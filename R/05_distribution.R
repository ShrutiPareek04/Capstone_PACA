# 05_distribution.R - Poisson or Negative Binomial? Same main-effect features for every candidate.
source("R/00_helpers.R")
suppressPackageStartupMessages(library(MASS)); select <- dplyr::select
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds")); features <- readRDS(file.path(DIR_DATA, "features.rds"))
f <- as.formula(paste("ClaimNb ~", paste(features, collapse = " + "), "+ offset(log(Exposure))"))

### 1. Fit the three candidates ----
m_pois  <- glm(f, family = poisson(), data = train)
m_qpois <- glm(f, family = quasipoisson(), data = train)   # same coefficients as Poisson; standard errors scaled for overdispersion
m_nb    <- glm.nb(f, data = train)                          # variance = mu + mu^2 / theta
phi <- sum(residuals(m_pois, "pearson")^2) / m_pois$df.residual

### 2. Do the coefficients or their uncertainty change? ----
cf <- function(m, lab) { s <- summary(m)$coefficients; tibble(term = rownames(s), model = lab, estimate = s[, 1], se = s[, 2], p = s[, 4]) }
coefs <- bind_rows(cf(m_pois, "Poisson"), cf(m_qpois, "Quasi-Poisson"), cf(m_nb, "Negative Binomial"))
wide <- coefs %>% select(term, model, estimate, se) %>% pivot_wider(names_from = model, values_from = c(estimate, se)) %>%
  mutate(relativity_Poisson = exp(`estimate_Poisson`), relativity_NB = exp(`estimate_Negative Binomial`),
         relativity_change_pct = 100 * (relativity_NB / relativity_Poisson - 1), se_ratio_NB_to_Poisson = `se_Negative Binomial` / se_Poisson)
save_tab("05_coefficients_by_distribution", wide)
sig <- coefs %>% filter(term != "(Intercept)") %>% mutate(significant = p < 0.05) %>% select(term, model, significant) %>% pivot_wider(names_from = model, values_from = significant)
save_tab("05_significance_by_distribution", sig)

### 3. Fit and predictive performance ----
nb_ll <- function(y, mu, th) sum(dnbinom(y, size = th, mu = mu, log = TRUE))
mu_p <- predict(m_pois, test, type = "response"); mu_n <- predict(m_nb, test, type = "response")
perf <- tibble(
  model = c("Poisson", "Negative Binomial"), parameters = c(length(coef(m_pois)), length(coef(m_nb)) + 1),
  train_loglik = c(as.numeric(logLik(m_pois)), as.numeric(logLik(m_nb))), AIC = c(AIC(m_pois), AIC(m_nb)), BIC = c(BIC(m_pois), BIC(m_nb)),
  test_loglik = c(sum(dpois(test$ClaimNb, mu_p, log = TRUE)), nb_ll(test$ClaimNb, mu_n, m_nb$theta)),
  test_poisson_deviance = c(poisson_deviance(mu_p, test$ClaimNb), poisson_deviance(mu_n, test$ClaimNb)),
  test_gini = c(gini_exposure(mu_p, test$ClaimNb, test$Exposure), gini_exposure(mu_n, test$ClaimNb, test$Exposure)),
  test_predicted_claims = c(sum(mu_p), sum(mu_n)), test_actual_claims = sum(test$ClaimNb))
save_tab("05_distribution_performance", perf)
save_tab("05_dispersion", tibble(measure = c("Pearson dispersion (phi) from Poisson fit", "Negative Binomial theta", "theta standard error", "Quasi-Poisson SE inflation, sqrt(phi)", "Max abs difference in predicted test frequency, NB vs Poisson (%)"),
  value = c(phi, m_nb$theta, m_nb$SE.theta, sqrt(phi), 100 * max(abs(mu_n / mu_p - 1)))))

### 4. Where does the overdispersion come from? ----
disp_by <- train %>% mutate(mu = fitted(m_pois), pr2 = (ClaimNb - mu)^2 / mu,
  ExposureBand = cut(Exposure, c(0, .1, .25, .5, .75, .99, 1), c("0-0.1", "0.1-0.25", "0.25-0.5", "0.5-0.75", "0.75-<1", "1"), include.lowest = TRUE)) %>%
  group_by(ExposureBand) %>% summarise(records = n(), claims = sum(ClaimNb), dispersion = sum(pr2) / n(), .groups = "drop")
save_tab("05_dispersion_by_exposure", disp_by)
# Same check with each split policy merged back into one record. Merging cannot change a Poisson fit, so any fall in dispersion comes from the split itself.
merged <- train %>% group_by(PolicyGroup) %>% summarise(across(all_of(features), first), ClaimNb = sum(ClaimNb), Exposure = sum(Exposure), .groups = "drop")
m_merged <- glm(f, family = poisson(), data = merged)
save_tab("05_dispersion_merged", tibble(data = c("Records as supplied", "Split policies merged"), rows = c(nrow(train), nrow(merged)),
  dispersion = c(phi, sum(residuals(m_merged, "pearson")^2) / m_merged$df.residual), max_coef_change = c(0, max(abs(coef(m_merged) - coef(m_pois))))))

### 5. Chart: relativities with 95% limits under each assumption ----
lab_terms <- function(x) x %>% str_replace("^VehPowerCap", "Power ") %>% str_replace("^VehAgeBand", "Vehicle age ") %>% str_replace("^DrivAgeBand", "Driver age ") %>%
  str_replace("^VehBrandGrp", "Brand ") %>% str_replace("^VehGas", "Fuel ") %>% str_replace("^BonusMalusCap", "BonusMalus (per point)") %>% str_replace("^AreaInt", "Area (per step)")
plot_df <- coefs %>% filter(term != "(Intercept)") %>% mutate(rel = exp(estimate), lo = exp(estimate - 1.96 * se), hi = exp(estimate + 1.96 * se), term = factor(lab_terms(term), rev(unique(lab_terms(term)))),
  model = factor(model, c("Poisson", "Quasi-Poisson", "Negative Binomial")))
save_fig("05_relativities_by_distribution", ggplot(plot_df, aes(rel, term, colour = model)) + geom_vline(xintercept = 1, colour = COL$bar) +
  geom_linerange(aes(xmin = lo, xmax = hi), position = position_dodge(0.6), linewidth = 0.6) + geom_point(position = position_dodge(0.6), size = 2) +
  scale_colour_manual(values = c(Poisson = COL$blue, `Quasi-Poisson` = COL$orange, `Negative Binomial` = "#00b894")) + scale_x_log10() +
  labs(title = "The three assumptions give almost the same relativities", subtitle = "Main-effects GLM; points are relativities, bars are 95% limits (log scale)", x = "Relativity", y = NULL, colour = NULL, caption = "Training data. Base levels: power 4, vehicle age 0-4, driver age 36-55, brand B12, Diesel.") +
  theme(panel.grid.major.y = element_blank(), panel.grid.major.x = element_line(colour = COL$grid, linewidth = 0.3)), w = 8.5, h = 6.5)

saveRDS(m_pois, file.path(DIR_DATA, "glm_base_poisson.rds"))
print(perf, width = Inf); cat("phi =", round(phi, 3), "| theta =", round(m_nb$theta, 3), "\n")
cat("05_distribution done\n")
