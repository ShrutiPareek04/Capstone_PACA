# 01_utils.R - shared look and helpers: colours, number formats, plotly layout, tables, KPI tiles.
# Shiny loads every file in dashboard/R/ automatically before app.R.

PAL <- list(blue = "#257de0", orange = "#f47230", band = "#cce3fd", bar = "#c2c2c2",
            ink = "#191919", ink2 = "#666666", grid = "#e7e7e7", axis = "#c2c2c2")
FONT <- 'system-ui, -apple-system, "Segoe UI", sans-serif'

fnum <- function(x, d = 0) formatC(x, format = "f", digits = d, big.mark = ",")
fpct <- function(x, d = 1) paste0(formatC(x, format = "f", digits = d), "%")
fsigned <- function(x, d = 1) { r <- round(x, d); paste0(ifelse(r > 0, "+", ifelse(r < 0, "\u2212", "")), formatC(abs(r), format = "f", digits = d, big.mark = ",")) }

# One plotly look for every chart: recessive grid and axes, legend above the plot, system font.
pl_style <- function(p, x = NULL, y = NULL, ylog = FALSE, xlog = FALSE, legend = TRUE, ...) {
  ax <- function(title, log, grid) list(title = list(text = title, font = list(color = PAL$ink2)), type = if (log) "log" else "-",
                                         showgrid = grid, gridcolor = PAL$grid, zeroline = FALSE, linecolor = PAL$axis,
                                         tickfont = list(color = PAL$ink2), automargin = TRUE)
  p |> plotly::layout(font = list(family = FONT, color = PAL$ink, size = 13),
                      xaxis = ax(x, xlog, FALSE), yaxis = ax(y, ylog, TRUE),
                      showlegend = legend, legend = list(orientation = "h", x = 0, xanchor = "left", y = 1.02, yanchor = "bottom", font = list(color = PAL$ink2)),
                      hoverlabel = list(bgcolor = "white", bordercolor = PAL$axis, font = list(family = FONT, color = PAL$ink)),
                      margin = list(l = 10, r = 10, t = 30, b = 10), plot_bgcolor = "white", paper_bgcolor = "white", ...) |>
    plotly::config(displaylogo = FALSE, modeBarButtonsToRemove = c("select2d", "lasso2d", "autoScale2d", "toggleSpikelines",
                                                                    "hoverClosestCartesian", "hoverCompareCartesian"))
}

# Readable ticks for log axes (plotly's default log ticks print bare digits such as "5 6 7 8 9")
log_axis <- function(values) { r <- range(values, na.rm = TRUE)
  v <- c(0.02, 0.03, 0.05, 0.07, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10)
  v <- v[v >= r[1] * 0.97 & v <= r[2] * 1.03]; list(type = "log", tickvals = v, ticktext = format(v, drop0trailing = TRUE, trim = TRUE)) }

# Asymmetric 95% error bars for plotly
err <- function(y, lo, hi, colour = PAL$blue) list(type = "data", symmetric = FALSE, array = hi - y, arrayminus = y - lo,
                                                  color = colour, thickness = 1.5, width = 0)

# Horizontal reference line across the plot (e.g. 1.0 for actual / expected)
ref_line <- function(y, dash = "solid") list(type = "line", xref = "paper", x0 = 0, x1 = 1, y0 = y, y1 = y,
                                              line = list(color = PAL$ink2, width = 1, dash = dash))

# Table output at its natural height (DT's default fill would give every table card a fixed height)
dt_out <- function(id) DT::DTOutput(id, fill = FALSE)

# Compact read-only table. Column names are shown as given, so pass display-ready names.
dt_table <- function(d, page = NULL) {
  DT::datatable(d, rownames = FALSE, selection = "none", class = "compact hover",
                options = list(dom = if (is.null(page)) "t" else "tp", paging = !is.null(page),
                               pageLength = if (is.null(page)) 1000 else page, ordering = FALSE, scrollX = TRUE,
                               columnDefs = list(list(className = "dt-left", targets = "_all"))))
}

kpi <- function(label, value, caption = NULL) div(class = "kpi", div(class = "kpi-label", label), div(class = "kpi-value", value),
                                                  if (!is.null(caption)) div(class = "kpi-caption", caption))
kpi_row <- function(...) div(class = "kpi-row", ...)

note <- function(...) p(class = "note", ...)

# Two-part caption used under every chart, so anyone can read it without the analyst:
#   how  = what is plotted and how to read it;  what = the conclusion we draw from it (text, or a textOutput for numbers that change)
how_note  <- function(...) div(class = "note", tags$span(class = "note-label", "How to read it: "), ...)
what_note <- function(...) div(class = "note note-what", tags$span(class = "note-label", "What it tells us: "), ...)
read_note <- function(how, what = NULL) tagList(how_note(how), if (!is.null(what)) what_note(what))

chart_card <- function(title, plot, ..., height = NULL) bslib::card(full_screen = TRUE, height = height,
                                                                    bslib::card_header(title), plot, ...)
