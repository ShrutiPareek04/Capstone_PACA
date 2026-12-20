# 13_deploy_dashboard.R - run the dashboard locally, then publish it to shinyapps.io.
# The dashboard (dashboard/) reads only dashboard/assets/, so re-run R/12_dashboard_assets.R first whenever results change.
# Works from any working folder: uses the current folder if it is the project, otherwise the path below.
PROJECT <- if (file.exists("dashboard/app.R")) getwd() else "C:/Users/shrut/Documents/Capstone_PACA"
APP_DIR <- file.path(PROJECT, "dashboard")

## 1. Try it locally first ----
# shiny::runApp(APP_DIR)

## 2. One-time setup: connect R to your shinyapps.io account ----
# On shinyapps.io: click your name (top right) > Tokens > Show > Show secret > Copy to clipboard.
# Paste the copied command into the R CONSOLE only and press Enter. It looks like:
# rsconnect::setAccountInfo(name = "<account>", token = "<token>", secret = "<secret>")
# Never paste it into app.R, this file or any file in the project: the dashboard folder is uploaded, and the project goes to GitHub.

## 3. Publish (and later, re-publish after any change) ----
# One app at one address: each stage updates the same app (Stage 1: EDA and GLM tabs; Stage 2 adds GAM, XGBoost and XAI).
deploy <- function(app_name = "paca-claim-frequency") {
  stopifnot("dashboard/app.R not found: check PROJECT at the top of this file" = file.exists(file.path(APP_DIR, "app.R")))
  stopifnot("No shinyapps.io account connected yet: do step 2 in the Console first" = length(rsconnect::accounts()$name) > 0)
  # Safety check: refuse to upload if any dashboard file contains account credentials
  files <- list.files(APP_DIR, pattern = "\\.(R|r|css|md)$", recursive = TRUE, full.names = TRUE)
  leaked <- files[vapply(files, function(f) any(grepl("setAccountInfo|secret\\s*=", readLines(f, warn = FALSE))), TRUE)]
  if (length(leaked)) stop("Remove the account token/secret from: ", paste(basename(leaked), collapse = ", "), " (save the file), then run deploy() again.")
  rsconnect::deployApp(appDir = APP_DIR, appName = app_name,
                       appTitle = "Claim frequency - Provence-Alpes-Cote d'Azur",
                       forceUpdate = TRUE, launch.browser = TRUE)
}
# deploy()
