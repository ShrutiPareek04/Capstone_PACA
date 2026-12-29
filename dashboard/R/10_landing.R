# 10_landing.R - landing page: a map of France with the study region highlighted.
# Clicking the region (or the button) zooms the map into it, then the dashboard underneath is revealed.
# The map is drawn by R/21_landing_map.R (www/france_map.svg); the animation lives in www/landing.js and www/landing.css.

LINKEDIN_URL <- "https://www.linkedin.com/in/shruti-pareek-5613a9233/"   # byline on the landing page and the LinkedIn icon in the top bar
REPO_URL <- "https://github.com/ShrutiPareek04/Capstone_PACA"

landing_ui <- function() {
  svg <- paste(readLines("www/france_map.svg", encoding = "UTF-8", warn = FALSE), collapse = "\n")
  n_rec <- MANIFEST$training$records + MANIFEST$test$records
  n_clm <- MANIFEST$training$claims + MANIFEST$test$claims
  div(id = "landing", class = "lp", `aria-label` = "Introduction",
    div(class = "lp-map", HTML(svg)),
    div(class = "lp-flag", `aria-hidden` = "true", span(), span(), span()),
    div(class = "lp-text",
      div(class = "lp-kicker", "Motor insurance pricing · France"),
      h1("Pricing with AI"),
      p(class = "lp-by", "by ", tags$a(href = LINKEDIN_URL, target = "_blank", rel = "noopener noreferrer", "Shruti Pareek"))),
    div(class = "lp-zoomcap",
      div(class = "lp-zoomcap-name", "Provence-Alpes-Côte d'Azur"),
      div(class = "lp-zoomcap-meta", sprintf("%s policy records · %s claims · opening the dashboard", fnum(n_rec), fnum(n_clm)))),
    div(class = "lp-source", "Map: IGN, Licence Ouverte"),   # attribution the map licence requires; full sources in the README
    div(class = "lp-tip", role = "tooltip"))
}
