# 00_validation.R - the same validation suite for every model (GLM, GAM, ML)
# validate_model() writes figures to outputs/figures/<slug>/, tables to outputs/tables/<slug>/,
# predictions to data/preds/<slug>.rds, and one row to outputs/tables/model_registry.csv.
# mu = expected claim COUNT for each record (exposure already included).

ratio_ci <- function(actual, expected) tibble(ae = actual / expected,
  lo = ifelse(actual == 0, 0, qchisq(0.025, 2 * actual) / 2) / expected, hi = qchisq(0.975, 2 * actual + 2) / 2 / expected)

# Randomised quantile residuals (Dunn & Smyth): approximately standard normal if the Poisson model fits
rq_resid <- function(y, mu) { a <- ppois(y - 1, mu); b <- ppois(y, mu); qnorm(pmin(pmax(a + runif(length(y)) * (b - a), 1e-12), 1 - 1e-12)) }

# Levels used to look for patterns left in the residuals. Raw variables, finer than the model's bands.
residual_views <- function(d) d %>% transmute(ClaimNb, Exposure, mu,
  `BonusMalus` = cut(BonusMalus, c(49, 50, 54, 57, 60, 64, 68, 72, 76, 80, 85, 90, 95, 100, 112, 125, 400), c("50", "51-54", "55-57", "58-60", "61-64", "65-68", "69-72", "73-76", "77-80", "81-85", "86-90", "91-95", "96-100", "101-112", "113-125", ">125")),
  `Driver age` = cut(DrivAge, c(17, 20, 23, 26, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 90), c("18-20", "21-23", "24-26", "27-30", "31-35", "36-40", "41-45", "46-50", "51-55", "56-60", "61-65", "66-70", "71-75", "76+")),
  `Vehicle age` = factor(pmin(VehAge, 20), 0:20, c(0:19, "20+")),
  `Exposure band` = cut(Exposure, c(0, .05, .1, .25, .5, .75, .99, 1), c("0-0.05", "0.05-0.1", "0.1-0.25", "0.25-0.5", "0.5-0.75", "0.75-<1", "1"), include.lowest = TRUE),
  `Density` = cut(Density, c(0, 50, 100, 250, 500, 1000, 2000, 3000, 30000), c("1-50", "51-100", "101-250", "251-500", "501-1k", "1k-2k", "2k-3k", ">3k"), include.lowest = TRUE),
  `Brand` = factor(VehBrand, paste0("B", c(1:6, 10:14))), `Vehicle power` = factor(pmin(VehPower, 12), 4:12, c(4:11, "12+")), `Area` = factor(Area), `Fuel` = factor(VehGas))

# rate_test: the per-year rate used to RANK policies (deciles, Lorenz, Gini). Default mu_test / Exposure.
# A model with an exposure term passes its full-year tariff here, so ranking reflects the price, not policy length.
validate_model <- function(slug, label, step_desc, mu_train, mu_test, train, test, n_params = NA, accent = COL$blue, rate_test = NULL, rate_train = NULL) {
  fd <- file.path(DIR_FIG, slug); td <- file.path(DIR_TAB, slug); for (d in c(fd, td, file.path(DIR_DATA, "preds"))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  sf <- function(n, p, w = 7.5, h = 4.8) ggsave(file.path(fd, paste0(n, ".png")), p, width = w, height = h, dpi = 200)
  st <- function(n, df) write.csv(df %>% mutate(across(where(is.double), ~round(.x, 4))), file.path(td, paste0(n, ".csv")), row.names = FALSE)
  if (is.null(rate_test)) rate_test <- mu_test / test$Exposure
  if (is.null(rate_train)) rate_train <- mu_train / train$Exposure
  te <- test %>% mutate(mu = mu_test, rate = rate_test); tr <- train %>% mutate(mu = mu_train)
  cap <- paste0(label, ". Test data unless stated.")

  ### Metrics ----
  m <- tibble(slug, model = label, step = step_desc, parameters = n_params,
    train_deviance = poisson_deviance(mu_train, train$ClaimNb), test_deviance = poisson_deviance(mu_test, test$ClaimNb),
    train_gini = gini_exposure(rate_train * train$Exposure, train$ClaimNb, train$Exposure), test_gini = gini_exposure(rate_test * test$Exposure, test$ClaimNb, test$Exposure),
    test_predicted = sum(mu_test), test_actual = sum(test$ClaimNb), test_actual_over_predicted = sum(test$ClaimNb) / sum(mu_test))
  st("metrics", m)

  ### Decile lift, loss ratio, ventiles (ranked by predicted rate, equal exposure groups) ----
  grp <- function(n) te %>% arrange(rate) %>% mutate(g = pmin(n, floor(n * (cumsum(Exposure) - Exposure / 2) / sum(Exposure)) + 1)) %>%
    group_by(g) %>% summarise(exposure = sum(Exposure), actual = sum(ClaimNb), predicted = sum(mu), .groups = "drop") %>%
    mutate(actual_freq = actual / exposure, predicted_freq = predicted / exposure, bind_cols(ratio_ci(actual, predicted)))
  dec <- grp(10); ven <- grp(20); st("decile_lift", dec); st("ventiles", ven)
  avg <- sum(te$ClaimNb) / sum(te$Exposure)
  sf("decile_lift", ggplot(dec, aes(factor(g))) + geom_col(aes(y = actual_freq, fill = "Actual"), width = 0.7) +
    geom_line(aes(y = predicted_freq, group = 1, colour = "Predicted"), linewidth = 0.8) + geom_point(aes(y = predicted_freq, colour = "Predicted"), size = 2.4) +
    geom_hline(yintercept = avg, linetype = "dashed", colour = COL$ink2, linewidth = 0.4) + scale_fill_manual(values = c(Actual = COL$bar)) + scale_colour_manual(values = c(Predicted = accent)) +
    labs(title = sprintf("Decile lift: top decile %.1fx the bottom", dec$actual_freq[10] / dec$actual_freq[1]), subtitle = "Policies ranked by predicted frequency; each decile has equal exposure",
         x = "Decile (1 = lowest predicted risk)", y = "Claim frequency", fill = NULL, colour = NULL, caption = paste(cap, "Dashed line = average.")))
  sf("loss_ratio", ggplot(dec, aes(factor(g), ae)) + geom_hline(yintercept = 1, colour = COL$ink2) + geom_col(fill = accent, width = 0.7, alpha = 0.85) +
    geom_errorbar(aes(ymin = lo, ymax = hi), width = 0.25, colour = COL$ink2) +
    labs(title = "Actual over predicted claims by decile", subtitle = "1.0 means the model is right on average for that decile; bars are 95% limits",
         x = "Decile (1 = lowest predicted risk)", y = "Actual / predicted", caption = cap))
  lim <- range(c(ven$actual_freq, ven$predicted_freq, ven$lo * ven$predicted_freq, ven$hi * ven$predicted_freq))
  sf("ventiles", ggplot(ven, aes(predicted_freq, actual_freq)) + geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = COL$ink2) +
    geom_linerange(aes(ymin = lo * predicted_freq, ymax = hi * predicted_freq), colour = accent, alpha = 0.5) + geom_point(colour = accent, size = 2.4) +
    coord_equal(xlim = lim, ylim = lim) + labs(title = "Actual against predicted frequency, 20 groups", subtitle = "Points on the dashed line are perfectly calibrated; bars are 95% limits",
    x = "Predicted frequency", y = "Actual frequency", caption = cap), w = 6.5, h = 6.5)
  ord <- order(te$rate); lz <- tibble(x = c(0, cumsum(te$Exposure[ord]) / sum(te$Exposure)), y = c(0, cumsum(te$ClaimNb[ord]) / sum(te$ClaimNb)))
  lz <- lz[unique(c(1, round(seq(1, nrow(lz), length.out = 2000)), nrow(lz))), ]
  st("lorenz", lz)
  sf("lorenz", ggplot(lz, aes(x, y)) + geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = COL$ink2) + geom_line(colour = accent, linewidth = 0.9) + coord_equal() +
    labs(title = sprintf("Lorenz curve: Gini %.3f", m$test_gini), subtitle = "Policies ordered from lowest to highest predicted frequency", x = "Share of exposure", y = "Share of claims", caption = cap), w = 6, h = 6)

  ### Residuals (training data: more claims, so patterns are easier to see) ----
  set.seed(SEED); rq <- rq_resid(tr$ClaimNb, tr$mu)
  qq <- tibble(s = sort(rq), t = qnorm(ppoints(length(rq))))[round(seq(1, length(rq), length.out = 3000)), ]
  st("residual_qq", qq %>% mutate(residual_sd = sd(rq)))
  sf("residual_qq", ggplot(qq, aes(t, s)) + geom_abline(slope = 1, intercept = 0, linetype = "dashed", colour = COL$ink2) + geom_point(colour = accent, size = 1.2, alpha = 0.6) +
    labs(title = "Randomised quantile residuals against a normal distribution", subtitle = sprintf("Points on the line support the Poisson assumption. SD %.2f (1.00 expected)", sd(rq)),
         x = "Theoretical quantile", y = "Residual quantile", caption = paste0(label, ". Training data.")), w = 6.5, h = 6)
  lp <- tr %>% mutate(lp = log(mu / Exposure), dr = sign(ClaimNb - mu) * sqrt(2 * (ifelse(ClaimNb == 0, 0, ClaimNb * log(ClaimNb / mu)) - (ClaimNb - mu))),
    g = ntile(lp, 40)) %>% group_by(g) %>% summarise(lp = mean(lp), ae = sum(ClaimNb) / sum(mu), actual = sum(ClaimNb), expected = sum(mu), .groups = "drop") %>% mutate(bind_cols(ratio_ci(actual, expected)) %>% select(-ae))
  st("residual_vs_prediction", lp)
  sf("residual_vs_prediction", ggplot(lp, aes(exp(lp), ae)) + geom_hline(yintercept = 1, colour = COL$ink2) + geom_linerange(aes(ymin = lo, ymax = hi), colour = accent, alpha = 0.5) + geom_point(colour = accent, size = 2) +
    scale_x_log10() + labs(title = "Actual over expected claims across the range of predictions", subtitle = "40 equal-size groups by predicted frequency; bars are 95% limits",
    x = "Predicted frequency (log scale)", y = "Actual / expected", caption = paste0(label, ". Training data.")))
  rv <- residual_views(tr)
  ae_all <- map_dfr(setdiff(names(rv), c("ClaimNb", "Exposure", "mu")), function(v) rv %>% group_by(level = .data[[v]]) %>%
    summarise(exposure = sum(Exposure), actual = sum(ClaimNb), expected = sum(mu), .groups = "drop") %>% mutate(variable = v, level = as.character(level), bind_cols(ratio_ci(actual, expected))))
  ae_all <- ae_all %>% mutate(outside_95 = lo > 1 | hi < 1); st("residual_by_variable", ae_all)
  for (v in unique(ae_all$variable)) {
    d <- ae_all %>% filter(variable == v) %>% mutate(level = factor(level, unique(level)))
    p <- ggplot(d, aes(level, ae)) + geom_hline(yintercept = 1, colour = COL$ink2) + geom_linerange(aes(ymin = lo, ymax = hi), colour = accent, linewidth = 0.7) +
      geom_point(aes(shape = outside_95), colour = accent, size = 2.6) + scale_shape_manual(values = c(`FALSE` = 16, `TRUE` = 15), labels = c(`FALSE` = "Limits include 1", `TRUE` = "Limits exclude 1")) +
      labs(title = paste("Actual over expected by", ifelse(v %in% c("BonusMalus", "Area", "Brand", "Density"), v, tolower(v))), subtitle = "1.0 means the model explains this variable fully; bars are 95% limits", x = v, y = "Actual / expected", shape = NULL, caption = paste0(label, ". Training data."))
    if (nlevels(d$level) > 8) p <- p + theme(axis.text.x = element_text(angle = 45, hjust = 1))
    sf(paste0("residual_", str_replace_all(tolower(v), " ", "_")), p)
  }

  saveRDS(list(train = tibble(IDpol = train$IDpol, mu = mu_train, rate = rate_train), test = tibble(IDpol = test$IDpol, mu = mu_test, rate = rate_test)),
          file.path(DIR_DATA, "preds", paste0(slug, ".rds")))
  reg <- file.path(DIR_TAB, "model_registry.csv")
  old <- if (file.exists(reg)) read.csv(reg) %>% filter(slug != !!slug) else NULL
  write.csv(bind_rows(old, m %>% mutate(across(where(is.double), ~round(.x, 4)))), reg, row.names = FALSE)
  invisible(list(metrics = m, residuals = ae_all, deciles = dec))
}
