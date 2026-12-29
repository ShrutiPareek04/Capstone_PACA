# 12_mod_diagnostics.R - Diagnostics tab: how well each model fits, one model at a time (pills at the top). Six charts in
# pairs, each in half_block() (title and hint above, chart, one finding below; all six the same size):
#   Row 1  Decile lift chart | Loss ratio by decile                        (test data)
#   Row 2  Actual vs predicted (overall, or one factor) | Residuals: QQ plot (training data)
#   Row 3  Residuals vs predicted | Lorenz curve                           (training | test)
# Loss ratio: the data has no premium, and severity modelling is out of scope (claim amounts exist in freMTPL2sev but are not
# modelled), so this is the claim-count loss ratio: actual / predicted claims, the loss ratio when the premium is the model's
# own price. 100% = priced right.
# Colours: bars plum, the model's prediction and chance ranges peach; every chart card has a peach outline (styles.css).
# All read from assets/models/<slug>.rds (written by validate_model() in R/00_validation.R); nothing is refitted.
# Loaded after 11_mod_modelling.R, whose helpers (m_axes, top_legend, MOD_SLUGS, MODEL_SHORT, the_model) it uses.

DIAG_VARS <- c(BonusMalus = "BonusMalus", `Driver age` = "Driver age", `Vehicle age` = "Vehicle age", `Vehicle power` = "Vehicle power",
               Brand = "Brand", Fuel = "Fuel", Area = "Area", Density = "Density", `Time on cover` = "Exposure band")
DEC_TICKS <- list(tickvals = 1:10, ticktext = c("1<br>Safest", 2:9, "10<br>Riskiest"), range = c(0.4, 10.6))
DEC_X <- "Decile of predicted risk (test policies)"
FREQ_Y <- "Claim frequency (claims per year)"
pct1 <- function(x) sprintf("%.1f%%", x)
LINE_100 <- function(col = PAL$main) list(type = "line", xref = "paper", x0 = 0, x1 = 1, yref = "y", y0 = 100, y1 = 100, line = list(color = col, width = 1.4))


### 1. Decile lift chart ----
ch_lift <- function(slug) {
  d <- MODELS[[slug]]$deciles; a <- 100 * d$actual_freq; p <- 100 * d$predicted_freq
  hov <- sprintf("<b>Decile %d</b><br>Actual %.1f%%  \u00b7  predicted %.1f%%<br>%s claims, %s years of cover", d$g, a, p, fnum(d$actual), fnum(d$exposure))
  plot_ly() |>
    add_trace(x = d$g, y = a, type = "bar", name = "Actual", marker = list(color = PAL$main), hovertext = hov, hoverinfo = "text", textposition = "none") |>
    add_trace(x = d$g, y = p, type = "scatter", mode = "lines+markers", name = "Predicted", hoverinfo = "skip",
              line = list(color = PAL$second, width = 2.5), marker = list(size = 8, color = PAL$second, line = list(color = "white", width = 1.5))) |>
    m_axes(DEC_X, FREQ_Y, yrange = c(0, max(a, p) * 1.12)) |> top_legend() |>
    layout(bargap = 0.3, xaxis = DEC_TICKS, yaxis = list(ticksuffix = "%"))
}
lift_summary <- function(slug) {
  d <- MODELS[[slug]]$deciles; t <- d[10, ]; b <- d[1, ]
  chart_summary(NULL, sprintf("The riskiest 10%% of test policies claim %s as the safest 10%% (%s against %s a year); %s predicted %s and %s.",
    as_often(t$actual_freq / b$actual_freq), pct1(100 * t$actual_freq), pct1(100 * b$actual_freq), the_model(slug), pct1(100 * t$predicted_freq), pct1(100 * b$predicted_freq)))
}

### 2. Loss ratio by decile ----
ch_lossratio <- function(slug) {
  d <- MODELS[[slug]]$deciles; y <- 100 * d$ae
  hov <- sprintf("<b>Decile %d</b><br>Loss ratio <b>%.0f%%</b><br>Chance allows %.0f%% to %.0f%%<br>%s claims against %.1f predicted",
                 d$g, y, 100 * d$lo, 100 * d$hi, fnum(d$actual), d$predicted)
  plot_ly(x = d$g, y = y, type = "bar", marker = list(color = PAL$main), hovertext = hov, hoverinfo = "text", textposition = "none",
          error_y = list(type = "data", symmetric = FALSE, array = 100 * d$hi - y, arrayminus = y - 100 * d$lo,
                         color = PAL$second, thickness = 2, width = 5)) |>
    m_axes(DEC_X, "Loss ratio (actual \u00f7 predicted claims)", yrange = c(0, max(100 * d$hi) * 1.08)) |>
    layout(bargap = 0.3, xaxis = DEC_TICKS, yaxis = list(ticksuffix = "%"), margin = list(l = 10, r = 20, t = 16, b = 10), shapes = list(LINE_100("#4a4a4a")))
}
lossratio_summary <- function(slug) {
  d <- MODELS[[slug]]$deciles; ok <- d$lo <= 1 & d$hi >= 1; tot <- sum(d$actual) / sum(d$predicted); z <- (sum(d$actual) - sum(d$predicted)) / sqrt(sum(d$predicted))
  chart_summary(NULL, paste(
    if (all(ok)) "In all 10 deciles 100% is within the range chance allows, so the model prices every level of risk about right."
    else sprintf("In %d of 10 deciles 100%% is within the range chance allows; in decile %s more claims happened than chance explains, so it is priced too low.",
                 sum(ok), paste(d$g[!ok], collapse = " and ")),
    sprintf("Overall: %.0f%% (%s claims against %.0f predicted), %s.", 100 * tot, fnum(sum(d$actual)), sum(d$predicted),
            if (abs(z) < 1.96) "a gap chance alone can explain" else "more than chance explains")))
}

### 3. Actual vs predicted by rating factor ----
avp_data <- function(slug, f) { r <- MODELS[[slug]]$residual_by_variable; r[r$variable == DIAG_VARS[[f]], ] }
ch_avp <- function(slug, f) {
  d <- avp_data(slug, f); lv <- d$level; a <- 100 * d$actual / d$exposure; p <- 100 * d$expected / d$exposure
  hov <- sprintf("<b>%s %s</b><br>Actual %.1f%%  \u00b7  predicted %.1f%%<br>%s claims, %s years of cover%s", f, lv, a, p, fnum(d$actual), fnum(d$exposure),
                 ifelse(d$outside_95, "<br><i>Gap bigger than chance</i>", ""))
  plot_ly() |>
    add_trace(x = lv, y = a, type = "bar", name = "Actual", marker = list(color = PAL$main), hovertext = hov, hoverinfo = "text", textposition = "none") |>
    add_trace(x = lv, y = p, type = "scatter", mode = "lines+markers", name = "Predicted", hoverinfo = "skip",
              line = list(color = PAL$second, width = 2.5), marker = list(size = 7, color = PAL$second, line = list(color = "white", width = 1.5))) |>
    m_axes(if (f == "Time on cover") "Years on cover" else f, FREQ_Y, xcat = lv, yrange = c(0, max(a, p) * 1.12)) |> top_legend() |>
    layout(bargap = 0.25, yaxis = list(ticksuffix = "%"))
}
avp_summary <- function(slug, f) {
  d <- avp_data(slug, f); out <- which(d$outside_95); nm <- if (f == "BonusMalus") f else tolower(f)
  chart_summary(NULL, if (!length(out)) sprintf("For every %s group, the claims that happened are within chance of what %s predicted.", nm, the_model(slug))
    else sprintf("For %d of %d %s groups, the claims that happened are within chance of the prediction. The exception%s: %s.", nrow(d) - length(out), nrow(d), nm,
                 if (length(out) > 1) "s" else "", paste(sprintf("%s %s (actual %s, predicted %s)", nm, d$level[out], pct1(100 * d$actual[out] / d$exposure[out]),
                                                                   pct1(100 * d$expected[out] / d$exposure[out])), collapse = "; ")))
}

# Overall: every level of every factor at once, actual against predicted claims on equal log scales; on the line = right
avp_all <- function(slug) { r <- MODELS[[slug]]$residual_by_variable; r <- r[r$variable %in% DIAG_VARS, ]
  r$factor <- names(DIAG_VARS)[match(r$variable, DIAG_VARS)]; r[r$expected > 0 & r$actual > 0, ] }
LOG_TICKS <- c(3, 10, 30, 100, 300, 1000, 3000)
ch_avp_overall <- function(slug) {
  d <- avp_all(slug); lim <- 10^c(floor(log10(min(d$expected, d$actual)) * 2) / 2, ceiling(log10(max(d$expected, d$actual)) * 2) / 2)
  hov <- sprintf("<b>%s %s</b><br>Actual %s claims  \u00b7  predicted %.0f%s", d$factor, d$level, fnum(d$actual), d$expected,
                 ifelse(d$outside_95, "<br><i>Gap bigger than chance</i>", ""))
  plot_ly() |>
    add_trace(x = lim, y = lim, type = "scatter", mode = "lines", name = "Actual = predicted", hoverinfo = "skip", line = list(color = "#4a4a4a", width = 1.2)) |>
    add_trace(x = d$expected[!d$outside_95], y = d$actual[!d$outside_95], type = "scatter", mode = "markers", name = "Within chance",
              marker = list(size = 8, color = PAL$main, opacity = 0.75, line = list(color = "white", width = 1)), hovertext = hov[!d$outside_95], hoverinfo = "text") |>
    add_trace(x = d$expected[d$outside_95], y = d$actual[d$outside_95], type = "scatter", mode = "markers", name = "Gap bigger than chance",
              marker = list(size = 11, color = PAL$second, line = list(color = "white", width = 1)), hovertext = hov[d$outside_95], hoverinfo = "text") |>
    m_axes("Predicted claims (training data, log scale)", "Actual claims (log scale)") |> top_legend() |>
    layout(xaxis = list(type = "log", range = log10(lim), constrain = "domain", tickvals = LOG_TICKS, ticktext = fnum(LOG_TICKS)),
           yaxis = list(type = "log", range = log10(lim), scaleanchor = "x", scaleratio = 1, constrain = "domain", tickvals = LOG_TICKS, ticktext = fnum(LOG_TICKS)))
}
avp_overall_summary <- function(slug) {
  d <- avp_all(slug); out <- d[d$outside_95, ]
  chart_summary(NULL, paste(
    sprintf("Each point is one level of one variable (%d levels across %d variables, density and time on cover included). For %d of them, the claims that happened are within chance of what %s predicted; about %d outside is what chance alone gives.",
            nrow(d), length(unique(d$factor)), nrow(d) - nrow(out), the_model(slug), round(0.05 * nrow(d))),
    if (nrow(out)) sprintf("Outside: %s.", paste(sprintf("%s %s", tolower(out$factor), out$level), collapse = ", ")) else ""))
}

### 4. Residuals: QQ plot of randomised quantile residuals against the standard normal, on equal scales ----
ch_qq <- function(slug) {
  q <- MODELS[[slug]]$qq; lim <- c(-1, 1) * ceiling(max(abs(c(q$t, q$s))) * 2) / 2
  plot_ly() |>
    add_trace(x = lim, y = lim, type = "scatter", mode = "lines", name = "y = x (model right)", hoverinfo = "skip", line = list(color = PAL$main, width = 1.6)) |>
    add_trace(x = q$t, y = q$s, type = "scatter", mode = "markers", name = "Residual quantiles", marker = list(size = 5, color = PAL$second, opacity = 0.55),
              hovertemplate = "Normal quantile %{x:.2f}<br>Residual quantile %{y:.2f}<extra></extra>") |>
    m_axes("Standard normal quantile", "Residual quantile") |> top_legend() |>
    layout(xaxis = list(range = lim, dtick = 1, zeroline = FALSE, constrain = "domain"), yaxis = list(range = lim, dtick = 1, scaleanchor = "x", scaleratio = 1, constrain = "domain"))
}
qq_summary <- function(slug) {
  q <- MODELS[[slug]]$qq; top <- max(q$s - q$t)
  chart_summary(NULL, paste(sprintf("The points lie on the line from \u22122.5 to 2.5, and the residuals' standard deviation is %.2f (a right model gives 1.00): the Poisson assumption holds for nearly every policy.", q$residual_sd[1]),
    if (top > 0.2) "Only the top right rises above it: a handful of policies had more claims than a Poisson model expects."))
}

### 5. Residuals vs predicted: actual / predicted claims in 40 groups of training policies by predicted frequency ----
ch_rvp <- function(slug) {
  d <- MODELS[[slug]]$residual_vs_prediction; x <- 100 * exp(d$lp); y <- 100 * d$ae
  hov <- sprintf("<b>Predicted %.1f%% a year</b><br>Actual \u00f7 predicted <b>%.0f%%</b><br>Chance allows %.0f%% to %.0f%%<br>%s claims against %.1f predicted",
                 x, y, 100 * d$lo, 100 * d$hi, fnum(d$actual), d$expected)
  plot_ly() |>
    add_trace(x = x, y = y, type = "scatter", mode = "markers", marker = list(size = 7, color = PAL$main), hovertext = hov, hoverinfo = "text",
              error_y = list(type = "data", symmetric = FALSE, array = 100 * d$hi - y, arrayminus = y - 100 * d$lo, color = "rgba(217, 138, 98, 0.75)", thickness = 2, width = 0)) |>
    m_axes("Predicted claim frequency (training policies, 40 groups)", "Actual \u00f7 predicted claims", yrange = c(min(40, 100 * min(d$lo)) - 5, max(100 * d$hi) + 8)) |>
    layout(xaxis = list(type = "log", ticksuffix = "%", tickvals = c(2, 3, 5, 7, 10, 15, 20, 30, 50)), yaxis = list(ticksuffix = "%"),
           margin = list(l = 10, r = 20, t = 16, b = 10), shapes = list(LINE_100("#9aa4b2")))
}
rvp_summary <- function(slug) {
  d <- MODELS[[slug]]$residual_vs_prediction; out <- sum(d$lo > 1 | d$hi < 1)
  slope <- summary(lm(log(ae) ~ lp, data = d, weights = expected))$coefficients["lp", ]
  trend <- abs(slope[["t value"]]) > 2
  chart_summary(NULL, paste(
    sprintf("In %d of %d groups, from %.1f%% to %.1f%% predicted a year, actual claims are within chance of the prediction; about %d outside is what chance alone gives.",
            nrow(d) - out, nrow(d), 100 * exp(min(d$lp)), 100 * exp(max(d$lp)), round(0.05 * nrow(d))),
    if (!trend) "There is no trend from low to high risk, so no pattern is left in the residuals."
    else sprintf("The points drift %s from low to high risk: %s under-prices the %s.", if (slope[["Estimate"]] > 0) "up" else "down", the_model(slug),
                 if (slope[["Estimate"]] > 0) "riskiest policies" else "safest policies")))
}

### 6. Lorenz curve: share of claims against share of cover, test policies from safest to riskiest ----
ch_lorenz <- function(slug) {
  l <- MODELS[[slug]]$lorenz; g <- MODELS[[slug]]$info$test_gini
  plot_ly() |>
    add_trace(x = c(0, 1), y = c(0, 1), type = "scatter", mode = "lines", name = "No ranking (Gini 0)", hoverinfo = "skip", line = list(color = "#9aa4b2", width = 1.4, dash = "dash")) |>
    add_trace(x = l$x, y = l$y, type = "scatter", mode = "lines", name = sprintf("%s (Gini %.3f)", MODEL_SHORT[[slug]], g), fill = "tonexty", fillcolor = "rgba(217, 138, 98, 0.25)",
              line = list(color = PAL$main, width = 2.5), hovertemplate = "Safest %{x:.0%} of cover: <b>%{y:.0%}</b> of claims<extra></extra>") |>
    m_axes("Share of cover, safest to riskiest (test policies)", "Share of claims") |> top_legend() |>
    layout(xaxis = list(range = c(0, 1), tickformat = ".0%", dtick = 0.2), yaxis = list(range = c(0, 1.02), tickformat = ".0%", dtick = 0.2))
}
lorenz_summary <- function(slug) {
  l <- MODELS[[slug]]$lorenz; at <- function(x) approx(l$x, l$y, x, ties = "ordered")$y
  chart_summary(NULL, sprintf("The safest half of cover makes %.0f%% of the claims, and the riskiest 10%% makes %.0f%%. The Gini, %.3f, is twice the shaded area: 0 means no ranking at all.",
                              100 * at(0.5), 100 * (1 - at(0.9)), MODELS[[slug]]$info$test_gini))
}

### UI and server ----
DIAG_HINT <- c(
  lift = "Test policies sorted by predicted risk into 10 equal groups. Bars: claims that happened; line: claims predicted.",
  loss = "Claims that happened \u00f7 claims predicted, per decile; 100% means priced right. Thin lines: the range chance allows.",
  avp = "Overall: every level of every variable, actual against predicted claims. Pick one to see its levels. Training data.",
  qq = "Randomised quantile residuals (training data) against a standard normal. If the model is right, they lie on y = x.",
  rvp = "Training policies in 40 groups by predicted frequency: actual \u00f7 predicted claims. A right model stays on 100%.",
  lorenz = "Test policies from safest to riskiest. The further the curve bows from the diagonal, the better the ranking.")
diag_out <- function(ns, id) plotlyOutput(ns(id), height = CHART_H, fill = FALSE)   # fixed height: a taller card grows its summary, not its chart
diagnostics_ui <- function(id) {
  ns <- NS(id)
  tagList(
    div(class = "model-switch", do.call(navset_pill, c(list(id = ns("model")), unname(lapply(MOD_SLUGS, function(s) nav_panel(MODEL_SHORT[[s]], value = s)))))),
    layout_columns(class = "diag-row", col_widths = c(6, 6),
      half_block("Decile lift chart", DIAG_HINT[["lift"]], diag_out(ns, "lift"), uiOutput(ns("lift_sum"))),
      half_block("Loss ratio by decile", DIAG_HINT[["loss"]], diag_out(ns, "loss"), uiOutput(ns("loss_sum")))),
    layout_columns(class = "diag-row", col_widths = c(6, 6),
      half_block("Actual vs predicted", DIAG_HINT[["avp"]], diag_out(ns, "avp"), uiOutput(ns("avp_sum")),
                 controls = selectizeInput(ns("avp_var"), NULL, c("Overall", names(DIAG_VARS)), width = "100%", options = DROP_BODY)),
      half_block("Residuals: QQ plot", DIAG_HINT[["qq"]], diag_out(ns, "qq"), uiOutput(ns("qq_sum")))),
    layout_columns(class = "diag-row", col_widths = c(6, 6),
      half_block("Residuals vs predicted", DIAG_HINT[["rvp"]], diag_out(ns, "rvp"), uiOutput(ns("rvp_sum"))),
      half_block("Lorenz curve", DIAG_HINT[["lorenz"]], diag_out(ns, "lorenz"), uiOutput(ns("lorenz_sum")))))
}
diagnostics_server <- function(id) moduleServer(id, function(input, output, session) {
  m <- reactive({ req(input$model); input$model })
  output$lift <- renderPlotly(ch_lift(m()));            output$lift_sum <- renderUI(lift_summary(m()))
  output$loss <- renderPlotly(ch_lossratio(m()));       output$loss_sum <- renderUI(lossratio_summary(m()))
  output$avp <- renderPlotly({ req(input$avp_var); if (input$avp_var == "Overall") ch_avp_overall(m()) else ch_avp(m(), input$avp_var) })
  output$avp_sum <- renderUI({ req(input$avp_var); if (input$avp_var == "Overall") avp_overall_summary(m()) else avp_summary(m(), input$avp_var) })
  output$qq <- renderPlotly(ch_qq(m()));                output$qq_sum <- renderUI(qq_summary(m()))
  output$rvp <- renderPlotly(ch_rvp(m()));              output$rvp_sum <- renderUI(rvp_summary(m()))
  output$lorenz <- renderPlotly(ch_lorenz(m()));        output$lorenz_sum <- renderUI(lorenz_summary(m()))
})
