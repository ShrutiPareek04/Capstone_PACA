# 06_mod_glm.R - final-GLM helpers used by the Modelling tab (11_mod_modelling.R): the rating plan, the multiplier
# table for one factor with its likely (bootstrap 95%) ranges, and a sentence per rating factor.

RP <- FINAL$rating_plan
REL_FACTORS <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Brand", "Fuel", "Area", "Time on cover")
REL_PREFIX <- c(`Vehicle power` = "VehPowerGrp", `Vehicle age` = "VehAgeBand", `Driver age` = "DrivAgeBand", Brand = "VehBrandGrp", Fuel = "VehGas")
REL_NOTES <- c(
  BonusMalus = "Rises 3.8% a point from 50 to 65, stays flat from 65 to 90, then rises 3.8% a point to the cap at 125 (6.6 times the 50 rate). A single straight line would miss the flat stretch.",
  `Driver age` = "Drivers aged 24-35 are the cheapest group, 38% below 36-55. Young drivers (18-23) pay only 14% more than 36-55, because the model compares drivers with the same BonusMalus: most young drivers have a high BonusMalus, which already carries most of their extra risk. Their likely range is wide (0.91 to 1.43) because there are few young drivers.",
  `Vehicle age` = "Cars aged 5-9 claim 14% more than cars under 5; older cars claim less, down to 29% less at 15 years and over.",
  `Vehicle power` = "Power 10 and over costs 16% more than 4-9. Levels 4 to 9 are one group because the differences between them were noise.",
  Brand = "Brands other than B12 claim 36% more, a gap that holds in all 500 refits on resampled data.",
  Fuel = "Regular cars are 7% cheaper than Diesel. Its likely range just includes 1; Regular stays cheaper in 94% of 500 refits on resampled data.",
  Area = "Each step from A (rural) to E (dense) adds 15%, so E is 1.73 times A.",
  `Time on cover` = "Half a year on cover carries about 59% of a full year's claims, not 50%: short policies claim more per day. This is fitted so the other relativities come out right, but it is not charged; the tariff is a full-year price.")

glm_relativity_table <- function(f) {
  d <- RP$relativities[RP$relativities$factor == f, ]; bt <- FINAL$bootstrap
  if (f == "Area") {
    k <- 0:4; r <- bt[bt$term == "AreaInt", ]
    lim <- function(v) ifelse(k == 0, NA, v^k)
    d$q_lo <- lim(r$quasi_lo); d$q_hi <- lim(r$quasi_hi); d$b_lo <- lim(r$boot_lo); d$b_hi <- lim(r$boot_hi)
  } else {
    m <- match(paste0(REL_PREFIX[[f]], d$level), bt$term)
    d$q_lo <- bt$quasi_lo[m]; d$q_hi <- bt$quasi_hi[m]; d$b_lo <- bt$boot_lo[m]; d$b_hi <- bt$boot_hi[m]
  }
  d
}
