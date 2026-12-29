# app.R - "Pricing with AI": claim frequency dashboard for Provence-Alpes-Côte d'Azur (R93).
# Read-only view of saved assets (dashboard/assets/, written by R/12_dashboard_assets.R): no raw data, no model fitting.
# Four tabs: EDA · Modelling (Summary, GLM, GAM, XGBoost, IBLM) · Diagnostics · Explainable AI, behind an intro map (landing page).
# Shiny sources every file in dashboard/R/ before this one, in name order (hence the numbers):
#   01_utils.R      look, formats, small UI helpers
#   02_registry.R   loads the assets and decides which models appear under Modelling (registry pattern)
#   04_mod_eda.R    EDA tab
#   06_mod_glm.R    final-GLM helpers: rating plan, multipliers with their likely ranges, one sentence per factor
#   08_mod_stage2.R one sentence per variable for the GAM, XGBoost and IBLM curves
#   09_mod_xai.R    Explainable AI tab: Global (SHAP, 3D interaction, top interactions, claims over the year) and Local (one policy)
#   10_landing.R    landing page: map of France, zoom into the study region (www/landing.js, www/landing.css)
#   11_mod_modelling.R  Modelling tab: a Summary page, then one page per model (GLM, GAM, XGBoost, IBLM)
#   12_mod_diagnostics.R Diagnostics tab: lift, loss ratio, actual vs predicted, residuals, one model at a time
library(shiny); library(bslib); library(plotly)

theme <- bs_theme(version = 5, bg = "#ffffff", fg = "#191919", primary = PAL$main, secondary = "#666666",
                  base_font = font_collection("system-ui", "-apple-system", "Segoe UI", "sans-serif"), "border-radius" = "6px")

# Two small inline icons (no icon font: Font Awesome would add two render-blocking stylesheets for two glyphs)
svg_icon <- function(path) HTML(sprintf("<svg viewBox='0 0 24 24' aria-hidden='true'><path d='%s'/></svg>", path))
ICON_LINKEDIN <- "M20.447 20.452h-3.554v-5.569c0-1.328-.027-3.037-1.852-3.037-1.853 0-2.136 1.445-2.136 2.939v5.667H9.351V9h3.414v1.561h.046c.477-.9 1.637-1.85 3.37-1.85 3.601 0 4.267 2.37 4.267 5.455v6.286zM5.337 7.433a2.062 2.062 0 01-2.063-2.065 2.064 2.064 0 112.063 2.065zm1.782 13.019H3.555V9h3.564v11.452zM22.225 0H1.771C.792 0 0 .774 0 1.729v20.542C0 23.227.792 24 1.771 24h20.451C23.2 24 24 23.227 24 22.271V1.729C24 .774 23.2 0 22.222 0h.003z"
ICON_GITHUB <- "M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"
# LinkedIn and GitHub as icons on the right of the top bar, always visible
nav_icons <- div(class = "nav-icons",
  tags$a(href = LINKEDIN_URL, target = "_blank", rel = "noopener noreferrer", class = "nav-icon", title = "LinkedIn", `aria-label` = "LinkedIn profile", svg_icon(ICON_LINKEDIN)),
  tags$a(href = REPO_URL, target = "_blank", rel = "noopener noreferrer", class = "nav-icon", title = "Code on GitHub", `aria-label` = "Code on GitHub", svg_icon(ICON_GITHUB)))

ui <- page_navbar(
  title = "Pricing with AI · Provence-Alpes-Côte d'Azur", id = "main", theme = theme, fillable = FALSE,
  header = tagList(
    tags$head(tags$link(rel = "stylesheet", href = "styles.css"), tags$link(rel = "stylesheet", href = "landing.css"),
              tags$script(src = "landing.js", defer = NA)),
    landing_ui()),
  nav_panel("EDA", value = "eda", eda_ui("eda")),
  nav_panel("Modelling", value = "modelling",
            div(class = "model-switch", modelling_ui("mod"))),
  nav_panel("Diagnostics", value = "diag", diagnostics_ui("diag")),
  nav_panel("Explainable AI", value = "xai", xai_ui("xai")),
  nav_spacer(),
  nav_item(nav_icons))

server <- function(input, output, session) {
  eda_server("eda")
  modelling_server("mod")
  diagnostics_server("diag")
  xai_server("xai")
}

shinyApp(ui, server)
