# 08c_noise_benchmark.R - a benchmark for the interaction result: add 94 columns of pure random numbers
# If the 94 real interaction columns behave like 94 columns of noise (training fit improves, unseen data gets
# worse), they carry no usable information. Needs data/elastic_net.rds from 08_elastic_net.R.
source("R/00_helpers.R")
en <- readRDS(file.path(DIR_DATA, "elastic_net.rds")); train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
X <- en$X; y <- train$ClaimNb; off <- log(train$Exposure); offte <- log(test$Exposure)
Xm_tr <- X[en$is_tr, !en$is_int]; Xm_te <- X[!en$is_tr, !en$is_int]
Xi_tr <- X[en$is_tr, en$is_int]; Xi_te <- X[!en$is_tr, en$is_int]
set.seed(99); k <- ncol(Xi_tr)
N_tr <- matrix(rnorm(nrow(Xm_tr) * k), ncol = k); N_te <- matrix(rnorm(nrow(Xm_te) * k), ncol = k)
score <- function(A, Ate) {
  fit <- glm.fit(cbind(1, A), y, family = poisson(), offset = off); b <- coef(fit); b[is.na(b)] <- 0
  cv <- sum(sapply(1:10, function(f) { h <- train$Fold == f
    g <- coef(glm.fit(cbind(1, A[!h, ]), y[!h], family = poisson(), offset = off[!h])); g[is.na(g)] <- 0
    poisson_deviance(exp(cbind(1, A[h, ]) %*% g + off[h]), y[h]) }))
  tibble(training_deviance = fit$deviance, cv_deviance = cv, test_deviance = poisson_deviance(exp(cbind(1, Ate) %*% b + offte), test$ClaimNb)) }
bench <- bind_rows(
  score(Xm_tr, Xm_te) %>% mutate(model = "Step 7 GLM, no extra columns", .before = 1),
  score(cbind(Xm_tr, N_tr), cbind(Xm_te, N_te)) %>% mutate(model = sprintf("+ %d columns of random numbers", k), .before = 1),
  score(cbind(Xm_tr, Xi_tr), cbind(Xm_te, Xi_te)) %>% mutate(model = sprintf("+ %d real interaction columns", k), .before = 1))
save_tab("08_noise_benchmark", bench); print(bench, width = Inf)
cat("08c_noise_benchmark done\n")
