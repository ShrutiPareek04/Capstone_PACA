# 10b_simplify.R - final simplification of the rating plan (Model Evolution row 5)
# Two review points from steps 11 and 12:
#  1. BonusMalus 65-90: the fitted slope (-0.3% a point) cannot be told from zero, yet it makes a worse record
#     slightly cheaper. Replace it with a flat segment: rise 50-65, flat 65-90, climb above 90.
#  2. Vehicle power 5-9: erratic and uncertain multipliers. Try groupings.
# Rule fixed before looking at the results: among the options, take the one with the fewest parameters whose
# CV deviance is within 5 points of the best option (a difference under about 5 is a tie). Ties: lower CV.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
m_fix <- readRDS(file.path(DIR_DATA, "glm_fix.rds"))
train$LogExp <- log(train$Exposure); test$LogExp <- log(test$Exposure)
TIE <- 5
others <- c("VehAgeBand", "DrivAgeBand", "VehBrandGrp", "VehGas", "AreaInt", "LogExp")
cv_glm <- function(f, d = train) sapply(1:10, function(k) { h <- d$Fold == k
  poisson_deviance(predict(glm(f, poisson(), d[!h, ]), d[h, ], type = "response"), d$ClaimNb[h]) })
frm <- function(terms) as.formula(paste("ClaimNb ~", paste(terms, collapse = " + "), "+ offset(log(Exposure))"))
score <- function(f, nm, d = train, dt = test) { cv <- cv_glm(f, d); m <- glm(f, poisson(), d)
  tibble(option = nm, parameters = length(coef(m)), cv_deviance = sum(cv), folds = list(cv),
         test_deviance = poisson_deviance(predict(m, dt, type = "response"), dt$ClaimNb)) }

### 1. BonusMalus: free middle slope against a flat middle segment (vehicle power as in step 10) ----
bm_free <- c("BonusMalusCap", "BM_h65", "BM_h90"); bm_flat <- c("pmin(BonusMalusCap, 65)", "BM_h90")
bm_opts <- bind_rows(score(frm(c("VehPowerCap", bm_free, others)), "Hinges at 65 and 90, middle slope free (step 10)"),
                     score(frm(c("VehPowerCap", bm_flat, others)), "Rise to 65, flat 65-90, climb above 90"))
print(bm_opts %>% select(-folds))

### 2. Vehicle power groupings, with the flat BonusMalus segment ----
power_opts <- list(
  `4 / 5 / 6 / 7 / 8 / 9 / 10+ (step 10)` = list(breaks = c(0, 4, 5, 6, 7, 8, 9, 100), labels = c("4", "5", "6", "7", "8", "9", "10+")),
  `4-5 / 6-7 / 8-9 / 10+` = list(breaks = c(0, 5, 7, 9, 100), labels = c("4-5", "6-7", "8-9", "10+")),
  `4-5 / 6-9 / 10+` = list(breaks = c(0, 5, 9, 100), labels = c("4-5", "6-9", "10+")),
  `4 / 5-9 / 10+` = list(breaks = c(0, 4, 9, 100), labels = c("4", "5-9", "10+")),
  `4-6 / 7-9 / 10+` = list(breaks = c(0, 6, 9, 100), labels = c("4-6", "7-9", "10+")),
  `4-9 / 10+` = list(breaks = c(0, 9, 100), labels = c("4-9", "10+")),
  `Left out` = list(breaks = c(0, 100), labels = "All"))
pw <- imap_dfr(power_opts, function(sp, nm) {
  d <- apply_final_spec(train, list(power_breaks = sp$breaks, power_labels = sp$labels)); dt <- apply_final_spec(test, list(power_breaks = sp$breaks, power_labels = sp$labels))
  terms <- c(if (length(sp$labels) > 1) "VehPowerGrp", "BM_rise", "BM_h90", others)
  r <- score(frm(terms), nm, d, dt); cat(sprintf("%-40s CV %.1f\n", nm, r$cv_deviance)); r })
best_cv <- min(pw$cv_deviance)
pw <- pw %>% mutate(vs_best = cv_deviance - best_cv, within_tie = vs_best <= TIE,
                    folds_better_than_step10 = map_int(folds, ~ sum(.x < folds[[1]])), cv_vs_step10 = cv_deviance - cv_deviance[1], test_vs_step10 = test_deviance - test_deviance[1])
rule_pick <- pw %>% filter(within_tie) %>% arrange(parameters, cv_deviance) %>% slice(1)
# Decision (2026-12-19), overriding the rule on purpose: the rule picks "Left out" (vehicle power removed, CV +4.5
# from the best, just inside the tie threshold). The agreed change was to GROUP vehicle power, not remove it, and
# the 10+ effect is consistent (above 1 in 98.6% of bootstrap refits, step 11). So the rule is applied among the
# groupings that keep the factor: the simplest of those within the tie threshold is 4-9 / 10+.
FINAL_POWER <- "4-9 / 10+"
chosen <- pw %>% filter(option == FINAL_POWER); stopifnot(nrow(chosen) == 1, chosen$within_tie)
pw <- pw %>% mutate(rule_pick = option == rule_pick$option, chosen = option == FINAL_POWER)
cat("Rule pick:", rule_pick$option, "| final choice:", FINAL_POWER, "\n")
save_tab("10b_simplify_candidates", bind_rows(bm_opts %>% mutate(stage = "BonusMalus"), pw %>% mutate(stage = "Vehicle power")) %>% select(stage, everything(), -folds))
print(pw %>% select(-folds), width = Inf)
cat("\nChosen vehicle power grouping:", chosen$option, "\n")

### 3. The final model ----
sp <- power_opts[[chosen$option]]; spec <- list(power_breaks = sp$breaks, power_labels = sp$labels, power_option = chosen$option)
features_final <- c(if (length(sp$labels) > 1) "VehPowerGrp", "VehAgeBand", "DrivAgeBand", "BM_rise", "BM_h90", "VehBrandGrp", "VehGas", "AreaInt", "LogExp")
spec$features <- features_final; saveRDS(spec, file.path(DIR_DATA, "final_spec.rds"))
train <- apply_final_spec(train, spec); test <- apply_final_spec(test, spec)
m_final <- glm(frm(features_final), poisson(), train); saveRDS(m_final, file.path(DIR_DATA, "glm_final.rds"))
phi <- sum(residuals(m_final, "pearson")^2) / m_final$df.residual
s <- summary(m_final, dispersion = phi)$coefficients
save_tab("10b_glm_final_coefficients", tibble(term = rownames(s), estimate = s[, 1], se = s[, 2], p = s[, 4], relativity = exp(s[, 1]),
  lo = exp(s[, 1] - 1.96 * s[, 2]), hi = exp(s[, 1] + 1.96 * s[, 2])))
print(tibble(term = rownames(s), relativity = round(exp(s[, 1]), 4), p = signif(s[, 4], 3)), n = 30)

# Full-year price: how far each test policy's price moves from the step 10 model
p10 <- predict(m_fix, full_year(test), type = "response"); pfin <- predict(m_final, full_year(test), type = "response")
moved <- tibble(ratio = pfin / p10) %>% summarise(median_change_pct = 100 * (median(ratio) - 1), p5_pct = 100 * (quantile(ratio, 0.05) - 1),
  p95_pct = 100 * (quantile(ratio, 0.95) - 1), share_within_5pct = mean(abs(ratio - 1) <= 0.05), rank_correlation = cor(p10, pfin, method = "spearman"))
save_tab("10b_price_movement", moved); print(moved)

### 4. Validation suite and Model Evolution row 5 ----
res <- validate_model("glm_final", "Final GLM (simplified)", sprintf("5. Final simplification: flat BonusMalus 65-90, vehicle power %s", chosen$option),
  fitted(m_final), predict(m_final, test, type = "response"), train, test, n_params = length(coef(m_final)),
  rate_test = predict(m_final, full_year(test), type = "response"), rate_train = predict(m_final, full_year(train), type = "response"))
print(res$metrics, width = Inf)
cat("\nResidual levels whose 95% limits exclude 1:\n"); print(res$residuals %>% filter(outside_95) %>% select(variable, level, actual, expected, ae, lo, hi), n = 50)
cat("10b_simplify done\n")
