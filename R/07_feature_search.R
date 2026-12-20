# 07_feature_search.R - automated feature engineering for the four numeric rating variables
# For each variable, six candidate shapes are built as columns: straight line, polynomial, spline,
# fine bins, lasso-selected steps, lasso-selected hinges. Each is fitted with glmnet (Poisson,
# log-exposure offset) on the same 10 folds used everywhere else. Only the candidate's own columns
# are penalised; every other rating factor stays in the model, unpenalised, as in the base GLM.
# CV deviance is computed from the out-of-fold predictions with the same deviance function as step 3.
source("R/00_helpers.R"); library(glmnet)
train <- readRDS(file.path(DIR_DATA, "train.rds")); features <- readRDS(file.path(DIR_DATA, "features.rds"))
n <- nrow(train); off <- log(train$Exposure); y <- train$ClaimNb; foldid <- train$Fold

# What each variable is, its current treatment in the base GLM, and the grid of candidate knots
vars <- list(
  BonusMalus = list(col = "BonusMalusCap", x = train$BonusMalusCap, current = "BonusMalusCap", knots = seq(55, 120, 5), bins = c(seq(49, 99, 5), 112, 125)),
  `Driver age` = list(col = "DrivAgeBand", x = train$DrivAge, current = "DrivAgeBand", knots = seq(20, 80, 3), bins = c(17, seq(20, 80, 5), 90)),
  `Vehicle age` = list(col = "VehAgeBand", x = pmin(train$VehAge, 25), current = "VehAgeBand", knots = 1:20, bins = c(-1, 0:15, 20, 25)),
  Area = list(col = "AreaInt", x = train$AreaInt, current = "AreaInt", knots = 2:5, bins = 0:5))

onehot <- function(f) { m <- model.matrix(~ f)[, -1, drop = FALSE]; colnames(m) <- paste0("[", levels(f)[-1], "]"); m }
shapes <- function(x, s) list(
  `Current (base GLM)` = if (is.factor(train[[s$col]])) onehot(train[[s$col]]) else cbind(lin = x),
  `Straight line` = cbind(lin = x),
  `Polynomial (3)` = { p <- poly(x, min(3, length(unique(x)) - 1)); colnames(p) <- paste0("p", seq_len(ncol(p))); p },
  `Spline (5 df)` = { b <- splines::ns(x, df = min(5, length(unique(x)) - 1)); colnames(b) <- paste0("s", seq_len(ncol(b))); b },
  `Fine bins` = onehot(cut(x, s$bins)),
  `Lasso steps` = sapply(s$knots, function(k) as.numeric(x >= k)) %>% `colnames<-`(paste0(">=", s$knots)),
  `Lasso hinges` = cbind(lin = x, sapply(setdiff(s$knots, max(x)), function(k) pmax(x - k, 0)) %>% `colnames<-`(paste0("h", setdiff(s$knots, max(x))))))

search <- function(v) {
  s <- vars[[v]]; others <- setdiff(features, s$col)
  Xo <- model.matrix(as.formula(paste("~", paste(others, collapse = " + "))), train)[, -1]
  imap(shapes(s$x, s), function(T, nm) {
    X <- cbind(Xo, T); pf <- c(rep(0, ncol(Xo)), rep(1, ncol(T)))
    set.seed(SEED)
    cv <- cv.glmnet(X, y, family = "poisson", offset = off, foldid = foldid, penalty.factor = pf, alpha = 1, nlambda = 60, keep = TRUE)
    li <- c(min = which(cv$lambda == cv$lambda.min), `1se` = which(cv$lambda == cv$lambda.1se))
    dev <- sapply(li, function(i) poisson_deviance(exp(cv$fit.preval[, i]), y))
    b <- as.matrix(coef(cv$glmnet.fit, s = cv$lambda.min))[colnames(T), 1]
    cat(sprintf("%-12s | %-20s | CV dev %.1f | columns %d, kept %d\n", v, nm, dev["min"], ncol(T), sum(b != 0)))
    list(row = tibble(variable = v, shape = nm, columns = ncol(T), kept = sum(b != 0), cv_deviance = dev["min"], cv_deviance_1se = dev["1se"],
                      kept_1se = sum(as.matrix(coef(cv$glmnet.fit, s = cv$lambda.1se))[colnames(T), 1] != 0)),
         effect = tibble(variable = v, shape = nm, x = s$x, eta = as.vector(T %*% b)), coefs = tibble(variable = v, shape = nm, term = colnames(T), coef = b))
  })
}
out <- map(names(vars), search) %>% flatten()

### Results table ----
res <- map_dfr(out, "row") %>% group_by(variable) %>% mutate(vs_best = cv_deviance - min(cv_deviance), vs_current = cv_deviance - cv_deviance[shape == "Current (base GLM)"]) %>% ungroup()
save_tab("07_feature_search", res)
save_tab("07_feature_search_coefs", map_dfr(out, "coefs") %>% filter(coef != 0))
print(res %>% select(variable, shape, columns, kept, cv_deviance, vs_best, vs_current), n = 40)

### Shapes found: relativity to the lowest value of each variable, one panel per shape ----
eff <- map_dfr(out, "effect") %>% distinct() %>% group_by(variable, shape) %>% mutate(rel = exp(eta - eta[which.min(x)])) %>% ungroup() %>%
  left_join(res %>% select(variable, shape, vs_best), by = c("variable", "shape"))
expo <- function(v) tibble(x = vars[[v]]$x, e = train$Exposure) %>% group_by(x) %>% summarise(e = sum(e))
for (v in names(vars)) {
  d <- eff %>% filter(variable == v) %>% mutate(lab = sprintf("%s\n+%.1f vs best", shape, vs_best), lab = fct_reorder(lab, vs_best))
  keep <- expo(v) %>% filter(e >= 50) %>% pull(x)      # draw only where there is at least 50 policy-years of data
  d <- d %>% filter(x %in% keep)
  d <- d %>% mutate(stepped = v != "Area" & (str_detect(shape, "bins|steps") | (shape == "Current (base GLM)" & is.factor(train[[vars[[v]]$col]]))))
  p <- ggplot(d, aes(x, rel)) + geom_hline(yintercept = 1, colour = COL$bar) +
    { if (n_distinct(d$x) <= 6) geom_point(colour = COL$blue, size = 2.4) } + geom_step(data = d %>% filter(stepped), colour = COL$blue, linewidth = 0.8, direction = "mid") +
    geom_line(data = d %>% filter(!stepped), colour = COL$blue, linewidth = 0.8) +
    facet_wrap(~lab, nrow = 2) + scale_y_log10(breaks = c(0.3, 0.5, 0.7, 1, 1.5, 2, 3, 4, 6)) +
    labs(title = sprintf("%s: the shapes each candidate found", v), subtitle = "Relativity to the lowest value, other rating factors held in the model. Panels ordered best first",
         x = v, y = "Relativity (log scale)", caption = "Training data, 10-fold CV, lasso penalty on the candidate's own columns only. Drawn where there are at least 50 policy-years.")
  save_fig(paste0("07_shapes_", str_replace_all(tolower(v), " ", "_")), p, w = 10, h = 5.6)
}

### Part B: turn what the search found into explicit rating terms and confirm with plain GLMs ----
# Same folds, unpenalised Poisson GLMs, so the CV deviance is directly comparable with step 3.
# BonusMalus: the lasso hinges kept knots at 65 and 90 (plus small ones at 110 and 120); the steps
# kept a large jump at 55. Both say: rise just above 50, flat in the middle, steep climb above 90.
# Vehicle age: the fine bins mainly add a further drop for vehicles aged 20+.
cv_glm <- function(f) sapply(1:10, function(k) { h <- train$Fold == k
  poisson_deviance(predict(glm(f, poisson(), train[!h, ]), train[h, ], type = "response"), train$ClaimNb[h]) })
frm <- function(swap, term) as.formula(paste("ClaimNb ~", paste(c(setdiff(features, swap), term), collapse = " + "), "+ offset(log(Exposure))"))
cands <- list(
  BonusMalus = c(`Straight line (base GLM)` = "BonusMalusCap",
                 `Spline, 5 df (search winner)` = "splines::ns(BonusMalusCap, df = 5)",
                 `Hinges at 65, 90, 110, 120 (lasso set)` = "BonusMalusCap + pmax(BonusMalusCap - 65, 0) + pmax(BonusMalusCap - 90, 0) + pmax(BonusMalusCap - 110, 0) + pmax(BonusMalusCap - 120, 0)",
                 `Hinges at 65 and 90` = "BonusMalusCap + pmax(BonusMalusCap - 65, 0) + pmax(BonusMalusCap - 90, 0)",
                 `Above-50 flag + hinge at 90` = "I(BonusMalusCap > 50) + pmax(BonusMalusCap - 90, 0)",
                 `Above-50 flag + line + hinge at 90` = "I(BonusMalusCap > 50) + BonusMalusCap + pmax(BonusMalusCap - 90, 0)"),
  `Vehicle age` = c(`Bands 0-4/5-9/10-14/15+ (base GLM)` = "VehAgeBand",
                    `Bands 0-4/5-9/10-14/15-19/20+` = "cut(VehAge, c(-1, 4, 9, 14, 19, 40))",
                    `Spline, 3 df` = "splines::ns(pmin(VehAge, 25), df = 3)"))
swap <- c(BonusMalus = "BonusMalusCap", `Vehicle age` = "VehAgeBand")
partB <- imap_dfr(cands, function(opts, v) imap_dfr(opts, function(term, nm) {
  f <- frm(swap[[v]], term); cv <- cv_glm(f); m <- glm(f, poisson(), train)
  cat(sprintf("%-12s | %-40s | CV %.1f\n", v, nm, sum(cv)))
  tibble(variable = v, option = nm, parameters = length(coef(m)), AIC = AIC(m), cv_deviance = sum(cv), folds = list(cv))
})) %>% group_by(variable) %>% mutate(vs_base = cv_deviance - cv_deviance[1],
  folds_better_than_base = map_int(folds, ~ sum(.x < folds[[1]])), vs_best = cv_deviance - min(cv_deviance)) %>% ungroup()
save_tab("07_feature_confirm", partB %>% select(-folds))
print(partB %>% select(-folds, -AIC), width = Inf)

### Part C: the engineered GLM (Model Evolution row 2) ----
# Decision from Part B: BonusMalus = straight line + hinges at 65 and 90. Vehicle age, driver age and Area unchanged.
source("R/00_validation.R")
test <- readRDS(file.path(DIR_DATA, "test.rds"))
features_fe <- c(features, "BM_h65", "BM_h90"); saveRDS(features_fe, file.path(DIR_DATA, "features_fe.rds"))
m_fe <- glm(as.formula(paste("ClaimNb ~", paste(features_fe, collapse = " + "), "+ offset(log(Exposure))")), poisson(), train)
phi <- sum(residuals(m_fe, "pearson")^2) / m_fe$df.residual
s <- summary(m_fe, dispersion = phi)$coefficients
save_tab("07_glm_fe_coefficients", tibble(term = rownames(s), estimate = s[, 1], se = s[, 2], p = s[, 4], relativity = exp(s[, 1]),
  lo = exp(s[, 1] - 1.96 * s[, 2]), hi = exp(s[, 1] + 1.96 * s[, 2])))
saveRDS(m_fe, file.path(DIR_DATA, "glm_fe.rds"))

# BonusMalus curve: base straight line, new hinged line, and what the data say once the other factors are allowed for
m_base <- readRDS(file.path(DIR_DATA, "glm_base_poisson.rds")); b0 <- coef(m_base); b1 <- coef(m_fe)
bm <- 50:BM_CAP
curve <- bind_rows(tibble(BM = bm, rel = exp(b0["BonusMalusCap"] * (bm - 50)), model = "Base GLM: straight line"),
  tibble(BM = bm, rel = exp(b1["BonusMalusCap"] * (bm - 50) + b1["BM_h65"] * pmax(bm - 65, 0) + b1["BM_h90"] * pmax(bm - 90, 0)), model = "Engineered GLM: hinges at 65 and 90"))
pts <- train %>% mutate(mu = fitted(m_base), base_rel = exp(b0["BonusMalusCap"] * (BonusMalusCap - 50)),
  band = cut(BonusMalusCap, c(49, 50, 54, 57, 60, 64, 68, 72, 76, 80, 85, 90, 95, 100, 112, 125))) %>%
  group_by(band) %>% summarise(BM = weighted.mean(BonusMalusCap, Exposure), rel = sum(ClaimNb) / sum(mu) * weighted.mean(base_rel, Exposure),
  a = sum(ClaimNb), e = sum(mu), expo = sum(Exposure), .groups = "drop") %>% mutate(lo = rel * ratio_ci(a, e)$lo / (a / e), hi = rel * ratio_ci(a, e)$hi / (a / e))
save_tab("07_bonusmalus_curve", pts)
lab <- curve %>% group_by(model) %>% filter(BM == BM_CAP)
save_fig("07_bonusmalus_curve", ggplot() + geom_linerange(data = pts, aes(BM, ymin = lo, ymax = hi), colour = COL$bar, linewidth = 0.7) +
  geom_point(data = pts, aes(BM, rel), colour = COL$ink2, size = 2.2) +
  geom_line(data = curve, aes(BM, rel, colour = model), linewidth = 1) +
  geom_text(data = lab, aes(BM, rel, label = c("Straight line", "Hinged"), colour = model), hjust = -0.1, size = 3.4, fontface = "bold") +
  scale_colour_manual(values = c(COL$bar, COL$blue), guide = "none") + scale_y_log10(breaks = c(1, 1.5, 2, 3, 4, 5)) + coord_cartesian(xlim = c(50, 132)) +
  labs(title = "Hinges let the BonusMalus effect jump early, level off, then climb above 90",
       subtitle = "Relativity to BonusMalus 50. Grey points: the data, other factors allowed for (95% limits)",
       x = "BonusMalus (capped at 125)", y = "Relativity (log scale)", caption = "Training data. Points use bands of 3 to 22 BonusMalus points, placed at their exposure-weighted average."))

res_fe <- validate_model("glm_fe", "GLM + BonusMalus hinges", "2. Automated feature search: BonusMalus hinges at 65 and 90",
  fitted(m_fe), predict(m_fe, test, type = "response"), train, test, n_params = length(coef(m_fe)))
print(res_fe$metrics, width = Inf)
cat("\nResidual levels whose 95% limits exclude 1:\n"); print(res_fe$residuals %>% filter(outside_95) %>% select(variable, level, actual, expected, ae, lo, hi), n = 50)
print(res_fe$deciles %>% select(g, actual_freq, predicted_freq, ae, lo, hi))
cat("07_feature_search done\n")
