# 27_xai_test_and_local.R - Explainable AI, second part, for the dashboard.
#  1. SHAP values on 1,000 TEST policies, by the same method as step 26 (which used 1,000 training policies), so the
#     dashboard can show the two side by side: if a model learned real patterns, its SHAP picture looks the same on
#     policies it never saw.
#  2. Local XAI: a short list of test policies, picked by fixed rules (no hand-picking), and every model's full-year
#     predicted claim frequency for each: final GLM, GAM, XGBoost, IBLM and the proposed GLM (glm_toc).
#     Full year (Exposure = 1) because that is the price basis; the policy's own time on cover and claims are kept as facts.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
suppressPackageStartupMessages(library(mgcv))
test <- readRDS(file.path(DIR_DATA, "test.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); ispec <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds")); gam_final <- readRDS(file.path(DIR_DATA, "gam_final.rds"))
glm_toc <- readRDS(file.path(DIR_DATA, "glm_toc.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); booster <- xgb.load(file.path(DIR_DATA, "iblm_booster.model"))
xgb.parameters(xgb) <- list(nthread = 4); xgb.parameters(booster) <- list(nthread = 4)
lo_t <- max(1 - ispec$trim, 0); hi_t <- 1 + ispec$trim
prep <- function(d) rebuild_features(d, spec) %>% mutate(LogExp = log(Exposure))
booster_margin <- function(d, full_year = FALSE) { x <- xgb.DMatrix(x_matrix(d, full_year)); setinfo(x, "base_margin", rep(0, nrow(d))); predict(booster, x, outputmargin = TRUE) }
VARS <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Brand", "Fuel", "Area", "Time on cover")

### 1. SHAP values on 1,000 test policies (method as in step 26) ----
set.seed(SEED + 27); s <- prep(test[sample(nrow(test), 1000), ])
term_var <- function(t) case_when(grepl("BM_|BonusMalus", t) ~ "BonusMalus", grepl("DrivAge", t) ~ "Driver age", grepl("VehAge", t) ~ "Vehicle age",
  grepl("VehPower", t) ~ "Vehicle power", grepl("Brand", t) ~ "Brand", grepl("VehGas", t) ~ "Fuel", grepl("Area|Density", t) ~ "Area", grepl("LogExp", t) ~ "Time on cover")
additive_shap <- function(m) {
  tm <- predict(m, s, type = "terms"); tm <- sweep(tm, 2, colMeans(tm)); v <- term_var(colnames(tm)); stopifnot(!anyNA(v))
  sapply(VARS, function(x) if (any(v == x)) rowSums(tm[, v == x, drop = FALSE]) else rep(0, nrow(s)))
}
tree_shap <- function(model, d) {
  x <- xgb.DMatrix(x_matrix(d)); setinfo(x, "base_margin", rep(0, nrow(d)))
  ph <- predict(model, x, predcontrib = TRUE); cols <- colnames(ph); cols <- cols[cols != "BIAS"]
  v <- unname(c(GROUP_LABELS, Density = "Area")[ifelse(grepl("^Brand", cols), "Brand", ifelse(cols == "LogDensity", "Density", cols))])
  list(phi = sapply(VARS, function(x) rowSums(ph[, cols[v == x], drop = FALSE])), bias = ph[, "BIAS"])
}
phi_glm <- additive_shap(glm_final); phi_gam <- additive_shap(gam_final)
phi_xgb <- tree_shap(xgb, s)$phi
tb <- tree_shap(booster, s); raw <- rowSums(tb$phi) + tb$bias; trimmed <- log(pmin(pmax(exp(raw), lo_t), hi_t))
scale <- ifelse(abs(raw - trimmed) > 1e-12 & abs(rowSums(tb$phi)) > 1e-12, (trimmed - tb$bias) / rowSums(tb$phi), 1)
phi_iblm <- phi_glm + tb$phi * scale
chk <- function(phi, pred) sd(rowSums(phi) - pred)
lr <- function(m) predict(m, s) - log(s$Exposure)
c(glm = chk(phi_glm, lr(glm_final)), gam = chk(phi_gam, lr(gam_final)),
  xgb = chk(phi_xgb, predict(xgb, { x <- xgb.DMatrix(x_matrix(s)); setinfo(x, "base_margin", rep(0, nrow(s))); x }, outputmargin = TRUE)),
  iblm = chk(phi_iblm, lr(glm_final) + log(pmin(pmax(exp(booster_margin(s)), lo_t), hi_t)))) %>% print()
value_text <- tibble(BonusMalus = as.character(s$BonusMalus), `Driver age` = as.character(s$DrivAge), `Vehicle age` = as.character(s$VehAge),
  `Vehicle power` = as.character(s$VehPower), Brand = as.character(s$VehBrand), Fuel = ifelse(s$VehGas == "Regular", "Petrol", "Diesel"),
  Area = sprintf("%s (density %s)", s$Area, format(s$Density, big.mark = ",")), `Time on cover` = sprintf("%.2f years", s$Exposure))
value_num <- tibble(BonusMalus = s$BonusMalus, `Driver age` = s$DrivAge, `Vehicle age` = s$VehAge, `Vehicle power` = s$VehPower, Brand = NA_real_,
  Fuel = as.numeric(s$VehGas == "Regular"), Area = log(s$Density), `Time on cover` = s$Exposure) %>% mutate(across(everything(), ~percent_rank(.x)))
long <- function(phi, model) map_dfr(VARS, function(v) tibble(model, id = seq_len(nrow(s)), variable = v, value = value_text[[v]], colour = value_num[[v]], phi = phi[, v]))
shap <- bind_rows(long(phi_glm, "glm_final"), long(phi_gam, "gam"), long(phi_xgb, "xgb"), long(phi_iblm, "iblm"))
save_tab("27_shap_values_test", shap)
print(shap %>% group_by(model, variable) %>% summarise(mean_abs_pct = 100 * (exp(mean(abs(phi))) - 1), .groups = "drop") %>%
        pivot_wider(names_from = model, values_from = mean_abs_pct) %>% arrange(desc(glm_final)))

### 2. Local XAI: a few test policies, every model's full-year prediction ----
full <- test %>% mutate(Exposure = 1) %>% prep()          # full year: the price basis
r_glm <- exp(predict(glm_final, full)); r_gam <- exp(predict(gam_final, full)); r_toc <- exp(predict(glm_toc, full))
xf <- xgb.DMatrix(x_matrix(full, full_year = TRUE)); setinfo(xf, "base_margin", rep(0, nrow(full))); r_xgb <- exp(predict(xgb, xf, outputmargin = TRUE))
r_iblm <- r_glm * pmin(pmax(exp(booster_margin(full, full_year = TRUE)), lo_t), hi_t)
rate <- tibble(glm_final = r_glm, gam = r_gam, xgb = r_xgb, iblm = r_iblm, glm_toc = r_toc)
print(sapply(rate, function(x) sum(x * test$Exposure) / sum(test$Exposure)))   # sanity: average full-year rates
pol <- bind_cols(test %>% select(IDpol, ClaimNb, Exposure, DrivAge, BonusMalus, VehAge, VehPower, VehBrand, VehGas, Area, Density), rate)
# Fixed rules, one policy each: within a rule, the policy whose GLM price is closest to the rule's median (a typical member)
typical <- function(d) d[which.min(abs(log(d$glm_final) - median(log(d$glm_final)))), ]
rules <- list(
  "A typical policy"                         = pol,
  "Best record, middle-aged, full year"      = pol %>% filter(BonusMalus == 50, between(DrivAge, 40, 55), Exposure == 1),
  "Young driver with a weaker record"        = pol %>% filter(DrivAge <= 22, BonusMalus >= 85),
  "Malus driver (BonusMalus 100 and above)"  = pol %>% filter(BonusMalus >= 100, DrivAge >= 30),
  "Old car in the countryside"               = pol %>% filter(VehAge >= 15, Area %in% c("A", "B")),
  "Powerful car in a dense town"             = pol %>% filter(VehPower >= 10, Area %in% c("E", "F")))
local <- imap_dfr(rules, function(d, nm) typical(d) %>% mutate(case = nm, members = nrow(d)))
# plus the policy on which XGBoost and the GLM disagree most
dis <- pol %>% filter(!IDpol %in% local$IDpol) %>% slice_max(abs(log(xgb / glm_final)), n = 1, with_ties = FALSE) %>%
  mutate(case = "Where XGBoost and the GLM disagree most", members = nrow(pol))
# the average policy, for comparison: the GLM's full-year prediction averaged over the test policies (weighted by time on cover)
local <- bind_rows(local, dis) %>% mutate(order = row_number(), avg_full_year = sum(r_glm * test$Exposure) / sum(test$Exposure)) %>% relocate(order, case)
stopifnot(!anyDuplicated(local$IDpol))
save_tab("27_local_policies", local)
print(local %>% mutate(across(c(glm_final:glm_toc), ~round(100 * .x, 1))), width = 250)

### 3. Local XAI, why: each factor's share of one policy's full-year prediction, in every model ----
# One exact method for all five models: Shapley values over the 7 factors (Area and density together), with a
# background of 500 test policies, all at a full year. v(S) = the average, over the background, of the log prediction
# when the factors in S take this policy's values and the others keep the background's. The shares add up exactly to
# log(this policy's prediction) - v(none), the log of the model's typical full-year policy (geometric mean). Time on
# cover is a full year for everyone here, so it has no share.
GROUPS <- list(BonusMalus = "BonusMalus", `Driver age` = "DrivAge", `Vehicle age` = "VehAge", `Vehicle power` = "VehPower",
               Brand = "VehBrand", Fuel = "VehGas", Area = c("Area", "Density"))
set.seed(SEED + 28); bg <- test[sample(nrow(test), 500), ] %>% mutate(Exposure = 1)
log_f <- list(
  glm_final = function(d) predict(glm_final, d),
  gam       = function(d) predict(gam_final, d),
  xgb       = function(d) { x <- xgb.DMatrix(x_matrix(d, full_year = TRUE)); setinfo(x, "base_margin", rep(0, nrow(d))); predict(xgb, x, outputmargin = TRUE) },
  iblm      = function(d) predict(glm_final, d) + log(pmin(pmax(exp(booster_margin(d, full_year = TRUE)), lo_t), hi_t)),
  glm_toc   = function(d) predict(glm_toc, d))
k <- length(GROUPS); subsets <- as.matrix(expand.grid(rep(list(c(FALSE, TRUE)), k))); colnames(subsets) <- names(GROUPS)
size <- rowSums(subsets); key <- function(m) apply(m, 1, function(r) paste(as.integer(r), collapse = ""))
idx <- setNames(seq_len(nrow(subsets)), key(subsets))
why_one <- function(p) {
  sub <- rep(seq_len(nrow(subsets)), each = nrow(bg)); big <- bg[rep(seq_len(nrow(bg)), nrow(subsets)), ]
  for (g in names(GROUPS)) { on <- subsets[sub, g]; for (col in GROUPS[[g]]) big[[col]][on] <- p[[col]] }
  big <- prep(big)
  v <- sapply(log_f, function(f) as.numeric(tapply(f(big), sub, mean)))            # subsets x models
  phi <- sapply(names(GROUPS), function(g) {
    without <- which(!subsets[, g]); with <- subsets[without, , drop = FALSE]; with[, g] <- TRUE
    w <- factorial(size[without]) * factorial(k - size[without] - 1) / factorial(k)
    colSums(w * (v[idx[key(with)], , drop = FALSE] - v[without, , drop = FALSE])) })  # models x factors
  list(phi = phi, base = v[size == 0, ], full = v[size == k, ])
}
why_text <- function(p) c(BonusMalus = as.character(p$BonusMalus), `Driver age` = as.character(p$DrivAge), `Vehicle age` = as.character(p$VehAge),
  `Vehicle power` = as.character(p$VehPower), Brand = as.character(p$VehBrand), Fuel = ifelse(p$VehGas == "Regular", "Petrol", "Diesel"),
  Area = sprintf("%s (density %s)", p$Area, format(p$Density, big.mark = ",")))
why <- map_dfr(seq_len(nrow(local)), function(j) {
  p <- test[test$IDpol == local$IDpol[j], ] %>% mutate(Exposure = 1); stopifnot(nrow(p) == 1)
  w <- why_one(p); txt <- why_text(p)
  # checks: shares add up to the prediction, and the prediction is the one in the bar chart
  stopifnot(max(abs(rowSums(w$phi) + w$base - w$full)) < 1e-8, max(abs(w$full - log(unlist(local[j, names(log_f)])))) < 1e-6)
  map_dfr(names(log_f), function(m) tibble(order = local$order[j], model = m, variable = names(GROUPS), value = unname(txt[names(GROUPS)]),
                                            phi = unname(w$phi[m, ]), base = exp(w$base[[m]]), pred = exp(w$full[[m]])))
})
save_tab("27_local_why", why)
print(why %>% filter(order == 7) %>% mutate(pct = round(100 * (exp(phi) - 1))) %>% select(model, variable, pct) %>%
        pivot_wider(names_from = model, values_from = pct))
print(why %>% distinct(model, base) %>% mutate(base = round(100 * base, 2)))
cat("27_xai_test_and_local done\n")
