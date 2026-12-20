# 00_run_all.R - rebuild every Stage 1 result from the raw CASdatasets data, in order
# Run from the project folder (open Capstone_PACA.Rproj in RStudio, or cd into the folder):
#   Rscript R/00_run_all.R            all modelling steps, then the dashboard assets
#   Rscript R/00_run_all.R --docs     the same, then the memo PDF and the notes HTML as well
# Each script runs in its own fresh R session, exactly as during development, and the run stops at the first error.
# Expect it to take a while: the cross-validation (03, 07, 08) and bootstrap (11) steps take several minutes each.
stopifnot("Run this from the project folder (the one containing R/ and dashboard/)" = file.exists("R/00_helpers.R"))

steps <- c(
  "01_data_prep.R",            # region filter, caps, split records, train/test split, folds
  "02_eda.R",                  # one-way, brand credibility, correlation, bivariate views
  "03_feature_decisions.R",    # the five feature decisions (cross-validation)
  "04_build_features.R",       # model features
  "05_distribution.R",         # Poisson against Negative Binomial
  "06_base_glm.R",             # Model Evolution row 1
  "07_feature_search.R",       # row 2: automated feature search
  "08_elastic_net.R",          # row 3: elastic net with interactions
  "08b_interaction_checks.R",  # row 3: confirmation checks
  "08c_noise_benchmark.R",     # row 3: noise benchmark
  "10_residual_fix.R",         # row 4: residual-driven fix
  "10b_simplify.R",            # row 5: final model
  "11_bootstrap.R",            # bootstrap stability
  "12a_refresh_validation.R",  # validation suite for every registered model
  "12_dashboard_assets.R")     # rating plan and dashboard/assets/
if ("--docs" %in% commandArgs(TRUE)) steps <- c(steps, "14_render_memo.R", "99_render_notes.R")

rscript <- file.path(R.home("bin"), "Rscript")
for (s in steps) {
  cat(sprintf("\n==== %s  (%s)\n", s, format(Sys.time(), "%H:%M:%S")))
  status <- system2(rscript, file.path("R", s))
  if (status != 0) stop("Stopped: ", s, " failed (exit status ", status, ")")
}
cat("\nAll steps finished. Publish the dashboard with R/13_deploy_dashboard.R.\n")
