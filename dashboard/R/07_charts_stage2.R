# 07_charts_stage2.R - plotly chart builders for Stage 2: challenger panels, head-to-head comparison, XAI.
# Same look as 03_charts.R. Model colours are fixed by model, never by rank: Final GLM ink, GAM blue, XGBoost orange.
MODEL_COL <- c(glm_final = PAL$ink, gam = PAL$blue, xgb = PAL$orange, glm_toc = PAL$blue)
model_col <- function(slug) unname(MODEL_COL[slug])

### Model A: GAM ----
# Fitted smooth with its 95% band against the final GLM's multiplier, for one variable
ch_gam_shape <- function(d) {
  v <- d$variable[1]; d <- d[order(d$x), ]
  hov <- sprintf("<b>%s %s</b><br>GAM <b>%.2f</b> (95%%: %.2f to %.2f)<br>Final GLM %.2f", v, format(d$x, trim = TRUE), d$gam, d$lo, d$hi, d$glm)
  plot_ly(d, x = ~x) |>
    add_lines(y = ~hi, line = list(width = 0), showlegend = FALSE, hoverinfo = "skip") |>
    add_lines(y = ~lo, fill = "tonexty", fillcolor = "rgba(37,125,224,0.18)", line = list(width = 0), name = "GAM 95% band", hoverinfo = "skip") |>
    add_lines(y = ~glm, name = "Final GLM", line = list(color = PAL$ink, width = 1.8, dash = "dash", shape = if (v %in% c("Vehicle age", "Driver age", "Vehicle power")) "hv" else "linear"),
              hoverinfo = "skip") |>
    add_lines(y = ~gam, name = "GAM (Model A)", line = list(color = PAL$blue, width = 2.5), text = hov, hoverinfo = "text") |>
    pl_style(x = v, y = if (v == "Years on cover") "Share of a full year's expected claims" else "Multiplier (log scale)", ylog = v != "Years on cover") |>
    layout(hovermode = "x", yaxis = if (v == "Years on cover") list(type = "-") else log_axis(c(d$lo, d$hi, d$glm)))
}

# Tuning stages: each option's CV deviance above the best option of its stage; the chosen option in the accent colour
ch_tuning_stages <- function(d, accent = PAL$blue) {
  st <- sub("^[0-9]+\\. ", "", d$stage); d$label <- ifelse(startsWith(d$option, paste(st, "")), d$option, sprintf("%s · %s", st, d$option)); d$label <- factor(d$label, rev(d$label))
  ch <- d$chosen %in% c(TRUE, "TRUE")
  plot_ly(d, y = ~label, x = ~vs_best, type = "bar", orientation = "h", marker = list(color = ifelse(ch, accent, PAL$bar)),
          text = sprintf("%.1f%s", d$vs_best, ifelse(ch, "  chosen", "")), textposition = "outside", cliponaxis = FALSE, textfont = list(color = PAL$ink2, size = 12),
          hovertext = sprintf("<b>%s</b>%s<br>%s CV deviance above the stage's best<br>CV %s · test %s · %.1f effective parameters", d$label, ifelse(ch, " (chosen)", ""),
                              fnum(d$vs_best, 1), fnum(d$cv_deviance, 1), fnum(d$test_deviance, 1), d$edf), hoverinfo = "text") |>
    pl_style(x = "CV deviance above the best option in its stage (within 5 is a tie: simpler wins)", legend = FALSE) |>
    layout(xaxis = list(range = c(0, max(d$vs_best) * 1.2)), yaxis = list(title = "", showgrid = FALSE), bargap = 0.35)
}

### Model B: XGBoost ----
ch_xgb_tuning <- function(d, chosen) {
  d <- d[order(d$cv_deviance), ]; d$rank <- seq_len(nrow(d)); ch <- d$config == chosen
  hov <- sprintf("<b>Configuration %d</b>%s<br>CV deviance %s (%s above best)<br>depth %d · learning rate %.3f · %d trees<br>subsample %.2f · columns %.2f · min child weight %.1f · gamma %.1f",
                 d$config, ifelse(ch, " (chosen)", ""), fnum(d$cv_deviance, 1), fnum(d$vs_best, 1), d$max_depth, d$eta, d$nrounds, d$subsample, d$colsample_bytree, d$min_child_weight, d$gamma)
  plot_ly(d, x = ~rank, y = ~vs_best, type = "scatter", mode = "markers", text = hov, hoverinfo = "text",
          marker = list(color = ifelse(ch, PAL$orange, PAL$bar), size = ifelse(ch, 12, 8), line = list(color = "white", width = 1))) |>
    pl_style(x = "Configuration, best first", y = "CV deviance above the best", legend = FALSE)
}

ch_importance <- function(d, value, xlab, accent = PAL$orange, digits = 3) {
  d <- d[order(d[[value]]), ]
  plot_ly(d, y = ~factor(label, label), x = d[[value]], type = "bar", orientation = "h", marker = list(color = accent),
          text = formatC(d[[value]], format = "f", digits = digits), textposition = "outside", cliponaxis = FALSE, textfont = list(color = PAL$ink2, size = 12),
          hovertext = sprintf("<b>%s</b><br>%s <b>%s</b>", d$label, xlab, formatC(d[[value]], format = "f", digits = digits)), hoverinfo = "text") |>
    pl_style(x = xlab, legend = FALSE) |> layout(xaxis = list(range = c(0, max(d[[value]]) * 1.2)), yaxis = list(title = "", showgrid = FALSE), bargap = 0.35)
}

ch_seeds <- function(d) {
  hov <- sprintf("<b>Seed %s</b><br>CV deviance %s<br>Test deviance %s · Gini %.3f", d$seed, fnum(d$cv_deviance, 1), fnum(d$test_deviance, 1), d$test_gini)
  plot_ly(d, x = ~factor(seed), y = ~cv_deviance, type = "scatter", mode = "markers", marker = list(color = PAL$orange, size = 11), text = hov, hoverinfo = "text") |>
    pl_style(x = "Random seed", y = "CV deviance", legend = FALSE, shapes = list(ref_line(mean(d$cv_deviance), "dot"))) |> layout(xaxis = list(type = "category"), yaxis = list(tickformat = ",.0f"))
}

### Head-to-head ----
# Lorenz curves of several models on one chart
ch_lorenz_overlay <- function(slugs) {
  p <- plot_ly() |> add_lines(x = c(0, 1), y = c(0, 1), name = "No ranking power", line = list(color = PAL$ink2, dash = "dash", width = 1), hoverinfo = "skip")
  for (s in slugs) { d <- MODELS[[s]]$lorenz; m <- MODELS[[s]]$info
    p <- add_lines(p, x = d$x, y = d$y, name = sprintf("%s (Gini %.3f)", model_label(s), m$test_gini), line = list(color = model_col(s), width = 2),
                   text = sprintf("<b>%s</b><br>Lowest-risk %.0f%% of exposure has %.1f%% of claims", model_label(s), 100 * d$x, 100 * d$y), hoverinfo = "text") }
  pl_style(p, x = "Share of exposure (lowest predicted risk first)", y = "Share of claims")
}

# Actual / predicted by decile for several models, side by side
ch_ae_overlay <- function(slugs) {
  off <- seq(-0.2, 0.2, length.out = length(slugs)); p <- plot_ly()
  for (k in seq_along(slugs)) { s <- slugs[k]; d <- MODELS[[s]]$deciles
    hov <- sprintf("<b>%s, decile %d</b><br>Actual / predicted <b>%.2f</b> (95%%: %.2f to %.2f)", model_label(s), d$g, d$ae, d$lo, d$hi)
    p <- dodge_points(p, d$g + off[k], d$ae, d$lo, d$hi, model_label(s), model_col(s), hov) }
  pl_style(p, x = "Decile of each model's own prediction (1 = lowest risk)", y = "Actual / predicted claims", shapes = list(ref_line(1))) |>
    layout(xaxis = list(tickvals = 1:10, range = c(0.5, 10.5)))
}

# Predicted frequency by decile of each model's own ranking, with actual (lift overlay)
ch_lift_overlay <- function(slugs) {
  p <- plot_ly()
  for (s in slugs) { d <- MODELS[[s]]$deciles
    p <- add_trace(p, x = d$g, y = d$actual_freq, type = "scatter", mode = "lines+markers", name = model_label(s), line = list(color = model_col(s), width = 2),
                   marker = list(color = model_col(s), size = 7),
                   text = sprintf("<b>%s, decile %d</b><br>Actual frequency <b>%.3f</b><br>Predicted %.3f", model_label(s), d$g, d$actual_freq, d$predicted_freq), hoverinfo = "text") }
  pl_style(p, x = "Decile of each model's own prediction (1 = lowest risk)", y = "Actual claim frequency") |> layout(xaxis = list(tickvals = 1:10))
}

# Double lift: test policies sorted by challenger price / GLM price; each model's actual / expected in each group
ch_double_lift <- function(d, slug) {
  off <- c(-0.1, 0.1)
  hov <- function(m, ae) sprintf("<b>Group %d</b> (challenger / GLM price about %.2f)<br>%s actual / expected <b>%.2f</b><br>%s actual claims", d$g, d$ratio_mid, m, ae, fnum(d$actual))
  plot_ly() |>
    add_trace(x = d$g + off[1], y = d$ae_glm, type = "scatter", mode = "lines+markers", name = "Final GLM", line = list(color = PAL$ink, width = 1.5),
              marker = list(color = PAL$ink, size = 8), text = hov("Final GLM", d$ae_glm), hoverinfo = "text") |>
    add_trace(x = d$g + off[2], y = d$ae_challenger, type = "scatter", mode = "lines+markers", name = model_label(slug), line = list(color = model_col(slug), width = 1.5),
              marker = list(color = model_col(slug), size = 8), text = hov(model_label(slug), d$ae_challenger), hoverinfo = "text") |>
    pl_style(x = "Price-ratio group, challenger / GLM (1 = much cheaper, 10 = much dearer)", y = "Actual / expected claims", shapes = list(ref_line(1))) |>
    layout(xaxis = list(tickvals = d$g, ticktext = sprintf("%d<br>%.2f", d$g, d$ratio_mid)))
}

### XAI ----
ch_interaction_ranking <- function(d, n = 12) {
  d <- head(d, n); d$pair <- paste(d$label_a, "\u00d7", d$label_b); d <- d[rev(seq_len(nrow(d))), ]
  kinds <- c("Involves time on cover", "Two rating factors"); cols <- c(PAL$orange, PAL$blue); p <- plot_ly()
  for (k in seq_along(kinds)) { s <- d[d$kind == kinds[k], ]
    p <- add_trace(p, y = factor(s$pair, d$pair), x = s$mean_abs_interaction, type = "bar", orientation = "h", name = kinds[k], marker = list(color = cols[k]),
                   text = sprintf("<b>%s</b><br>Mean |TreeSHAP interaction| <b>%.4f</b> (about %.1f%% on the price)<br>H-statistic %.3f (absolute %.3f)",
                                  s$pair, s$mean_abs_interaction, 100 * (exp(s$mean_abs_interaction) - 1), s$H, s$H_abs), hoverinfo = "text", textposition = "none") }
  pl_style(p, x = "Average size of the interaction, log scale (0.01 is about 1% on the price)") |>
    layout(yaxis = list(title = "", showgrid = FALSE, categoryorder = "array", categoryarray = d$pair), barmode = "overlay", bargap = 0.3)
}

# Time-on-cover curves at two BonusMalus levels, one panel per model (small multiples, one axis each, shared scale)
ch_toc_curves <- function(d) {
  mods <- intersect(c("Final GLM", "XGBoost (Model B)", "Proposed GLM"), unique(d$model)); bms <- sort(unique(d$bm)); cols <- c(PAL$blue, PAL$orange)
  panels <- lapply(seq_along(mods), function(i) {
    p <- plot_ly() |> add_lines(x = c(0, 1), y = c(0, 1), name = "Strictly pro rata", line = list(color = PAL$ink2, dash = "dash", width = 1),
                                hoverinfo = "skip", legendgroup = "pr", showlegend = i == 1)
    for (k in seq_along(bms)) { s <- d[d$model == mods[i] & d$bm == bms[k], ]
      p <- add_lines(p, x = s$e, y = s$rel, name = bms[k], line = list(color = cols[k], width = 2.2), legendgroup = bms[k], showlegend = i == 1,
                     text = sprintf("<b>%s, %s</b><br>%.2f years on cover: %.0f%% of a full year's expected claims (pro rata %.0f%%)", mods[i], bms[k], s$e, 100 * s$rel, 100 * s$e),
                     hoverinfo = "text") }
    p })
  heads <- lapply(seq_along(mods), function(i) list(text = mods[i], x = (i - 0.5) / length(mods), y = 1, xref = "paper", yref = "paper", xanchor = "center",
                                                    yanchor = "bottom", showarrow = FALSE, font = list(color = PAL$ink2)))
  axes <- setNames(lapply(seq_along(mods), function(i) list(title = list(text = "Years on cover", font = list(color = PAL$ink2)), tickvals = c(0, 0.5, 1),
                                                             range = c(0, 1.02), showgrid = FALSE, tickfont = list(color = PAL$ink2))),
                   paste0("xaxis", c("", seq_along(mods)[-1])))
  out <- subplot(panels, nrows = 1, shareY = TRUE, margin = 0.025) |> pl_style(y = "Share of a full year's expected claims")
  do.call(layout, c(list(out), axes, list(annotations = heads, legend = list(y = 1.1), margin = list(t = 60))))
}

ch_evidence <- function(d) {
  bands <- unique(d$band); groups <- unique(d$group); cols <- c(PAL$blue, PAL$orange); off <- c(-0.1, 0.1); p <- plot_ly()
  for (k in seq_along(groups)) { s <- d[d$group == groups[k], ]
    hov <- sprintf("<b>%s, %s years on cover</b><br>Actual / expected <b>%.2f</b> (95%%: %.2f to %.2f)<br>%s actual, %s expected claims",
                   s$group, s$band, s$ae, s$lo, s$hi, fnum(s$actual), fnum(s$expected, 1))
    p <- dodge_points(p, match(s$band, bands) + off[k], s$ae, s$lo, s$hi, groups[k], cols[k], hov) }
  pl_style(p, x = "Years on cover", y = "Actual / expected (final GLM)", shapes = list(ref_line(1))) |>
    layout(xaxis = list(tickvals = seq_along(bands), ticktext = bands, range = c(0.5, length(bands) + 0.5)))
}

ch_bm_multipliers <- function(d) {
  mods <- c("Final GLM", "Proposed GLM", "XGBoost (Model B)"); cols <- c(PAL$ink, PAL$blue, PAL$orange); dash <- c("solid", "solid", "dot"); p <- plot_ly()
  for (k in seq_along(mods)) { s <- d[d$model == mods[k], ]
    p <- add_lines(p, x = s$bm, y = s$rel, name = mods[k], line = list(color = cols[k], width = 2.2, dash = dash[k]),
                   text = sprintf("<b>BonusMalus %d</b><br>%s multiplier <b>%.2f</b>", s$bm, mods[k], s$rel), hoverinfo = "text") }
  pl_style(p, x = "BonusMalus (capped at 125)", y = "Full-year multiplier vs BonusMalus 50 (log scale)", ylog = TRUE) |> layout(yaxis = log_axis(d$rel))
}

# Candidate GLM terms: CV deviance change against the final GLM (negative = better); the proposal in the accent colour
ch_candidates <- function(d) {
  d <- d[-1, ]; d <- d[order(-d$cv_vs_glm), ]; pr <- d$proposed %in% c(TRUE, "TRUE")
  plot_ly(d, y = ~factor(option, option), x = ~cv_vs_glm, type = "bar", orientation = "h", marker = list(color = ifelse(pr, PAL$blue, PAL$bar)),
          text = sprintf("%s%s", fsigned(d$cv_vs_glm, 1), ifelse(pr, "  proposed", "")), textposition = "outside", cliponaxis = FALSE, textfont = list(color = PAL$ink2, size = 12),
          hovertext = sprintf("<b>%s</b>%s<br>CV %s vs final GLM · better in %d of 10 folds<br>Test %s · %d parameters", d$option, ifelse(pr, " (proposed)", ""),
                              fsigned(d$cv_vs_glm, 1), d$folds_better, fsigned(d$test_vs_glm, 1), d$parameters), hoverinfo = "text") |>
    pl_style(x = "CV deviance change against the final GLM (negative is better)", legend = FALSE) |>
    layout(xaxis = list(range = c(min(d$cv_vs_glm) * 1.35, max(5, max(d$cv_vs_glm) * 1.5))), yaxis = list(title = "", showgrid = FALSE), bargap = 0.35)
}

# Interaction surface as a heatmap of multipliers: red = XGBoost charges more than the two main effects add up to, blue = less
ch_surface <- function(d) {
  a <- sort(unique(d$a_num)); b <- unique(d$b_value); bn <- tapply(d$b_num, d$b_value, `[`, 1)[b]; b <- b[order(bn)]
  z <- matrix(NA_real_, length(b), length(a)); for (r in seq_len(nrow(d))) z[match(d$b_value[r], b), match(d$a_num[r], a)] <- d$multiplier[r]
  lim <- max(abs(log(z)), na.rm = TRUE); lab <- c(BonusMalus = "BonusMalus", DrivAge = "Driver age", VehAge = "Vehicle age", Brand = "Brand")
  hov <- outer(b, a, function(y, x) sprintf("<b>%s %s, %s %s</b>", lab[d$b[1]], y, lab[d$a[1]], x))
  hov <- matrix(sprintf("%s<br>Interaction multiplier <b>%.2f</b>", hov, z), nrow(z))
  plot_ly(x = a, y = b, z = log(z), type = "heatmap", zmin = -lim, zmax = lim, xgap = 1, ygap = 1, text = hov, hoverinfo = "text",
          colorscale = list(list(0, "#1b64be"), list(0.5, "#efefef"), list(1, "#dc3c3d")),
          colorbar = list(title = list(text = "Multiplier", font = list(color = PAL$ink2)), tickvals = log(c(0.9, 0.95, 1, 1.05, 1.1)), ticktext = c("0.90", "0.95", "1.00", "1.05", "1.10"),
                          len = 0.8, thickness = 12, outlinewidth = 0, tickfont = list(color = PAL$ink2))) |>
    pl_style(x = lab[d$a[1]], y = lab[d$b[1]], legend = FALSE) |>
    layout(xaxis = list(showgrid = FALSE), yaxis = list(type = "category", categoryorder = "array", categoryarray = b, showgrid = FALSE))
}
