# 24_price_waterfall.R - how each model builds the full-year claim frequency of a few example drivers, step by step
# Start: a reference driver (the GLM's base levels: BonusMalus 50, driver age 45, vehicle 2 years old, power 6, brand B12,
# diesel, Area C with density 500), full year of cover. Then one step per variable, ending at the example driver.
# Each step is the variable's exact Shapley value on the log scale against that single reference driver: the average change
# in log frequency from switching the variable from the reference value to the driver's value, over every order of
# switching the 7 variables (2^7 = 128 combinations, so exact). For the GLM and the GAM, which add effects on the log scale,
# this is exactly the multiplier of the driver's level (the relativity); for XGBoost and IBLM, any interaction between two
# variables is shared fairly between them. The steps multiply to the driver's predicted frequency (checked below).
# Example drivers are illustrations, not real policyholders; the frequencies are the models' own predictions for them.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
suppressPackageStartupMessages(library(mgcv))
train <- readRDS(file.path(DIR_DATA, "train.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); ispec <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds")); gam_final <- readRDS(file.path(DIR_DATA, "gam_final.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); booster <- xgb.load(file.path(DIR_DATA, "iblm_booster.model"))

PLAYERS <- list(BonusMalus = "BonusMalus", `Driver age` = "DrivAge", `Vehicle age` = "VehAge", `Vehicle power` = "VehPower",
                Brand = "VehBrand", Fuel = "VehGas", Area = c("Area", "Density"))
raw <- function(BonusMalus, DrivAge, VehAge, VehPower, VehBrand, VehGas, Area, Density) list(BonusMalus = BonusMalus, DrivAge = DrivAge,
  VehAge = VehAge, VehPower = VehPower, VehBrand = VehBrand, VehGas = VehGas, Area = Area, Density = Density)
REF <- raw(50, 45, 2, 6, "B12", "Diesel", "C", 500)
DRIVERS <- list(
  young = list(label = "Young driver in the city", desc = "Aged 20, BonusMalus 90, 3-year-old car, power 6, brand B1, petrol, Area E",
               x = raw(90, 20, 3, 6, "B1", "Regular", "E", 3500)),
  best = list(label = "Best record, countryside", desc = "Aged 50, BonusMalus 50, 12-year-old car, power 5, brand B12, petrol, Area A",
              x = raw(50, 50, 12, 5, "B12", "Regular", "A", 25)),
  weak = list(label = "Weak record, middle-aged", desc = "Aged 40, BonusMalus 110, 6-year-old car, power 7, brand B3, petrol, Area D",
              x = raw(110, 40, 6, 7, "B3", "Regular", "D", 1200)),
  older = list(label = "Older driver, new powerful car", desc = "Aged 72, BonusMalus 50, new car, power 10, brand B12, diesel, Area C",
               x = raw(50, 72, 0, 10, "B12", "Diesel", "C", 400)))

# One record per combination of variables switched to the driver's values (the rest at the reference)
template <- train[1, ]
make_rows <- function(x) {
  S <- as.matrix(expand.grid(rep(list(c(FALSE, TRUE)), length(PLAYERS)))); colnames(S) <- names(PLAYERS)
  d <- template[rep(1, nrow(S)), ]
  for (p in names(PLAYERS)) for (v in PLAYERS[[p]]) {
    val <- ifelse(S[, p], x[[v]], REF[[v]])
    d[[v]] <- if (is.factor(train[[v]])) factor(val, levels = levels(train[[v]])) else as.numeric(val)
  }
  d$Exposure <- 1; list(S = S, d = rebuild_features(d, spec) %>% mutate(LogExp = 0))
}
# Log full-year frequency of each model
log_f <- list(
  glm_final = function(d) predict(glm_final, d),
  gam = function(d) predict(gam_final, d),
  xgb = function(d) { x <- xgb.DMatrix(x_matrix(d, full_year = TRUE)); setinfo(x, "base_margin", rep(0, nrow(d))); predict(xgb, x, outputmargin = TRUE) },
  iblm = function(d) { x <- xgb.DMatrix(x_matrix(d, full_year = TRUE)); setinfo(x, "base_margin", rep(0, nrow(d)))
    c <- exp(predict(booster, x, outputmargin = TRUE)); predict(glm_final, d) + log(pmin(pmax(c, max(1 - ispec$trim, 0)), 1 + ispec$trim)) })
# How each step is labelled on the chart: the driver's own value of the variable
show_value <- function(x) c(BonusMalus = format(x$BonusMalus), `Driver age` = format(x$DrivAge),
  `Vehicle age` = if (x$VehAge == 0) "New" else sprintf("%d years", x$VehAge), `Vehicle power` = format(x$VehPower), Brand = x$VehBrand,
  Fuel = if (x$VehGas == "Regular") "Petrol" else x$VehGas, Area = x$Area)
shapley <- function(S, v) {
  n <- ncol(S); k <- rowSums(S); key <- apply(S, 1, function(r) sum(r * 2^(seq_along(r) - 1)))
  vv <- setNames(v, key)
  sapply(seq_len(n), function(j) { w <- !S[, j]
    sum(factorial(k[w]) * factorial(n - k[w] - 1) / factorial(n) * (vv[as.character(key[w] + 2^(j - 1))] - v[w])) })
}

out <- map_dfr(names(DRIVERS), function(dn) { r <- make_rows(DRIVERS[[dn]]$x)
  map_dfr(names(log_f), function(m) {
    v <- log_f[[m]](r$d); none <- v[rowSums(r$S) == 0]; all <- v[rowSums(r$S) == ncol(r$S)]
    phi <- shapley(r$S, v); stopifnot(abs(sum(phi) - (all - none)) < 1e-8)
    tibble(driver = dn, driver_label = DRIVERS[[dn]]$label, driver_desc = DRIVERS[[dn]]$desc, model = m,
           step = names(PLAYERS), value = unname(show_value(DRIVERS[[dn]]$x)), multiplier = exp(phi), reference_freq = exp(none), driver_freq = exp(all))
  }) })
save_tab("24_price_waterfall", out)
print(out %>% group_by(driver, model) %>% summarise(ref = first(reference_freq), freq = first(driver_freq), biggest = step[which.max(abs(log(multiplier)))], .groups = "drop"), n = 20)
cat("24_price_waterfall done\n")
