# 02_eda.R - univariate, credibility, correlation and bivariate views
# Everything here uses TRAINING data only, so the test set plays no part in any decision.
source("R/00_helpers.R")
train <- readRDS(file.path(DIR_DATA, "train_clean.rds"))
avg <- sum(train$ClaimNb) / sum(train$Exposure)

### 1. Exposure ----
save_fig("02_exposure_histogram", ggplot(train, aes(Exposure)) +
  geom_histogram(breaks = seq(0, 1, 0.05), fill = COL$blue, colour = "white", linewidth = 0.4) + scale_y_continuous(labels = scales::label_comma()) +
  labs(title = "Many records cover only a few weeks", subtitle = sprintf("%.0f%% of records last under 0.1 years; %.0f%% cover a full year", 100 * mean(train$Exposure < 0.1), 100 * mean(train$Exposure == 1)),
       x = "Exposure (years)", y = "Records", caption = "Training data."))

### 2. One-way frequency for every feature ----
cl <- function(x, b, l) cut(x, b, labels = l, include.lowest = TRUE)
ow <- train %>% transmute(ClaimNb, TrueExposure = Exposure,
  ExposureBand = cl(Exposure, c(0, .05, .1, .25, .5, .75, .99, 1), c("0-0.05", "0.05-0.1", "0.1-0.25", "0.25-0.5", "0.5-0.75", "0.75-<1", "1")),
  VehPower = factor(ifelse(VehPower >= 12, "12+", VehPower), levels = c(4:11, "12+")),
  VehAge = factor(ifelse(VehAge >= 20, "20+", VehAge), levels = c(0:19, "20+")),
  DrivAge = cl(DrivAge, c(17, 20, 23, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 90), c("18-20", "21-23", "24-25", "26-30", "31-35", "36-40", "41-45", "46-50", "51-55", "56-60", "61-65", "66-70", "71-75", "76+")),
  BonusMalus = cl(BonusMalus, c(49, 50, 57, 64, 72, 80, 90, 100, 112, 125, 400), c("50", "51-57", "58-64", "65-72", "73-80", "81-90", "91-100", "101-112", "113-125", ">125")),
  VehBrand = factor(VehBrand, levels = paste0("B", c(1:6, 10:14))), VehGas = factor(VehGas), Area = factor(as.character(Area)),
  Density = cl(Density, c(0, 50, 100, 250, 500, 1000, 2000, 3000, 30000), c("1-50", "51-100", "101-250", "251-500", "501-1k", "1k-2k", "2k-3k", ">3k"))) %>% rename(Exposure = TrueExposure)
titles <- c(ExposureBand = "Short records show a much higher annualised frequency", VehPower = "Vehicle power separates risk only weakly",
  VehAge = "Frequency peaks for vehicles aged 5-9, then falls", DrivAge = "Risk is high up to age 23, then much flatter, with no rise at older ages",
  BonusMalus = "Frequency plateaus between 58 and 90, then climbs steeply above 90", VehBrand = "B12 is the largest brand and sits clearly below average",
  VehGas = "Diesel is slightly higher than Regular", Area = "Frequency rises from A to E; there is no Area F in this region", Density = "Density tells the same story as Area, with more noise")
for (v in names(titles)) {
  tab <- freq_table(ow, level = .data[[v]]); save_tab(paste0("02_oneway_", v), tab)
  p <- plot_oneway(tab, titles[[v]], v, avg); if (v %in% c("DrivAge", "Density", "BonusMalus")) p <- p + theme(axis.text.x = element_text(angle = 45, hjust = 1))
  save_fig(paste0("02_oneway_", v), p)
}

### 3. Brand credibility: observed, then adjusted for the other factors ----
brand <- freq_table(train, VehBrand = as.character(VehBrand)) %>% mutate(se_pct_of_freq = 100 * se / freq)
b12 <- brand %>% filter(VehBrand == "B12")
brand <- brand %>% mutate(overlaps_B12 = lo <= b12$hi & hi >= b12$lo) %>% arrange(desc(exposure))
adj_dat <- train %>% mutate(VehBrand = relevel(factor(VehBrand), "B12"), P = factor(pmin(VehPower, 10)), BM = pmin(BonusMalus, BM_CAP), AreaInt = match(as.character(Area), LETTERS))
adj <- glm(ClaimNb ~ VehBrand + VehGas + P + ns(VehAge, 3) + ns(DrivAge, 5) + ns(BM, knots = c(60, 90)) + AreaInt + offset(log(Exposure)), family = quasipoisson(), data = adj_dat)
s <- summary(adj)$coefficients; s <- s[grepl("^VehBrand", rownames(s)), ]
brand_adj <- tibble(VehBrand = sub("VehBrand", "", rownames(s)), relativity = exp(s[, 1]), rel_lo = exp(s[, 1] - 1.96 * s[, 2]), rel_hi = exp(s[, 1] + 1.96 * s[, 2]))
save_tab("02_brand_credibility", brand %>% left_join(brand_adj, by = "VehBrand"))
p1 <- "Observed claim frequency"; p2 <- "Relativity to B12, other factors held equal"
long <- bind_rows(brand %>% transmute(VehBrand, panel = p1, v = freq, lo, hi), brand_adj %>% transmute(VehBrand, panel = p2, v = relativity, lo = rel_lo, hi = rel_hi), tibble(VehBrand = "B12", panel = p2, v = 1, lo = 1, hi = 1)) %>%
  mutate(VehBrand = factor(VehBrand, levels = rev(brand$VehBrand)), grp = ifelse(VehBrand == "B12", "B12", "Other brands"))
save_fig("02_brand_credibility", ggplot(long, aes(v, VehBrand, colour = grp)) + geom_linerange(aes(xmin = lo, xmax = hi), linewidth = 0.7) + geom_point(size = 2.6) + facet_wrap(~panel, scales = "free_x") +
  scale_colour_manual(values = c(B12 = COL$orange, `Other brands` = COL$blue)) +
  labs(title = "B12 stands apart; most other brands cannot be told from each other", subtitle = "Brands ordered by exposure, largest at the top. Bars are 95% limits", x = NULL, y = NULL, colour = NULL, caption = "Training data.") +
  theme(panel.grid.major.y = element_blank(), panel.grid.major.x = element_line(colour = COL$grid, linewidth = 0.3)), w = 8.5)

### 4. Correlation ----
num <- train %>% transmute(VehPower, VehAge, DrivAge, BonusMalus, AreaInt = match(as.character(Area), LETTERS), LogDensity = log(Density), Exposure)
pe <- cor(num); sp <- cor(num, method = "spearman"); nm <- colnames(num)
cors <- expand.grid(a = nm, b = nm, stringsAsFactors = FALSE) %>% mutate(i = match(a, nm), j = match(b, nm)) %>% filter(i < j) %>%
  mutate(pearson = pe[cbind(i, j)], spearman = sp[cbind(i, j)], above_0.8 = pmax(abs(pearson), abs(spearman)) > 0.8) %>% arrange(desc(abs(spearman)))
save_tab("02_correlation", cors %>% select(-i, -j))
save_fig("02_correlation", cors %>% pivot_longer(c(pearson, spearman)) %>% mutate(name = str_to_title(name), a = factor(a, nm), b = factor(b, rev(nm))) %>%
  ggplot(aes(a, b, fill = value)) + geom_tile(colour = "white", linewidth = 1) + geom_text(aes(label = sprintf("%.2f", value), colour = abs(value) > 0.7), size = 3.2, show.legend = FALSE) + facet_wrap(~name) +
  scale_colour_manual(values = c(`FALSE` = COL$ink, `TRUE` = "white")) + scale_fill_gradient2(low = COL$red, mid = "#efefef", high = COL$blue, limits = c(-1, 1)) +
  labs(title = "Area and log density are the only pair above 0.8", x = NULL, y = NULL, fill = "Correlation", caption = "Training data.") + theme(axis.text.x = element_text(angle = 45, hjust = 1), panel.grid = element_blank()), w = 9, h = 5)

### 5. Bivariate views ----
# 5a. DrivAge x BonusMalus. Cells under 50 policy-years are left blank because their frequency is not credible.
bv1 <- train %>% mutate(DrivAgeBand = drivage_band(DrivAge), BMBand = cl(BonusMalus, c(49, 50, 64, 90, 400), c("50", "51-64", "65-90", "91+"))) %>% freq_table(DrivAgeBand, BMBand) %>% mutate(credible = exposure >= 50)
save_tab("02_bivariate_DrivAge_BonusMalus", bv1)
save_fig("02_bivariate_DrivAge_BonusMalus", ggplot(bv1, aes(DrivAgeBand, BMBand)) + geom_tile(aes(fill = ifelse(credible, freq, NA)), colour = "white", linewidth = 1.2) +
  geom_text(aes(label = ifelse(credible, sprintf("%.3f\n%.0f claims", freq, claims), sprintf("thin: %.0f yrs", exposure)), colour = credible & freq > 0.2), size = 3.3, show.legend = FALSE) +
  scale_colour_manual(values = c(`FALSE` = COL$ink, `TRUE` = "white")) + scale_fill_gradient(low = "#cce3fd", high = "#0f4a96", na.value = "#f4f4f4") +
  labs(title = "Age and BonusMalus overlap: few drivers aged 18-23 are at 50", x = "Driver age", y = "BonusMalus", fill = "Frequency", caption = "Training data. Cells under 50 policy-years are not shown as a frequency.") + theme(panel.grid = element_blank(), legend.position = "none"))
# 5b. VehAge x brand
bv2 <- train %>% mutate(VehAgeBand = vehage_band(VehAge), Brand = ifelse(VehBrand == "B12", "B12", "Other brands")) %>% freq_table(VehAgeBand, Brand)
save_tab("02_bivariate_VehAge_Brand", bv2)
save_fig("02_bivariate_VehAge_Brand", ggplot(bv2, aes(VehAgeBand, freq, colour = Brand)) + geom_hline(yintercept = avg, linetype = "dashed", colour = COL$ink2, linewidth = 0.4) +
  geom_linerange(aes(ymin = lo, ymax = hi), position = position_dodge(0.4), linewidth = 0.7) + geom_point(position = position_dodge(0.4), size = 2.8) + scale_colour_manual(values = c(B12 = COL$orange, `Other brands` = COL$blue)) +
  scale_y_continuous(limits = c(0, NA)) + labs(title = "B12 is lower at every vehicle age, most clearly up to nine years", x = "Vehicle age (years)", y = "Claim frequency", colour = NULL, caption = "Training data. Bars are 95% limits. Dashed line = portfolio average."))

cat("02_eda done. Average training frequency:", round(avg, 4), "\n")
