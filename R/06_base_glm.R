# 06_base_glm.R - Step 1 of the model evolution: main-effects Poisson GLM
# Standard errors use the quasi-Poisson correction chosen in 05_distribution.R.
source("R/00_helpers.R"); source("R/00_validation.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds")); features <- readRDS(file.path(DIR_DATA, "features.rds"))
f <- as.formula(paste("ClaimNb ~", paste(features, collapse = " + "), "+ offset(log(Exposure))"))
m <- glm(f, family = poisson(), data = train)
phi <- sum(residuals(m, "pearson")^2) / m$df.residual

### Relativity table ----
s <- summary(m, dispersion = phi)$coefficients
rel <- tibble(term = rownames(s), estimate = s[, 1], se = s[, 2], p = s[, 4]) %>%
  mutate(relativity = exp(estimate), lo = exp(estimate - 1.96 * se), hi = exp(estimate + 1.96 * se))
save_tab("06_base_glm_coefficients", rel)

# Chart: one panel per factor, base level shown at 1.0
base_lv <- c(VehPowerCap = "4", VehAgeBand = "0-4", DrivAgeBand = "36-55", VehBrandGrp = "B12", VehGas = "Diesel")
nice <- c(VehPowerCap = "Vehicle power", VehAgeBand = "Vehicle age", DrivAgeBand = "Driver age", VehBrandGrp = "Brand", VehGas = "Fuel")
fac <- map_dfr(names(base_lv), function(v) {
  lv <- levels(train[[v]]); if (v == "DrivAgeBand") lv <- c("18-23", "24-35", "36-55", "56+"); r <- rel %>% filter(str_starts(term, v)) %>% mutate(level = str_remove(term, v))
  tibble(level = lv) %>% left_join(r, by = "level") %>% mutate(relativity = coalesce(relativity, 1), lo = coalesce(lo, 1), hi = coalesce(hi, 1), factor = nice[[v]])
}) %>% mutate(level = factor(level, unique(level)))
save_fig("06_base_glm_relativities", ggplot(fac, aes(level, relativity)) + geom_hline(yintercept = 1, colour = COL$bar) +
  geom_linerange(aes(ymin = lo, ymax = hi), colour = COL$blue, linewidth = 0.7) + geom_point(colour = COL$blue, size = 2.6) + facet_wrap(~factor, scales = "free_x", nrow = 1) +
  scale_y_log10(breaks = c(0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.2, 1.4, 1.6)) + labs(title = "Base GLM relativities by rating factor", subtitle = "Relative to the base level of each factor (shown at 1.0); bars are 95% limits with the overdispersion correction",
  x = NULL, y = "Relativity (log scale)", caption = "Main-effects Poisson GLM, training data. BonusMalus (+2.1% a point) and Area (+14.4% a step) enter as straight lines.") +
  theme(strip.text = element_text(size = 10, face = "bold")), w = 9.5, h = 4.4)
bm <- tibble(BM = 50:BM_CAP, relativity = exp(coef(m)["BonusMalusCap"] * (BM - 50)))
ar <- tibble(Area = LETTERS[1:5], relativity = exp(coef(m)["AreaInt"] * (0:4)))
save_tab("06_base_glm_bm_area", bind_rows(bm %>% transmute(variable = "BonusMalus", level = as.character(BM), relativity), ar %>% transmute(variable = "Area", level = Area, relativity)))

### Validation suite ----
res <- validate_model("glm_base", "Base GLM (main effects)", "1. Main effects only", fitted(m), predict(m, test, type = "response"), train, test, n_params = length(coef(m)))
saveRDS(m, file.path(DIR_DATA, "glm_base_poisson.rds"))
print(res$metrics, width = Inf)
cat("\nResidual levels whose 95% limits exclude 1:\n"); print(res$residuals %>% filter(outside_95) %>% select(variable, level, actual, expected, ae, lo, hi), n = 50)
cat("06_base_glm done\n")
