# 01_data_prep.R - load R93, clean it, and split into train and test
source("R/00_helpers.R")
suppressPackageStartupMessages(library(CASdatasets))
data(freMTPL2freq)

all_regions <- freMTPL2freq %>% mutate(IDpol = as.numeric(as.character(IDpol)), Region = as.character(Region))
raw <- all_regions %>% filter(Region == REGION) %>% arrange(IDpol)
stopifnot(nrow(raw) > 0, !anyDuplicated(raw$IDpol), !anyNA(raw))

### 1. Caps on extreme values ----
# Record how many rows each cap touches so the memo can report it.
save_tab("01_caps_applied", tibble(
  variable = c("Exposure", "ClaimNb", "DrivAge", "VehAge"), cap = c(1, 4, 90, 40),
  rows_changed = c(sum(raw$Exposure > 1), sum(raw$ClaimNb > 4), sum(raw$DrivAge > 90), sum(raw$VehAge > 40)),
  max_before = c(max(raw$Exposure), max(raw$ClaimNb), max(raw$DrivAge), max(raw$VehAge))))
clean <- function(d) d %>% mutate(Exposure = pmin(Exposure, 1), ClaimNb = pmin(ClaimNb, 4), DrivAge = pmin(DrivAge, 90), VehAge = pmin(VehAge, 40))
dat <- clean(raw)

### 2. Find policies that were split into several records ----
# Neighbouring IDs often match on all eight rating factors. Shuffling the rows shows how many matches chance would give.
key <- c("VehPower", "VehAge", "DrivAge", "BonusMalus", "VehBrand", "VehGas", "Area", "Density")
same_as_previous <- function(d) c(FALSE, rowSums(sapply(key, function(v) as.character(d[[v]][-1]) == as.character(d[[v]][-nrow(d)]))) == length(key))
dat$PolicyGroup <- cumsum(!same_as_previous(dat))
set.seed(SEED); by_chance <- sum(same_as_previous(dat[sample(nrow(dat)), ]))
grp <- dat %>% group_by(PolicyGroup) %>% summarise(records = n(), exposure = sum(Exposure), .groups = "drop")
save_tab("01_split_records", tibble(
  measure = c("Records", "Policy groups", "Records matching the previous record", "Matches expected by chance", "Records in groups of 2+", "Share of groups of 2+ whose exposure sums to about 1 year or less"),
  value = c(nrow(dat), nrow(grp), sum(same_as_previous(dat)), by_chance, sum(grp$records[grp$records > 1]), mean(grp$exposure[grp$records > 1] <= 1.01))))

### 3. Train / test split by policy group ----
# Keeping the pieces of one policy together stops the test set seeing near-copies of training rows.
set.seed(SEED); train_groups <- sample(grp$PolicyGroup, floor(0.8 * nrow(grp)))
train <- dat %>% filter(PolicyGroup %in% train_groups); test <- dat %>% filter(!PolicyGroup %in% train_groups)
set.seed(SEED + 1); g <- unique(train$PolicyGroup); fold <- setNames(sample(rep(1:10, length.out = length(g))), g)
train$Fold <- unname(fold[as.character(train$PolicyGroup)])   # cross-validation folds, reused by every model
save_tab("01_split_summary", bind_rows(train = train, test = test, .id = "set") %>% group_by(set) %>%
  summarise(records = n(), exposure = sum(Exposure), claims = sum(ClaimNb), freq = claims / exposure))

### 4. Portfolio profile ----
profile <- function(d) d %>% summarise(
  Policies = n(), `Exposure (years)` = sum(Exposure), Claims = sum(ClaimNb), `Claim frequency` = Claims / `Exposure (years)`,
  `Policies with a claim (%)` = 100 * mean(ClaimNb > 0), `Mean exposure (years)` = mean(Exposure), `Exposure under 0.1 years (%)` = 100 * mean(Exposure < 0.1),
  `Mean driver age` = mean(DrivAge), `Drivers aged 60+ (%)` = 100 * mean(DrivAge >= 60), `Mean BonusMalus` = mean(BonusMalus),
  `At BonusMalus floor of 50 (%)` = 100 * mean(BonusMalus == 50), `Mean vehicle age` = mean(VehAge), `Diesel (%)` = 100 * mean(VehGas == "Diesel"),
  `Brand B12 (%)` = 100 * mean(VehBrand == "B12"), `Median density` = median(Density)) %>% pivot_longer(everything(), names_to = "measure")
save_tab("01_portfolio_profile", profile(dat))

saveRDS(train, file.path(DIR_DATA, "train_clean.rds")); saveRDS(test, file.path(DIR_DATA, "test_clean.rds"))
cat("01_data_prep done:", nrow(train), "train /", nrow(test), "test records\n")
