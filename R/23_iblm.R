# 23_iblm.R - Stage 2, an extra challenger: IBLM, the interpretable boosted linear model (Gawlowski & Wang, 2025)
# The final GLM, corrected by XGBoost trees fitted to what the GLM leaves unexplained:
#   expected claims = GLM expected claims x booster correction, with the correction trimmed to [1 - trim, 1 + trim].
# The GLM part is exactly glm_final, so IBLM reads as "our rate table, plus a bounded correction".
#
# Built directly with xgboost (the version used by every other model): the booster starts from the GLM's log prediction
# (base_margin = log of the GLM's expected claims), so each policy counts in proportion to its expected claims. The IBLM
# R package instead fits the booster to actual / GLM ratios with no weights; with 22% of records under 0.1 years on cover,
# a policy insured for a few days with one claim (a ratio near 100) would steer the trees. The package also needs
# xgboost 3, which would change the other models. Method, trim and explanation are the same.
#
# Tuning surface (as in the brief): the trim and the booster's hyperparameters. Random search over the booster settings,
# nrounds by early stopping, every candidate scored by exact Poisson deviance on the same 10 held-out folds as every other
# model. The GLM part is refitted inside each fold, so no fold is scored by a GLM that saw it. Then the trim is chosen on
# the same folds: the tightest trim within 5 CV points of the best (the tie rule of Stage 1; a tighter trim keeps the
# price closer to the GLM's rate table).
source("R/00_helpers.R"); source("R/00_validation.R"); source("R/00_xgb_features.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds"))
trn <- apply_final_spec(train, spec); tst <- apply_final_spec(test, spec)
frm <- formula(glm_final)
TIE <- 5; MAX_ROUNDS <- 3000; PATIENCE <- 100
t0 <- Sys.time()

# Booster data: XGBoost's features, starting from the GLM's log expected claims
bdm <- function(d, margin) { x <- xgb.DMatrix(x_matrix(d), label = d$ClaimNb); setinfo(x, "base_margin", margin); x }
# Correction for a full year of cover: trees only (base margin 0), time on cover at a full year
correction <- function(model, d, full_year = TRUE) {
  x <- xgb.DMatrix(x_matrix(d, full_year = full_year)); setinfo(x, "base_margin", rep(0, nrow(d)))
  exp(predict(model, x, outputmargin = TRUE))
}
trimmed <- function(c, trim) pmin(pmax(c, max(1 - trim, 0)), 1 + trim)
nll_to_dev <- function(nll, y) 2 * length(y) * nll - 2 * sum(lgamma(y + 1)) + 2 * sum(ifelse(y > 0, y * log(y) - y, 0))

### The GLM part, refitted in each fold ----
folds <- lapply(1:10, function(k) {
  h <- trn$Fold == k; g <- glm(frm, poisson(), trn[!h, ])
  m_tr <- log(fitted(g)); m_ho <- predict(g, trn[h, ])        # link scale, offset included
  list(tr = bdm(trn[!h, ], m_tr), ho = bdm(trn[h, ], m_ho), y = trn$ClaimNb[h], glm_ho = exp(m_ho), d_ho = trn[h, ])
})
glm_cv <- sum(sapply(folds, function(f) poisson_deviance(f$glm_ho, f$y)))
cat(sprintf("GLM alone on the 10 folds: CV %.1f\n", glm_cv))

### Random search over the booster ----
xparams <- function(p) c(p, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4))
# All 10 folds grow together, CHUNK trees at a time, and stop when the TOTAL held-out deviance has not improved for PATIENCE
# trees. (Stopping each fold on its own lets one fold that gains nothing cut every fold's curve short: a small correction
# can help most folds and not one.)
CHUNK <- 50
cv_config <- function(p) {
  models <- vector("list", length(folds)); curves <- replicate(length(folds), numeric(0), simplify = FALSE); n <- 0
  repeat {
    for (k in seq_along(folds)) { f <- folds[[k]]
      m <- xgb.train(params = xparams(p), data = f$tr, nrounds = CHUNK, watchlist = list(ho = f$ho), verbose = 0, xgb_model = models[[k]])
      models[[k]] <- m; curves[[k]] <- c(curves[[k]], nll_to_dev(tail(m$evaluation_log$ho_poisson_nloglik, CHUNK), f$y)) }
    n <- n + CHUNK; total <- Reduce(`+`, curves)
    if (n - which.min(total) >= PATIENCE || n >= MAX_ROUNDS) break
  }
  list(nrounds = which.min(total), cv = min(total))
}
set.seed(SEED + 23); N <- 20
grid <- tibble(config = 1:N, max_depth = sample(1:4, N, TRUE), eta = round(exp(runif(N, log(0.02), log(0.1))), 4),
  gamma = sample(c(0, 0.5, 1, 2), N, TRUE), subsample = round(runif(N, 0.6, 1), 2), colsample_bytree = round(runif(N, 0.5, 1), 2),
  min_child_weight = round(exp(runif(N, log(5), log(100))), 1))
cache_file <- file.path(DIR_DATA, "iblm_tuning_cache.rds")
res <- if (file.exists(cache_file)) readRDS(cache_file) else vector("list", N)
for (i in 1:N) {
  if (!is.null(res[[i]])) next
  p <- as.list(grid[i, -1]); set.seed(SEED + 2300 + i); r <- cv_config(p)
  res[[i]] <- tibble(nrounds = r$nrounds, cv_deviance = r$cv); saveRDS(res, cache_file)
  cat(sprintf("%2d/%d depth %d eta %.3f gamma %.1f sub %.2f col %.2f mcw %5.1f -> rounds %4d CV %.1f [%.1f min]\n", i, N, p$max_depth, p$eta, p$gamma,
              p$subsample, p$colsample_bytree, p$min_child_weight, r$nrounds, r$cv, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
tuning <- bind_cols(grid, bind_rows(res)) %>% arrange(cv_deviance) %>% mutate(vs_best = cv_deviance - min(cv_deviance), vs_glm = cv_deviance - glm_cv)
save_tab("23_iblm_tuning", tuning)
best <- tuning %>% dplyr::slice(1); params <- as.list(best %>% select(max_depth, eta, gamma, subsample, colsample_bytree, min_child_weight))

### Trim, chosen on the same folds ----
# Out-of-fold corrections of the chosen booster; each trim caps them, then the fold is scored as usual.
set.seed(SEED + 2399)
oof <- lapply(folds, function(f) {
  m <- xgb.train(params = xparams(params), data = f$tr, nrounds = best$nrounds, verbose = 0)
  list(c = exp(predict(m, f$ho, outputmargin = TRUE) - log(f$glm_ho)), glm = f$glm_ho, y = f$y)
})
TRIMS <- c(Inf, 1, 0.5, 0.3, 0.2, 0.1, 0.05, 0)
trims <- tibble(trim = TRIMS, cv_deviance = sapply(TRIMS, function(t) sum(sapply(oof, function(o) poisson_deviance(o$glm * trimmed(o$c, t), o$y))))) %>%
  mutate(vs_best = cv_deviance - min(cv_deviance), within_tie = vs_best <= TIE, vs_glm = cv_deviance - glm_cv)
stopifnot(abs(trims$cv_deviance[trims$trim == 0] - glm_cv) < 1e-6)           # trim 0 is the GLM itself
TRIM <- trims %>% filter(within_tie) %>% arrange(trim) %>% dplyr::slice(1) %>% pull(trim)
trims <- trims %>% mutate(chosen = trim == TRIM)
save_tab("23_iblm_trim", trims); print(trims)

### Final model: glm_final plus the booster on all training data ----
set.seed(SEED + 23)
mu_glm_tr <- fitted(glm_final); stopifnot(isTRUE(all.equal(unname(mu_glm_tr), unname(predict(glm(frm, poisson(), trn), type = "response")))))
booster <- xgb.train(params = xparams(params), data = bdm(trn, log(mu_glm_tr)), nrounds = best$nrounds, verbose = 0)
xgb.save(booster, file.path(DIR_DATA, "iblm_booster.model"))
c_tr <- trimmed(exp(predict(booster, bdm(trn, log(mu_glm_tr)), outputmargin = TRUE) - log(mu_glm_tr)), TRIM)
mu_glm_te <- predict(glm_final, tst, type = "response")
c_te <- trimmed(exp(predict(booster, bdm(tst, log(mu_glm_te)), outputmargin = TRUE) - log(mu_glm_te)), TRIM)
rate_tr <- predict(glm_final, full_year(trn), type = "response") * trimmed(correction(booster, trn), TRIM)
rate_te <- predict(glm_final, full_year(tst), type = "response") * trimmed(correction(booster, tst), TRIM)
saveRDS(list(params = params, nrounds = best$nrounds, trim = TRIM, cv_deviance = trims$cv_deviance[trims$chosen], glm_cv = glm_cv,
             glm_parameters = length(coef(glm_final))), file.path(DIR_DATA, "iblm_spec.rds"))

### How much the booster changes the GLM's full-year price (test policies) ----
cf <- trimmed(correction(booster, tst), TRIM)
moves <- tibble(median_pct = 100 * (median(cf) - 1), p5_pct = 100 * (quantile(cf, 0.05) - 1), p95_pct = 100 * (quantile(cf, 0.95) - 1),
                within_5pct = mean(abs(cf - 1) <= 0.05), within_10pct = mean(abs(cf - 1) <= 0.10), at_trim = mean(abs(cf - 1) >= TRIM - 1e-9))
save_tab("23_iblm_correction_summary", moves); print(moves)
# Which variables the correction uses: mean absolute SHAP of the booster (log scale), full-year test policies
xt <- xgb.DMatrix(x_matrix(tst, full_year = TRUE)); setinfo(xt, "base_margin", rep(0, nrow(tst)))
sh <- predict(booster, xt, predcontrib = TRUE); sh <- sh[, colnames(sh) != "BIAS", drop = FALSE]
use <- tibble(feature = xgb_groups(colnames(sh)), v = colMeans(abs(sh))) %>% group_by(feature) %>% summarise(mean_abs_shap = sum(v), .groups = "drop") %>%
  mutate(label = GROUP_LABELS[feature]) %>% arrange(desc(mean_abs_shap))
save_tab("23_iblm_correction_by_variable", use); print(use)

### Validation: same suite as every other model ----
validate_model("iblm", "IBLM", sprintf("Stage 2 extra challenger: IBLM, final GLM + boosted correction (depth %d, %d trees, trim %s)", params$max_depth, best$nrounds, format(TRIM)),
  mu_glm_tr * c_tr, mu_glm_te * c_te, train, test, n_params = NA, accent = COL$red, rate_test = rate_te, rate_train = rate_tr)
cat(sprintf("\nChosen config %d: depth %d, eta %.3f, %d trees, trim %s. CV %.1f (GLM %.1f). Done in %.1f min.\n", best$config, params$max_depth, params$eta,
            best$nrounds, format(TRIM), trims$cv_deviance[trims$chosen], glm_cv, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
