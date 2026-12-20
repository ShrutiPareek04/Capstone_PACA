# 00_xgb_features.R - the XGBoost feature matrix, shared by 17_xgboost.R, 18_compare_models.R and 19_xai_interactions.R
# Raw features: BonusMalus (capped at 125), driver age, vehicle age, vehicle power, Area (1-5), log density, fuel,
# log exposure (time on cover, fitted not charged) and one column per brand. Exposure also enters as an offset (base_margin).
# full_year = TRUE prices a full year of cover: log exposure 0 and offset 0.
suppressPackageStartupMessages(library(xgboost))
xgb_brands <- function() c("B1", "B10", "B11", "B12", "B13", "B14", "B2", "B3", "B4", "B5", "B6")
x_matrix <- function(d, full_year = FALSE) {
  b <- xgb_brands()
  m <- cbind(BonusMalus = d$BonusMalusCap, DrivAge = d$DrivAge, VehAge = d$VehAge, VehPower = d$VehPower, AreaInt = d$AreaInt,
             LogDensity = log(d$Density), FuelRegular = as.numeric(d$VehGas == "Regular"), LogExp = if (full_year) 0 else log(d$Exposure),
             sapply(b, function(x) as.numeric(d$VehBrand == x)))
  colnames(m)[-(1:8)] <- paste0("Brand", b); m
}
dmat <- function(d, full_year = FALSE) {
  x <- xgb.DMatrix(x_matrix(d, full_year), label = d$ClaimNb)
  setinfo(x, "base_margin", if (full_year) rep(0, nrow(d)) else log(d$Exposure)); x
}
# Feature groups used for explanations: the 11 brand columns count as one feature, "Brand"
xgb_groups <- function(cols) ifelse(grepl("^Brand", cols), "Brand", cols)
GROUP_LABELS <- c(BonusMalus = "BonusMalus", DrivAge = "Driver age", VehAge = "Vehicle age", VehPower = "Vehicle power", AreaInt = "Area",
                  LogDensity = "Density", FuelRegular = "Fuel", LogExp = "Time on cover", Brand = "Brand")
