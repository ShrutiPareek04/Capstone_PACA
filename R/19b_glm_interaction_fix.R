# 19b_glm_interaction_fix.R - XAI Question A, part 2: can a GLM term close the BonusMalus x driver-age gap?
# Part 1 (19_xai_interactions.R) found BonusMalus x driver age to be XGBoost's strongest rating interaction. Its shape:
# for drivers under 36 a moderate BonusMalus (55-90) is less risky than the GLM assumes and a high one (above 100) more risky;
# for older drivers the reverse. A single straight-line BonusMalus x age term (what step 8 offered) averages these out,
# so the candidates here let each of the GLM's own BonusMalus segments (rise to 65, climb above 90) vary with age.
# Scored like every Stage 1 change: CV deviance on the same 10 folds, then the untouched test set; quasi-Poisson F-tests.
# "Gap closed" compares each candidate's interaction surface with XGBoost's, weighted by where the policies actually are.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds"))
prep <- function(d) d %>% mutate(VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels), BM_rise = pmin(BonusMalusCap, 65), BM_h90 = pmax(BonusMalusCap - 90, 0),
  LogExp = log(Exposure), Under36 = as.numeric(DrivAge <= 35))
train <- prep(train); test <- prep(test)
base_f <- formula(glm_final)
cands <- list(
  "Final GLM (no interaction)" = character(0),
  "+ BonusMalus rise (50-65) slope by age band" = "BM_rise:DrivAgeBand",
  "+ BonusMalus climb (above 90) slope by age band" = "BM_h90:DrivAgeBand",
  "+ both slopes by age band" = c("BM_rise:DrivAgeBand", "BM_h90:DrivAgeBand"),
  "+ rise slope, under 36 vs 36+" = "BM_rise:Under36",
  "+ rise and climb slopes, under 36 vs 36+" = c("BM_rise:Under36", "BM_h90:Under36"))
f_of <- function(extra) if (length(extra)) update(base_f, as.formula(paste(". ~ . +", paste(extra, collapse = " + ")))) else base_f

### XGBoost's surface (from part 1) and where the exposure sits ----
surf <- read.csv(file.path(DIR_TAB, "19_interaction_surfaces.csv")) %>% filter(a == "BonusMalus", b == "DrivAge") %>% transmute(bm = a_num, age = b_num, xgb = interaction)
cell_exp <- train %>% mutate(bm = pmin(125, 50 + 5 * round((BonusMalusCap - 50) / 5)), age = pmin(90, 18 + 3 * round((DrivAge - 18) / 3))) %>%
  group_by(bm, age) %>% summarise(exposure = sum(Exposure), .groups = "drop")
surf <- surf %>% left_join(cell_exp, by = c("bm", "age")) %>% mutate(exposure = coalesce(exposure, 0))
# A GLM's pure interaction on the same grid: joint effect minus its two one-way effects, centred like XGBoost's
glm_surface <- function(m) {
  g <- train[rep(1, nrow(surf)), ] %>% mutate(BonusMalusCap = surf$bm, DrivAge = surf$age, DrivAgeBand = relevel(drivage_band(DrivAge), "36-55"), Exposure = 1) %>% prep()
  eta <- predict(m, g)
  tibble(bm = surf$bm, age = surf$age, eta) %>% group_by(bm) %>% mutate(ra = mean(eta)) %>% group_by(age) %>% mutate(ca = mean(eta)) %>% ungroup() %>%
    mutate(inter = eta - ra - ca + mean(eta), inter = inter - mean(inter)) %>% pull(inter)
}
xgb_c <- surf %>% group_by(bm) %>% mutate(ra = mean(xgb)) %>% group_by(age) %>% mutate(ca = mean(xgb)) %>% ungroup() %>% mutate(x = xgb - ra - ca + mean(xgb)) %>% pull(x)
wrmse <- function(v) sqrt(sum(surf$exposure * (v - xgb_c)^2) / sum(surf$exposure))

### Score every candidate ----
res <- imap_dfr(cands, function(extra, nm) {
  f <- f_of(extra)
  cv <- sapply(1:10, function(k) { h <- train$Fold == k; poisson_deviance(predict(glm(f, poisson(), train[!h, ]), train[h, ], type = "response"), train$ClaimNb[h]) })
  m <- glm(f, poisson(), train)
  p_f <- if (length(extra)) { phi <- sum(residuals(m, "pearson")^2) / m$df.residual; a <- anova(glm(base_f, poisson(), train), m, test = "F", dispersion = phi); a$`Pr(>F)`[2] } else NA
  rate <- predict(m, full_year(test), type = "response")
  gs <- glm_surface(m)
  cat(sprintf("%-50s CV %9.1f test %7.1f\n", nm, sum(cv), poisson_deviance(predict(m, test, type = "response"), test$ClaimNb)))
  tibble(option = nm, terms = paste(extra, collapse = " + "), parameters = length(coef(m)), cv_deviance = sum(cv), folds = list(cv),
         test_deviance = poisson_deviance(predict(m, test, type = "response"), test$ClaimNb), test_gini = gini_exposure(rate * test$Exposure, test$ClaimNb, test$Exposure),
         p_value_F = p_f, surface_rmse_vs_xgb = wrmse(gs), surface = list(gs), model = list(m))
})
base_cv <- res$folds[[1]]
res <- res %>% mutate(cv_vs_glm = cv_deviance - cv_deviance[1], test_vs_glm = test_deviance - test_deviance[1], folds_better = map_int(folds, ~sum(.x < base_cv)),
                      surface_gap_closed = 1 - surface_rmse_vs_xgb / surface_rmse_vs_xgb[1])
xgb_test <- read.csv(file.path(DIR_TAB, "xgb", "metrics.csv"))$test_deviance
res <- res %>% mutate(test_gap_closed = (test_deviance[1] - test_deviance) / (test_deviance[1] - xgb_test))
save_tab("19b_glm_interaction_candidates", res %>% select(option, terms, parameters, cv_deviance, cv_vs_glm, folds_better, test_deviance, test_vs_glm, test_gini,
                                                          p_value_F, surface_rmse_vs_xgb, surface_gap_closed, test_gap_closed))

### Proposal: best CV among candidates (it is a proposal; adopting it is a pricing decision, see the memo) ----
best <- res %>% dplyr::slice(-1) %>% arrange(cv_deviance) %>% dplyr::slice(1)
save_tab("19b_proposed_term_coefficients", tibble(term = names(coef(best$model[[1]])), estimate = coef(best$model[[1]])) %>%
  filter(grepl(":", term)) %>% mutate(per_point_pct = 100 * (exp(estimate) - 1)))

### Picture: XGBoost's interaction surface against the proposed GLM term ----
plot_d <- bind_rows(tibble(bm = surf$bm, age = surf$age, v = xgb_c, who = "XGBoost (Model B)", exposure = surf$exposure),
                    tibble(bm = surf$bm, age = surf$age, v = best$surface[[1]], who = paste("Best GLM version (not adopted):", sub("^\\+ ", "", best$option)), exposure = surf$exposure)) %>%
  mutate(who = factor(who, unique(who)), thin = exposure < 20)
p <- ggplot(plot_d, aes(age, bm, fill = v)) + geom_tile(aes(alpha = thin), colour = "white", linewidth = 0.2) +
  scale_alpha_manual(values = c(`FALSE` = 1, `TRUE` = 0.25), labels = c(`FALSE` = "20+ policy-years", `TRUE` = "Under 20 policy-years (faded)"), name = NULL) +
  scale_fill_gradient2(low = "#1b64be", mid = "#efefef", high = "#dc3c3d", midpoint = 0, limits = c(-0.2, 0.2), oob = scales::squish,
                       breaks = c(-0.2, -0.1, 0, 0.1, 0.2), labels = function(x) sprintf("%+.0f%%", 100 * (exp(x) - 1)), name = "Interaction\neffect",
                       guide = guide_colourbar(barwidth = grid::unit(16, "lines"))) +
  facet_wrap(~who, labeller = label_wrap_gen(55)) + labs(title = "BonusMalus × driver age: the effect beyond the two one-way effects", subtitle = "Red = riskier than the one-way effects add up to; blue = less risky. Log scale, centred",
                          x = "Driver age", y = "BonusMalus (capped at 125)", caption = "XGBoost: partial dependence, 300 training policies. Exposure: training data.")
save_fig("19b_interaction_surface", p, w = 10, h = 5.2)
print(res %>% select(option, parameters, cv_vs_glm, folds_better, test_vs_glm, p_value_F, surface_gap_closed, test_gap_closed), width = 200)
