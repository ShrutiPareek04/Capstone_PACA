# 03_feature_decisions.R - test each feature choice with 10-fold cross-validation, training data only
# Lower CV deviance is better. All candidates use the same folds and the same control variables. Takes several minutes.
source("R/00_helpers.R")
t <- readRDS(file.path(DIR_DATA, "train_clean.rds")) %>% mutate(
  P = factor(pmin(VehPower, 10)), AreaInt = match(as.character(Area), LETTERS), AreaF = factor(as.character(Area)), LogDensity = log(Density), Brand2 = ifelse(VehBrand == "B12", "B12", "Other"),
  Brand3 = case_when(VehBrand == "B12" ~ "B12", VehBrand %in% c("B3", "B4", "B10", "B11", "B13") ~ "Higher", TRUE ~ "Core"), Brand11 = relevel(factor(VehBrand), "B12"))
bc <- function(x, b) cut(x, b, include.lowest = TRUE)
# Flexible versions of the other factors, so each choice is judged after allowing for them
ctl <- list(brand = "Brand2", area = "AreaInt", vehage = "ns(VehAge, 3)", drivage = "ns(DrivAge, 5)", bm = "ns(pmin(BonusMalus, 125), knots = c(60, 90))")
frm <- function(slot, term) as.formula(paste("ClaimNb ~ offset(log(Exposure)) + VehGas + P +", paste(c(unlist(ctl[setdiff(names(ctl), slot)]), term), collapse = " + ")), env = globalenv())
score <- function(decision, slot, option, term) {
  f <- frm(slot, term); m <- glm(f, poisson(), t)
  cv <- sapply(1:10, function(k) { h <- t$Fold == k; poisson_deviance(predict(glm(f, poisson(), t[!h, ]), t[h, ], type = "response"), t$ClaimNb[h]) })
  cat(decision, "|", option, "|", round(sum(cv), 1), "\n")
  tibble(decision, option, parameters = length(coef(m)), AIC = AIC(m), cv_deviance = sum(cv))
}
run <- function(decision, slot, opts) imap_dfr(opts, ~score(decision, slot, .y, .x)) %>% mutate(vs_best = cv_deviance - min(cv_deviance))
bmc <- function(c) sprintf("pmin(BonusMalus, %d)", c); bms <- function(c) sprintf("ns(pmin(BonusMalus, %d), knots = c(60, 90))", c)

res <- bind_rows(
  run("VehAge", "vehage", c("Left out" = "1", "Straight line" = "VehAge", "Spline" = "ns(VehAge, 3)", "Bands 0-1/2-5/6-10/11+" = "bc(VehAge, c(-1, 1, 5, 10, 40))", "Bands 0-4/5-9/10-14/15+" = "bc(VehAge, c(-1, 4, 9, 14, 40))")),
  run("BonusMalus cap", "bm", c("Linear, cap 100" = bmc(100), "Linear, cap 125" = bmc(125), "Linear, cap 150" = bmc(150), "Linear, no cap" = bmc(400), "Curve, cap 100" = bms(100), "Curve, cap 125" = bms(125), "Curve, cap 150" = bms(150), "Curve, no cap" = bms(400))),
  run("Brand", "brand", c("Left out " = "1", "B12 / Other" = "Brand2", "B12 / Core / Higher (hindsight)" = "Brand3", "All 11 brands" = "Brand11")),
  run("Area or density", "area", c("Left out  " = "1", "Area as 1-5" = "AreaInt", "Area as factor" = "AreaF", "Log density" = "LogDensity", "Both" = "AreaInt + LogDensity")),
  run("DrivAge", "drivage", c("Left out   " = "1", "Straight line " = "DrivAge", "Spline " = "ns(DrivAge, 5)", "Seven finer bands" = "bc(DrivAge, c(17, 20, 25, 30, 40, 50, 70, 90))", "Bands 18-23/24-35/36-55/56+" = "bc(DrivAge, c(17, 23, 35, 55, 90))", "Same, split again at 70" = "bc(DrivAge, c(17, 23, 35, 55, 70, 90))")))
save_tab("03_feature_decisions_cv", res %>% mutate(option = trimws(option)))

### Brand groups re-derived inside each fold ----
# The three-way grouping was chosen after seeing the data, so its score above is flattering.
# Here the "Higher" group is picked from the other nine folds only, then scored on the held-out fold.
nested <- map_dfr(1:10, function(k) {
  a <- t[t$Fold != k, ]; h <- t[t$Fold == k, ]
  z <- coef(glm(frm("brand", "Brand11"), poisson(), a)); z <- z[grepl("^Brand11", names(z))]; names(z) <- sub("Brand11", "", names(z))
  w <- tapply(a$Exposure, as.character(a$VehBrand), sum)[names(z)]; hi <- names(z)[z > weighted.mean(z, w) + 0.05]
  g <- function(v) case_when(v == "B12" ~ "B12", v %in% hi ~ "Higher", TRUE ~ "Core")
  a$G <- g(a$VehBrand); h$G <- g(h$VehBrand)
  dv <- function(f) poisson_deviance(predict(glm(f, poisson(), a), h, type = "response"), h$ClaimNb)
  tibble(fold = k, higher_group = paste(hi, collapse = " "), three_way = dv(frm("brand", "G")), b12_other = dv(frm("brand", "Brand2")))
})
save_tab("03_brand_nested_cv", nested)
cat("Nested CV: three-way", round(sum(nested$three_way), 1), "| B12/Other", round(sum(nested$b12_other), 1), "| folds won by three-way", sum(nested$three_way < nested$b12_other), "\n")

### What happens with both Area and density in one model ----
sm <- function(term, pick) { s <- summary(glm(frm("area", term), quasipoisson(), t))$coefficients; tibble(model = term, variable = pick, estimate = s[pick, 1], se = s[pick, 2], p = s[pick, 4]) }
save_tab("03_area_density_collinearity", bind_rows(sm("AreaInt", "AreaInt"), sm("LogDensity", "LogDensity"), sm("AreaInt + LogDensity", c("AreaInt", "LogDensity"))))

### Thinness of the BonusMalus tail ----
save_tab("03_bm_tail", map_dfr(c(100, 112, 118, 125, 150), function(v) t %>% filter(BonusMalus > v) %>% summarise(above = v, policies = n(), exposure = sum(Exposure), claims = sum(ClaimNb), freq = claims / exposure)))

### DrivAge before and after allowing for BonusMalus ----
t <- t %>% mutate(AgeFine = relevel(cut(DrivAge, c(17, 20, 23, 27, 31, 35, 40, 45, 50, 55, 60, 65, 70, 90), labels = c("18-20", "21-23", "24-27", "28-31", "32-35", "36-40", "41-45", "46-50", "51-55", "56-60", "61-65", "66-70", "71+")), "41-45"))
age_rel <- function(drop_slots, lab) {
  f <- as.formula(paste("ClaimNb ~ offset(log(Exposure)) + VehGas + P + AgeFine +", paste(unlist(ctl[setdiff(names(ctl), drop_slots)]), collapse = " + ")))
  s <- summary(glm(f, quasipoisson(), t))$coefficients; s <- s[grepl("^AgeFine", rownames(s)), ]
  bind_rows(tibble(age = sub("AgeFine", "", rownames(s)), rel = exp(s[, 1]), lo = exp(s[, 1] - 1.96 * s[, 2]), hi = exp(s[, 1] + 1.96 * s[, 2])), tibble(age = "41-45", rel = 1, lo = 1, hi = 1)) %>% mutate(model = lab)
}
ages <- bind_rows(age_rel(c("drivage", "bm"), "Without BonusMalus"), age_rel("drivage", "Allowing for BonusMalus")) %>% mutate(age = factor(age, sort(unique(age)))); save_tab("03_drivage_adjusted", ages)
save_fig("03_drivage_adjusted", ggplot(ages, aes(age, rel, colour = model)) + geom_vline(xintercept = c(2.5, 5.5, 9.5), linetype = "dotted", colour = COL$ink2) + geom_hline(yintercept = 1, colour = COL$bar) +
  geom_linerange(aes(ymin = lo, ymax = hi), position = position_dodge(0.5), linewidth = 0.6) + geom_point(position = position_dodge(0.5), size = 2.4) + scale_colour_manual(values = c(`Without BonusMalus` = COL$orange, `Allowing for BonusMalus` = COL$blue)) + scale_y_log10() +
  labs(title = "Once BonusMalus is allowed for, ages 24-35 are the lowest risk", subtitle = "Relativity to ages 41-45, log scale. Dotted lines mark the chosen bands", x = "Driver age", y = "Relativity", colour = NULL, caption = "Training data. Bars are 95% limits.") + theme(axis.text.x = element_text(angle = 45, hjust = 1)))
save_fig("03_feature_decisions", res %>% mutate(option = fct_reorder(option, -cv_deviance)) %>% ggplot(aes(vs_best, option)) + geom_point(size = 2.6, colour = COL$blue) + facet_wrap(~decision, scales = "free_y", ncol = 2) +
  labs(title = "How each option scored in cross-validation", subtitle = "Deviance above the best option for that decision; further left is better", x = "Extra CV deviance", y = NULL, caption = "Training data, 10 folds."), w = 10, h = 6.5)
cat("03_feature_decisions done\n")
