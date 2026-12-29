# 12_dashboard_assets.R - export everything the Shiny dashboard needs into dashboard/assets/
# The app reads only these files: no raw data, no CASdatasets, no model refitting at runtime.
# Registry pattern: every model in outputs/tables/model_registry.csv gets a bundle dashboard/assets/models/<slug>.rds
# with the same elements, so Stage 2 models appear in the dashboard by being registered and re-running this script.
source("R/00_helpers.R")
A <- "dashboard/assets"; dir.create(file.path(A, "models"), recursive = TRUE, showWarnings = FALSE)
rd <- function(f) read.csv(file.path(DIR_TAB, f), check.names = FALSE, encoding = "UTF-8")
GROUP_LABELS_DASH <- c(BonusMalus = "BonusMalus", DrivAge = "Driver age", VehAge = "Vehicle age", VehPower = "Vehicle power", AreaInt = "Area", LogDensity = "Density", FuelRegular = "Fuel", LogExp = "Time on cover", Brand = "Brand")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))

### 1. EDA tab ----
oneway_vars <- c(ExposureBand = "Years on cover", VehPower = "Vehicle power", VehAge = "Vehicle age", DrivAge = "Driver age",
                 BonusMalus = "BonusMalus", VehBrand = "Vehicle brand", VehGas = "Fuel", Area = "Area", Density = "Population density")
oneway <- imap(oneway_vars, function(label, v) rd(paste0("02_oneway_", v, ".csv")) %>% mutate(level = factor(level, unique(level)), variable = label))
decisions <- tibble(
  decision = c("Vehicle age", "BonusMalus cap", "Brand", "Area or density", "Driver age"),
  chosen = c("Bands 0-4 / 5-9 / 10-14 / 15+", "Cap at 125", "B12 against all other brands", "Area as a scale from 1 (A) to 5 (E)", "Bands 18-23 / 24-35 / 36-55 / 56+"),
  why = c("Risk rises to a peak at 5-9 years and then falls, so a straight line is wrong (+11.3 CV deviance). These bands match a smooth curve (+0.2) and fit in a rate table.",
          "Only 48 training policies (8 claims) sit above 125, too few to price. A curve fits best capped at 125 (+11 at 150, +16 with no cap).",
          "B12 is the only brand clearly apart from the rest. A three-way grouping looked better until the groups were re-chosen inside each fold, when it lost (8.3 worse, 2 of 10 folds).",
          "Area and density are almost the same variable (correlation 0.97). Area scores better (5.1 lower) and is easier to explain; with both in, density's sign flips.",
          "Four bands beat seven finer bands by 31 and a spline by 19. Once BonusMalus is in the model, ages 24-35 are the lowest risk."))
expo_hist <- train %>% mutate(bin = pmin(floor(Exposure / 0.05), 19)) %>% group_by(bin) %>%
  summarise(records = n(), .groups = "drop") %>% mutate(from = bin * 0.05, to = from + 0.05)
eda <- list(profile = rd("01_portfolio_profile.csv"), split = rd("01_split_summary.csv"), caps = rd("01_caps_applied.csv"),
            split_records = rd("01_split_records.csv"), oneway = oneway, exposure_hist = expo_hist,
            correlation = rd("02_correlation.csv"), bivariate_age_bm = rd("02_bivariate_DrivAge_BonusMalus.csv"),
            bivariate_vehage_brand = rd("02_bivariate_VehAge_Brand.csv"), brand_credibility = rd("02_brand_credibility.csv"),
            decisions = decisions, decision_cv = rd("03_feature_decisions_cv.csv"), drivage_adjusted = rd("03_drivage_adjusted.csv"))
saveRDS(eda, file.path(A, "eda.rds"))

### 2. Rating plan of the final GLM (full-year tariff), checked against the model ----
FINAL <- "glm_final"
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds"))
train <- apply_final_spec(train, spec); test <- apply_final_spec(test, spec)
m <- readRDS(file.path(DIR_DATA, "glm_final.rds")); b <- coef(m)
base_profile <- c(`Vehicle power` = spec$power_labels[1], `Vehicle age` = "0-4", `Driver age` = "36-55", BonusMalus = "50", Brand = "B12", Fuel = "Diesel", Area = "A")
base_rate <- unname(exp(b["(Intercept)"] + 50 * b["BM_rise"] + 1 * b["AreaInt"]))
bm_curve_of <- function(cf, bm) cf["BM_rise"] * (pmin(bm, 65) - 50) + cf["BM_h90"] * pmax(bm - 90, 0)
fac_tab <- function(v, label, lv = levels(train[[v]])) tibble(factor = label, level = lv, relativity = unname(exp(coalesce(b[paste0(v, lv)], 0))))
bm <- 50:BM_CAP
plan <- bind_rows(
  fac_tab("VehPowerGrp", "Vehicle power"), fac_tab("VehAgeBand", "Vehicle age"),
  fac_tab("DrivAgeBand", "Driver age", c("18-23", "24-35", "36-55", "56+")),
  tibble(factor = "BonusMalus", level = as.character(bm), relativity = unname(exp(bm_curve_of(b, bm)))),
  fac_tab("VehBrandGrp", "Brand"), fac_tab("VehGas", "Fuel"),
  tibble(factor = "Area", level = LETTERS[1:5], relativity = unname(exp(b["AreaInt"] * (0:4)))))
# Lookups from raw policy values to rating levels, so the calculator needs no banding code
lookups <- list(
  `Vehicle power` = tibble(raw = 4:15, level = as.character(cut(4:15, spec$power_breaks, spec$power_labels))),
  `Vehicle age` = tibble(raw = 0:40, level = as.character(vehage_band(0:40))),
  `Driver age` = tibble(raw = 18:90, level = as.character(drivage_band(18:90))),
  BonusMalus = tibble(raw = 50:230, level = as.character(pmin(50:230, BM_CAP))),
  Brand = tibble(raw = paste0("B", c(1:6, 10:14)), level = ifelse(raw == "B12", "B12", "Other")))
# Check: base rate x relativities reproduces the model's full-year prediction for every test policy
rel_of <- function(f, l) plan$relativity[match(paste(f, l), paste(plan$factor, plan$level))]
calc <- base_rate * rel_of("Vehicle power", as.character(test$VehPowerGrp)) * rel_of("Vehicle age", as.character(test$VehAgeBand)) *
  rel_of("Driver age", as.character(test$DrivAgeBand)) * rel_of("BonusMalus", as.character(test$BonusMalusCap)) *
  rel_of("Brand", as.character(test$VehBrandGrp)) * rel_of("Fuel", as.character(test$VehGas)) * rel_of("Area", as.character(test$Area))
pred <- predict(m, full_year(test), type = "response")
cat(sprintf("Rating plan check: largest relative difference from the model %.2e over %d test policies\n", max(abs(calc / pred - 1)), nrow(test)))
stopifnot(max(abs(calc / pred - 1)) < 1e-8)
rating_plan <- list(base_rate = base_rate, base_profile = base_profile, relativities = plan, lookups = lookups,
                    exposure_power = unname(1 + b["LogExp"]),
                    note = "Full-year tariff. The time-on-cover term is fitted but not charged; the overall level is set separately in pricing.")
write.csv(bind_rows(tibble(factor = "Base rate (full year)", level = paste(names(base_profile), base_profile, sep = " ", collapse = ", "), relativity = base_rate), plan) %>%
            mutate(relativity = round(relativity, 4)), file.path(DIR_TAB, "12_rating_plan.csv"), row.names = FALSE)

### 2b. EDA credibility checks (classical limited-fluctuation credibility) ----
# Full credibility: 90% chance the observed frequency is within 5% of the true one -> (1.645 / 0.05)^2 = 1,082 claims.
# Below that, Z = sqrt(claims / 1,082). Computed for the raw EDA levels and for the final model's rating levels (training data).
FULL_CRED <- (qnorm(0.95) / 0.05)^2
zf <- function(claims) pmin(1, sqrt(claims / FULL_CRED))
cred_raw <- imap_dfr(oneway, ~ .x %>% transmute(key = .y, variable = as.character(variable), level = as.character(level), policies, exposure, claims, freq))
model_levels <- list(`Vehicle power` = train$VehPowerGrp, `Vehicle age` = train$VehAgeBand, `Driver age` = factor(train$DrivAgeBand, c("18-23", "24-35", "36-55", "56+")),
                     BonusMalus = cut(train$BonusMalusCap, c(49, 50, 64, 90, 100, BM_CAP), c("50", "51-64", "65-90", "91-100", "101-125")),
                     Brand = train$VehBrandGrp, Fuel = train$VehGas, Area = train$Area)
cred_model <- imap_dfr(model_levels, ~ tibble(level = .x, claims = train$ClaimNb, exposure = train$Exposure) %>% group_by(level) %>%
                         summarise(policies = n(), exposure = sum(exposure), claims = sum(claims), .groups = "drop") %>%
                         transmute(key = .y, variable = .y, level = as.character(level), policies, exposure, claims, freq = claims / exposure))
stopifnot(all(cred_model %>% count(variable, wt = claims) %>% pull(n) == sum(train$ClaimNb)))
eda$credibility <- list(full_standard = FULL_CRED, raw = cred_raw %>% mutate(Z = zf(claims)), model = cred_model %>% mutate(Z = zf(claims)),
  handling = c(`Years on cover` = "Not a rating factor: enters as a continuous time-on-cover term.", `Vehicle power` = "Grouped: 4-9 and 10+.",
               `Vehicle age` = "Banded: 0-4, 5-9, 10-14, 15+.", `Driver age` = "Banded: 18-23, 24-35, 36-55, 56+.",
               BonusMalus = "A piecewise line capped at 125: thin high levels borrow strength from the slope fitted across all levels.",
               `Vehicle brand` = "Grouped: B12 against all other brands.", Fuel = "Two large levels, used as they are.",
               Area = "One slope across A to E, so the thin rural levels borrow strength from the others.", `Population density` = "Not used: Area carries the same information.",
               Brand = "B12 against all other brands.", `Model levels` = "Z counts only the claims in each level. The 95% limits on the Final GLM Relativities panel give the model's own view of how well each multiplier is supported."))
eda$bivariate_age_bm <- eda$bivariate_age_bm %>% mutate(Z = zf(claims))
eda$bivariate_vehage_brand <- eda$bivariate_vehage_brand %>% mutate(Z = zf(claims), credible = exposure >= 50)

### 2c. EDA explorer: a two-way table for every pair of the nine variables ----
# Training data only, as in 02_eda.R. Coarse bands (2 to 6 per variable) keep the cells large enough to read;
# the BonusMalus and driver-age bands are the ones used in the memo's bivariate view.
# A cell under 50 policy-years is marked thin (the memo's rule for two-way cells).
tc <- readRDS(file.path(DIR_DATA, "train_clean.rds"))
cl2 <- function(x, b, l) cut(x, b, labels = l, include.lowest = TRUE)
pb <- tc %>% transmute(ClaimNb, Exposure,
  ExposureBand = cl2(Exposure, c(0, 0.1, 0.25, 0.5, 0.99, 1), c("Under 0.1", "0.1-0.25", "0.25-0.5", "0.5-<1", "Full year")),
  VehPower = cl2(VehPower, c(3, 4, 5, 6, 7, 9, 100), c("4", "5", "6", "7", "8-9", "10+")),
  VehAge = vehage_band(VehAge), DrivAge = drivage_band(DrivAge),
  BonusMalus = cl2(BonusMalus, c(49, 50, 64, 90, 400), c("50", "51-64", "65-90", "91+")),
  VehBrand = factor(ifelse(VehBrand == "B12", "B12", "Other brands"), c("B12", "Other brands")),
  VehGas = factor(VehGas), Area = factor(as.character(Area)),
  Density = cl2(Density, c(0, 100, 500, 2000, 1e6), c("Up to 100", "101-500", "501-2k", "Over 2k")))
pair_keys <- combn(names(oneway_vars), 2, simplify = FALSE)
eda$pairs <- setNames(lapply(pair_keys, function(k) pb %>% group_by(a = .data[[k[1]]], b = .data[[k[2]]]) %>%
  summarise(policies = n(), exposure = sum(Exposure), claims = sum(ClaimNb), .groups = "drop") %>%
  mutate(freq = claims / exposure, thin = exposure < 50, a = as.character(a), b = as.character(b))), vapply(pair_keys, paste, "", collapse = "|"))
eda$pair_levels <- lapply(pb[names(oneway_vars)], levels)
eda$labels <- oneway_vars
eda$average <- sum(tc$ClaimNb) / sum(tc$Exposure)
eda$n_train <- list(records = nrow(tc), claims = sum(tc$ClaimNb), exposure = sum(tc$Exposure))
stopifnot(length(eda$pairs) == 36, all(vapply(eda$pairs, function(d) sum(d$claims), 0) == sum(tc$ClaimNb)), !anyNA(unlist(lapply(eda$pairs, `[[`, "a"))))
saveRDS(eda, file.path(A, "eda.rds"))
cat(sprintf("Credibility: full standard %.0f claims; raw levels with Z < 0.3: %d of %d; model levels: %d of %d\n", FULL_CRED,
            sum(eda$credibility$raw$Z < 0.3), nrow(cred_raw), sum(eda$credibility$model$Z < 0.3), nrow(cred_model)))

### 3. Final GLM tab: uncertainty, BonusMalus band, time on cover, evolution ----
boot <- readRDS(file.path(DIR_DATA, "bootstrap_coefs.rds"))
stopifnot(identical(colnames(boot), names(b)))                     # refits must belong to the final model
cb <- apply(boot, 1, bm_curve_of, bm = bm)
bm_curve <- tibble(BonusMalus = bm, relativity = plan$relativity[plan$factor == "BonusMalus"],
                   lo = exp(apply(cb, 1, quantile, 0.025)), hi = exp(apply(cb, 1, quantile, 0.975)),
                   straight_line_base_glm = exp(coef(readRDS(file.path(DIR_DATA, "glm_base_poisson.rds")))["BonusMalusCap"] * (bm - 50)))
ev <- c(bm_ref = rd("07_feature_confirm.csv")$cv_deviance[1], fe = rd("07_feature_confirm.csv") %>% filter(str_detect(option, "^Hinges at 65 and 90")) %>% pull(cv_deviance),
        enet = readRDS(file.path(DIR_DATA, "elastic_net.rds"))$best$cv_deviance, fix = rd("10_fix_candidates.csv") %>% filter(option == "+ log-exposure slope") %>% pull(cv_deviance),
        final = rd("10b_simplify_candidates.csv") %>% filter(chosen %in% c(TRUE, "TRUE")) %>% pull(cv_deviance))
evolution <- rd("model_registry.csv") %>% filter(slug %in% c("glm_base", "glm_fe", "enet", "glm_fix", FINAL)) %>% left_join(tibble(slug = c("glm_base", "glm_fe", "enet", "glm_fix", FINAL), cv_deviance = unname(ev)), by = "slug")
final <- list(slug = FINAL, rating_plan = rating_plan, coefficients = rd("10b_glm_final_coefficients.csv"), bootstrap = rd("11_bootstrap_relativities.csv"),
              simplify_candidates = rd("10b_simplify_candidates.csv"), price_movement = rd("10b_price_movement.csv"), power_spec = spec,
              bm_curve = bm_curve, bm_slopes = rd("11_bootstrap_bm_slopes.csv"), price_stability = rd("11_bootstrap_price_stability.csv"),
              exposure_curve = tibble(exposure = seq(0.02, 1, by = 0.02), fitted_share = exposure^rating_plan$exposure_power, pro_rata = exposure),
              exposure_diagnostics = rd("10_exposure_diagnostics.csv"), fix_candidates = rd("10_fix_candidates.csv"), relativity_changes = rd("10_relativity_changes.csv"),
              interactions = list(grid = rd("08_elastic_net_grid.csv"), single_pairs = rd("08_single_pairs.csv"), lasso_path = rd("08_lasso_path.csv"), noise = rd("08_noise_benchmark.csv")),
              feature_search = rd("07_feature_search.csv"), evolution = evolution)
saveRDS(final, file.path(A, "final_glm.rds"))

### 4. Model bundles: one per registered model, identical structure (the registry pattern) ----
# Each bundle carries a model card. Stage 2 models add their own card row here (or in their script) with the same fields.
reg <- rd("model_registry.csv")
# Card = short set-up fields + a rating factor table (factor | how it enters | levels), so the dashboard can lay it out cleanly.
phi_of <- function(f) { g <- readRDS(file.path(DIR_DATA, f)); sprintf("%.2f", sum(residuals(g, "pearson")^2) / df.residual(g)) }
fac <- function(...) tibble::tribble(~factor, ~form, ~levels, ...)
f_vehage <- fac("Vehicle age", "4 bands", "0-4 (base), 5-9, 10-14, 15+")
f_drivage <- fac("Driver age", "4 bands", "36-55 (base), 18-23, 24-35, 56+")
f_rest <- fac("Brand", "2 groups", "B12 (base), Other", "Fuel", "2 levels", "Diesel (base), Regular", "Area", "Scale 1 to 5", "A (base) to E, same multiplier per step")
f_bm_hinge <- fac("BonusMalus", "Hinged line, capped at 125", "Slopes change at 65 and 90; base 50")
f_power7 <- fac("Vehicle power", "7 levels", "4 (base), 5, 6, 7, 8, 9, 10+")
f_time <- fac("Time on cover", "Fitted, not charged", sprintf("Claims grow with exposure^%.2f; the tariff is a full-year price", rating_plan$exposure_power))
glm_setup <- list(family = "GLM", distribution = "Poisson", link = "Log",
                  method = "Maximum likelihood; every choice compared by 10-fold CV deviance (folds by policy group)",
                  errors = "Standard errors scaled for overdispersion (quasi-Poisson)")
offset_only <- list(exposure = "Offset", exposure_detail = "log(exposure): claims in proportion to time on cover")
with_time <- list(exposure = "Offset + fitted term", exposure_detail = sprintf("power %.2f; not charged", rating_plan$exposure_power))
cards <- list(
  glm_base = c(glm_setup, offset_only, dispersion = phi_of("glm_base_poisson.rds"),
               list(factors = bind_rows(f_power7, f_vehage, f_drivage, fac("BonusMalus", "Straight line, capped at 125", "Base 50"), f_rest))),
  glm_fe = c(glm_setup, offset_only, dispersion = phi_of("glm_fe.rds"),
             list(factors = bind_rows(f_power7, f_vehage, f_drivage, f_bm_hinge, f_rest))),
  enet = c(glm_setup[c("family", "distribution", "link")], offset_only,
           list(method = "Elastic net (glmnet); alpha and lambda chosen by 10-fold CV", errors = "Penalised fit: no standard errors",
                factors = bind_rows(f_power7, f_vehage, f_drivage, f_bm_hinge, f_rest,
                                    fac("Interactions", "21 pairs offered under a penalty", "None kept")))),
  glm_fix = c(glm_setup, with_time, dispersion = phi_of("glm_fix.rds"),
              list(factors = bind_rows(f_power7, f_vehage, f_drivage, f_bm_hinge, f_rest, f_time))),
  glm_final = c(glm_setup, with_time, dispersion = phi_of("glm_final.rds"),
                list(factors = bind_rows(fac("Vehicle power", "2 groups", "4-9 (base), 10+"), f_vehage, f_drivage,
                                         fac("BonusMalus", "Piecewise line, capped at 125", "Rises 50-65, flat 65-90, rises above 90; base 50"), f_rest, f_time))))
# Stage 2: the two challengers and the GLM proposal from the XAI question. size_value/size_caption replace the parameter count where it does not apply.
gs <- readRDS(file.path(DIR_DATA, "gam_spec.rds")); xs <- readRDS(file.path(DIR_DATA, "xgb_spec.rds")); h2h <- rd("18_head_to_head.csv")
toc <- rd("19d_time_on_cover_candidates.csv") %>% filter(proposed %in% c(TRUE, "TRUE"))
cards$gam <- list(family = "GAM", distribution = "Poisson", link = "Log", exposure = "Offset + smooth term", exposure_detail = "Smooth of log exposure; came out a straight line",
  method = "mgcv bam (fREML). Basis, k, brand grouping, location, interactions and family chosen in stages by 10-fold CV, same folds and tie rule as the GLM",
  errors = "Smoothness chosen by REML; Bayesian credible bands", size_value = sprintf("%.1f", h2h$size[h2h$slug == "gam"] %>% readr::parse_number()), size_caption = "effective parameters (edf)",
  factors = fac("BonusMalus", "Smooth, thin-plate, k = 10", "Capped at 125", "Driver age", "Smooth, k = 10", "18 to 90+", "Vehicle age", "Smooth, k = 10", "0 to 40 years",
                "Vehicle power", "Smooth, k = 6", "4 to 12+; came out a straight line", "Brand", "2 groups", "B12 (base), Other", "Fuel", "2 levels", "Diesel (base), Regular",
                "Area", "Scale 1 to 5", "Same as the GLM", "Interactions", "Tensor smooths tried", "None kept: CV worse", "Time on cover", "Smooth, fitted, not charged", "Straight line on the log scale"))
cards$xgb <- list(family = "Gradient boosting", distribution = "Poisson", link = "Log", exposure = "Base margin + feature", exposure_detail = "log(exposure) as offset and as a feature; not charged",
  method = sprintf("xgboost, 40-configuration random search scored by 10-fold CV deviance (same folds); early stopping; chosen: depth %d, learning rate %.3f, %d trees",
                   xs$params$max_depth, xs$params$eta, xs$nrounds),
  errors = "No standard errors; stability checked by refitting with 5 seeds", size_value = format(xs$nrounds), size_caption = sprintf("trees of depth %d", xs$params$max_depth),
  factors = fac("BonusMalus", "Raw value, capped at 125", "Trees find the shape", "Driver age", "Raw value", "Trees find the shape", "Vehicle age", "Raw value", "Trees find the shape",
                "Vehicle power", "Raw value", "As recorded", "Brand", "11 indicator columns", "Each brand separately", "Fuel", "Indicator", "Regular vs Diesel",
                "Area and density", "Area 1-5 and log density", "Both offered", "Interactions", "Learned by the trees", "Any pair, up to depth 6", "Time on cover", "Feature + base margin", "Fitted, not charged"))
is <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
cards$iblm <- list(family = "IBLM", distribution = "Poisson", link = "Log", exposure = "Offset (GLM) + feature (booster)", exposure_detail = "As the final GLM; the booster also sees time on cover; not charged",
  method = sprintf("Final GLM plus xgboost trees fitted to what it leaves unexplained (base margin = the GLM's log prediction); 20-configuration random search and trim chosen by 10-fold CV deviance (same folds); chosen: depth %d, learning rate %.3f, %d trees, trim %s",
                   is$params$max_depth, is$params$eta, is$nrounds, if (is.finite(is$trim)) sprintf("%g%%", 100 * is$trim) else "none"),
  errors = "No standard errors; stability from 200 bootstrap refits of the curves",
  size_value = sprintf("%d + %d", is$glm_parameters, is$nrounds), size_caption = sprintf("GLM parameters + trees of depth %d", is$params$max_depth),
  factors = fac("Rating factors", "As the final GLM", "Same bands, hinges and base levels", "Correction", "Boosted trees on all raw features", sprintf("Capped at %s of the GLM price", if (is.finite(is$trim)) sprintf("\u00b1%g%%", 100 * is$trim) else "no limit")))
cards$glm_toc <- c(glm_setup, list(exposure = "Offset + fitted terms", exposure_detail = "Exposure power depends on BonusMalus; not charged", dispersion = phi_of("glm_toc.rds"),
  factors = bind_rows(fac("Vehicle power", "2 groups", "4-9 (base), 10+"), f_vehage, f_drivage,
                      fac("BonusMalus", "Piecewise line, capped at 125", "Rises 50-65, flat 65-90, rises above 90; base 50"), f_rest,
                      fac("Time on cover", "Fitted, not charged", sprintf("Power changes with BonusMalus 50-65 (%s); the tariff is a full-year price", toc$terms)))))
parts <- c(metrics = "metrics", deciles = "decile_lift", ventiles = "ventiles", lorenz = "lorenz", qq = "residual_qq",
           residual_vs_prediction = "residual_vs_prediction", residual_by_variable = "residual_by_variable")
for (s in reg$slug) {
  bundle <- map(parts, ~ read.csv(file.path(DIR_TAB, s, paste0(.x, ".csv")), check.names = FALSE))
  bundle$info <- reg %>% filter(slug == s)
  bundle$card <- cards[[s]]
  stopifnot(!is.null(bundle$card))
  saveRDS(bundle, file.path(A, "models", paste0(s, ".rds")))
}
# role "final" and (in Stage 2) "challenger" get their own dashboard tab; "evolution" models are viewable inside the Final GLM tab
# "proposal" (the XAI question's GLM modification) is shown inside the XAI tab, not as a tab of its own
roles <- tribble(~slug, ~role, ~tab_label, ~accent,
  FINAL, "final", "GLM", COL$blue,
  "gam", "challenger", "GAM", COL$blue,
  "xgb", "challenger", "XGBoost", COL$orange,
  "iblm", "challenger", "IBLM", COL$red,
  "glm_toc", "proposal", NA_character_, COL$blue)
models_index <- reg %>% select(slug, model, step) %>% left_join(roles, by = "slug") %>%
  mutate(family = map_chr(slug, ~ cards[[.x]]$family), role = coalesce(role, "evolution"), accent = coalesce(accent, COL$blue))
saveRDS(models_index, file.path(A, "models_index.rds"))

### 4b. Stage 2: challenger panels, head-to-head comparison, XAI question A ----
ranking <- rd("19_interaction_ranking.csv") %>% arrange(desc(mean_abs_interaction)) %>%
  mutate(label_a = GROUP_LABELS_DASH[a], label_b = GROUP_LABELS_DASH[b], kind = ifelse(involves_time_on_cover %in% c(TRUE, "TRUE"), "Involves time on cover", "Two rating factors"))
techniques <- tribble(~technique, ~question, ~why,
  "TreeSHAP interaction values", "Which pairs of variables interact in XGBoost, and how strongly?",
    "Exact for tree models: every prediction splits into main effects plus one term per pair, on the log-rate scale the GLM uses, so all 36 pairs are ranked on one scale.",
  "Friedman's H-statistic", "Does a second, model-agnostic method agree on the ranking?",
    "Built from partial dependence, not from the trees, so it is an independent check. Reported both as a share of the pair's joint effect and in absolute size.",
  "2D partial dependence", "What shape does the interaction have?",
    "The double-centred surface shows where the effect sits (which ages, which BonusMalus levels), which is what a GLM term has to copy.",
  "Partial dependence by BonusMalus", "How does the time-on-cover curve differ between bonus and malus drivers?",
    "Shows XGBoost's curve for each BonusMalus level next to the GLM's single curve.",
  "Actual / expected on the final GLM", "Is the pattern in the claims themselves, not only in XGBoost?",
    "Residuals of the GLM by time on cover and BonusMalus; independent of XGBoost.",
  "Bootstrap refits of XGBoost", "Would a different sample give the same answer?",
    "5 refits on resampled policy groups: does the top pair stay on top, and does the shape repeat?",
  "Surrogate GLM on XGBoost's prices", "What GLM coefficients would reproduce XGBoost's pattern?",
    "A GLM fitted to XGBoost's log prices translates the trees into GLM terms.",
  "Cross-validated GLM candidates", "Does the GLM gain from the term on the claims?",
    "Same 10 folds, test set and tie rule as Stage 1, so the proposal is judged exactly like every other GLM change.")
stage2 <- list(
  gam = list(tuning = rd("16_gam_tuning.csv"), kcheck = rd("16_gam_kcheck.csv"), terms = rd("16_gam_terms.csv"), curves = rd("16_gam_curves.csv"), spec = gs),
  xgb = list(tuning = rd("17_xgb_tuning.csv"), gain = rd("17_xgb_importance.csv") %>% mutate(label = GROUP_LABELS_DASH[feature]),
             shap = rd("19_shap_main_effects.csv"), curves = rd("22_xgb_curves.csv"), seeds = rd("17b_xgb_seed_check.csv"), seed_summary = rd("17b_xgb_seed_summary.csv"), spec = xs),
  iblm = list(tuning = rd("23_iblm_tuning.csv"), trim = rd("23_iblm_trim.csv"), correction = rd("23_iblm_correction_summary.csv"),
              by_variable = rd("23_iblm_correction_by_variable.csv"), curves = rd("25_iblm_curves.csv"), spec = is),
  compare = list(head_to_head = h2h, price_vs_glm = rd("18_price_vs_glm.csv"), double_lift = rd("18_double_lift.csv")),
  xai = list(ranking = ranking, h_all = rd("19d_h_statistic_all_pairs.csv"), share = rd("19_interaction_share.csv")[[1]], surfaces = rd("19_interaction_surfaces.csv"), materiality = rd("19_interaction_materiality.csv"),
             bm_age_glm = rd("19b_glm_interaction_candidates.csv"), bootstrap = rd("19c_bootstrap_stability.csv"), surrogate = rd("19c_surrogate_terms.csv"), data_test = rd("19c_data_test.csv"),
             toc_candidates = rd("19d_time_on_cover_candidates.csv"), toc_curves = bind_rows(rd("19d_time_on_cover_curves.csv") %>% mutate(bm = as.character(bm), model = as.character(model)), rd("26_time_on_cover_curves.csv")),
             shap = rd("26_shap_values.csv"), shap_test = rd("27_shap_values_test.csv"), local = rd("27_local_policies.csv"), local_why = rd("27_local_why.csv"), surface3d = rd("26_surfaces.csv"), iblm_interactions = rd("26_iblm_interactions.csv"), evidence = rd("19d_evidence_ae.csv"),
             bm_multipliers = rd("19d_bm_multipliers_full.csv"), exposure_power = rd("19d_exposure_power_by_bm.csv"), price_movement = rd("19d_price_movement.csv"),
             price_by_bm = rd("19d_price_movement_by_bm.csv"), techniques = techniques, toc_bootstrap = rd("20_proposal_bootstrap.csv"), toc_holdout = rd("20_proposal_holdout_evidence.csv"),
             toc_double_lift = rd("20_proposal_double_lift.csv")))
saveRDS(stage2, file.path(A, "stage2.rds"))

### 5. Manifest ----
files <- list.files(A, recursive = TRUE, full.names = TRUE)
manifest <- list(built = format(Sys.time(), "%Y-%m-%d %H:%M"), r_version = R.version.string, region = REGION,
                 training = list(records = nrow(train), claims = sum(train$ClaimNb)), test = list(records = nrow(test), claims = sum(test$ClaimNb)),
                 models = reg$slug, files = tibble(file = sub(paste0(A, "/"), "", files), kb = round(file.size(files) / 1024, 1)))
saveRDS(manifest, file.path(A, "manifest.rds"))
print(manifest$files); cat(sprintf("Total %.0f KB\n", sum(manifest$files$kb)))
cat("12_dashboard_assets done\n")
