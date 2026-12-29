# 00_run_all.R - rebuild every Stage 1 and Stage 2 result from the raw CASdatasets data, in order
# Run from the project folder (open Capstone_PACA.Rproj in RStudio, or cd into the folder):
#   Rscript R/00_run_all.R            all modelling steps, then the dashboard assets
#   Rscript R/00_run_all.R --docs     the same, then the memo PDF and the notes HTML as well
# Each script runs in its own fresh R session, exactly as during development, and the run stops at the first error.
# Expect it to take a while: the cross-validation (03, 07, 08) and bootstrap (11) steps take several minutes each, and the
# XGBoost random search (17) takes one to two hours. 17 keeps a cache (data/xgb_tuning_cache.rds), so an interrupted run resumes
# where it stopped; delete the cache to retune from scratch. Keep the computer awake: sleep pauses the run.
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
  # Stage 2: challengers, comparison, explainability (XAI question A)
  "16_gam.R",                  # Model A: GAM, tuned in stages by cross-validation
  "17_xgboost.R",              # Model B: XGBoost, 40-configuration random search
  "17b_xgb_seed_check.R",      # Model B: the chosen settings refitted with 5 seeds
  "18_compare_models.R",       # head-to-head: deviance, Gini, lift, Lorenz, loss ratio, double lift
  "19_xai_interactions.R",     # XAI: TreeSHAP interactions, H-statistic, interaction surfaces
  "19b_glm_interaction_fix.R", # XAI: BonusMalus x driver age as GLM terms
  "19c_interaction_checks.R",  # XAI: bootstrap stability, surrogate GLM, data test
  "19d_time_on_cover_interaction.R", # XAI: the answer, BonusMalus x time on cover, and the proposed GLM (glm_toc)
  "20_proposal_bootstrap.R",   # stability of the proposed GLM (500 bootstrap refits)
  "22_xgb_curves.R",           # XGBoost's curve per variable with a 200-refit bootstrap band (Modelling tab)
  "23_iblm.R",                 # IBLM: the GLM plus a trimmed boosted correction (challenger)
  "25_iblm_curves.R",          # IBLM's curve per variable with a bootstrap band (Modelling tab)
  "26_xai_all_models.R",       # XAI for every model: SHAP (training), 3D surfaces, IBLM interactions, time-on-cover curves
  "27_xai_test_and_local.R",   # XAI: SHAP on test policies, and the Local XAI policies with every model's prediction
  "12a_refresh_validation.R",  # validation suite for every registered model
  "12_dashboard_assets.R",     # rating plan and dashboard/assets/
  "21_landing_map.R")          # France map for the dashboard's landing page (downloads open IGN boundaries once)
if ("--docs" %in% commandArgs(TRUE)) steps <- c(steps, "14_render_memo.R", "99_render_notes.R")

rscript <- file.path(R.home("bin"), "Rscript")
for (s in steps) {
  cat(sprintf("\n==== %s  (%s)\n", s, format(Sys.time(), "%H:%M:%S")))
  status <- system2(rscript, file.path("R", s))
  if (status != 0) stop("Stopped: ", s, " failed (exit status ", status, ")")
}
cat("\nAll steps finished. Publish the dashboard with R/13_deploy_dashboard.R.\n")
