# 17b_xgb_seed_check.R - how much of XGBoost's score is luck?
# Row and column subsampling make each XGBoost fit depend on the random seed. Re-running the same settings with a different
# seed moved CV deviance by up to about 25 points during tuning, which is as large as some gaps between models.
# So the chosen configuration is re-scored with 5 seeds, on the same 10 folds (CV) and on the test set (fixed trees).
source("R/00_helpers.R"); source("R/00_xgb_features.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
xs <- readRDS(file.path(DIR_DATA, "xgb_spec.rds"))
params <- c(xs$params, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4))
folds <- lapply(1:10, function(k) list(tr = dmat(train[train$Fold != k, ]), ho = train[train$Fold == k, ]))
dtrain <- dmat(train); dtest <- dmat(test)
seeds <- SEED + 100 * (1:5)
res <- map_dfr(seeds, function(s) {
  set.seed(s)
  cv <- sum(sapply(folds, function(f) { m <- xgb.train(params, f$tr, nrounds = xs$nrounds, verbose = 0); poisson_deviance(predict(m, dmat(f$ho)), f$ho$ClaimNb) }))
  set.seed(s); m <- xgb.train(params, dtrain, nrounds = xs$nrounds, verbose = 0); mu <- predict(m, dtest)
  rate <- predict(m, dmat(test, full_year = TRUE))
  cat(sprintf("seed %d: CV %.1f, test %.1f\n", s, cv, poisson_deviance(mu, test$ClaimNb)))
  tibble(seed = s, cv_deviance = cv, test_deviance = poisson_deviance(mu, test$ClaimNb), test_gini = gini_exposure(rate * test$Exposure, test$ClaimNb, test$Exposure))
})
save_tab("17b_xgb_seed_check", res)
summ <- res %>% summarise(across(c(cv_deviance, test_deviance, test_gini), list(mean = mean, sd = sd, min = min, max = max)))
save_tab("17b_xgb_seed_summary", summ)
print(summ, width = 200)
