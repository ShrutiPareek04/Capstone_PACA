# 04_build_features.R - apply the chosen feature engineering and save model-ready data
source("R/00_helpers.R")
build <- function(d) d %>% mutate(
  VehPowerCap   = factor(ifelse(VehPower >= 10, "10+", VehPower), levels = c(4:9, "10+")),
  VehAgeBand    = vehage_band(VehAge),                                     # base: 0-4
  DrivAgeBand   = relevel(drivage_band(DrivAge), ref = "36-55"),           # base: largest band
  BonusMalusCap = pmin(BonusMalus, BM_CAP),
  BM_h65        = pmax(BonusMalusCap - 65, 0),                             # hinge terms chosen in step 7 (07_feature_search.R)
  BM_h90        = pmax(BonusMalusCap - 90, 0),
  VehBrandGrp   = factor(ifelse(VehBrand == "B12", "B12", "Other"), levels = c("B12", "Other")),
  VehGas        = factor(VehGas, levels = c("Diesel", "Regular")),
  AreaInt       = match(as.character(Area), LETTERS),                      # A = 1 ... E = 5; no F in this region
  LogDensity    = log(Density))                                            # kept for Stage 2 only; not a GLM feature
train <- build(readRDS(file.path(DIR_DATA, "train_clean.rds"))); test <- build(readRDS(file.path(DIR_DATA, "test_clean.rds")))
features <- c("VehPowerCap", "VehAgeBand", "DrivAgeBand", "BonusMalusCap", "VehBrandGrp", "VehGas", "AreaInt")
stopifnot(!anyNA(train[features]), !anyNA(test[features]), length(intersect(train$PolicyGroup, test$PolicyGroup)) == 0)
saveRDS(train, file.path(DIR_DATA, "train.rds")); saveRDS(test, file.path(DIR_DATA, "test.rds")); saveRDS(features, file.path(DIR_DATA, "features.rds"))
save_tab("04_final_levels", map_dfr(setdiff(features, "BonusMalusCap"), function(v) freq_table(train, level = as.character(.data[[v]])) %>% mutate(feature = v, .before = 1)))
cat("04_build_features done:", length(features), "features\n")
