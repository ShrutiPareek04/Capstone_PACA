# 08b_interaction_checks.R - why the elastic net keeps no interactions, checked three ways; registers row 3
# Needs data/elastic_net.rds from 08_elastic_net.R.
source("R/00_helpers.R"); source("R/00_validation.R"); library(glmnet)
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
features_fe <- readRDS(file.path(DIR_DATA, "features_fe.rds")); en <- readRDS(file.path(DIR_DATA, "elastic_net.rds"))
X <- en$X; Xtr <- X[en$is_tr, ]; Xte <- X[!en$is_tr, ]; is_int <- en$is_int; pair_of <- en$pair_of
y <- train$ClaimNb; off <- log(train$Exposure); foldid <- train$Fold; offte <- log(test$Exposure)
m_fe <- readRDS(file.path(DIR_DATA, "glm_fe.rds")); ref_test <- poisson_deviance(predict(m_fe, test, type = "response"), test$ClaimNb)

### 1. The lasso path: let interactions in one at a time, score on CV folds and on the test set ----
set.seed(SEED)
cvl <- cv.glmnet(Xtr, y, family = "poisson", offset = off, foldid = foldid, alpha = 1, penalty.factor = ifelse(is_int, 1, 0),
                 nlambda = 60, lambda.min.ratio = 1e-4, keep = TRUE, thresh = 1e-10)
B <- as.matrix(cvl$glmnet.fit$beta)
mu_te <- predict(cvl$glmnet.fit, Xte, newoffset = offte, type = "response")
path <- tibble(step = seq_along(cvl$lambda), lambda = cvl$lambda, interaction_columns = colSums(B[is_int, , drop = FALSE] != 0),
  cv_deviance = apply(cvl$fit.preval, 2, function(e) if (anyNA(e)) NA else poisson_deviance(exp(e), y)),
  test_deviance = apply(mu_te, 2, poisson_deviance, obs = test$ClaimNb)) %>% filter(!is.na(cv_deviance)) %>%
  mutate(cv_vs_glm = cv_deviance - en$ref_cv, test_vs_glm = test_deviance - ref_test)
save_tab("08_lasso_path", path)
first_in <- tibble(term = rownames(B)[is_int], pair = pair_of, enters_at = apply(B[is_int, ] != 0, 1, function(r) if (any(r)) which(r)[1] else NA)) %>%
  filter(!is.na(enters_at)) %>% arrange(enters_at) %>% left_join(path %>% select(enters_at = step, cv_vs_glm, test_vs_glm), by = "enters_at")
save_tab("08_lasso_entry_order", first_in)
cat("First ten interaction terms to enter the lasso:\n"); print(head(first_in, 10))
cat(sprintf("lambda.min is step %d of %d, with %d interaction columns\n", which(cvl$lambda == cvl$lambda.min), length(cvl$lambda), path$interaction_columns[path$lambda == cvl$lambda.min]))

pp <- path %>% select(interaction_columns, `Cross-validation (training folds)` = cv_vs_glm, `Test set` = test_vs_glm) %>%
  pivot_longer(-interaction_columns) %>% group_by(name, interaction_columns) %>% summarise(value = min(value), .groups = "drop")
save_fig("08_lasso_path", ggplot(pp, aes(interaction_columns, value)) + geom_hline(yintercept = 0, colour = COL$ink2) +
  geom_line(colour = COL$blue, linewidth = 0.9) + geom_point(colour = COL$blue, size = 1.8) + facet_wrap(~name, scales = "free_y") +
  labs(title = "Every interaction the lasso lets in makes predictions worse",
       subtitle = "Deviance against the step 7 GLM (0 = no interactions). Above 0 is worse",
       x = "Interaction columns in the model (lasso path, weakest penalty to the right)", y = "Deviance minus step 7 GLM",
       caption = "Lasso with main effects unpenalised; 94 interaction columns offered from all 21 pairs of rating factors."), w = 9.5, h = 4.6)

### 2. Each of the 21 pairs added alone to the step 7 GLM (unpenalised), same folds ----
cv_dev <- function(Xa) sum(sapply(1:10, function(k) { h <- foldid == k
  fit <- glm.fit(cbind(1, Xa[!h, , drop = FALSE]), y[!h], family = poisson(), offset = off[!h])
  b <- coef(fit); b[is.na(b)] <- 0; poisson_deviance(exp(cbind(1, Xa[h, , drop = FALSE]) %*% b + off[h]), y[h]) }))
Xmain <- Xtr[, !is_int]
base_cv <- cv_dev(Xmain); d0 <- glm.fit(cbind(1, Xmain), y, family = poisson(), offset = off)$deviance
single <- map_dfr(unique(pair_of), function(p) { cols <- which(is_int)[pair_of == p]
  Xa <- cbind(Xmain, Xtr[, cols, drop = FALSE]); fit <- glm.fit(cbind(1, Xa), y, family = poisson(), offset = off)
  phi <- sum((y - fit$fitted.values)^2 / fit$fitted.values) / fit$df.residual
  tibble(pair = p, columns = length(cols), cv_vs_glm = cv_dev(Xa) - base_cv, deviance_drop = d0 - fit$deviance,
         p_value_quasi = pf((d0 - fit$deviance) / length(cols) / phi, length(cols), fit$df.residual, lower.tail = FALSE)) }) %>% arrange(cv_vs_glm)
save_tab("08_single_pairs", single); cat("\nEach pair added alone:\n"); print(single, n = 21)

### 3. All interactions at once, no penalty: what overfitting looks like ----
fit_all <- glm.fit(cbind(1, Xtr), y, family = poisson(), offset = off); b <- coef(fit_all); b[is.na(b)] <- 0
all_int <- tibble(model = c("Step 7 GLM (no interactions)", "GLM with all 94 interaction columns, unpenalised"),
  parameters = c(ncol(Xmain) + 1, sum(!is.na(coef(fit_all)))),
  train_deviance = c(deviance(m_fe), fit_all$deviance), cv_deviance = c(base_cv, cv_dev(Xtr)),
  test_deviance = c(ref_test, poisson_deviance(exp(cbind(1, Xte) %*% b + offte), test$ClaimNb)))
save_tab("08_all_interactions_unpenalised", all_int); print(all_int, width = Inf)

### Model Evolution row 3: the elastic net as selected (lasso, best lambda) ----
mu_tr <- as.vector(predict(cvl, Xtr, newoffset = off, s = "lambda.min", type = "response"))
mu_test <- as.vector(predict(cvl, Xte, newoffset = offte, s = "lambda.min", type = "response"))
k <- sum(as.matrix(coef(cvl, s = "lambda.min")) != 0)
res <- validate_model("enet", "Elastic net, all pairs offered", "3. Elastic net with pairwise interactions: none kept", mu_tr, mu_test, train, test, n_params = k)
print(res$metrics, width = Inf)
cat("08b_interaction_checks done\n")
