# 26_xai_all_models.R - Explainable AI for every model (GLM, GAM, XGBoost, IBLM), for the dashboard.
#  1. SHAP values: each policy's predicted claim frequency (per year, actual time on cover) split into one share per variable,
#     on the log scale, so the shares add up to the prediction. 1,000 training policies.
#       GLM and GAM add their effects on the log scale, so SHAP is exact: each term minus its average over the sample.
#       XGBoost: exact TreeSHAP (predcontrib); brand columns summed into "Brand", Area and density into "Area".
#       IBLM: the GLM's shares plus TreeSHAP of the booster's correction. Where the correction is trimmed (0.4% of policies)
#       the booster's shares are scaled so they add up to the trimmed correction.
#  2. 3D surfaces: average full-year claim frequency when BonusMalus and driver age are set to each grid value, over the same
#     300 background policies as steps 19 and 19d (partial dependence).
#  3. IBLM's interactions: TreeSHAP interaction values of the booster on the same 8,000 training policies as step 19
#     (the GLM part has none, so these are all of IBLM's interactions).
#  4. Time-on-cover curves at BonusMalus 50 and 75 for the GAM and IBLM, drawn as in step 19d.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
suppressPackageStartupMessages(library(mgcv))
train <- readRDS(file.path(DIR_DATA, "train.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); ispec <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds")); gam_final <- readRDS(file.path(DIR_DATA, "gam_final.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); booster <- xgb.load(file.path(DIR_DATA, "iblm_booster.model"))
xgb.parameters(xgb) <- list(nthread = 4); xgb.parameters(booster) <- list(nthread = 4)
lo_t <- max(1 - ispec$trim, 0); hi_t <- 1 + ispec$trim
prep <- function(d) rebuild_features(d, spec) %>% mutate(LogExp = log(Exposure))
booster_margin <- function(d, full_year = FALSE) { x <- xgb.DMatrix(x_matrix(d, full_year)); setinfo(x, "base_margin", rep(0, nrow(d))); predict(booster, x, outputmargin = TRUE) }
VARS <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Brand", "Fuel", "Area", "Time on cover")

### 1. SHAP values ----
set.seed(SEED + 26); s <- prep(train[sample(nrow(train), 1000), ])
term_var <- function(t) case_when(grepl("BM_|BonusMalus", t) ~ "BonusMalus", grepl("DrivAge", t) ~ "Driver age", grepl("VehAge", t) ~ "Vehicle age",
  grepl("VehPower", t) ~ "Vehicle power", grepl("Brand", t) ~ "Brand", grepl("VehGas", t) ~ "Fuel", grepl("Area|Density", t) ~ "Area", grepl("LogExp", t) ~ "Time on cover")
additive_shap <- function(m) {     # terms on the log scale, centred on the sample, summed per variable
  tm <- predict(m, s, type = "terms"); tm <- sweep(tm, 2, colMeans(tm)); v <- term_var(colnames(tm)); stopifnot(!anyNA(v))
  sapply(VARS, function(x) if (any(v == x)) rowSums(tm[, v == x, drop = FALSE]) else rep(0, nrow(s)))
}
tree_shap <- function(model, d) {  # TreeSHAP per feature (bias dropped), grouped per variable
  x <- xgb.DMatrix(x_matrix(d)); setinfo(x, "base_margin", rep(0, nrow(d)))
  ph <- predict(model, x, predcontrib = TRUE); cols <- colnames(ph); cols <- cols[cols != "BIAS"]
  v <- unname(c(GROUP_LABELS, Density = "Area")[ifelse(grepl("^Brand", cols), "Brand", ifelse(cols == "LogDensity", "Density", cols))])
  list(phi = sapply(VARS, function(x) rowSums(ph[, cols[v == x], drop = FALSE])), bias = ph[, "BIAS"])
}
phi_glm <- additive_shap(glm_final); phi_gam <- additive_shap(gam_final)
tx <- tree_shap(xgb, s); phi_xgb <- tx$phi
tb <- tree_shap(booster, s); raw <- rowSums(tb$phi) + tb$bias; trimmed <- log(pmin(pmax(exp(raw), lo_t), hi_t))
scale <- ifelse(abs(raw - trimmed) > 1e-12 & abs(rowSums(tb$phi)) > 1e-12, (trimmed - tb$bias) / rowSums(tb$phi), 1)
phi_iblm <- phi_glm + tb$phi * scale
# checks: the shares add up to each model's prediction (log frequency per year), up to a constant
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
save_tab("26_shap_values", shap)
print(shap %>% group_by(model, variable) %>% summarise(mean_abs_pct = 100 * (exp(mean(abs(phi))) - 1), .groups = "drop") %>%
        pivot_wider(names_from = model, values_from = mean_abs_pct) %>% arrange(desc(glm_final)))

### 2. 3D surfaces: BonusMalus x driver age, full year ----
set.seed(SEED + 1); bg <- train[sample(nrow(train), 300), ]
log_f <- list(
  glm_final = function(d) predict(glm_final, d),
  gam = function(d) predict(gam_final, d),
  xgb = function(d) { x <- xgb.DMatrix(x_matrix(d, full_year = TRUE)); setinfo(x, "base_margin", rep(0, nrow(d))); predict(xgb, x, outputmargin = TRUE) },
  iblm = function(d) predict(glm_final, d) + log(pmin(pmax(exp(booster_margin(d, full_year = TRUE)), lo_t), hi_t)))
grid <- expand_grid(bm = seq(50, 125, 5), age = seq(18, 90, 3))
big <- bg[rep(seq_len(nrow(bg)), times = nrow(grid)), ] %>% mutate(BonusMalus = rep(grid$bm, each = nrow(bg)), DrivAge = rep(grid$age, each = nrow(bg)), Exposure = 1)
big <- rebuild_features(big, spec) %>% mutate(LogExp = 0); cell <- rep(seq_len(nrow(grid)), each = nrow(bg))
surf <- map_dfr(names(log_f), function(m) grid %>% mutate(model = m, freq = as.numeric(tapply(exp(log_f[[m]](big)), cell, mean))))
save_tab("26_surfaces", surf)
print(surf %>% group_by(model) %>% summarise(min = min(freq), max = max(freq), at_50_45 = freq[bm == 50 & age == 45]))

### 3. IBLM's interactions (booster TreeSHAP interaction values) ----
set.seed(SEED); idx <- sample(nrow(train), 8000); d8 <- prep(train[idx, ])
x8 <- xgb.DMatrix(x_matrix(d8)); setinfo(x8, "base_margin", rep(0, nrow(d8)))
phi <- predict(booster, x8, predinteraction = TRUE); cols <- colnames(x_matrix(d8[1:2, ])); grp <- xgb_groups(cols); G <- unique(grp)
A <- sapply(G, function(g) c(as.numeric(grp == g), 0))
phig <- array(0, c(nrow(d8), length(G), length(G)), dimnames = list(NULL, G, G))
for (i in seq_len(nrow(d8))) phig[i, , ] <- t(A) %*% phi[i, , ] %*% A
inter <- as_tibble(t(combn(G, 2)), .name_repair = ~c("a", "b")) %>%
  mutate(mean_abs_interaction = map2_dbl(a, b, ~mean(abs(phig[, .x, .y] + phig[, .y, .x]))), pair = paste(GROUP_LABELS[a], "×", GROUP_LABELS[b])) %>%
  arrange(desc(mean_abs_interaction))
save_tab("26_iblm_interactions", inter); print(head(inter, 8))

### 4. Time-on-cover curves for the GAM and IBLM (BonusMalus 50 and 75), as in step 19d ----
e_grid <- seq(0.04, 1, by = 0.02)
gam_curve <- function(bm) { d <- train[rep(1, length(e_grid)), ] %>% mutate(BonusMalus = bm, Exposure = e_grid) %>% prep(); p <- predict(gam_final, d); exp(p - p[length(p)]) }
iblm_curve <- function(bm) { mm <- sapply(e_grid, function(e) { d <- bg %>% mutate(BonusMalus = bm, Exposure = e) %>% prep()
  mean(predict(glm_final, d) + log(pmin(pmax(exp(booster_margin(d)), lo_t), hi_t))) }); exp(mm - mm[length(mm)]) }
toc <- bind_rows(lapply(c(50, 75), function(b) bind_rows(tibble(model = "GAM", bm = b, e = e_grid, rel = gam_curve(b)),
                                                          tibble(model = "IBLM", bm = b, e = e_grid, rel = iblm_curve(b))))) %>%
  mutate(bm = paste("BonusMalus", bm))
save_tab("26_time_on_cover_curves", toc)
print(toc %>% filter(abs(e - 0.5) < 1e-9))
cat("26_xai_all_models done\n")
