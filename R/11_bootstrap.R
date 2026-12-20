# 11_bootstrap.R - stability of the final GLM (10b_simplify.R) under resampling
# 500 bootstrap samples of the training data. Policy groups are resampled whole (pieces of a split policy stay
# together). The final model is refitted each time; we record every multiplier, the BonusMalus curve,
# and every test policy's full-year price.
source("R/00_helpers.R")
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds"))
train <- apply_final_spec(readRDS(file.path(DIR_DATA, "train.rds")), spec); test <- apply_final_spec(readRDS(file.path(DIR_DATA, "test.rds")), spec)
m_final <- readRDS(file.path(DIR_DATA, "glm_final.rds"))
B <- 500
tt <- delete.response(terms(m_final))
X <- model.matrix(tt, train); y <- train$ClaimNb; off <- log(train$Exposure)
Xte_full <- model.matrix(tt, full_year(test))                      # full-year tariff design for test policies
grp <- split(seq_len(nrow(train)), train$PolicyGroup); ng <- length(grp)

# Saved refits are reused only if they belong to this exact model (same columns); otherwise all 500 are refitted
boot_file <- file.path(DIR_DATA, "bootstrap_coefs.rds")
set.seed(SEED)
boot <- matrix(NA_real_, B, ncol(X), dimnames = list(NULL, colnames(X)))
saved_ok <- file.exists(boot_file) && identical(colnames(readRDS(boot_file)), colnames(X)) && nrow(readRDS(boot_file)) == B
if (saved_ok) { boot <- readRDS(boot_file); cat("Reusing", nrow(boot), "saved bootstrap refits\n") } else {
t0 <- Sys.time()
for (b in seq_len(B)) {
  idx <- unlist(grp[sample.int(ng, ng, replace = TRUE)], use.names = FALSE)
  fit <- glm.fit(X[idx, ], y[idx], family = poisson(), offset = off[idx], control = list(epsilon = 1e-8, maxit = 50))
  boot[b, ] <- coef(fit)
  if (b %% 100 == 0) cat(b, "fits,", round(as.numeric(difftime(Sys.time(), t0, units = "secs"))), "s\n")
}
saveRDS(boot, boot_file) }

### 1. Multipliers: bootstrap spread against the model-based (quasi-Poisson) limits ----
phi <- sum(residuals(m_final, "pearson")^2) / m_final$df.residual
se_q <- sqrt(diag(vcov(m_final)) * phi); est <- coef(m_final)
stab <- tibble(term = colnames(X), estimate = est, relativity = exp(est),
  boot_lo = exp(apply(boot, 2, quantile, 0.025)), boot_hi = exp(apply(boot, 2, quantile, 0.975)),
  quasi_lo = exp(est - 1.96 * se_q), quasi_hi = exp(est + 1.96 * se_q),
  boot_se = apply(boot, 2, sd), quasi_se = se_q, se_ratio = boot_se / quasi_se,
  same_side_of_1 = apply(boot, 2, function(z) max(mean(z > 0), mean(z < 0)))) %>% filter(term != "(Intercept)")
save_tab("11_bootstrap_relativities", stab); print(stab %>% select(term, relativity, boot_lo, boot_hi, quasi_lo, quasi_hi, se_ratio, same_side_of_1), n = 30)
cat(sprintf("\nMedian ratio of bootstrap SE to quasi-Poisson SE: %.2f\n", median(stab$se_ratio)))

nice <- c(VehPowerGrp = "Vehicle power", VehAgeBand = "Vehicle age", DrivAgeBand = "Driver age", VehBrandGrp = "Brand", VehGas = "Fuel")
lv <- function(v) { l <- levels(train[[v]]); if (v == "DrivAgeBand") l <- c("18-23", "24-35", "36-55", "56+"); l }
fac <- map_dfr(names(nice), function(v) tibble(level = lv(v), term = paste0(v, level), factor = nice[[v]])) %>% left_join(stab, by = "term") %>%
  mutate(across(c(relativity, boot_lo, boot_hi, quasi_lo, quasi_hi), ~ coalesce(.x, 1)), level = factor(level, unique(level)))
iv <- bind_rows(fac %>% transmute(factor, level, relativity, lo = quasi_lo, hi = quasi_hi, type = "Model-based (quasi-Poisson)"),
                fac %>% transmute(factor, level, relativity, lo = boot_lo, hi = boot_hi, type = "Bootstrap, 500 refits"))
save_fig("11_bootstrap_relativities", ggplot(iv, aes(level, relativity, colour = type)) + geom_hline(yintercept = 1, colour = COL$bar) +
  geom_pointrange(aes(ymin = lo, ymax = hi), position = position_dodge(width = 0.55), size = 0.35, linewidth = 0.7) +
  facet_wrap(~factor, scales = "free_x", nrow = 1) + scale_colour_manual(values = c(`Model-based (quasi-Poisson)` = COL$bar, `Bootstrap, 500 refits` = COL$blue)) +
  scale_y_log10(breaks = c(0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.2, 1.4, 1.6)) +
  labs(title = "Bootstrap and model-based 95% limits agree",
       subtitle = "Final GLM multipliers; base level of each factor at 1.0", x = NULL, y = "Relativity (log scale)", colour = NULL,
       caption = "Training data. Bootstrap resamples whole policy groups.") + theme(strip.text = element_text(size = 10, face = "bold")), w = 10, h = 4.8)

### 2. BonusMalus curve: does the hinged shape survive resampling? ----
bm <- 50:BM_CAP
curve_of <- function(cf) cf["BM_rise"] * (pmin(bm, 65) - 50) + cf["BM_h90"] * pmax(bm - 90, 0)
cb <- apply(boot, 1, curve_of)
bmc <- tibble(BM = bm, relativity = exp(curve_of(est)), lo = exp(apply(cb, 1, quantile, 0.025)), hi = exp(apply(cb, 1, quantile, 0.975)))
save_tab("11_bootstrap_bonusmalus", bmc %>% filter(BM %in% c(55, 60, 65, 70, 80, 90, 100, 110, 125)))
slopes <- tibble(`50-65` = boot[, "BM_rise"], `above 90` = boot[, "BM_h90"]) %>%        # 65-90 is flat by construction
  pivot_longer(everything(), names_to = "segment", values_to = "slope") %>% group_by(segment) %>%
  summarise(pct_per_point = 100 * (exp(median(slope)) - 1), lo = 100 * (exp(quantile(slope, 0.025)) - 1), hi = 100 * (exp(quantile(slope, 0.975)) - 1), share_positive = mean(slope > 0))
save_tab("11_bootstrap_bm_slopes", slopes); print(slopes)
save_fig("11_bootstrap_bonusmalus", ggplot(bmc, aes(BM, relativity)) + geom_ribbon(aes(ymin = lo, ymax = hi), fill = COL$blue, alpha = 0.18) +
  geom_line(colour = COL$blue, linewidth = 1) + scale_y_log10(breaks = c(1, 1.5, 2, 3, 4, 6, 8, 10)) +
  labs(title = "The BonusMalus curve holds its shape across 500 refits",
       subtitle = "Relativity to BonusMalus 50; band = middle 95% of bootstrap curves", x = "BonusMalus (capped at 125)", y = "Relativity (log scale)",
       caption = "Training data. Bootstrap resamples whole policy groups."), w = 7.5, h = 4.6)

### 3. How much does each test policy's full-year price move? ----
# Split into (a) the overall level, which pricing resets separately, and (b) the price relative to the average,
# which is what the multipliers decide.
P <- exp(Xte_full %*% t(boot))                                     # 15,847 policies x 500 refits
level <- colSums(P * test$Exposure) / sum(test$Exposure)            # each refit's average full-year price
R <- sweep(P, 2, level, "/")                                       # price relative to that refit's average
pp <- tibble(cv_abs = apply(P, 1, sd) / rowMeans(P), cv_rel = apply(R, 1, sd) / rowMeans(R),
             BM = test$BonusMalus, DrivAge = test$DrivAge)
price_summary <- pp %>% mutate(group = case_when(BM > 100 ~ "BonusMalus above 100", DrivAge <= 23 ~ "Driver aged 18-23", TRUE ~ "All other policies")) %>%
  bind_rows(pp %>% mutate(group = "All test policies")) %>% group_by(group) %>%
  summarise(policies = n(), median_cv_relative_pct = 100 * median(cv_rel), p90_cv_relative_pct = 100 * quantile(cv_rel, 0.9),
            median_cv_absolute_pct = 100 * median(cv_abs), .groups = "drop") %>%
  mutate(overall_level_cv_pct = 100 * sd(level) / mean(level))
save_tab("11_bootstrap_price_stability", price_summary); print(price_summary, width = Inf)
save_fig("11_bootstrap_price_stability", ggplot(pp, aes(100 * cv_rel)) + geom_histogram(binwidth = 0.5, boundary = 0, fill = COL$blue, colour = "white") +
  geom_vline(xintercept = 100 * median(pp$cv_rel), linetype = "dashed", colour = COL$ink2) + scale_x_continuous(breaks = seq(0, 30, 2)) +
  labs(title = sprintf("A typical policy's relative price moves by about %.0f%% between refits", 100 * median(pp$cv_rel)),
       subtitle = "Variation (CV) of each test policy's price relative to the portfolio average, across 500 bootstrap refits",
       x = "Variation of relative price (%)", y = "Test policies",
       caption = sprintf("Dashed line = median. The overall price level itself varies by %.1f%%; pricing sets it separately.", 100 * sd(level) / mean(level))), w = 7.5, h = 4.4)
cat("11_bootstrap done\n")
