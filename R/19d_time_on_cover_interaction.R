# 19d_time_on_cover_interaction.R - XAI Question A, part 4: the interaction that matters, BonusMalus x time on cover
# Parts 1-3 looked only at pairs of charged rating factors. Counting every pair, XGBoost's strongest interactions involve time on
# cover, led by BonusMalus x time on cover. The GLM assumes one time-on-cover curve for everybody (claims ~ exposure^0.77), so
# this interaction is missing from it. Because the time-on-cover term is fitted but not charged, getting it wrong can still
# distort the charged multipliers, exactly as in the Stage 1 residual fix (step 10).
# Here: (1) full ranking chart; (2) GLM candidates that let the time-on-cover curve vary by each rating factor, on the same folds
# and test set; (3) the proposed term with the full validation suite (registered as glm_toc, a proposal, not the deployed model);
# (4) pictures: XGBoost's curves, the evidence in the claims, and what it does to the charged BonusMalus multipliers.
source("R/00_helpers.R"); source("R/00_validation.R"); source("R/00_xgb_features.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); xgb.parameters(xgb) <- list(nthread = 4)
prep <- function(d) d %>% mutate(VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels), BM_rise = pmin(BonusMalusCap, 65), BM_h90 = pmax(BonusMalusCap - 90, 0), LogExp = log(Exposure))
train <- prep(train); test <- prep(test); f0 <- formula(glm_final)
TIE <- 5

### 1. Ranking of every pair, coloured by kind ----
rk <- read.csv(file.path(DIR_TAB, "19_interaction_ranking.csv")) %>%
  mutate(kind = case_when(involves_time_on_cover ~ "Involves time on cover", same_information ~ "Area × density (same information)", TRUE ~ "Two rating factors")) %>%
  arrange(desc(mean_abs_interaction)) %>% dplyr::slice(1:12) %>% mutate(pair = fct_reorder(pair, mean_abs_interaction))
p_rank <- ggplot(rk, aes(mean_abs_interaction, pair, fill = kind)) + geom_col(width = 0.65) +
  scale_fill_manual(values = c(`Involves time on cover` = COL$orange, `Two rating factors` = COL$blue, `Area × density (same information)` = COL$bar)) +
  labs(title = "XGBoost's strongest interactions: time on cover dominates", subtitle = "Average size of the TreeSHAP interaction effect, log scale (0.01 is about 1%); top 12 of 36 pairs",
       x = "Mean |TreeSHAP interaction|", y = NULL, fill = NULL, caption = "8,000 training policies.") + theme(legend.position = "top")
save_fig("19d_interaction_ranking_all", p_rank, w = 9, h = 5.2)

### 1b. Second opinion: Friedman's H for all 36 pairs, time on cover included ----
# Step 19 computed H on full-year prices, where time on cover is held at one year, so pairs involving time on cover could not be
# measured. Here the same 300 background policies keep their actual time on cover. Ranked by absolute H (size on the log scale).
set.seed(SEED + 1); XA <- x_matrix(train[sample(nrow(train), 300), ]); nA <- nrow(XA); grpA <- xgb_groups(colnames(XA)); GA <- unique(grpA)
pd_pts <- function(groups) { big <- XA[rep(1:nA, times = nA), ]; who <- rep(1:nA, each = nA)
  for (g in groups) for (cc in which(grpA == g)) big[, cc] <- XA[who, cc]
  v <- tapply(predict(xgb, xgb.DMatrix(big), outputmargin = TRUE), who, mean); v - mean(v) }
pd1A <- map(setNames(GA, GA), pd_pts)
h_all <- as_tibble(t(combn(GA, 2)), .name_repair = ~c("a", "b")) %>%
  mutate(stats = map2(a, b, function(x, y) { pj <- pd_pts(c(x, y)); d <- pj - pd1A[[x]] - pd1A[[y]]; tibble(H = sqrt(sum(d^2) / sum(pj^2)), H_abs = sqrt(mean(d^2))) })) %>%
  unnest(stats) %>% mutate(pair = paste(GROUP_LABELS[a], "×", GROUP_LABELS[b])) %>% arrange(desc(H_abs)) %>% mutate(rank_h_abs = row_number())
save_tab("19d_h_statistic_all_pairs", h_all)
print(head(h_all, 8))

### 2. GLM candidates: let the time-on-cover curve vary with one rating factor ----
cands <- list("Final GLM (one curve for everybody)" = character(0), "BonusMalus rise (50-65) × time on cover" = "BM_rise:LogExp",
  "BonusMalus climb (above 90) × time on cover" = "BM_h90:LogExp", "Both BonusMalus segments × time on cover" = c("BM_rise:LogExp", "BM_h90:LogExp"),
  "Vehicle age × time on cover" = "VehAgeBand:LogExp", "Driver age × time on cover" = "DrivAgeBand:LogExp",
  "Brand × time on cover" = "VehBrandGrp:LogExp", "Area × time on cover" = "AreaInt:LogExp")
f_of <- function(x) if (length(x)) update(f0, as.formula(paste(". ~ . +", paste(x, collapse = " + ")))) else f0
res <- imap_dfr(cands, function(x, nm) {
  f <- f_of(x); cv <- sapply(1:10, function(k) { h <- train$Fold == k; poisson_deviance(predict(glm(f, poisson(), train[!h, ]), train[h, ], type = "response"), train$ClaimNb[h]) })
  m <- glm(f, poisson(), train); phi <- sum(residuals(m, "pearson")^2) / m$df.residual
  z <- if (length(x)) { k <- grepl(":", names(coef(m))); max(abs(coef(m)[k] / (sqrt(diag(vcov(m)))[k] * sqrt(phi)))) } else NA
  rate <- predict(m, full_year(test), type = "response")
  cat(sprintf("%-45s CV %9.1f test %7.1f\n", nm, sum(cv), poisson_deviance(predict(m, test, type = "response"), test$ClaimNb)))
  tibble(option = nm, terms = paste(x, collapse = " + "), parameters = length(coef(m)), cv_deviance = sum(cv), folds = list(cv),
         test_deviance = poisson_deviance(predict(m, test, type = "response"), test$ClaimNb), test_gini = gini_exposure(rate * test$Exposure, test$ClaimNb, test$Exposure),
         max_abs_z_quasi = z)
})
b0 <- res$folds[[1]]
res <- res %>% mutate(cv_vs_glm = cv_deviance - cv_deviance[1], folds_better = map_int(folds, ~sum(.x < b0)), test_vs_glm = test_deviance - test_deviance[1],
                      within_tie = cv_deviance - min(cv_deviance) <= TIE) %>% select(-folds)
# Same rule as Stage 1: fewest parameters among the options within 5 of the best (the no-change option included)
pick <- res %>% filter(within_tie) %>% arrange(parameters, cv_deviance) %>% dplyr::slice(1)
res <- res %>% mutate(proposed = option == pick$option)
save_tab("19d_time_on_cover_candidates", res)
stopifnot(pick$terms != "")

### 3. The proposed model, through the full validation suite ----
m_toc <- glm(f_of(strsplit(pick$terms, " \\+ ")[[1]]), poisson(), train)
saveRDS(m_toc, file.path(DIR_DATA, "glm_toc.rds"))
validate_model("glm_toc", "GLM + BonusMalus × time on cover (proposal)", paste("Stage 2 XAI proposal:", pick$option, "(fitted, not charged)"),
  fitted(m_toc), predict(m_toc, test, type = "response"), train, test, n_params = length(coef(m_toc)), accent = COL$blue,
  rate_test = predict(m_toc, full_year(test), type = "response"), rate_train = predict(m_toc, full_year(train), type = "response"))
r_new <- predict(m_toc, full_year(test), type = "response"); r_old <- predict(glm_final, full_year(test), type = "response")
rel <- function(r) r / weighted.mean(r, test$Exposure)        # level set separately in pricing, so compare relative prices too
mv <- tibble(measure = c("Median change in full-year price", "5th percentile", "95th percentile", "Median change in relative price", "Relative price: 5th percentile",
                         "Relative price: 95th percentile", "Share within 10% (relative price)", "Rank correlation of prices"),
  value = c(100 * (median(r_new / r_old) - 1), 100 * (quantile(r_new / r_old, c(0.05, 0.95)) - 1), 100 * (median(rel(r_new) / rel(r_old)) - 1),
            100 * (quantile(rel(r_new) / rel(r_old), c(0.05, 0.95)) - 1), mean(abs(rel(r_new) / rel(r_old) - 1) <= 0.10), cor(r_new, r_old, method = "spearman")))
save_tab("19d_price_movement", mv)
# Who moves: relative full-year price change by BonusMalus group (test policies)
rel_ch <- 100 * (rel(r_new) / rel(r_old) - 1)
mv_bm <- tibble(group = cut(test$BonusMalusCap, c(49, 50, 64, 90, 125), c("50 (bonus floor)", "51-64", "65-90", "91-125")), ch = rel_ch, e = test$Exposure) %>%
  group_by(group) %>% summarise(share_of_exposure = sum(e) / sum(test$Exposure), median_change_pct = median(ch), p5_pct = quantile(ch, 0.05), p95_pct = quantile(ch, 0.95))
save_tab("19d_price_movement_by_bm", mv_bm); print(mv_bm)
cf <- coef(m_toc); g <- cf[["BM_rise:LogExp"]]
power <- tibble(BonusMalus = c(50, 55, 60, 65), exposure_power = 1 + cf[["LogExp"]] + g * c(50, 55, 60, 65),
                final_glm_power = 1 + coef(glm_final)[["LogExp"]])
save_tab("19d_exposure_power_by_bm", power)

### 4a. Pictures: time-on-cover curves by BonusMalus in each model ----
e_grid <- seq(0.04, 1, by = 0.02)
set.seed(SEED + 1); bg <- train[sample(nrow(train), 300), ]; Xb <- x_matrix(bg, full_year = TRUE)
xgb_curve <- function(bm) { mm <- sapply(e_grid, function(e) { X <- Xb; X[, "BonusMalus"] <- bm; X[, "LogExp"] <- log(e); mean(predict(xgb, xgb.DMatrix(X), outputmargin = TRUE)) + log(e) }); exp(mm - mm[length(mm)]) }
glm_curve <- function(m, bm) { d <- train[rep(1, length(e_grid)), ] %>% mutate(BonusMalusCap = bm, Exposure = e_grid) %>% prep(); p <- predict(m, d); exp(p - p[length(p)]) }
curves <- bind_rows(lapply(c(50, 75), function(b) bind_rows(
  tibble(model = "XGBoost (Model B)", bm = b, e = e_grid, rel = xgb_curve(b)),
  tibble(model = "Final GLM", bm = b, e = e_grid, rel = glm_curve(glm_final, b)),
  tibble(model = "Proposed GLM", bm = b, e = e_grid, rel = glm_curve(m_toc, b))))) %>%
  mutate(model = factor(model, c("Final GLM", "XGBoost (Model B)", "Proposed GLM")), bm = factor(paste("BonusMalus", bm), c("BonusMalus 50", "BonusMalus 75")))
save_tab("19d_time_on_cover_curves", curves)
p_cur <- ggplot(curves, aes(e, rel, colour = bm)) + geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = COL$ink2, linewidth = 0.4) + geom_line(linewidth = 0.9) +
  facet_wrap(~model) + scale_colour_manual(values = c(`BonusMalus 50` = COL$blue, `BonusMalus 75` = COL$orange)) + coord_equal() +
  scale_x_continuous(breaks = c(0, 0.5, 1)) + theme(panel.spacing = unit(1.2, "lines")) +
  labs(title = "Expected claims for part of a year, relative to a full year", subtitle = "Dashed line = strictly pro-rata. The final GLM uses one curve for everybody",
       x = "Years on cover", y = "Share of a full year's expected claims", colour = NULL, caption = "XGBoost: partial dependence over 300 training policies.") + theme(legend.position = "top")
save_fig("19d_time_on_cover_curves", p_cur, w = 10, h = 4.6)

### 4b. The evidence in the claims: final GLM's actual / expected by time on cover, bonus floor against the rest ----
ev <- train %>% mutate(mu = fitted(glm_final), group = ifelse(BonusMalusCap == 50, "BonusMalus 50 (bonus floor)", "BonusMalus above 50"),
  band = cut(Exposure, c(0, 0.1, 0.25, 0.5, 0.99, 1), c("0-0.1", "0.1-0.25", "0.25-0.5", "0.5-<1", "1"), include.lowest = TRUE)) %>%
  group_by(group, band) %>% summarise(actual = sum(ClaimNb), expected = sum(mu), .groups = "drop") %>% mutate(bind_cols(ratio_ci(actual, expected)))
save_tab("19d_evidence_ae", ev)
p_ev <- ggplot(ev, aes(band, ae, colour = group)) + geom_hline(yintercept = 1, colour = COL$ink2, linewidth = 0.3) +
  geom_linerange(aes(ymin = lo, ymax = hi), position = position_dodge(0.5)) + geom_point(position = position_dodge(0.5), size = 2.6) +
  scale_colour_manual(values = c(`BonusMalus 50 (bonus floor)` = COL$blue, `BonusMalus above 50` = COL$orange)) +
  labs(title = "The final GLM's residuals by time on cover, split by BonusMalus", subtitle = "Short records at the bonus floor claim more than the GLM expects, full-year ones less;\nmalus records show the opposite. Bars are 95% limits",
       x = "Years on cover", y = "Actual / expected (final GLM)", colour = NULL, caption = "Training data.") + theme(legend.position = "top")
save_fig("19d_evidence_ae", p_ev, w = 8, h = 4.8)

### 4c. What it does to the charged BonusMalus multipliers (full year, relative to BonusMalus 50) ----
bm_grid <- 50:125
bm_rel <- function(m) { d <- train[rep(1, length(bm_grid)), ] %>% mutate(BonusMalusCap = bm_grid, Exposure = 1) %>% prep(); p <- predict(m, d); exp(p - p[1]) }
xgb_bm <- sapply(bm_grid, function(b) { X <- Xb; X[, "BonusMalus"] <- b; mean(predict(xgb, xgb.DMatrix(X), outputmargin = TRUE)) }); xgb_bm <- exp(xgb_bm - xgb_bm[1])
bmc <- bind_rows(tibble(model = "Final GLM", bm = bm_grid, rel = bm_rel(glm_final)), tibble(model = "Proposed GLM", bm = bm_grid, rel = bm_rel(m_toc)),
                 tibble(model = "XGBoost (Model B)", bm = bm_grid, rel = xgb_bm)) %>% mutate(model = factor(model, c("Final GLM", "Proposed GLM", "XGBoost (Model B)")))
save_tab("19d_bm_multipliers", bmc %>% filter(bm %in% c(55, 60, 65, 75, 90, 100, 110, 125)))
save_tab("19d_bm_multipliers_full", bmc)
p_bm <- ggplot(bmc, aes(bm, rel, colour = model, linetype = model)) + geom_line(linewidth = 0.9) + scale_y_log10(breaks = c(1, 1.5, 2, 3, 5, 8)) + scale_x_continuous(breaks = seq(50, 125, 10)) +
  scale_colour_manual(values = c(`Final GLM` = COL$ink, `Proposed GLM` = COL$blue, `XGBoost (Model B)` = COL$orange)) +
  scale_linetype_manual(values = c(`Final GLM` = "solid", `Proposed GLM` = "solid", `XGBoost (Model B)` = "22")) +
  labs(title = "Full-year BonusMalus multipliers: the proposal moves the GLM towards XGBoost", subtitle = "Relative to BonusMalus 50, full year of cover, log scale",
       x = "BonusMalus (capped at 125)", y = "Multiplier", colour = NULL, linetype = NULL, caption = "XGBoost: partial dependence over 300 training policies.") + theme(legend.position = "top")
save_fig("19d_bm_multipliers", p_bm, w = 8, h = 4.8)

print(res %>% select(option, parameters, cv_vs_glm, folds_better, test_vs_glm, test_gini, max_abs_z_quasi, proposed), width = 200)
print(mv); print(power); print(bmc %>% filter(bm %in% c(60, 65, 90, 100, 125)) %>% pivot_wider(names_from = model, values_from = rel))
