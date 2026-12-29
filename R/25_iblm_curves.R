# 25_iblm_curves.R - IBLM's shape for each of the GAM's five variables, drawn like XGBoost's (22_xgb_curves.R)
# Partial dependence: the same 1,000 background training policies as step 22 are priced at every value of the variable
# (their other features kept, a full year of cover), the log predictions are averaged, and the curve is shown relative to the
# GAM's reference value (BonusMalus 50, driver age 45, vehicle age 2, power 6, a full year on cover). For time on cover the
# curve is the share of a full year's expected claims. IBLM = final GLM x trimmed booster correction (23_iblm.R).
# 95% band: the same curve from B refits on bootstrap samples (policy groups resampled whole, as in 11_bootstrap.R); each refit
# refits the GLM part and then the booster with the chosen settings, number of trees and trim. Cached, so a stopped run resumes.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
B <- as.integer(Sys.getenv("IBLM_CURVE_B", "200"))
train <- readRDS(file.path(DIR_DATA, "train.rds"))
spec <- readRDS(file.path(DIR_DATA, "final_spec.rds")); ispec <- readRDS(file.path(DIR_DATA, "iblm_spec.rds"))
glm_final <- readRDS(file.path(DIR_DATA, "glm_final.rds")); booster <- xgb.load(file.path(DIR_DATA, "iblm_booster.model"))
xgb.parameters(booster) <- list(nthread = 4)
gam <- read.csv(file.path(DIR_TAB, "16_gam_curves.csv"))
trn <- apply_final_spec(train, spec); frm <- formula(glm_final)
VARS <- list(BonusMalus = c("BonusMalus", 50), `Driver age` = c("DrivAge", 45), `Vehicle age` = c("VehAge", 2),
             `Vehicle power` = c("VehPower", 6), `Years on cover` = c("Exposure", 1))
grids <- lapply(setNames(names(VARS), names(VARS)), function(v) gam$x[gam$variable == v])

set.seed(SEED + 22); bg <- train[sample(nrow(train), 1000), ] %>% mutate(Exposure = 1); nb <- nrow(bg)   # the same background as step 22
key <- do.call(rbind, lapply(names(VARS), function(v) data.frame(variable = v, x = grids[[v]])))
big <- bind_rows(lapply(names(VARS), function(v) { col <- VARS[[v]][1]; g <- grids[[v]]
  d <- bg[rep(seq_len(nb), times = length(g)), ]; d[[col]] <- rep(g, each = nb); d })) %>% rebuild_features(spec)
X <- xgb.DMatrix(x_matrix(big)); setinfo(X, "base_margin", rep(0, nrow(big)))       # LogExp = log(Exposure): the time-on-cover curve moves it
cell <- rep(seq_len(nrow(key)), each = nb)
trim <- function(c) pmin(pmax(c, max(1 - ispec$trim, 0)), 1 + ispec$trim)
curve_of <- function(g, b) {
  eta <- predict(g, big) + log(trim(exp(predict(b, X, outputmargin = TRUE))))           # GLM link includes the exposure offset
  pd <- as.vector(tapply(eta, cell, mean))
  ref <- vapply(key$variable, function(v) pd[key$variable == v & key$x == as.numeric(VARS[[v]][2])], 0)
  exp(pd - ref)
}
fit_curve <- curve_of(glm_final, booster)

### Bootstrap refits ----
cache <- file.path(DIR_DATA, "iblm_curves_boot.rds")
boot <- if (file.exists(cache)) readRDS(cache) else list()
grp <- split(seq_len(nrow(trn)), trn$PolicyGroup); ng <- length(grp)
params <- c(ispec$params, list(objective = "count:poisson", eval_metric = "poisson-nloglik", tree_method = "hist", nthread = 4))
t0 <- Sys.time()
for (b in seq_len(B)) {
  if (b <= length(boot) && !is.null(boot[[b]])) next
  set.seed(SEED + 2500 + b); idx <- unlist(grp[sample.int(ng, ng, replace = TRUE)], use.names = FALSE)
  d <- trn[idx, ]; g <- glm(frm, poisson(), d)
  dm <- xgb.DMatrix(x_matrix(d), label = d$ClaimNb); setinfo(dm, "base_margin", log(fitted(g)))
  m <- xgb.train(params = params, data = dm, nrounds = ispec$nrounds, verbose = 0)
  boot[[b]] <- curve_of(g, m); saveRDS(boot, cache)
  if (b %% 10 == 0 || b <= 2) cat(sprintf("%d refits, %.1f min\n", b, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
Bm <- do.call(cbind, boot[seq_len(B)])
curves <- key %>% mutate(iblm = fit_curve, lo = apply(Bm, 1, quantile, 0.025), hi = apply(Bm, 1, quantile, 0.975),
                         glm = gam$glm[match(paste(variable, x), paste(gam$variable, gam$x))], refits = B)
save_tab("25_iblm_curves", curves)
print(curves %>% group_by(variable) %>% summarise(min = min(iblm), at_min = x[which.min(iblm)], max = max(iblm), at_max = x[which.max(iblm)],
                                                  glm_inside = mean(glm >= lo & glm <= hi), width = median(hi / lo)))
cat("25_iblm_curves done\n")
