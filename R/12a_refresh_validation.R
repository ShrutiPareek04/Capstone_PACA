# 12a_refresh_validation.R - re-run the validation suite for every registered model from its saved predictions
# Use after changing R/00_validation.R, so all models' outputs follow the current suite without refitting.
# Models fitted with an exposure term rank by their full-year tariff; that tariff is rebuilt from the saved model.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
reg <- read.csv(file.path(DIR_TAB, "model_registry.csv"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds"))
# slug -> saved model with an exposure term, and how to build its predictors
tariff_models <- list(glm_fix = list(file = "glm_fix.rds", prep = function(d) d %>% mutate(LogExp = log(Exposure))),
                      glm_final = list(file = "glm_final.rds", prep = function(d) apply_final_spec(d, spec)))
for (i in seq_len(nrow(reg))) {
  r <- reg[i, ]; p <- readRDS(file.path(DIR_DATA, "preds", paste0(r$slug, ".rds")))
  stopifnot(identical(p$train$IDpol, train$IDpol), identical(p$test$IDpol, test$IDpol))
  rt <- p$test$rate; rr <- p$train$rate
  if (r$slug %in% names(tariff_models)) { tm <- tariff_models[[r$slug]]; m <- readRDS(file.path(DIR_DATA, tm$file))
    rr <- predict(m, full_year(tm$prep(train)), type = "response"); rt <- predict(m, full_year(tm$prep(test)), type = "response") }
  res <- validate_model(r$slug, r$model, r$step, p$train$mu, p$test$mu, train, test, n_params = r$parameters, rate_test = rt, rate_train = rr)
  cat(sprintf("%-10s test deviance %.1f  test Gini %.4f\n", r$slug, res$metrics$test_deviance, res$metrics$test_gini))
}
cat("12a_refresh_validation done\n")
