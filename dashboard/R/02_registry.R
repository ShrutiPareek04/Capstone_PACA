# 02_registry.R - load the saved assets and define which models get a tab.
# Registry pattern: R/12_dashboard_assets.R writes one bundle per model (assets/models/<slug>.rds), all with the same parts,
# plus assets/models_index.rds listing each model's role. This file turns that index into dashboard tabs.
#   role "final"      -> its own pill under Modelling (Stage 1: the Final GLM)
#   role "challenger" -> its own pill under Modelling (Stage 2: Model A and Model B), same layout as the GLM
#   role "evolution"  -> earlier iterations, viewable inside the GLM view
#   role "proposal"   -> the GLM change proposed by the XAI question: loaded, but not shown (it is in the memo and report)
# Adding a model needs no code here: register it with validate_model(), give it a card and role, re-run the assets script.

ASSETS <- "assets"
asset <- function(...) readRDS(file.path(ASSETS, ...))

EDA <- asset("eda.rds")
FINAL <- asset("final_glm.rds")
MANIFEST <- asset("manifest.rds")
MODELS_INDEX <- asset("models_index.rds")
STAGE2 <- asset("stage2.rds")
MODELS <- setNames(lapply(MODELS_INDEX$slug, function(s) asset("models", paste0(s, ".rds"))), MODELS_INDEX$slug)

TAB_MODELS <- MODELS_INDEX[MODELS_INDEX$role %in% c("final", "challenger"), ]
FINAL_SLUG <- MODELS_INDEX$slug[MODELS_INDEX$role == "final"]
model_label <- function(slug) MODELS_INDEX$model[MODELS_INDEX$slug == slug]

