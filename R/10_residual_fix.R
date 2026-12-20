# 10_residual_fix.R - residual-driven fix (Model Evolution row 4)
# Residuals of the step 7 GLM: actual/expected falls from about 2 for very short records to 0.84 for full-year
# records. The log(exposure) offset assumes claims are proportional to time on cover; here they are not.
# Fix: fit an exposure term so the rating factors are not distorted by it, but price at a full year of cover
# (the tariff). Brand B11 (A/E 1.45) is tested as a second candidate.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
features_fe <- readRDS(file.path(DIR_DATA, "features_fe.rds")); m_fe <- readRDS(file.path(DIR_DATA, "glm_fe.rds"))

add_exp <- function(d) d %>% mutate(
  ExpBand = relevel(cut(Exposure, c(0, 0.1, 0.25, 0.5, 0.99, 1), c("0-0.1", "0.1-0.25", "0.25-0.5", "0.5-<1", "Full year"), include.lowest = TRUE), ref = "Full year"),
  LogExp = log(Exposure),
  VehBrandGrp3 = factor(case_when(VehBrand == "B12" ~ "B12", VehBrand == "B11" ~ "B11", TRUE ~ "Other"), levels = c("B12", "B11", "Other")))
train <- add_exp(train); test <- add_exp(test)

### 1. Where the pattern comes from (diagnostics, step 7 GLM) ----
tr <- train %>% mutate(mu = fitted(m_fe)) %>% group_by(PolicyGroup) %>% mutate(pieces = n()) %>% ungroup()
diag <- bind_rows(
  tr %>% mutate(view = ifelse(pieces == 1, "Single-record policies", "Pieces of split policies"), band = ExpBand),
  tr %>% group_by(PolicyGroup) %>% summarise(Exposure = sum(Exposure), ClaimNb = sum(ClaimNb), mu = sum(mu), .groups = "drop") %>%
    mutate(view = "Split policies merged back", band = add_exp(tibble(Exposure = pmin(Exposure, 1), VehBrand = ""))$ExpBand)) %>%
  group_by(view, band) %>% summarise(records = n(), exposure = sum(Exposure), actual = sum(ClaimNb), expected = sum(mu), .groups = "drop") %>%
  mutate(bind_cols(ratio_ci(actual, expected)), band = factor(band, c("0-0.1", "0.1-0.25", "0.25-0.5", "0.5-<1", "Full year")))
save_tab("10_exposure_diagnostics", diag)
save_tab("10_short_record_mix", train %>% mutate(record = ifelse(Exposure < 0.25, "Under 0.25 years", "0.25 years or more")) %>% group_by(record) %>%
  summarise(records = n(), mean_bonusmalus = mean(BonusMalus), share_age_18_23 = mean(DrivAge <= 23), share_vehicle_0_1 = mean(VehAge <= 1),
            share_b12 = mean(VehBrand == "B12"), mean_area = mean(AreaInt)))
save_fig("10_exposure_diagnostics", diag %>% filter(records >= 50) %>% ggplot(aes(band, ae)) + geom_hline(yintercept = 1, colour = COL$ink2) +
  geom_linerange(aes(ymin = lo, ymax = hi), colour = COL$blue, linewidth = 0.7) + geom_point(colour = COL$blue, size = 2.6) + facet_wrap(~view) +
  labs(title = "Short records claim more per year whether or not the policy was split",
       subtitle = "Actual over expected claims by years on cover, step 7 GLM; bars are 95% limits",
       x = "Years on cover", y = "Actual / expected", caption = "Training data. Bands with fewer than 50 records are not shown."), w = 10, h = 4.6)

### 2. Candidate fixes, same 10 folds ----
frm <- function(extra = NULL, swap = NULL, with = NULL) {
  f <- features_fe; if (!is.null(swap)) f[f == swap] <- with
  as.formula(paste("ClaimNb ~", paste(c(f, extra), collapse = " + "), "+ offset(log(Exposure))")) }
cv_glm <- function(f) sapply(1:10, function(k) { h <- train$Fold == k
  poisson_deviance(predict(glm(f, poisson(), train[!h, ]), train[h, ], type = "response"), train$ClaimNb[h]) })
cands <- list(
  `Step 7 GLM (no fix)` = frm(),
  `+ log-exposure slope` = frm("LogExp"),
  `+ exposure bands (5)` = frm("ExpBand"),
  `+ log-exposure spline (3 df)` = frm("splines::ns(LogExp, df = 3)"),
  `Brand B12 / B11 / Other` = frm(swap = "VehBrandGrp", with = "VehBrandGrp3"),
  `+ log-exposure slope, brand B12 / B11 / Other` = frm("LogExp", swap = "VehBrandGrp", with = "VehBrandGrp3"))
fixes <- imap_dfr(cands, function(f, nm) { cv <- cv_glm(f); m <- glm(f, poisson(), train)
  cat(sprintf("%-48s CV %.1f\n", nm, sum(cv)))
  tibble(option = nm, parameters = length(coef(m)), cv_deviance = sum(cv), folds = list(cv),
         test_deviance = poisson_deviance(predict(m, test, type = "response"), test$ClaimNb)) }) %>%
  mutate(cv_vs_step7 = cv_deviance - cv_deviance[1], folds_better = map_int(folds, ~ sum(.x < folds[[1]])), test_vs_step7 = test_deviance - test_deviance[1])
save_tab("10_fix_candidates", fixes %>% select(-folds)); print(fixes %>% select(-folds), width = Inf)

### 3. The chosen fix: log-exposure slope (see GLM_notes.md, step 10, for the choice) ----
f_fix <- cands[["+ log-exposure slope"]]
m_fix <- glm(f_fix, poisson(), train); saveRDS(m_fix, file.path(DIR_DATA, "glm_fix.rds"))
phi <- sum(residuals(m_fix, "pearson")^2) / m_fix$df.residual
s <- summary(m_fix, dispersion = phi)$coefficients
coef_fix <- tibble(term = rownames(s), estimate = s[, 1], se = s[, 2], p = s[, 4], relativity = exp(s[, 1]), lo = exp(s[, 1] - 1.96 * s[, 2]), hi = exp(s[, 1] + 1.96 * s[, 2]))
save_tab("10_glm_fix_coefficients", coef_fix)
b <- coef(m_fix)["LogExp"]
cat(sprintf("\nlog-exposure coefficient %.3f: expected claims grow as Exposure^%.2f, not Exposure^1\n", b, 1 + b))

# Tariff = expected claims for a full year of cover (Exposure = 1, so the exposure term is zero)
tariff <- function(m, d) predict(m, add_exp(d %>% mutate(Exposure = 1)), type = "response")
rate_tr <- tariff(m_fix, train); rate_te <- tariff(m_fix, test)

### 4. How the rating factors moved (step 7 GLM -> fixed GLM, both at a full year) ----
shared <- intersect(names(coef(m_fe)), names(coef(m_fix))) %>% setdiff("(Intercept)")
moves <- tibble(term = shared, step7 = exp(coef(m_fe)[shared]), fixed = exp(coef(m_fix)[shared])) %>% mutate(change_pct = 100 * (fixed / step7 - 1))
save_tab("10_relativity_changes", moves); cat("\nRelativity changes:\n"); print(moves %>% arrange(desc(abs(change_pct))), n = 30)
lv <- function(v) { l <- levels(train[[v]]); if (v == "DrivAgeBand") l <- c("18-23", "24-35", "36-55", "56+"); l }
nice <- c(VehPowerCap = "Vehicle power", VehAgeBand = "Vehicle age", DrivAgeBand = "Driver age", VehBrandGrp = "Brand", VehGas = "Fuel")
rel_long <- map_dfr(names(nice), function(v) tibble(level = lv(v)) %>% mutate(term = paste0(v, level), factor = nice[[v]])) %>%
  left_join(moves, by = "term") %>% mutate(across(c(step7, fixed), ~ coalesce(.x, 1))) %>%
  pivot_longer(c(step7, fixed), names_to = "model") %>% mutate(model = ifelse(model == "step7", "Step 7 GLM", "With exposure fix"), level = factor(level, unique(level)))
save_fig("10_relativity_changes", ggplot(rel_long, aes(level, value, colour = model)) + geom_hline(yintercept = 1, colour = COL$bar) +
  geom_point(size = 2.6, position = position_dodge(width = 0.5)) + facet_wrap(~factor, scales = "free_x", nrow = 1) +
  scale_colour_manual(values = c(`Step 7 GLM` = COL$bar, `With exposure fix` = COL$blue)) + scale_y_log10(breaks = c(0.6, 0.7, 0.8, 0.9, 1, 1.2, 1.4)) +
  labs(title = "Allowing for time on cover moves the multipliers by 4% at most",
       subtitle = "Relativity to each factor's base level (1.0), both models priced at a full year of cover",
       x = NULL, y = "Relativity (log scale)", colour = NULL, caption = "Training data. BonusMalus and Area are shown in the notes.") +
  theme(strip.text = element_text(size = 10, face = "bold")), w = 10, h = 4.6)

### 5. Validation suite (ranking by the full-year tariff) and Model Evolution row 4 ----
res <- validate_model("glm_fix", "GLM + exposure adjustment", "4. Residual-driven fix: log-exposure term (fitted, not charged)",
  fitted(m_fix), predict(m_fix, test, type = "response"), train, test, n_params = length(coef(m_fix)), rate_test = rate_te, rate_train = rate_tr)
print(res$metrics, width = Inf)
cat("\nResidual levels whose 95% limits exclude 1:\n"); print(res$residuals %>% filter(outside_95) %>% select(variable, level, actual, expected, ae, lo, hi), n = 50)

# Exposure residuals before and after, side by side
ba <- bind_rows(read.csv(file.path(DIR_TAB, "glm_fe", "residual_by_variable.csv")) %>% mutate(model = "Step 7 GLM"),
                res$residuals %>% mutate(model = "With exposure fix")) %>% filter(variable == "Exposure band") %>%
  mutate(level = factor(level, unique(level)), model = factor(model, c("Step 7 GLM", "With exposure fix")))
save_fig("10_exposure_residual_before_after", ggplot(ba, aes(level, ae)) + geom_hline(yintercept = 1, colour = COL$ink2) +
  geom_linerange(aes(ymin = lo, ymax = hi), colour = COL$blue, linewidth = 0.7) + geom_point(colour = COL$blue, size = 2.6) + facet_wrap(~model) +
  labs(title = "The exposure term removes the pattern in the residuals",
       subtitle = "Actual over expected claims by years on cover; bars are 95% limits", x = "Years on cover", y = "Actual / expected", caption = "Training data."), w = 10, h = 4.6)
cat("10_residual_fix done\n")
