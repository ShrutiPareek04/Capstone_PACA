# 22_xgb_curves.R - XGBoost's shape for each of the GAM's five variables, so the Modelling tab can draw it like the GAM's curves
# Partial dependence: each of 1,000 background training policies is priced at every value of the variable (its other features
# kept, a full year of cover), the log predictions are averaged, and the curve is shown relative to the GAM's reference value
# (BonusMalus 50, driver age 45, vehicle age 2, power 6, a full year on cover). For time on cover the exposure offset is added
# back, so that curve is the share of a full year's expected claims, as for the GAM and the GLM.
# 95% band: the same curve from B refits on bootstrap samples of the training data (policy groups resampled whole, as in
# 11_bootstrap.R), each with the chosen hyperparameters and number of trees. Refits are cached, so a stopped run resumes.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
B <- as.integer(Sys.getenv("XGB_CURVE_B", "200"))
train <- readRDS(file.path(DIR_DATA, "train.rds"))
spec <- readRDS(file.path(DIR_DATA, "xgb_spec.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); xgb.parameters(xgb) <- list(nthread = 4)
gam <- read.csv(file.path(DIR_TAB, "16_gam_curves.csv"))
VARS <- list(BonusMalus = c("BonusMalus", 50), `Driver age` = c("DrivAge", 45), `Vehicle age` = c("VehAge", 2),
             `Vehicle power` = c("VehPower", 6), `Years on cover` = c("LogExp", 1))
grids <- lapply(setNames(names(VARS), names(VARS)), function(v) gam$x[gam$variable == v])

set.seed(SEED + 22); Xb <- x_matrix(train[sample(nrow(train), 1000), ], full_year = TRUE); nb <- nrow(Xb)
# one matrix: every background policy at every grid value of every variable
key <- do.call(rbind, lapply(names(VARS), function(v) data.frame(variable = v, x = grids[[v]])))
big <- do.call(rbind, lapply(names(VARS), function(v) { col <- VARS[[v]][1]; g <- grids[[v]]
  M <- Xb[rep(seq_len(nb), times = length(g)), ]; M[, col] <- rep(if (col == "LogExp") log(g) else g, each = nb); M }))
DM <- xgb.DMatrix(big); cell <- rep(seq_len(nrow(key)), each = nb)
curve_of <- function(model) {
  pd <- as.vector(tapply(predict(model, DM, outputmargin = TRUE), cell, mean))
  pd <- pd + ifelse(key$variable == "Years on cover", log(key$x), 0)
  ref <- vapply(key$variable, function(v) pd[key$variable == v & key$x == as.numeric(VARS[[v]][2])], 0)
  exp(pd - ref)
}
fit_curve <- curve_of(xgb)

### Bootstrap refits ----
cache <- file.path(DIR_DATA, "xgb_curves_boot.rds")
boot <- if (file.exists(cache)) readRDS(cache) else list()
grp <- split(seq_len(nrow(train)), train$PolicyGroup); ng <- length(grp)
params <- c(spec$params, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4))
t0 <- Sys.time()
for (b in seq_len(B)) {
  if (b <= length(boot) && !is.null(boot[[b]])) next
  set.seed(SEED + 2200 + b); idx <- unlist(grp[sample.int(ng, ng, replace = TRUE)], use.names = FALSE)
  m <- xgb.train(params = params, data = dmat(train[idx, ]), nrounds = spec$nrounds, verbose = 0)
  boot[[b]] <- curve_of(m); saveRDS(boot, cache)
  if (b %% 10 == 0 || b <= 2) cat(sprintf("%d refits, %.1f min\n", b, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
Bm <- do.call(cbind, boot[seq_len(B)])
curves <- key %>% mutate(xgb = fit_curve, lo = apply(Bm, 1, quantile, 0.025), hi = apply(Bm, 1, quantile, 0.975),
                         glm = gam$glm[match(paste(variable, x), paste(gam$variable, gam$x))], refits = B)
save_tab("22_xgb_curves", curves)
print(curves %>% group_by(variable) %>% summarise(min = min(xgb), at_min = x[which.min(xgb)], max = max(xgb), at_max = x[which.max(xgb)],
                                                  glm_inside = mean(glm >= lo & glm <= hi), width = median(hi / lo)))
cat("22_xgb_curves done\n")
