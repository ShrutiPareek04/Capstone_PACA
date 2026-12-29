# 18_compare_models.R - Stage 2 head-to-head: final GLM against the GAM (Model A), XGBoost (Model B) and IBLM (extra challenger)
# Everything is on the same untouched test set and the same 10 training folds.
# Rankings (lift, Lorenz, Gini) use each model's full-year tariff, so they reflect price, not policy length.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
MODELS <- c(glm_final = "Final GLM", gam = "GAM (Model A)", xgb = "XGBoost (Model B)", iblm = "IBLM")
MCOL <- c(`Final GLM` = COL$ink, `GAM (Model A)` = COL$blue, `XGBoost (Model B)` = COL$orange, IBLM = COL$red)

preds <- imap(MODELS, function(lbl, s) { p <- readRDS(file.path(DIR_DATA, "preds", paste0(s, ".rds")))$test; stopifnot(identical(p$IDpol, test$IDpol)); p })
metrics <- map_dfr(names(MODELS), ~read.csv(file.path(DIR_TAB, .x, "metrics.csv")))
resid <- map_dfr(names(MODELS), ~read.csv(file.path(DIR_TAB, .x, "residual_by_variable.csv")) %>% mutate(slug = .x))
dec <- map_dfr(names(MODELS), ~read.csv(file.path(DIR_TAB, .x, "decile_lift.csv")) %>% mutate(slug = .x))
ven <- map_dfr(names(MODELS), ~read.csv(file.path(DIR_TAB, .x, "ventiles.csv")) %>% mutate(slug = .x))

### CV deviance on the same 10 folds, from each model's own tuning table ----
cv <- c(glm_final = read.csv(file.path(DIR_TAB, "10b_simplify_candidates.csv")) %>% filter(chosen %in% TRUE) %>% pull(cv_deviance),
        gam = read.csv(file.path(DIR_TAB, "16_gam_tuning.csv")) %>% filter(stage == "6. Family", chosen) %>% pull(cv_deviance),
        xgb = readRDS(file.path(DIR_DATA, "xgb_spec.rds"))$cv_deviance, iblm = readRDS(file.path(DIR_DATA, "iblm_spec.rds"))$cv_deviance)
is <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
xs <- readRDS(file.path(DIR_DATA, "xgb_spec.rds"))
size <- c(glm_final = "14 parameters", gam = sprintf("%.1f effective parameters", metrics$parameters[metrics$slug == "gam"]),
          xgb = sprintf("%d trees of depth %d", xs$nrounds, xs$params$max_depth),
          iblm = sprintf("GLM + %d trees of depth %d%s", is$nrounds, is$params$max_depth, if (is.finite(is$trim)) sprintf(", trim %g%%", 100 * is$trim) else ""))

h2h <- metrics %>% transmute(slug, model = MODELS[slug], size = size[slug], cv_deviance = cv[slug], test_deviance, test_gini,
                             test_actual_over_predicted, train_gini) %>%
  left_join(dec %>% group_by(slug) %>% summarise(top_bottom_ratio = actual_freq[g == 10] / actual_freq[g == 1], top_decile_ae = ae[g == 10]), by = "slug") %>%
  left_join(ven %>% filter(g == 20) %>% transmute(slug, top_ventile_ae = ae, top_ventile_lo = lo, top_ventile_hi = hi), by = "slug") %>%
  left_join(resid %>% group_by(slug) %>% summarise(residual_levels_outside = sum(outside_95), residual_levels = n()), by = "slug")
save_tab("18_head_to_head", h2h)

### Price comparison: full-year tariff of each challenger against the GLM, test policies ----
ratio <- function(s) preds[[s]]$rate / preds$glm_final$rate
price_move <- map_dfr(c("gam", "xgb", "iblm"), function(s) { r <- ratio(s); tibble(model = MODELS[s], median_pct = 100 * (median(r) - 1),
  p5_pct = 100 * (quantile(r, 0.05) - 1), p95_pct = 100 * (quantile(r, 0.95) - 1), within_10pct = mean(abs(r - 1) <= 0.10),
  rank_correlation = cor(preds[[s]]$rate, preds$glm_final$rate, method = "spearman")) })
save_tab("18_price_vs_glm", price_move)

### Overlays ----
dec_l <- dec %>% mutate(model = factor(MODELS[slug], MODELS))
p_lift <- ggplot(dec_l, aes(g, actual_freq, colour = model, shape = model)) + geom_line(linewidth = 0.7) + geom_point(size = 2.4) +
  scale_colour_manual(values = MCOL) + scale_x_continuous(breaks = 1:10) +
  labs(title = "Decile lift: actual frequency by each model's own deciles", subtitle = "A steeper line separates low and high risks better",
       x = "Decile (1 = lowest predicted risk)", y = "Actual claim frequency", colour = NULL, shape = NULL, caption = "Test data.") + theme(legend.position = "top")
save_fig("18_lift_overlay", p_lift)
p_lr <- ggplot(dec_l, aes(g, ae, colour = model, shape = model)) + geom_hline(yintercept = 1, colour = COL$ink2, linewidth = 0.3) +
  geom_linerange(aes(ymin = lo, ymax = hi), position = position_dodge(0.6), alpha = 0.6) + geom_point(position = position_dodge(0.6), size = 2.2) +
  scale_colour_manual(values = MCOL) + scale_x_continuous(breaks = 1:10) +
  labs(title = "Loss ratio by decile: actual over predicted claims", subtitle = "Premium set at each model's predicted frequency; 1.0 is right on average; bars are 95% limits",
       x = "Decile (1 = lowest predicted risk)", y = "Actual / predicted", colour = NULL, shape = NULL, caption = "Test data.") + theme(legend.position = "top")
save_fig("18_loss_ratio_overlay", p_lr)
lz <- map_dfr(names(MODELS), ~read.csv(file.path(DIR_TAB, .x, "lorenz.csv")) %>% mutate(model = factor(MODELS[.x], MODELS)))
gl <- setNames(sprintf("%s (Gini %.3f)", MODELS, h2h$test_gini[match(names(MODELS), h2h$slug)]), MODELS)
p_lz <- ggplot(lz, aes(x, y, colour = model)) + geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = COL$ink2) + geom_line(linewidth = 0.8) +
  scale_colour_manual(values = MCOL, labels = gl) + coord_equal() +
  labs(title = "Lorenz curves", subtitle = "Further from the diagonal = better ranking of policies", x = "Share of exposure (lowest predicted first)", y = "Share of claims",
       colour = NULL, caption = "Test data.") + theme(legend.position = "top", legend.direction = "vertical")
save_fig("18_lorenz_overlay", p_lz, w = 6.5, h = 7)

### Double lift: where a challenger and the GLM disagree, which one is right? ----
# Test policies are sorted by the ratio challenger price / GLM price and cut into 10 equal-exposure groups.
# In each group, the better model has actual / predicted closer to 1.
double_lift <- map_dfr(c("gam", "xgb", "iblm"), function(s) {
  tibble(Exposure = test$Exposure, ClaimNb = test$ClaimNb, r = ratio(s), mu_glm = preds$glm_final$mu, mu_ch = preds[[s]]$mu) %>% arrange(r) %>%
    mutate(g = pmin(10, floor(10 * (cumsum(Exposure) - Exposure / 2) / sum(Exposure)) + 1)) %>% group_by(g) %>%
    summarise(ratio_mid = median(r), actual = sum(ClaimNb), glm = sum(mu_glm), challenger = sum(mu_ch), .groups = "drop") %>%
    mutate(challenger_model = MODELS[s], ae_glm = actual / glm, ae_challenger = actual / challenger)
})
save_tab("18_double_lift", double_lift)
dl <- double_lift %>% pivot_longer(c(ae_glm, ae_challenger), names_to = "who", values_to = "ae") %>%
  mutate(model = ifelse(who == "ae_glm", "Final GLM", challenger_model), model = factor(model, MODELS),
         panel = paste("Final GLM against", challenger_model))
p_dl <- ggplot(dl, aes(g, ae, colour = model, shape = model)) + geom_hline(yintercept = 1, colour = COL$ink2, linewidth = 0.3) + geom_line(linewidth = 0.6) + geom_point(size = 2.2) +
  facet_wrap(~panel) + scale_colour_manual(values = MCOL) + scale_x_continuous(breaks = 1:10) +
  labs(title = "Double lift: when the models disagree, whose price is closer to the claims?", subtitle = "Groups sorted by challenger price / GLM price (1 = challenger much cheaper, 10 = much dearer); flatter at 1 is better",
       x = "Group (challenger price relative to GLM, low to high)", y = "Actual / predicted", colour = NULL, shape = NULL, caption = "Test data.") + theme(legend.position = "top")
save_fig("18_double_lift", p_dl, w = 10, h = 5)

print(h2h %>% select(model, size, cv_deviance, test_deviance, test_gini, top_ventile_ae, residual_levels_outside))
print(price_move)
