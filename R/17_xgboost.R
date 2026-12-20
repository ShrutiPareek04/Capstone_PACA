# 17_xgboost.R - Stage 2, Model B: XGBoost with a Poisson objective, tuned on the same 10 folds as the GLM and GAM
# The black-box benchmark: it sees the raw features (actual ages and BonusMalus, all 11 brands, both Area and density)
# and finds its own shapes and interactions. Exposure enters as an offset (base_margin = log exposure), and log exposure
# is also a feature, so time on cover is fitted but not charged: prices and rankings use a full year (feature 0, offset 0).
# Tuning: random search over max_depth, eta, gamma, subsample, colsample_bytree and min_child_weight; nrounds by early stopping.
# Every candidate is scored by exact Poisson deviance on the 10 held-out folds, the same measure as every other model.
source("R/00_helpers.R"); source("R/00_validation.R")
suppressPackageStartupMessages(library(xgboost))
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
BRANDS <- levels(train$VehBrand)

### Feature matrix (shared with the XAI step through data/xgb_final.rds) ----
x_matrix <- function(d, full_year = FALSE) {
  m <- cbind(BonusMalus = d$BonusMalusCap, DrivAge = d$DrivAge, VehAge = d$VehAge, VehPower = d$VehPower, AreaInt = d$AreaInt,
             LogDensity = log(d$Density), FuelRegular = as.numeric(d$VehGas == "Regular"), LogExp = if (full_year) 0 else log(d$Exposure),
             sapply(BRANDS, function(b) as.numeric(d$VehBrand == b)))
  colnames(m)[-(1:8)] <- paste0("Brand", BRANDS); m
}
dmat <- function(d, full_year = FALSE) { x <- xgb.DMatrix(x_matrix(d, full_year), label = d$ClaimNb); setinfo(x, "base_margin", if (full_year) rep(0, nrow(d)) else log(d$Exposure)); x }
# Poisson deviance from xgboost's mean negative log-likelihood: 2 * sum(mu - y log mu) + constant per data set
dev_const <- function(y) 2 * sum(ifelse(y > 0, y * log(y) - y, 0)) + 2 * sum(lgamma(y + 1))
nll_to_dev <- function(nll, y) 2 * length(y) * nll - 2 * sum(lgamma(y + 1)) + 2 * sum(ifelse(y > 0, y * log(y) - y, 0))

folds <- lapply(1:10, function(k) list(tr = dmat(train[train$Fold != k, ]), ho = dmat(train[train$Fold == k, ]), y = train$ClaimNb[train$Fold == k]))
MAX_ROUNDS <- 4000; PATIENCE <- 150
cv_config <- function(p) {
  curves <- lapply(folds, function(f) {
    m <- xgb.train(params = c(p, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4)),
                   data = f$tr, nrounds = MAX_ROUNDS, watchlist = list(ho = f$ho), early_stopping_rounds = PATIENCE, verbose = 0)
    nll_to_dev(m$evaluation_log$ho_poisson_nloglik, f$y)
  })
  n <- min(lengths(curves)); total <- Reduce(`+`, lapply(curves, `[`, 1:n))
  list(nrounds = which.min(total), cv = min(total), folds = sapply(curves, `[`, which.min(total)))
}

### Random search ----
set.seed(SEED); N <- 40
grid <- tibble(config = 1:N, max_depth = sample(2:6, N, TRUE), eta = round(exp(runif(N, log(0.02), log(0.1))), 4),
  gamma = sample(c(0, 0.1, 0.5, 1, 2), N, TRUE), subsample = round(runif(N, 0.6, 1), 2), colsample_bytree = round(runif(N, 0.5, 1), 2),
  min_child_weight = round(exp(runif(N, log(1), log(50))), 1))
# Each finished configuration is cached, so an interrupted run resumes where it stopped. Each configuration has its own seed,
# so its result does not depend on which configurations ran before it in the same session.
cache_file <- file.path(DIR_DATA, "xgb_tuning_cache.rds")
res <- if (file.exists(cache_file)) readRDS(cache_file) else vector("list", N)
t0 <- Sys.time()
for (i in 1:N) {
  if (!is.null(res[[i]])) next
  p <- as.list(grid[i, -1]); set.seed(SEED + i); r <- cv_config(p); res[[i]] <- tibble(nrounds = r$nrounds, cv_deviance = r$cv); saveRDS(res, cache_file)
  cat(sprintf("%2d/%d depth %d eta %.3f gamma %.1f sub %.2f col %.2f mcw %5.1f -> rounds %4d CV %.1f [%.1f min]\n", i, N, p$max_depth, p$eta, p$gamma, p$subsample,
              p$colsample_bytree, p$min_child_weight, r$nrounds, r$cv, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
tuning <- bind_cols(grid, bind_rows(res)) %>% arrange(cv_deviance) %>% mutate(vs_best = cv_deviance - min(cv_deviance))
save_tab("17_xgb_tuning", tuning)
best <- tuning %>% dplyr::slice(1); params <- as.list(best %>% select(max_depth, eta, gamma, subsample, colsample_bytree, min_child_weight))

### Final model on all training data, with the CV-chosen number of trees ----
set.seed(SEED)
dtrain <- dmat(train)
xgb_final <- xgb.train(params = c(params, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4)), data = dtrain, nrounds = best$nrounds, verbose = 0)
xgb.save(xgb_final, file.path(DIR_DATA, "xgb_final.model"))
saveRDS(list(params = params, nrounds = best$nrounds, cv_deviance = best$cv_deviance, brands = BRANDS, features = colnames(x_matrix(train[1:2, ]))), file.path(DIR_DATA, "xgb_spec.rds"))

mu_train <- predict(xgb_final, dtrain); mu_test <- predict(xgb_final, dmat(test))
stopifnot(abs(poisson_deviance(mu_train, train$ClaimNb) - nll_to_dev(mean(mu_train - train$ClaimNb * log(mu_train) + lgamma(train$ClaimNb + 1)), train$ClaimNb)) < 1e-6 * poisson_deviance(mu_train, train$ClaimNb))

### Tuning picture: CV deviance against each hyperparameter ----
long <- tuning %>% select(config, cv_deviance, max_depth, eta, gamma, subsample, colsample_bytree, min_child_weight, nrounds) %>%
  pivot_longer(-c(config, cv_deviance), names_to = "hyperparameter") %>% mutate(best = config == best$config)
p <- ggplot(long, aes(value, cv_deviance)) + geom_point(aes(colour = best), size = 2) + facet_wrap(~hyperparameter, scales = "free_x", ncol = 4) +
  scale_colour_manual(values = c(`FALSE` = COL$bar, `TRUE` = COL$blue), labels = c(`FALSE` = "Other configurations", `TRUE` = "Chosen")) +
  labs(title = "XGBoost random search: cross-validated deviance by hyperparameter", subtitle = sprintf("%d configurations, 10 folds each; lower is better", N),
       x = NULL, y = "CV deviance", colour = NULL, caption = "Training data, same folds as the GLM and GAM.") + theme(legend.position = "top")
save_fig("17_xgb_tuning", p, w = 10, h = 5.6)

### Importance (gain), with the 11 brand columns added together ----
imp <- xgb.importance(model = xgb_final) %>% as_tibble() %>% mutate(Feature = ifelse(grepl("^Brand", Feature), "Brand", Feature)) %>%
  group_by(feature = Feature) %>% summarise(gain = sum(Gain), .groups = "drop") %>% arrange(desc(gain))
save_tab("17_xgb_importance", imp)

### Validation: same suite as every other model ----
validate_model("xgb", "XGBoost (Model B)", sprintf("Stage 2 Model B: XGBoost, depth %d, eta %.3f, %d trees", params$max_depth, params$eta, best$nrounds),
  mu_train, mu_test, train, test, n_params = NA, accent = COL$orange,
  rate_test = predict(xgb_final, dmat(test, full_year = TRUE)), rate_train = predict(xgb_final, dmat(train, full_year = TRUE)))
cat(sprintf("\nChosen config %d: depth %d, eta %.3f, gamma %.1f, subsample %.2f, colsample %.2f, min_child_weight %.1f, %d trees. CV %.1f. Done in %.1f min.\n",
  best$config, params$max_depth, params$eta, params$gamma, params$subsample, params$colsample_bytree, params$min_child_weight, best$nrounds, best$cv_deviance,
  as.numeric(difftime(Sys.time(), t0, units = "mins"))))
