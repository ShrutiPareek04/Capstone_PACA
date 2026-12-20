# 19c_interaction_checks.R - XAI Question A, part 3: is XGBoost's BonusMalus x driver-age interaction real, and what GLM term would carry it?
# Part 2 found that the GLM cannot estimate the pattern reliably from the claims. Three further checks:
#  1. Bootstrap stability: refit XGBoost on 5 resamples of the training policies (whole policy groups) with the chosen settings.
#     Does BonusMalus x driver age stay the strongest rating interaction, and does its surface keep the same shape?
#  2. Surrogate: a GLM fitted to XGBoost's own full-year log prices (not to claims), with the part-2 interaction terms added.
#     Its interaction coefficients are the concrete GLM term that would reproduce XGBoost's pattern.
#  3. That surrogate-implied term, and a targeted one-parameter version, tested on the claims (same folds, test set).
source("R/00_helpers.R"); source("R/00_xgb_features.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
xs <- readRDS(file.path(DIR_DATA, "xgb_spec.rds")); xgb0 <- xgb.load(file.path(DIR_DATA, "xgb_final.model"))
params <- c(xs$params, list(objective = "count:poisson", tree_method = "hist", nthread = 4))
cols <- colnames(x_matrix(train[1:2, ])); grp <- xgb_groups(cols); G <- unique(grp); RATING <- setdiff(G, "LogExp")

### 1. Bootstrap stability ----
set.seed(SEED); idx <- sample(nrow(train), 4000); Xs <- dmat(train[idx, ])
A <- sapply(G, function(g) c(as.numeric(grp == g), 0))
pair_strength <- function(model) {
  phi <- predict(model, Xs, predinteraction = TRUE)
  pg <- array(0, c(length(idx), length(G), length(G)), dimnames = list(NULL, G, G)); for (i in seq_along(idx)) pg[i, , ] <- t(A) %*% phi[i, , ] %*% A
  pr <- t(combn(G, 2)); tibble(a = pr[, 1], b = pr[, 2], strength = map2_dbl(pr[, 1], pr[, 2], ~mean(abs(pg[, .x, .y] + pg[, .y, .x])))) %>%
    mutate(rating_pair = a != "LogExp" & b != "LogExp")
}
set.seed(SEED + 1); bg <- train[sample(nrow(train), 300), ]; Xb <- x_matrix(bg, full_year = TRUE)
bm_grid <- seq(50, 125, 5); age_grid <- seq(18, 90, 3)
bm_age_surface <- function(model) {
  f <- function(X) predict(model, xgb.DMatrix(X), outputmargin = TRUE)
  joint <- outer(bm_grid, age_grid, Vectorize(function(b, a) { X <- Xb; X[, "BonusMalus"] <- b; X[, "DrivAge"] <- a; mean(f(X)) }))
  joint - outer(rowMeans(joint), colMeans(joint), `+`) + mean(joint)      # pure interaction, double-centred
}
s0 <- bm_age_surface(xgb0); st0 <- pair_strength(xgb0)
groups <- unique(train$PolicyGroup)
boot <- map_dfr(1:5, function(r) {
  set.seed(SEED + 500 + r); gs <- sample(groups, replace = TRUE)
  bt <- tibble(PolicyGroup = gs) %>% left_join(train, by = "PolicyGroup", relationship = "many-to-many")
  set.seed(SEED + 500 + r); m <- xgb.train(params, dmat(bt), nrounds = xs$nrounds, verbose = 0)
  st <- pair_strength(m) %>% arrange(desc(strength)) %>% mutate(rank_all = row_number()) %>% group_by(rating_pair) %>% mutate(rank_within = row_number()) %>% ungroup()
  s <- bm_age_surface(m); r_bm_age <- st %>% filter(a == "BonusMalus", b == "DrivAge"); r_bm_toc <- st %>% filter(a == "BonusMalus", b == "LogExp")
  cat(sprintf("refit %d: BonusMalus x time on cover rank %d of all pairs (%.4f); BonusMalus x age rank %d of rating pairs (%.4f), surface correlation %.2f\n",
              r, r_bm_toc$rank_all, r_bm_toc$strength, r_bm_age$rank_within, r_bm_age$strength, cor(c(s), c(s0))))
  tibble(refit = r, bm_time_on_cover_rank_all = r_bm_toc$rank_all, bm_time_on_cover_strength = r_bm_toc$strength,
         bm_age_rank_rating = r_bm_age$rank_within, bm_age_strength = r_bm_age$strength, top_pair_all = paste(st$a[1], "x", st$b[1]),
         top_rating_pair = st %>% filter(rating_pair) %>% dplyr::slice(1) %>% with(paste(a, "x", b)), bm_age_surface_correlation = cor(c(s), c(s0)))
})
save_tab("19c_bootstrap_stability", boot)

### 2. Surrogate: what GLM term reproduces XGBoost's pattern? ----
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds"))
prep <- function(d) d %>% mutate(VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels), BM_rise = pmin(BonusMalusCap, 65), BM_h90 = pmax(BonusMalusCap - 90, 0),
  LogExp = log(Exposure), Under36 = as.numeric(DrivAge <= 35), Over55 = as.numeric(DrivAge >= 56))
trp <- prep(train); tep <- prep(test)
trp$xgb_log_rate <- log(predict(xgb0, dmat(train, full_year = TRUE)))
rhs <- c("VehPowerGrp", "VehAgeBand", "DrivAgeBand", "BM_rise", "BM_h90", "VehBrandGrp", "VehGas", "AreaInt")
sur <- function(extra) lm(as.formula(paste("xgb_log_rate ~", paste(c(rhs, extra), collapse = " + "))), data = trp, weights = Exposure)
s_add <- sur(character(0)); s_int <- sur(c("BM_rise:DrivAgeBand", "BM_h90:DrivAgeBand"))
surrogate <- tibble(term = names(coef(s_int)), estimate = coef(s_int)) %>% filter(grepl(":", term)) %>% mutate(pct_per_point = 100 * (exp(estimate) - 1))
save_tab("19c_surrogate_terms", surrogate %>% bind_rows(tibble(term = c("R2 additive surrogate", "R2 with interaction terms"), estimate = c(summary(s_add)$r.squared, summary(s_int)$r.squared))))

### 3. Data test of the surrogate-implied term (fixed at XGBoost's coefficients) and of a targeted one-parameter term ----
base_f <- formula(glm_final)
score <- function(f, offset_fn = NULL) {
  cv <- sapply(1:10, function(k) { h <- trp$Fold == k; d <- trp[!h, ]; nd <- trp[h, ]
    if (!is.null(offset_fn)) { d$sur_off <- offset_fn(d); nd$sur_off <- offset_fn(nd) }
    poisson_deviance(predict(glm(f, poisson(), d), nd, type = "response"), nd$ClaimNb) })
  d <- trp; nd <- tep; if (!is.null(offset_fn)) { d$sur_off <- offset_fn(d); nd$sur_off <- offset_fn(nd) }
  m <- glm(f, poisson(), d); list(cv = cv, test = poisson_deviance(predict(m, nd, type = "response"), nd$ClaimNb), m = m)
}
# The surrogate's interaction, frozen at XGBoost's values and added as an offset: "price the interaction exactly as XGBoost does"
sur_terms <- surrogate$term; sur_coef <- setNames(surrogate$estimate, sur_terms)
sur_offset <- function(d) { X <- model.matrix(as.formula(paste("~", paste(c(rhs, "BM_rise:DrivAgeBand", "BM_h90:DrivAgeBand"), collapse = " + "))), d); drop(X[, sur_terms, drop = FALSE] %*% sur_coef) }
opts <- list(
  list(name = "Final GLM (no interaction)", f = base_f, off = NULL),
  list(name = "XGBoost's implied interaction, fixed as an offset", f = update(base_f, . ~ . + offset(sur_off)), off = sur_offset),
  list(name = "+ climb above 90 slower for drivers 56+ (1 parameter)", f = update(base_f, . ~ . + BM_h90:Over55), off = NULL))
chk <- map_dfr(opts, function(o) { s <- score(o$f, o$off); cat(sprintf("%-55s CV %.1f test %.1f\n", o$name, sum(s$cv), s$test))
  tibble(option = o$name, cv_deviance = sum(s$cv), folds = list(s$cv), test_deviance = s$test,
         coef = if (grepl("56", o$name)) coef(s$m)[["BM_h90:Over55"]] else NA_real_, se = if (grepl("56", o$name)) sqrt(diag(vcov(s$m)))[["BM_h90:Over55"]] else NA_real_) })
b0 <- chk$folds[[1]]
chk <- chk %>% mutate(cv_vs_glm = cv_deviance - cv_deviance[1], test_vs_glm = test_deviance - test_deviance[1], folds_better = map_int(folds, ~sum(.x < b0))) %>% select(-folds)
save_tab("19c_data_test", chk)
print(boot); print(surrogate); print(chk, width = 200)
