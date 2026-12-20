# 03_charts.R - plotly chart builders. Each takes a saved table and returns a chart; none refits anything.
library(plotly)

# Frequency by level with 95% limits, over an exposure panel (two panels, one axis each)
ch_oneway <- function(d, label) {
  avg <- sum(d$claims) / sum(d$exposure)
  hov <- sprintf("<b>%s</b><br>Frequency <b>%.3f</b> (95%%: %.3f to %.3f)<br>%s claims · %s policy-years · %s policies",
                 d$level, d$freq, d$lo, d$hi, fnum(d$claims), fnum(d$exposure), fnum(d$policies))
  p1 <- plot_ly(d, x = ~level) |>
    add_trace(y = ~freq, type = "scatter", mode = "markers", name = "Claim frequency", marker = list(color = PAL$blue, size = 9),
              error_y = err(d$freq, d$lo, d$hi), text = hov, hoverinfo = "text") |>
    add_lines(y = rep(avg, nrow(d)), name = sprintf("Portfolio average %.3f", avg), line = list(color = PAL$ink2, dash = "dash", width = 1), hoverinfo = "skip")
  p2 <- plot_ly(d, x = ~level, y = ~exposure, type = "bar", name = "Policy-years", marker = list(color = PAL$bar),
                text = hov, hoverinfo = "text", textposition = "none")
  subplot(pl_style(p1, y = "Claim frequency"), pl_style(p2, y = "Policy-years"), nrows = 2, shareX = TRUE, heights = c(0.68, 0.32),
          titleY = TRUE, margin = 0.04) |> pl_style(x = label, y = "Claim frequency") |>
    layout(yaxis2 = list(title = list(text = "Policy-years", font = list(color = PAL$ink2)), gridcolor = PAL$grid, tickfont = list(color = PAL$ink2)),
           xaxis = list(type = "category"))
}

ch_exposure_hist <- function(d) {
  d$label <- sprintf("%.2f-%.2f", d$from, d$to)
  plot_ly(d, x = ~label, y = ~records, type = "bar", marker = list(color = PAL$bar), textposition = "none",
          text = sprintf("<b>%s years</b><br>%s records", d$label, fnum(d$records)), hoverinfo = "text") |>
    pl_style(x = "Years on cover (exposure)", y = "Records", legend = FALSE) |> layout(xaxis = list(type = "category", tickangle = -45))
}

# Points with 95% limits at numeric positions, so two series can sit side by side on a category axis
dodge_points <- function(p, x, y, lo, hi, name, colour, hover, open = FALSE, symbol = "circle", ...) {
  if (length(x) == 0) return(p)
  add_trace(p, x = x, y = y, type = "scatter", mode = "markers", name = name, error_y = err(y, lo, hi, colour),
            marker = list(color = colour, size = 9, symbol = if (open) paste0(symbol, "-open") else symbol, line = list(color = colour, width = 1.5)),
            text = hover, hoverinfo = "text", ...)
}

ch_bivar_age_bm <- function(d) {
  bands <- unique(d$BMBand); ages <- unique(d$DrivAgeBand); n <- length(bands)
  panels <- lapply(seq_len(n), function(i) {
    s <- d[d$BMBand == bands[i], ]; x <- match(s$DrivAgeBand, ages); cr <- s$credible %in% c(TRUE, "TRUE")
    hov <- sprintf("<b>Driver %s, BonusMalus %s</b><br>Frequency <b>%.3f</b> (95%%: %.3f to %.3f)<br>%s claims · %s policy-years%s",
                   s$DrivAgeBand, s$BMBand, s$freq, s$lo, s$hi, fnum(s$claims), fnum(s$exposure), ifelse(cr, "", "<br><i>Thin cell: under 50 policy-years</i>"))
    plot_ly() |>
      dodge_points(x[cr], s$freq[cr], s$lo[cr], s$hi[cr], "50+ policy-years", PAL$blue, hov[cr], legendgroup = "c", showlegend = i == 1) |>
      dodge_points(x[!cr], s$freq[!cr], s$lo[!cr], s$hi[!cr], "Thin cell (under 50 policy-years)", PAL$blue, hov[!cr], open = TRUE, legendgroup = "t", showlegend = i == 2)
  })
  axes <- setNames(lapply(seq_len(n), function(i) list(tickvals = seq_along(ages), ticktext = ages, range = c(0.5, length(ages) + 0.5), showgrid = FALSE,
                                                     title = list(text = "Driver age", font = list(color = PAL$ink2)), tickfont = list(color = PAL$ink2))),
                   paste0("xaxis", c("", seq_len(n)[-1])))
  heads <- lapply(seq_len(n), function(i) list(text = paste("BonusMalus", bands[i]), x = (i - 0.5) / n, y = 1, xref = "paper", yref = "paper",
                                              xanchor = "center", yanchor = "bottom", showarrow = FALSE, font = list(color = PAL$ink2)))
  out <- subplot(panels, nrows = 1, shareY = TRUE, margin = 0.015) |> pl_style(y = "Claim frequency")
  do.call(layout, c(list(out), axes, list(annotations = heads, legend = list(y = 1.08), margin = list(t = 60))))
}

ch_vehage_brand <- function(d) {
  ages <- unique(d$VehAgeBand); groups <- unique(d$Brand); cols <- c(PAL$blue, PAL$orange); off <- c(-0.08, 0.08)
  p <- plot_ly()
  for (i in seq_along(groups)) {
    s <- d[d$Brand == groups[i], ]
    hov <- sprintf("<b>%s, vehicle age %s</b><br>Frequency <b>%.3f</b> (95%%: %.3f to %.3f)<br>%s claims · %s policy-years", s$Brand, s$VehAgeBand, s$freq, s$lo, s$hi, fnum(s$claims), fnum(s$exposure))
    p <- dodge_points(p, match(s$VehAgeBand, ages) + off[i], s$freq, s$lo, s$hi, groups[i], cols[i], hov)
  }
  pl_style(p, x = "Vehicle age", y = "Claim frequency") |> layout(xaxis = list(tickvals = seq_along(ages), ticktext = ages, range = c(0.5, length(ages) + 0.5)))
}

ch_brand_credibility <- function(d) {
  d <- d[order(d$relativity, na.last = FALSE), ]; d$x <- seq_len(nrow(d)); base <- is.na(d$relativity)
  hov <- sprintf("<b>%s</b><br>%s<br>%s claims · %s policy-years<br>Standard error %.1f%% of the frequency",
                 d$VehBrand, ifelse(base, "Reference brand", sprintf("Relativity to B12 <b>%.2f</b> (95%%: %.2f to %.2f)", d$relativity, d$rel_lo, d$rel_hi)),
                 fnum(d$claims), fnum(d$exposure), d$se_pct_of_freq)
  nb <- !base
  plot_ly() |> dodge_points(d$x[nb], d$relativity[nb], d$rel_lo[nb], d$rel_hi[nb], "Relativity to B12", PAL$blue, hov[nb]) |>
    add_trace(x = d$x[base], y = 1, type = "scatter", mode = "markers", name = "B12 (reference)", text = hov[base], hoverinfo = "text",
              marker = list(color = PAL$ink2, size = 10, symbol = "diamond")) |>
    pl_style(x = "Vehicle brand (ordered by relativity)", y = "Relativity to B12", shapes = list(ref_line(1, "dot"))) |>
    layout(xaxis = list(tickvals = d$x, ticktext = d$VehBrand))
}

ch_decision_cv <- function(d, chosen) {
  d <- d[order(-d$vs_best), ]; is_c <- d$option == chosen
  plot_ly(d, y = ~factor(option, option), x = ~vs_best, type = "bar", orientation = "h", textposition = "outside", cliponaxis = FALSE,
          marker = list(color = ifelse(is_c, PAL$blue, PAL$bar)), text = sprintf("%.1f%s", d$vs_best, ifelse(is_c, "  chosen", "")),
          textfont = list(color = PAL$ink2, size = 12), hovertext = sprintf("<b>%s</b>%s<br>%s CV deviance above the best option<br>%d parameters", d$option, ifelse(is_c, " (chosen)", ""), fnum(d$vs_best, 1), d$parameters),
          hoverinfo = "text") |> layout(xaxis = list(range = c(0, max(d$vs_best) * 1.25))) |>
    pl_style(x = "CV deviance above the best option (lower is better)", legend = FALSE) |> layout(yaxis = list(title = "", showgrid = FALSE))
}

ch_drivage_adjusted <- function(d) {
  ages <- unique(d$age); ages <- ages[order(as.numeric(sub("[-+].*", "", ages)))]; mods <- unique(d$model); off <- c(-0.1, 0.1)
  p <- plot_ly()
  for (i in seq_along(mods)) {
    s <- d[d$model == mods[i], ]
    hov <- sprintf("<b>Driver age %s</b><br>%s: relativity <b>%.2f</b> (95%%: %.2f to %.2f)", s$age, s$model, s$rel, s$lo, s$hi)
    p <- dodge_points(p, match(s$age, ages) + off[i], s$rel, s$lo, s$hi, mods[i], if (i == 1) PAL$ink2 else PAL$blue, hov)
  }
  pl_style(p, x = "Driver age", y = "Relativity (log scale)", ylog = TRUE, shapes = list(ref_line(1, "dot"))) |>
    layout(xaxis = list(tickvals = seq_along(ages), ticktext = ages, tickangle = -45), yaxis = log_axis(c(d$lo, d$hi)))
}

### Validation suite (same for every model) ----
ch_decile_lift <- function(d, accent = PAL$blue) {
  hov <- sprintf("<b>Decile %d</b><br>Actual <b>%.3f</b> · predicted %.3f<br>%s actual claims, %s predicted", d$g, d$actual_freq, d$predicted_freq, fnum(d$actual), fnum(d$predicted, 1))
  plot_ly(d, x = ~factor(g)) |>
    add_bars(y = ~actual_freq, name = "Actual frequency", marker = list(color = PAL$bar), text = hov, hoverinfo = "text", textposition = "none") |>
    add_trace(y = ~predicted_freq, type = "scatter", mode = "lines+markers", name = "Predicted frequency", line = list(color = accent, width = 2),
              marker = list(color = accent, size = 8), text = hov, hoverinfo = "text") |>
    pl_style(x = "Decile (1 = lowest predicted risk)", y = "Claim frequency") |> layout(xaxis = list(type = "category", dtick = 1))
}

ch_loss_ratio <- function(d, accent = PAL$blue) {
  hov <- sprintf("<b>Decile %d</b><br>Actual / predicted <b>%.2f</b> (95%%: %.2f to %.2f)<br>%s actual claims, %s predicted", d$g, d$ae, d$lo, d$hi, fnum(d$actual), fnum(d$predicted, 1))
  plot_ly(d, x = ~factor(g), y = ~ae, type = "bar", marker = list(color = accent), error_y = err(d$ae, d$lo, d$hi, PAL$ink2),
          text = hov, hoverinfo = "text", textposition = "none") |>
    pl_style(x = "Decile (1 = lowest predicted risk)", y = "Actual / predicted claims", legend = FALSE, shapes = list(ref_line(1))) |>
    layout(xaxis = list(type = "category", dtick = 1))
}

ch_ventiles <- function(d, accent = PAL$blue) {
  lim <- range(c(d$predicted_freq, d$lo * d$predicted_freq, d$hi * d$predicted_freq))
  hov <- sprintf("<b>Group %d of 20</b><br>Predicted %.3f · actual <b>%.3f</b><br>%s claims", d$g, d$predicted_freq, d$actual_freq, fnum(d$actual))
  plot_ly(d) |>
    add_lines(x = lim, y = lim, name = "Perfect calibration", line = list(color = PAL$ink2, dash = "dash", width = 1), hoverinfo = "skip") |>
    add_trace(x = ~predicted_freq, y = ~actual_freq, type = "scatter", mode = "markers", name = "20 equal-exposure groups",
              error_y = err(d$actual_freq, d$lo * d$predicted_freq, d$hi * d$predicted_freq, accent),
              marker = list(color = accent, size = 8), text = hov, hoverinfo = "text") |>
    pl_style(x = "Predicted frequency", y = "Actual frequency")
}

ch_lorenz <- function(d, gini, accent = PAL$blue) {
  plot_ly(d) |>
    add_lines(x = c(0, 1), y = c(0, 1), name = "No ranking power", line = list(color = PAL$ink2, dash = "dash", width = 1), hoverinfo = "skip") |>
    add_lines(x = ~x, y = ~y, name = sprintf("Model (Gini %.3f)", gini), line = list(color = accent, width = 2),
              text = sprintf("Lowest-risk %.0f%% of exposure has %.1f%% of claims", 100 * d$x, 100 * d$y), hoverinfo = "text") |>
    pl_style(x = "Share of exposure (lowest predicted risk first)", y = "Share of claims")
}

ch_qq <- function(d, accent = PAL$blue) {
  r <- range(c(d$t, d$s))
  plot_ly(d) |>
    add_lines(x = r, y = r, name = "Poisson holds", line = list(color = PAL$ink2, dash = "dash", width = 1), hoverinfo = "skip") |>
    add_trace(x = ~t, y = ~s, type = "scatter", mode = "markers", name = "Residuals", marker = list(color = accent, size = 4, opacity = 0.6),
              text = sprintf("Theoretical %.2f · residual %.2f", d$t, d$s), hoverinfo = "text") |>
    pl_style(x = "Theoretical normal quantile", y = "Residual quantile")
}

ch_residual_prediction <- function(d, accent = PAL$blue) {
  hov <- sprintf("<b>Group %d of 40</b><br>Predicted frequency %.3f<br>Actual / expected <b>%.2f</b> (95%%: %.2f to %.2f)", d$g, exp(d$lp), d$ae, d$lo, d$hi)
  plot_ly(d, x = ~exp(lp), y = ~ae, type = "scatter", mode = "markers", marker = list(color = accent, size = 7),
          error_y = err(d$ae, d$lo, d$hi, accent), text = hov, hoverinfo = "text") |>
    pl_style(x = "Predicted frequency (log scale)", y = "Actual / expected", xlog = TRUE, legend = FALSE, shapes = list(ref_line(1))) |>
    layout(xaxis = log_axis(exp(d$lp)))
}

ch_residual_variable <- function(d, accent = PAL$blue) {
  d$x <- seq_len(nrow(d)); out <- d$outside_95 %in% c(TRUE, "TRUE")
  hov <- sprintf("<b>%s</b><br>Actual / expected <b>%.2f</b> (95%%: %.2f to %.2f)<br>%s actual, %s expected claims", d$level, d$ae, d$lo, d$hi, fnum(d$actual), fnum(d$expected, 1))
  p <- plot_ly() |> dodge_points(d$x[!out], d$ae[!out], d$lo[!out], d$hi[!out], "Limits include 1", accent, hov[!out])
  if (any(out)) p <- dodge_points(p, d$x[out], d$ae[out], d$lo[out], d$hi[out], "Limits exclude 1", accent, hov[out], symbol = "square")
  pl_style(p, x = d$variable[1], y = "Actual / expected", shapes = list(ref_line(1))) |>
    layout(xaxis = list(tickvals = d$x, ticktext = d$level, tickangle = if (nrow(d) > 8) -45 else 0))
}

### Final GLM ----
ch_relativity <- function(d) {
  d$x <- seq_len(nrow(d)); base <- is.na(d$b_lo)
  hov <- sprintf("<b>%s</b><br>%s", d$level, ifelse(base, "Base level (1.00)",
                 sprintf("Multiplier <b>%.3f</b><br>Model 95%%: %.2f to %.2f<br>Bootstrap 95%%: %.2f to %.2f", d$relativity, d$q_lo, d$q_hi, d$b_lo, d$b_hi)))
  nb <- !base
  plot_ly() |>
    dodge_points(d$x[nb] - 0.08, d$relativity[nb], d$q_lo[nb], d$q_hi[nb], "Model-based 95%", PAL$ink2, hov[nb]) |>
    dodge_points(d$x[nb] + 0.08, d$relativity[nb], d$b_lo[nb], d$b_hi[nb], "Bootstrap 95% (500 refits)", PAL$blue, hov[nb]) |>
    add_trace(x = d$x[base], y = rep(1, sum(base)), type = "scatter", mode = "markers", name = "Base level", text = hov[base], hoverinfo = "text",
              marker = list(color = PAL$ink2, size = 10, symbol = "diamond")) |>
    pl_style(x = d$factor[1], y = "Multiplier (log scale)", ylog = TRUE, shapes = list(ref_line(1, "dot"))) |>
    layout(xaxis = list(tickvals = d$x, ticktext = d$level, range = c(0.5, nrow(d) + 0.5)), yaxis = log_axis(c(1, d$q_lo, d$q_hi, d$b_lo, d$b_hi)))
}

ch_bm_curve <- function(d) {
  hov <- sprintf("<b>BonusMalus %d</b><br>Final GLM <b>%.2f</b> (bootstrap 95%%: %.2f to %.2f)<br>Base GLM straight line %.2f", d$BonusMalus, d$relativity, d$lo, d$hi, d$straight_line_base_glm)
  plot_ly(d, x = ~BonusMalus) |>
    add_lines(y = ~hi, line = list(width = 0), showlegend = FALSE, hoverinfo = "skip") |>
    add_lines(y = ~lo, fill = "tonexty", fillcolor = "rgba(37,125,224,0.18)", line = list(width = 0), name = "Bootstrap 95%", hoverinfo = "skip") |>
    add_lines(y = ~straight_line_base_glm, name = "Base GLM (straight line)", line = list(color = PAL$ink2, dash = "dash", width = 1.2), hoverinfo = "skip") |>
    add_lines(y = ~relativity, name = "Final GLM", line = list(color = PAL$blue, width = 2.5), text = hov, hoverinfo = "text") |>
    pl_style(x = "BonusMalus (capped at 125)", y = "Multiplier vs BonusMalus 50") |> layout(hovermode = "x")
}

ch_exposure_curve <- function(d, power) {
  plot_ly(d, x = ~exposure) |>
    add_lines(y = ~pro_rata, name = "Strictly pro rata", line = list(color = PAL$ink2, dash = "dash", width = 1.2), hoverinfo = "skip") |>
    add_lines(y = ~fitted_share, name = sprintf("Fitted: exposure^%.2f", power), line = list(color = PAL$blue, width = 2.5),
              text = sprintf("<b>%.0f%% of a year on cover</b><br>Expected claims: %.0f%% of a full year (pro rata %.0f%%)", 100 * d$exposure, 100 * d$fitted_share, 100 * d$pro_rata),
              hoverinfo = "text") |>
    pl_style(x = "Share of the year on cover", y = "Expected claims as share of a full year") |> layout(hovermode = "x")
}

ch_price_stability <- function(d) {
  d <- d[order(d$median_cv_relative_pct), ]
  plot_ly(d, y = ~factor(group, group), x = ~median_cv_relative_pct, type = "bar", orientation = "h", marker = list(color = PAL$blue), textposition = "none",
          text = sprintf("<b>%s</b> (%s policies)<br>Median movement <b>%.1f%%</b><br>90%% of policies under %.1f%%", d$group, fnum(d$policies), d$median_cv_relative_pct, d$p90_cv_relative_pct),
          hoverinfo = "text") |>
    pl_style(x = "Median movement of relative price across refits (%)", legend = FALSE) |> layout(yaxis = list(title = "", showgrid = FALSE))
}

ch_evolution <- function(d) {
  d$row <- seq_len(nrow(d))
  one <- function(col, title, digits, better) {
    plot_ly(d, x = ~row, y = d[[col]], type = "scatter", mode = "lines+markers", line = list(color = PAL$blue, width = 2), marker = list(color = PAL$blue, size = 8),
            text = sprintf("<b>Row %d: %s</b><br>%s <b>%s</b>", d$row, d$model, title, fnum(d[[col]], digits)), hoverinfo = "text", showlegend = FALSE) |>
      pl_style(y = paste0(title, " (", better, ")")) |>
      layout(annotations = list(list(text = paste0("<b>", title, "</b> · ", better), x = 0, y = 1.04, xref = "paper", yref = "paper", xanchor = "left", yanchor = "bottom",
                                     showarrow = FALSE, font = list(color = PAL$ink2, size = 12))))
  }
  subplot(one("cv_deviance", "CV deviance", 1, "lower is better"), one("test_deviance", "Test deviance", 1, "lower is better"),
          one("test_gini", "Test Gini", 3, "higher is better"), nrows = 1, margin = 0.06) |>
    pl_style(legend = FALSE) |>
    layout(xaxis = list(dtick = 1, title = list(text = "Model Evolution row", font = list(color = PAL$ink2))),
           xaxis2 = list(dtick = 1, title = list(text = "Model Evolution row", font = list(color = PAL$ink2))),
           xaxis3 = list(dtick = 1, title = list(text = "Model Evolution row", font = list(color = PAL$ink2))),
           yaxis = list(title = ""), yaxis2 = list(title = ""), yaxis3 = list(title = ""), margin = list(t = 40))
}

# Credibility factor Z by level (one series; reference line at full credibility)
ch_credibility <- function(d, full) {
  d <- d[rev(seq_len(nrow(d))), ]
  hov <- sprintf("<b>%s</b><br>Z <b>%.2f</b><br>%s claims (full credibility at %s) · %s policy-years", d$level, d$Z, fnum(d$claims), fnum(full), fnum(d$exposure))
  plot_ly(d, y = ~factor(level, level), x = ~Z, type = "bar", orientation = "h", marker = list(color = PAL$blue),
          text = sprintf("%.2f", d$Z), textposition = "outside", cliponaxis = FALSE, textfont = list(color = PAL$ink2, size = 12),
          hovertext = hov, hoverinfo = "text") |>
    pl_style(x = "Credibility factor Z (1 = fully credible)", legend = FALSE,
             shapes = list(list(type = "line", yref = "paper", y0 = 0, y1 = 1, x0 = 1, x1 = 1, line = list(color = PAL$ink2, dash = "dot", width = 1)))) |>
    layout(xaxis = list(range = c(0, 1.12), showgrid = TRUE, gridcolor = PAL$grid), yaxis = list(title = "", showgrid = FALSE),
           bargap = 0.35)
}

# Correlation matrix as a heatmap: lower triangle, diverging red (negative) - grey (0) - blue (positive)
CORR_LABELS <- c(AreaInt = "Area (1-5)", LogDensity = "Log density", DrivAge = "Driver age", BonusMalus = "BonusMalus",
                 VehAge = "Vehicle age", VehPower = "Vehicle power", Exposure = "Exposure")
ch_correlation <- function(d, method = "spearman") {
  v <- names(CORR_LABELS); m <- matrix(NA_real_, length(v), length(v), dimnames = list(v, v))
  for (i in seq_len(nrow(d))) m[d$a[i], d$b[i]] <- m[d$b[i], d$a[i]] <- d[[method]][i]
  m[upper.tri(m, diag = TRUE)] <- NA; m <- m[-1, -ncol(m), drop = FALSE]
  xl <- unname(CORR_LABELS[colnames(m)]); yl <- unname(CORR_LABELS[rownames(m)])
  hov <- outer(yl, xl, function(a, b) paste(a, "and", b)); hov <- matrix(ifelse(is.na(m), "", sprintf("%s<br>%s correlation <b>%.2f</b>", hov, tools::toTitleCase(method), m)), nrow(m))
  cells <- which(!is.na(m), arr.ind = TRUE)
  notes <- lapply(seq_len(nrow(cells)), function(k) { r <- m[cells[k, 1], cells[k, 2]]
    list(x = xl[cells[k, 2]], y = yl[cells[k, 1]], text = sprintf("%.2f", r), showarrow = FALSE,
         font = list(size = 12, color = if (abs(r) > 0.6) "white" else PAL$ink)) })
  plot_ly(x = xl, y = yl, z = m, type = "heatmap", zmin = -1, zmax = 1, xgap = 2, ygap = 2, hovertext = hov, hoverinfo = "text",
          colorscale = list(list(0, "#dc3c3d"), list(0.25, "#f2a3a3"), list(0.5, "#efefef"), list(0.75, "#84b9f3"), list(1, "#1b64be")),
          colorbar = list(title = list(text = "r", font = list(color = PAL$ink2)), tickvals = c(-1, -0.5, 0, 0.5, 1), len = 0.8, thickness = 12, outlinewidth = 0,
                          tickfont = list(color = PAL$ink2))) |>
    pl_style(legend = FALSE) |>
    layout(annotations = notes, xaxis = list(categoryorder = "array", categoryarray = xl, tickangle = -30, showgrid = FALSE),
           yaxis = list(categoryorder = "array", categoryarray = yl, autorange = "reversed", showgrid = FALSE), plot_bgcolor = "white")
}