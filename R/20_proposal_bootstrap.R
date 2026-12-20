# 20_proposal_bootstrap.R - stability of the XAI proposal (glm_toc: glm_final + BonusMalus rise x log time on cover)
# Same method as 11_bootstrap.R: 500 resamples of the training data with policy groups kept whole; the proposed model is
# refitted each time. Reports whether the new term keeps its sign, how much the full-year BonusMalus multipliers and the
# exposure power by BonusMalus move, and how much test policies' prices move between refits. Feeds the regulatory report.
source("R/00_helpers.R")
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds"))
prep <- function(d) d %>% mutate(VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels), BM_rise = pmin(BonusMalusCap, 65),
                                 BM_h90 = pmax(BonusMalusCap - 90, 0), LogExp = log(Exposure))
train <- prep(readRDS(file.path(DIR_DATA, "train.rds"))); test <- prep(readRDS(file.path(DIR_DATA, "test.rds")))
m <- readRDS(file.path(DIR_DATA, "glm_toc.rds")); stopifnot("BM_rise:LogExp" %in% names(coef(m)))
B <- 500
tt <- delete.response(terms(m))
X <- model.matrix(tt, train); y <- train$ClaimNb; off <- log(train$Exposure)
Xte <- model.matrix(tt, full_year(test))
grp <- split(seq_len(nrow(train)), train$PolicyGroup); ng <- length(grp)

boot_file <- file.path(DIR_DATA, "bootstrap_coefs_glm_toc.rds")
set.seed(SEED)
saved_ok <- file.exists(boot_file) && identical(colnames(readRDS(boot_file)), colnames(X)) && nrow(readRDS(boot_file)) == B
if (saved_ok) { boot <- readRDS(boot_file); cat("Reusing saved refits\n") } else {
  boot <- matrix(NA_real_, B, ncol(X), dimnames = list(NULL, colnames(X))); t0 <- Sys.time()
  for (b in seq_len(B)) {
    idx <- unlist(grp[sample.int(ng, ng, replace = TRUE)], use.names = FALSE)
    boot[b, ] <- coef(glm.fit(X[idx, ], y[idx], family = poisson(), offset = off[idx], control = list(epsilon = 1e-8, maxit = 50)))
    if (b %% 100 == 0) cat(b, "fits,", round(as.numeric(difftime(Sys.time(), t0, units = "secs"))), "s\n")
  }
  saveRDS(boot, boot_file)
}

### Key quantities of the proposal, fitted value and bootstrap 95% range ----
cf <- coef(m); phi <- sum(residuals(m, "pearson")^2) / m$df.residual; se_q <- sqrt(diag(vcov(m)) * phi)
g <- "BM_rise:LogExp"
q <- function(v) c(lo = unname(quantile(v, 0.025)), hi = unname(quantile(v, 0.975)))
key <- function(name, fitted, draws) tibble(quantity = name, fitted = fitted, boot_lo = q(draws)[["lo"]], boot_hi = q(draws)[["hi"]])
pw <- function(b, bm) 1 + b[, "LogExp"] + b[, g] * bm                # exposure power at a BonusMalus level (50-65)
bm_full <- function(b, bm) exp(b[, "BM_rise"] * (min(bm, 65) - 50) + b[, "BM_h90"] * max(bm - 90, 0))   # full-year multiplier
cfm <- matrix(cf, 1, dimnames = list(NULL, names(cf)))
stab <- bind_rows(
  key("Coefficient: BonusMalus rise x log exposure", cf[[g]], boot[, g]),
  key("Exposure power at BonusMalus 50", pw(cfm, 50), pw(boot, 50)),
  key("Exposure power at BonusMalus 65+", pw(cfm, 65), pw(boot, 65)),
  key("Full-year multiplier, BonusMalus 65-90", bm_full(cfm, 65), bm_full(boot, 65)),
  key("Full-year multiplier, BonusMalus 100", bm_full(cfm, 100), bm_full(boot, 100)),
  key("Full-year multiplier, BonusMalus 125", bm_full(cfm, 125), bm_full(boot, 125))) %>%
  mutate(share_same_sign_as_fitted = c(mean(sign(boot[, g]) == sign(cf[[g]])), rep(NA, 5)))
stab$quasi_lo <- c(cf[[g]] - 1.96 * se_q[[g]], rep(NA, 5)); stab$quasi_hi <- c(cf[[g]] + 1.96 * se_q[[g]], rep(NA, 5))
save_tab("20_proposal_bootstrap", stab); print(stab, width = 200)

### Price stability: each test policy's relative full-year price across refits ----
P <- exp(Xte %*% t(boot)); rel <- sweep(P, 2, colSums(P * test$Exposure) / sum(test$Exposure), "/")
cv_pol <- 100 * apply(rel, 1, sd) / rowMeans(rel)
ps <- tibble(policies = nrow(test), median_cv_relative_pct = median(cv_pol), p90_cv_relative_pct = unname(quantile(cv_pol, 0.9)))
save_tab("20_proposal_price_stability", ps); print(ps)

### Hold-out checks of the proposal (the test set was not used to choose it) ----
source("R/00_validation.R")
pr <- function(s) { x <- readRDS(file.path(DIR_DATA, "preds", paste0(s, ".rds")))$test; stopifnot(identical(x$IDpol, test$IDpol)); x }
f <- pr("glm_final"); tc <- pr("glm_toc"); xg <- pr("xgb")
# 1. The training evidence (A/E by BonusMalus floor x time on cover), repeated on the hold-out set
ho <- test %>% mutate(glm = f$mu, toc = tc$mu, xgb = xg$mu, group = ifelse(BonusMalusCap == 50, "BonusMalus 50 (bonus floor)", "BonusMalus above 50"),
                      band = cut(Exposure, c(0, 0.25, 0.99, 1), c("under 0.25", "0.25 to under 1", "1 (full year)"), include.lowest = TRUE)) %>%
  group_by(group, band) %>% summarise(actual = sum(ClaimNb), ae_final_glm = actual / sum(glm), ae_proposed_glm = actual / sum(toc), ae_xgboost = actual / sum(xgb), .groups = "drop")
ci <- ratio_ci(ho$actual, ho$actual / ho$ae_final_glm); ho$final_glm_lo <- ci$lo; ho$final_glm_hi <- ci$hi
save_tab("20_proposal_holdout_evidence", ho); print(ho, width = 200)
# 2. Double lift against XGBoost (groups by XGBoost / final GLM full-year price), with the proposal added
r <- xg$rate / f$rate; o <- order(r); cw <- cumsum(test$Exposure[o]) / sum(test$Exposure); g <- integer(length(r)); g[o] <- pmin(10, ceiling(cw * 10))
dl <- tibble(g, y = test$ClaimNb, glm = f$mu, toc = tc$mu, xgb = xg$mu) %>% group_by(g) %>%
  summarise(actual = sum(y), ae_final_glm = sum(y) / sum(glm), ae_proposed_glm = sum(y) / sum(toc), ae_xgboost = sum(y) / sum(xgb))
save_tab("20_proposal_double_lift", dl); print(dl)
cat("20_proposal_bootstrap done\n")
