# 08_elastic_net.R - elastic net with all pairwise interactions (Model Evolution row 3)
# Starting point: the step 7 GLM (main effects + BonusMalus hinges). Every pair of the seven rating factors
# is offered as an interaction. glmnet (Poisson, log-exposure offset) picks which to keep, on the same 10 folds.
# Two penalty set-ups x five alpha values (alpha = 1 lasso, 0 ridge, in between = elastic net).
source("R/00_helpers.R"); source("R/00_validation.R"); library(glmnet)
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
features_fe <- readRDS(file.path(DIR_DATA, "features_fe.rds"))
y <- train$ClaimNb; off <- log(train$Exposure); foldid <- train$Fold

### Design matrix ----
# Numeric factors are centred so an interaction changes a slope, not the level at the base:
# BonusMalus per 10 points above 50, Area in steps from C (3).
both <- bind_rows(train, test) %>% mutate(BM10 = (BonusMalusCap - 50) / 10, AreaC = AreaInt - 3)
is_tr <- seq_len(nrow(both)) <= nrow(train)
nice <- c(VehPowerCap = "Power", VehAgeBand = "VehAge", DrivAgeBand = "DrivAge", BM10 = "BM", VehBrandGrp = "Brand", VehGas = "Fuel", AreaC = "Area")
dm <- function(v) { x <- both[[v]]
  if (is.factor(x)) { m <- model.matrix(~ x)[, -1, drop = FALSE]; colnames(m) <- paste0(nice[[v]], "[", levels(x)[-1], "]"); m }
  else matrix(x, dimnames = list(NULL, nice[[v]])) }
Xm <- model.matrix(~ VehPowerCap + VehAgeBand + DrivAgeBand + BM10 + BM_h65 + BM_h90 + VehBrandGrp + VehGas + AreaC, both)[, -1]
pairs <- combn(names(nice), 2, simplify = FALSE)
Xi <- map(pairs, function(p) { a <- dm(p[1]); b <- dm(p[2])
  m <- do.call(cbind, map(seq_len(ncol(a)), function(i) a[, i] * b))
  colnames(m) <- as.vector(outer(colnames(b), colnames(a), function(bb, aa) paste0(aa, " x ", bb)))
  attr(m, "pair") <- paste(nice[[p[1]]], "x", nice[[p[2]]]); m })
pair_of <- unlist(map(Xi, ~ rep(attr(.x, "pair"), ncol(.x)))); Xi <- do.call(cbind, Xi)
# Drop interaction columns that are non-zero on less than 100 policy-years of training data: too thin to estimate
thin <- colSums((Xi[is_tr, ] != 0) * train$Exposure) < 100
cat("Interaction columns offered:", sum(!thin), "of", ncol(Xi), "(", sum(thin), "too thin )\n")
Xi <- Xi[, !thin]; pair_of <- pair_of[!thin]
X <- cbind(Xm, Xi); Xtr <- X[is_tr, ]; Xte <- X[!is_tr, ]
is_int <- colnames(X) %in% colnames(Xi)

### Reference: the step 7 GLM, no interactions, same folds ----
f_fe <- as.formula(paste("ClaimNb ~", paste(features_fe, collapse = " + "), "+ offset(log(Exposure))"))
ref_cv <- sum(sapply(1:10, function(k) { h <- foldid == k
  poisson_deviance(predict(glm(f_fe, poisson(), train[!h, ]), train[h, ], type = "response"), y[h]) }))
cat(sprintf("Reference (step 7 GLM, no interactions): CV deviance %.1f\n", ref_cv))

### Grid: penalty set-up x alpha ----
setups <- list(`Main effects free, interactions penalised` = ifelse(is_int, 1, 0), `Everything penalised` = rep(1, ncol(X)))
alphas <- c(0, 0.25, 0.5, 0.75, 1)
runs <- list()
for (su in names(setups)) for (a in alphas) {
  set.seed(SEED)
  cv <- cv.glmnet(Xtr, y, family = "poisson", offset = off, foldid = foldid, alpha = a, penalty.factor = setups[[su]], nlambda = 80, keep = TRUE)
  key <- paste(su, a, sep = " | "); runs[[key]] <- cv
  for (s in c("lambda.min", "lambda.1se")) {
    i <- which(cv$lambda == cv[[s]]); b <- as.matrix(coef(cv, s = s))[-1, 1]
    runs[[paste(key, s)]] <- tibble(setup = su, alpha = a, lambda_rule = s, lambda = cv[[s]],
      cv_deviance = poisson_deviance(exp(cv$fit.preval[, i]), y), vs_no_interactions = cv_deviance - ref_cv,
      interaction_columns_kept = sum(b[is_int] != 0), pairs_kept = n_distinct(pair_of[b[colnames(Xi)] != 0]),
      main_columns_kept = sum(b[!is_int] != 0))
  }
  cat(sprintf("%-42s alpha %.2f done\n", su, a))
}
grid <- bind_rows(runs[map_lgl(runs, is_tibble)])
save_tab("08_elastic_net_grid", grid)
print(grid %>% select(-lambda), n = 40, width = Inf)

### Chart: CV deviance against the no-interaction GLM, every set-up / alpha / lambda rule ----
save_fig("08_elastic_net_grid", grid %>% mutate(alpha = factor(alpha), rule = ifelse(lambda_rule == "lambda.min", "Best lambda", "Simpler lambda (1 SE rule)")) %>%
  ggplot(aes(alpha, vs_no_interactions, shape = rule)) + geom_hline(yintercept = 0, colour = COL$ink2) +
  geom_point(colour = COL$blue, size = 3) + facet_wrap(~setup) + scale_shape_manual(values = c(16, 1)) +
  labs(title = "Do interactions help? CV deviance against the step 7 GLM",
       subtitle = "Below 0 means the elastic net predicts unseen folds better than the GLM without interactions",
       x = "alpha (0 = ridge, 1 = lasso)", y = "CV deviance minus step 7 GLM", shape = NULL, caption = "Training data, the same 10 folds as every earlier step."), w = 9, h = 4.8)

### Which interactions survive, at the best set-up ----
best <- grid %>% filter(lambda_rule == "lambda.min") %>% slice_min(cv_deviance, n = 1, with_ties = FALSE)
bcv <- runs[[paste(best$setup, best$alpha, sep = " | ")]]
cat(sprintf("\nBest: %s, alpha %.2f, CV %.1f (%.1f vs no interactions)\n", best$setup, best$alpha, best$cv_deviance, best$vs_no_interactions))
kept <- map_dfr(c("lambda.min", "lambda.1se"), function(s) { b <- as.matrix(coef(bcv, s = s))[colnames(Xi), 1]
  tibble(lambda_rule = s, term = colnames(Xi), pair = pair_of, coef = b) %>% filter(coef != 0) }) %>%
  mutate(multiplier = exp(coef)) %>% arrange(lambda_rule, desc(abs(coef)))
save_tab("08_interactions_kept", kept)
print(kept, n = 60)
saveRDS(list(X = X, is_tr = is_tr, is_int = is_int, pair_of = pair_of, best = best, cv = bcv, ref_cv = ref_cv), file.path(DIR_DATA, "elastic_net.rds"))
cat("08_elastic_net search done\n")
