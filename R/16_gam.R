# 16_gam.R - Stage 2, Model A: a Poisson GAM (mgcv), tuned on the same 10 folds as the GLM
# Smooth curves replace the GLM's bands and hinges, so the data choose each shape, with a penalty that stops them wiggling.
# Tuning surface (as in the brief): basis, k (maximum flexibility of each smooth), te() vs ti() interactions, family (Poisson vs NB).
# Also tested: brand as a random effect (credibility-weighted, all 11 brands) and log density instead of Area.
# Selection rule, as in Stage 1: lowest CV deviance; anything within 5 points of the best counts as a tie and the simpler option wins.
# Like the GLM, the GAM has a time-on-cover term that is fitted but not charged: prices and rankings use a full year of cover.
source("R/00_helpers.R"); source("R/00_validation.R")
suppressPackageStartupMessages(library(mgcv))
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
prep <- function(d) d %>% mutate(LogExp = log(Exposure), VehBrand = factor(VehBrand, levels = levels(train$VehBrand)), VehPowerC = pmin(VehPower, 12))
train <- prep(train); test <- prep(test)
TIE <- 5
t0 <- Sys.time()

### Fitting and scoring ----
fit_gam <- function(f, d, fam = "poisson") bam(f, family = if (fam == "nb") nb() else poisson(), data = d, method = "fREML", discrete = TRUE, nthreads = 4)
cv_score <- function(f, fam = "poisson") {
  dev <- sapply(1:10, function(k) { h <- train$Fold == k; m <- fit_gam(f, train[!h, ], fam); poisson_deviance(predict(m, train[h, ], type = "response"), train$ClaimNb[h]) })
  m <- fit_gam(f, train, fam)
  list(cv = sum(dev), folds = dev, edf = sum(m$edf), test = poisson_deviance(predict(m, test, type = "response"), test$ClaimNb), model = m)
}
log_rows <- list()
# in_order = TRUE: options are listed simplest first, and a tie goes to the first listed (used where edf barely differ, e.g. family)
run_stage <- function(stage, options, fam = rep("poisson", length(options)), in_order = FALSE) {
  res <- imap(options, function(f, nm) { s <- cv_score(as.formula(f), fam[match(nm, names(options))])
    cat(sprintf("%-14s %-52s CV %9.1f  edf %5.1f  test %7.1f  [%s]\n", stage, nm, s$cv, s$edf, s$test, format(round(difftime(Sys.time(), t0, units = "mins"), 1)))); s })
  tab <- tibble(stage, option = names(options), formula = unlist(options), family = fam, edf = map_dbl(res, "edf"), cv_deviance = map_dbl(res, "cv"), test_deviance = map_dbl(res, "test")) %>%
    mutate(vs_best = cv_deviance - min(cv_deviance), within_tie = vs_best <= TIE)
  # Rule: among options within TIE of the best, take the fewest effective parameters
  pick <- tab %>% mutate(pos = row_number()) %>% filter(within_tie) %>% { if (in_order) arrange(., pos) else arrange(., edf, cv_deviance) } %>% slice(1) %>% pull(option)
  tab <- tab %>% mutate(chosen = option == pick); log_rows[[stage]] <<- tab
  list(option = pick, formula = options[[pick]], family = fam[match(pick, names(options))], fit = res[[pick]])
}
terms_to_formula <- function(tt) paste("ClaimNb ~ offset(log(Exposure)) +", paste(unlist(tt), collapse = " + "))
mk_terms <- function(B, K) list(bm = sprintf("s(BonusMalusCap, bs = '%s', k = %d)", B, K), da = sprintf("s(DrivAge, bs = '%s', k = %d)", B, K),
  va = sprintf("s(VehAge, bs = '%s', k = %d)", B, K), vp = sprintf("s(VehPowerC, bs = '%s', k = %d)", B, min(K, 6)),
  brand = "VehBrandGrp", gas = "VehGas", area = "AreaInt", exp = sprintf("s(LogExp, bs = '%s', k = %d)", B, min(K, 6)))

### Stage 1: basis (k = 10) ----
s1 <- run_stage("1. Basis", list("Thin-plate regression spline (tp)" = terms_to_formula(mk_terms("tp", 10)), "Cubic regression spline (cr)" = terms_to_formula(mk_terms("cr", 10))), in_order = TRUE)
B <- if (grepl("(cr)", s1$option, fixed = TRUE)) "cr" else "tp"

### Stage 2: k, the most flexibility each smooth may use (the penalty then decides how much it does use) ----
s2 <- run_stage("2. k", setNames(map(c(5, 10, 20), ~terms_to_formula(mk_terms(B, .x))), paste("k =", c(5, 10, 20))))
K <- as.integer(sub("k = ", "", s2$option)); tt <- mk_terms(B, K)

### Stage 3: brand ----
tt_re <- modifyList(tt, list(brand = "s(VehBrand, bs = 're')"))
s3 <- run_stage("3. Brand", list("B12 / Other (as the GLM)" = terms_to_formula(tt), "All 11 brands, random effect (credibility-weighted)" = terms_to_formula(tt_re)))
if (grepl("random", s3$option)) tt <- tt_re

### Stage 4: location ----
tt_den <- modifyList(tt, list(area = sprintf("s(LogDensity, bs = '%s', k = %d)", B, K)))
s4 <- run_stage("4. Location", list("Area as 1-5 (as the GLM)" = terms_to_formula(tt), "Smooth of log density" = terms_to_formula(tt_den)))
if (grepl("density", s4$option)) tt <- tt_den
area_var <- if (grepl("density", s4$option)) "LogDensity" else "AreaInt"

### Stage 5: interactions. ti() adds only the joint effect on top of the main smooths; te() replaces both mains with one surface ----
kk <- min(K, 6)
ia <- list("None" = terms_to_formula(tt),
  "+ ti(BonusMalus, driver age)" = terms_to_formula(c(tt, sprintf("ti(BonusMalusCap, DrivAge, bs = '%s', k = c(%d, %d))", B, kk, kk))),
  "te(BonusMalus, driver age) replacing both" = terms_to_formula(c(tt[setdiff(names(tt), c("bm", "da"))], sprintf("te(BonusMalusCap, DrivAge, bs = '%s', k = c(%d, %d))", B, kk, kk))),
  "+ ti(vehicle age, driver age)" = terms_to_formula(c(tt, sprintf("ti(VehAge, DrivAge, bs = '%s', k = c(%d, %d))", B, kk, kk))),
  "+ ti(driver age, location)" = terms_to_formula(c(tt, sprintf("ti(DrivAge, %s, bs = '%s', k = c(%d, %d))", area_var, B, kk, if (area_var == "AreaInt") 4 else kk))))
s5 <- run_stage("5. Interaction", ia)
f_best <- s5$formula

### Stage 6: family ----
s6 <- run_stage("6. Family", list("Poisson" = f_best, "Negative Binomial" = f_best), fam = c("poisson", "nb"), in_order = TRUE)
gam_final <- s6$fit$model; fam_final <- s6$family

tuning <- bind_rows(log_rows) %>% mutate(across(c(edf, cv_deviance, test_deviance, vs_best), ~round(.x, 2)))
save_tab("16_gam_tuning", tuning %>% select(-formula))
saveRDS(list(formula = f_best, family = fam_final, basis = B, k = K, choices = map_chr(list(s1, s2, s3, s4, s5, s6), "option")), file.path(DIR_DATA, "gam_spec.rds"))
saveRDS(gam_final, file.path(DIR_DATA, "gam_final.rds"))

### Diagnostics: is k big enough? (k-index well below 1 with a small p-value means a smooth wants more flexibility) ----
kc <- k.check(gam_final); save_tab("16_gam_kcheck", tibble(term = rownames(kc), as_tibble(kc)) %>% rename(k_index = `k-index`, p_value = `p-value`))
sm <- summary(gam_final)
save_tab("16_gam_terms", bind_rows(
  tibble(term = rownames(sm$p.table), type = "parametric", estimate = sm$p.table[, 1], edf = NA_real_, p_value = sm$p.table[, 4]),
  tibble(term = rownames(sm$s.table), type = "smooth", estimate = NA_real_, edf = sm$s.table[, "edf"], p_value = sm$s.table[, "p-value"])))

### Shapes: GAM curve (with 95% band) against the GLM's multipliers, everything else held at a reference policy ----
glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds")); spec <- readRDS(file.path(DIR_DATA, "final_spec.rds"))
glm_data <- function(d) d %>% mutate(VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels), BM_rise = pmin(BonusMalusCap, 65), BM_h90 = pmax(BonusMalusCap - 90, 0))
ref <- train %>% slice(1) %>% mutate(BonusMalusCap = 50, BonusMalus = 50, DrivAge = 45, VehAge = 2, VehPower = 6, VehPowerC = 6, VehBrand = factor("B12", levels(train$VehBrand)),
  VehBrandGrp = factor("B12", levels(train$VehBrandGrp)), VehGas = factor("Diesel", levels(train$VehGas)), AreaInt = 3L, Area = factor("C", levels(train$Area)),
  Density = 500L, LogDensity = log(500), Exposure = 1, LogExp = 0, DrivAgeBand = factor("36-55", levels(train$DrivAgeBand)), VehAgeBand = factor("0-4", levels(train$VehAgeBand)))
curve_for <- function(var, grid, label) {
  g <- ref[rep(1, length(grid)), ]; g[[var]] <- grid
  if (var == "BonusMalusCap") g$BonusMalus <- grid
  if (var == "DrivAge") g$DrivAgeBand <- relevel(drivage_band(grid), "36-55")
  if (var == "VehAge") g$VehAgeBand <- vehage_band(grid)
  if (var == "VehPowerC") g$VehPower <- grid
  if (var == "LogExp") g$Exposure <- exp(grid)
  if (var == "LogDensity") g$Density <- exp(grid)
  X <- predict(gam_final, g, type = "lpmatrix"); X0 <- predict(gam_final, ref, type = "lpmatrix")
  # lpmatrix leaves out the offset, so add the change in log(exposure) back (it only differs on the time-on-cover curve)
  D <- sweep(X, 2, X0[1, ]); eta <- drop(D %*% coef(gam_final)) + log(g$Exposure) - log(ref$Exposure); se <- sqrt(pmax(rowSums((D %*% gam_final$Vp) * D), 0))
  glm_rel <- exp(predict(glm_final, glm_data(g)) - predict(glm_final, glm_data(ref)))
  tibble(variable = label, x = if (var == "LogExp") exp(grid) else if (var == "LogDensity") exp(grid) else grid,
         gam = exp(eta), lo = exp(eta - 1.96 * se), hi = exp(eta + 1.96 * se), glm = glm_rel)
}
curves <- bind_rows(curve_for("BonusMalusCap", 50:125, "BonusMalus"), curve_for("DrivAge", 18:90, "Driver age"), curve_for("VehAge", 0:25, "Vehicle age"),
  curve_for("VehPowerC", 4:12, "Vehicle power"), curve_for("LogExp", log(seq(0.02, 1, by = 0.02)), "Years on cover"),
  if (area_var == "LogDensity") curve_for("LogDensity", log(seq(10, 20000, length.out = 80)), "Density"))
save_tab("16_gam_curves", curves)
p <- ggplot(curves, aes(x)) + geom_ribbon(aes(ymin = lo, ymax = hi), fill = COL$blue, alpha = 0.18) + geom_line(aes(y = gam, colour = "GAM"), linewidth = 0.9) +
  geom_step(aes(y = glm, colour = "Final GLM"), linewidth = 0.6, direction = "mid") + geom_hline(yintercept = 1, colour = COL$ink2, linewidth = 0.3) +
  facet_wrap(~variable, scales = "free", ncol = 3) + scale_colour_manual(values = c(GAM = COL$blue, `Final GLM` = COL$orange)) + scale_y_log10() +
  labs(title = "The GAM's smooth curves against the GLM's multipliers", subtitle = "Relative to a reference policy (BonusMalus 50, age 45, vehicle 2 years, power 6, full year); band = GAM 95% limits",
       x = NULL, y = "Relativity (log scale)", colour = NULL, caption = "Training data.") + theme(legend.position = "top")
save_fig("16_gam_vs_glm_shapes", p, w = 10, h = 6.2)

### Validation: same suite as every Stage 1 model ----
edf_total <- sum(gam_final$edf)
validate_model("gam", "GAM (Model A)", sprintf("Stage 2 Model A: GAM, %s basis, k = %d, %s", B, K, ifelse(fam_final == "nb", "Negative Binomial", "Poisson")),
  fitted(gam_final), predict(gam_final, test, type = "response"), train, test, n_params = round(edf_total, 1), accent = COL$blue,
  rate_test = predict(gam_final, full_year(test), type = "response"), rate_train = predict(gam_final, full_year(train), type = "response"))
cat(sprintf("\nChosen: %s\nEffective parameters %.1f. CV %.1f. Done in %s.\n", paste(map_chr(list(s1, s2, s3, s4, s5, s6), "option"), collapse = " | "), edf_total, s6$fit$cv,
            format(round(difftime(Sys.time(), t0, units = "mins"), 1))))
