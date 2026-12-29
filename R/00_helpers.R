# 00_helpers.R - shared functions for every script in this project
# Run all scripts with the working directory set to Capstone_PACA/
suppressPackageStartupMessages({library(tidyverse); library(splines)})

REGION <- "Provence-Alpes-Cotes-D'Azur"   # R93, spelled as in CASdatasets
SEED   <- 2026
DIR_DATA <- "data"; DIR_FIG <- "outputs/figures"; DIR_TAB <- "outputs/tables"
for (d in c(DIR_DATA, DIR_FIG, DIR_TAB)) dir.create(d, recursive = TRUE, showWarnings = FALSE)

### Metrics ----
# mu = expected claim COUNT (exposure included); obs = observed claim count.
poisson_deviance <- function(mu, obs) 2 * sum(ifelse(obs == 0, mu, obs * log(obs / mu) - (obs - mu)))

# Policies are ranked by predicted RATE (mu / exposure), not by count. Ranking by count
# mostly sorts policies by how long they were insured and badly understates the Gini.
gini_exposure <- function(mu, obs, exposure) {
  ord <- order(mu / exposure)
  ce <- c(0, cumsum(exposure[ord]) / sum(exposure)); cl <- c(0, cumsum(obs[ord]) / sum(obs))
  1 - sum(diff(ce) * (head(cl, -1) + tail(cl, -1)))
}

### Frequency with exact Poisson (Garwood) 95% limits ----
freq_table <- function(data, ...) {
  data %>% group_by(...) %>%
    summarise(policies = n(), exposure = sum(Exposure), claims = sum(ClaimNb), .groups = "drop") %>%
    mutate(freq = claims / exposure, se = sqrt(claims) / exposure,
           lo = ifelse(claims == 0, 0, qchisq(0.025, 2 * claims) / 2) / exposure,
           hi = qchisq(0.975, 2 * claims + 2) / 2 / exposure)
}

### Bands chosen in 03_feature_decisions.R ----
band <- function(x, breaks, labels) cut(x, breaks = breaks, labels = labels, include.lowest = TRUE)
drivage_band <- function(x) band(x, c(17, 23, 35, 55, 90), c("18-23", "24-35", "36-55", "56+"))
vehage_band  <- function(x) band(x, c(-1, 4, 9, 14, 40), c("0-4", "5-9", "10-14", "15+"))
BM_CAP <- 125

### Final rating-plan features (chosen in 10b_simplify.R, saved in data/final_spec.rds) ----
# BonusMalus: rise from 50 to 65, flat from 65 to 90, climb above 90. Vehicle power: grouped bands.
apply_final_spec <- function(d, spec) d %>% mutate(
  LogExp = log(Exposure),
  BM_rise = pmin(BonusMalusCap, 65), BM_h90 = pmax(BonusMalusCap - 90, 0),
  VehPowerGrp = cut(VehPower, spec$power_breaks, spec$power_labels))
# Full-year version of a data set, for the tariff (the time-on-cover term is fitted, not charged)
full_year <- function(d) d %>% mutate(Exposure = 1, LogExp = 0)
# Recompute every derived column from the raw ones (as 04_build_features.R, 16_gam.R and apply_final_spec do), for scripts
# that edit raw values of existing records: curves and price waterfalls
rebuild_features <- function(d, spec) d %>% mutate(
  BonusMalusCap = pmin(BonusMalus, BM_CAP), BM_h65 = pmax(BonusMalusCap - 65, 0), BM_h90 = pmax(BonusMalusCap - 90, 0),
  DrivAgeBand = relevel(drivage_band(DrivAge), ref = "36-55"), VehAgeBand = vehage_band(VehAge),
  VehPowerCap = factor(ifelse(VehPower >= 10, "10+", VehPower), levels = c(4:9, "10+")), VehPowerC = pmin(VehPower, 12),
  VehBrandGrp = factor(ifelse(VehBrand == "B12", "B12", "Other"), levels = c("B12", "Other")),
  AreaInt = match(as.character(Area), LETTERS), LogDensity = log(Density)) %>% apply_final_spec(spec)

### Plot style ----
COL <- list(blue = "#257de0", orange = "#f47230", red = "#ec4647", ink = "#191919", ink2 = "#666666", grid = "#e7e7e7", bar = "#c2c2c2")
theme_set(theme_minimal(base_size = 12) + theme(
  panel.grid.minor = element_blank(), panel.grid.major.x = element_blank(), panel.grid.major.y = element_line(colour = COL$grid, linewidth = 0.3),
  text = element_text(colour = COL$ink), axis.text = element_text(colour = COL$ink2), axis.title = element_text(colour = COL$ink2),
  plot.title = element_text(face = "bold"), plot.subtitle = element_text(colour = COL$ink2), plot.caption = element_text(colour = COL$ink2, hjust = 0),
  plot.title.position = "plot", plot.caption.position = "plot", legend.position = "top", legend.justification = "left",
  strip.text = element_text(hjust = 0, colour = COL$ink2), plot.background = element_rect(fill = "white", colour = NA)))
save_fig <- function(name, plot, w = 7.5, h = 4.8) ggsave(file.path(DIR_FIG, paste0(name, ".png")), plot, width = w, height = h, dpi = 200)
save_tab <- function(name, df) write.csv(df %>% mutate(across(where(is.double), ~round(.x, 4))), file.path(DIR_TAB, paste0(name, ".csv")), row.names = FALSE)

# One-way view: frequency with 95% limits above, exposure below (two panels, never two y-axes)
plot_oneway <- function(tab, title, xlab, avg) {
  pf <- "Claim frequency"; pe <- "Exposure (policy-years)"
  a <- tab %>% mutate(panel = factor(pf, c(pf, pe))); b <- tab %>% mutate(panel = factor(pe, c(pf, pe)))
  ggplot() + geom_col(data = b, aes(level, exposure), fill = COL$bar, width = 0.7) +
    geom_hline(data = data.frame(panel = factor(pf, c(pf, pe)), y = avg), aes(yintercept = y), linetype = "dashed", colour = COL$ink2, linewidth = 0.4) +
    geom_linerange(data = a, aes(level, ymin = lo, ymax = hi), colour = COL$blue, linewidth = 0.7) + geom_point(data = a, aes(level, freq), colour = COL$blue, size = 2.6) +
    facet_grid(panel ~ ., scales = "free_y", switch = "y") + scale_y_continuous(labels = scales::label_comma(), limits = c(0, NA)) +
    labs(title = title, x = xlab, y = NULL, caption = "Training data. Bars on points are 95% limits. Dashed line = portfolio average.") + theme(strip.placement = "outside")
}
