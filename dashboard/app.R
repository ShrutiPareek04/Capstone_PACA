# app.R - Claim frequency dashboard, Provence-Alpes-Côte d'Azur (R93).
# Read-only view of saved assets (dashboard/assets/, written by R/12_dashboard_assets.R): no raw data, no model fitting.
# Shiny sources every file in dashboard/R/ before this one, in name order (hence the numbers):
#   01_utils.R      look, formats, small UI helpers
#   02_registry.R   loads the assets and decides which models get a tab (registry pattern)
#   03_charts.R     plotly chart builders
#   04_mod_eda.R    EDA tab
#   05_mod_model.R  generic model tab: KPI tiles, model card, validation, residuals (any registered model)
#   06_mod_glm.R    final-GLM panels: relativities, rating plan, stability, model evolution
#   07_charts_stage2.R  chart builders for Stage 2
#   08_mod_stage2.R Model A (GAM) and Model B (XGBoost) panels, head-to-head comparison against the GLM
#   09_mod_xai.R    XAI tab: Question A, the hidden interaction hunt
library(shiny); library(bslib); library(plotly); library(DT)

theme <- bs_theme(version = 5, bg = "#ffffff", fg = "#191919", primary = "#257de0", secondary = "#666666",
                  base_font = font_collection("system-ui", "-apple-system", "Segoe UI", "sans-serif"), "border-radius" = "6px")

model_tabs <- lapply(seq_len(nrow(TAB_MODELS)), function(i) {
  s <- TAB_MODELS$slug[i]; nav_panel(TAB_MODELS$tab_label[i], value = s, model_tab_ui(paste0("m_", s), s))
})

ui <- do.call(page_navbar, c(
  list(title = "Claim frequency · Provence-Alpes-Côte d'Azur", id = "main", theme = theme, fillable = FALSE,
       header = tags$head(tags$link(rel = "stylesheet", href = "styles.css")),
       nav_panel("EDA", value = "eda", eda_ui("eda"))),
  model_tabs,
  list(nav_panel("XAI", value = "xai", xai_ui("xai")),
       nav_spacer(),
       nav_item(popover(tags$span(class = "about-link", "About"), title = "About this dashboard",
                        p("French motor third-party liability (freMTPL2), region R93. Claim frequency models: the Stage 1 GLM, two machine-learning challengers (GAM and XGBoost) and an explainability study (Stage 2)."),
                        p(sprintf("Read-only view of saved results built on %s with %s. Nothing is refitted here.", MANIFEST$built, MANIFEST$r_version)),
                        placement = "bottom")))))

server <- function(input, output, session) {
  eda_server("eda")
  for (s in TAB_MODELS$slug) local({
    slug <- s; id <- paste0("m_", slug)
    model_server(id, slug)
    if (!is.null(EXTRAS[[slug]])) EXTRAS[[slug]]$server(id)
  })
  xai_server("xai")
}

shinyApp(ui, server)
