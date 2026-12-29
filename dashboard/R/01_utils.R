# 01_utils.R - shared look and helpers: colours, number format, the one chart layout, summary boxes and key cards.
# Shiny loads every file in dashboard/R/ automatically before app.R.

# Palette: plum and muted peach (checked for colour-blind separation with the dataviz validator). main = first series and
# accents, second = the contrasting series, deep = top bar and headings, pale = background bars
PAL <- list(main = "#8e4585", second = "#d98a62", deep = "#4a2545", pale = "#e3cde0",
            ink = "#191919", ink2 = "#666666", grid = "#e7e7e7", axis = "#c2c2c2")
FONT <- 'system-ui, -apple-system, "Segoe UI", sans-serif'

fnum <- function(x, d = 0) formatC(x, format = "f", digits = d, big.mark = ",")

### One layout for every chart in the app (EDA, Modelling, Explainable AI), so all charts have the same size ----
# A card with a 300px panel on the left (title, one-line hint, any controls) and the chart on the right,
# with its summary directly below the chart.
CHART_H <- "360px"
chart_block <- function(title, hint, controls = NULL, main, summary = NULL, id = NULL)
  bslib::card(id = id, class = "explorer",
    bslib::layout_sidebar(
      sidebar = bslib::sidebar(width = 300, open = "always", bg = "#ffffff", class = "ex-side",
                               div(class = "ex-title", title), div(class = "ex-hint", hint), controls),
      main, summary))

# Two charts side by side (Diagnostics, Explainable AI): half-width cards of equal height. The chart keeps its fixed
# height (fill = FALSE), so a taller card grows its summary, not its chart.
half_block <- function(title, hint, main, summary, controls = NULL)
  bslib::card(class = "half-block",
       div(class = "hb-head", div(class = "hb-text", div(class = "ex-title", title), div(class = "hb-hint", hint)),
           if (!is.null(controls)) div(class = "hb-ctrl", controls)),
       main, summary)
# Dropdowns open on the page body, so a card edge never crops their list
DROP_BODY <- list(dropdownParent = "body")
half_plot <- function(id) plotly::plotlyOutput(id, height = CHART_H, fill = FALSE)
pair_row <- function(a, b) bslib::layout_columns(class = "diag-row", col_widths = c(6, 6), a, b)

# Summary under a chart: small labelled boxes, all in one style (the tag says what each is), one finding sentence, a footnote
sum_chip <- function(tag, label, value) div(class = "ex-chip",
  div(class = "ex-chip-kind", tag),
  div(class = "ex-chip-label", label), div(class = "ex-chip-value", value))
chart_summary <- function(chips, finding = NULL, foot = NULL) div(class = if (length(chips)) "ex-summary" else "ex-summary solo", if (length(chips)) div(class = "ex-chips", chips),
  div(if (length(finding) && nzchar(finding)) p(class = "ex-finding", gsub("\\s+", " ", trimws(finding))),
      if (length(foot) && nzchar(foot)) div(class = "ex-foot", foot)))

# Row of three compact headline cards (title, big value, one line)
key_cards <- function(cards) div(class = "insight-row", lapply(cards, function(k)
  div(class = "insight static", div(class = "insight-title", k$title), div(class = "insight-value", k$value), div(class = "insight-text", k$text))))