# 09_mod_xai.R - Explainable AI tab, two sub-tabs:
#   Global XAI (how each model works overall), five charts:
#     One model switch at the top drives the page. Every model: the two SHAP charts, then claims over the year.
#     XGBoost and IBLM only: 3D interaction (for the picked model) | top interactions, between the two (the GLM and the
#     GAM have no interactions). The proposed GLM change is in the memo and report only: the dashboard shows final
#     results (user, 2026-12-28).
#     SHAP beeswarms, training and test policies side by side: if a model learned real patterns, the picture on
#       policies it never saw looks the same
#     3D interaction: the picked tree model's claim frequency by BonusMalus and driver age
#     Top interactions: TreeSHAP interaction ranking, XGBoost and IBLM
#     Claims over the year: every model (full width); its finding sits in the left panel under the
#       hint, as the chart has no controls there
#   Local XAI (one policy): pick one of seven test policies (chosen by fixed rules in R/27_xai_test_and_local.R) and
#     compare every model's full-year prediction for it; below, "Factor contributions": each factor's exact Shapley share
#     of that prediction in one chosen model (step 27, section 3).
# Charts in pairs use half_block (01_utils.R), single charts chart_block; one finding below each.
# Plain words on screen: BonusMalus 50 = "best record", above 50 = "weaker record".
# Numbers come from assets/stage2.rds (steps 19, 19c, 19d, 20, 26 and 27). Functions from 11_mod_modelling.R (the_model, CMP_COL)
# are used at run time only, since this file is loaded first.
XAI <- STAGE2$xai
XAI_TOP <- XAI$ranking[1, ]
XAI_SLUGS <- c(GLM = FINAL_SLUG, GAM = "gam", XGBoost = "xgb", IBLM = "iblm")
XAI_MODELS <- c(GLM = "Final GLM", GAM = "GAM", XGBoost = "XGBoost (Model B)", IBLM = "IBLM")
XAI_BM_COL <- c(`BonusMalus 50` = PAL$main, `BonusMalus 75` = PAL$second)   # best record plum, weaker record peach
XAI_BM_LAB <- c(`BonusMalus 50` = "Best record (50)", `BonusMalus 75` = "Weaker record (75)")
xai_pct <- function(m) 100 * (exp(m) - 1)                    # log-scale effect -> % on the price
xai_half <- function(model, bm) { s <- XAI$toc_curves[XAI$toc_curves$model == model & XAI$toc_curves$bm == bm, ]; approx(s$e, s$rel, 0.5)$y }
xai_ae <- function(floor, band) { e <- XAI$evidence; e[grepl(if (floor) "bonus floor" else "above", e$group) & e$band == band, ] }
spct <- function(x, d = 0) sub("^-", "\u2212", sprintf(paste0("%+.", d, "f%%"), x))   # signed percent with a true minus
pct0 <- function(x) sprintf("%.0f%%", 100 * x)
xai_lc <- function(v) if (v == "BonusMalus") v else tolower(v)
model_pills <- function(id, selected = "xgb", slugs = XAI_SLUGS) div(class = "pill-row", radioButtons(id, NULL, setNames(unname(slugs), names(slugs)), selected = selected, inline = TRUE))

### SHAP beeswarm: one dot per policy and variable, training and test policies ----
# Dots are spread vertically where they pile up (a beeswarm), so the thickness of a row shows how many policies share an effect.
# Both charts list the variables in the training order, so the two can be read row against row.
shap_data <- function(data) if (data == "test") XAI$shap_test else XAI$shap
shap_model <- function(slug, data, lv = NULL) {
  d <- shap_data(data); d <- d[d$model == slug, ]; imp <- sort(tapply(abs(d$phi), d$variable, mean), decreasing = TRUE)
  if (is.null(lv)) lv <- names(imp)
  d$row <- length(lv) - match(d$variable, lv) + 1; d$off <- 0
  for (v in lv) { k <- which(d$variable == v); b <- cut(d$phi[k], 80, labels = FALSE); r <- ave(seq_along(k), b, FUN = seq_along)
    d$off[k] <- ifelse(r %% 2 == 0, 1, -1) * floor(r / 2) }
  d$y <- d$row + 0.4 * d$off / max(1, abs(d$off)); d$pct <- xai_pct(d$phi)
  list(d = d, lv = lv, imp = imp)
}
SHAP_CACHE <- list()
for (s in unname(XAI_SLUGS)) { tr <- shap_model(s, "train"); SHAP_CACHE[[paste(s, "train")]] <- tr; SHAP_CACHE[[paste(s, "test")]] <- shap_model(s, "test", tr$lv) }
SHAP_RANGE <- lapply(setNames(unname(XAI_SLUGS), unname(XAI_SLUGS)), function(s) range(c(SHAP_CACHE[[paste(s, "train")]]$d$phi, SHAP_CACHE[[paste(s, "test")]]$d$phi)))
# 8,000 dots per chart, so the payload is kept small (it was 1.5 MB, and a model switch sends two charts): positions rounded
# to well below a pixel, one shared hover template instead of a sentence per dot, and plotly's unbuilt copy of the data
# (attrs), which the browser never uses, dropped. The chart looks and hovers exactly as before.
ch_shap <- function(slug, data = "train") {
  s <- SHAP_CACHE[[paste(slug, data)]]; d <- s$d; lv <- s$lv; br <- is.na(d$colour)
  lab <- paste(d$variable, d$value); pc <- spct(d$pct); x <- round(d$phi, 4); y <- round(d$y, 3)
  hov <- "<b>%{text}</b><br>%{customdata} on this policy's claim frequency<extra></extra>"
  tk <- c(0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 3, 4); tv <- log(tk); r <- SHAP_RANGE[[slug]]; keep <- tv >= r[1] - 0.05 & tv <= r[2] + 0.05
  p <- plot_ly() |>
    add_trace(x = x[!br], y = y[!br], type = "scattergl", mode = "markers", text = lab[!br], customdata = pc[!br], hovertemplate = hov, name = "Policies",
              marker = list(size = 4.5, opacity = 0.8, color = round(d$colour[!br], 3), cmin = 0, cmax = 1, colorscale = list(c(0, PAL$second), c(1, PAL$main)),
                            colorbar = list(orientation = "v", x = 1.01, xanchor = "left", y = 0.5, yanchor = "middle", len = 0.7, thickness = 10, outlinewidth = 0,
                                            tickvals = c(0, 1), ticktext = c("Low<br>value", "High<br>value"), tickfont = list(size = 10)))) |>
    add_trace(x = x[br], y = y[br], type = "scattergl", mode = "markers", text = lab[br], customdata = pc[br], hovertemplate = hov, name = "Brand",
              marker = list(size = 4.5, opacity = 0.6, color = "#9a9a9a")) |>
    eda_style() |>
    layout(margin = list(l = 10, r = 10, t = 16, b = 10),
           xaxis = list(title = list(text = "Effect on the predicted claim frequency", standoff = 10), tickvals = tv[keep],
                        ticktext = ifelse(tk[keep] == 1, "0%", spct(100 * (tk[keep] - 1))), range = r + c(-0.05, 0.05),
                        showgrid = FALSE, zeroline = TRUE, zerolinecolor = "#9a9a9a", zerolinewidth = 1, ticks = "", tickfont = list(size = 10)),
           yaxis = list(tickvals = length(lv):1, ticktext = paste0(lv, "  "), range = c(0.4, length(lv) + 0.6), showgrid = FALSE, zeroline = FALSE,
                        ticks = "", tickfont = list(size = 11, color = PAL$ink), fixedrange = TRUE))
  p <- plotly_build(p); p$x$attrs <- NULL
  p$x$data <- lapply(p$x$data, function(t) { if (length(t$hovertemplate) > 1) t$hovertemplate <- t$hovertemplate[[1]]; t })  # one, not one per dot
  p
}
shap_summary <- function(slug) {
  s <- SHAP_CACHE[[paste(slug, "train")]]; p <- xai_pct(s$imp); lv <- s$lv; d <- s$d[s$d$variable == lv[1], ]
  top2 <- vapply(unname(XAI_SLUGS), function(x) paste(SHAP_CACHE[[paste(x, "train")]]$lv[1:2], collapse = "|"), "")
  chart_summary(NULL, paste(
    sprintf("In %s, %s moves the predicted claim frequency the most (about %.0f%% for a typical policy), then %s (%.0f%%) and %s (%.0f%%).",
            the_model(slug), lv[1], p[1], xai_lc(lv[2]), p[2], xai_lc(lv[3]), p[3]),
    sprintf("Plum dots (high %s) sit on the %s: a higher value means %s claims.", xai_lc(lv[1]), if (cor(d$colour, d$phi) > 0) "right" else "left",
            if (cor(d$colour, d$phi) > 0) "more" else "fewer"),
    if (length(unique(top2)) == 1) sprintf("All four models agree on the top two.")))
}
shap_test_summary <- function(slug) {
  a <- SHAP_CACHE[[paste(slug, "train")]]; b <- SHAP_CACHE[[paste(slug, "test")]]; ob <- names(b$imp)
  same3 <- identical(a$lv[1:3], ob[1:3]); k <- a$lv[1]
  chart_summary(NULL, paste(
    sprintf("On 1,000 policies %s never saw, %s.", the_model(slug),
            if (same3) sprintf("the top three are the same: %s, %s and %s", xai_lc(ob[1]), xai_lc(ob[2]), xai_lc(ob[3]))
            else sprintf("the order shifts a little: %s, %s and %s at the top", xai_lc(ob[1]), xai_lc(ob[2]), xai_lc(ob[3]))),
    sprintf("%s moves a typical policy by about %.0f%% here, against %.0f%% in training%s", k, xai_pct(b$imp[[k]]), xai_pct(a$imp[[k]]),
            if (abs(b$imp[[k]] / a$imp[[k]] - 1) < 0.25 && same3) ", so what the model learned carries over to new policies." else ".")))
}
### 3D interaction: claim frequency by BonusMalus and driver age, XGBoost or IBLM (one z scale for both) ----
TREE_SLUGS <- XAI_SLUGS[c("XGBoost", "IBLM")]   # the models that have interactions
SURF_ZMAX <- 100 * max(XAI$surface3d$freq[XAI$surface3d$model %in% TREE_SLUGS]) * 1.05
surf_z <- function(slug) { d <- XAI$surface3d[XAI$surface3d$model == slug, ]; tapply(100 * d$freq, list(d$bm, d$age), mean) }
ch_surface <- function(slug) {
  z <- surf_z(slug)
  plot_ly(x = as.numeric(colnames(z)), y = as.numeric(rownames(z)), z = z, type = "surface", showscale = FALSE,
          colorscale = list(c(0, "#fbe6da"), c(0.2, PAL$second), c(0.55, PAL$main), c(1, PAL$deep)), cmin = 0, cmax = SURF_ZMAX,
          hovertemplate = "Driver age %{x}, BonusMalus %{y}<br><b>%{z:.1f}%</b> claim frequency<extra></extra>",
          contours = list(z = list(show = FALSE))) |>
    layout(font = list(family = FONT, color = PAL$ink2, size = 11), paper_bgcolor = "white", margin = list(l = 0, r = 0, t = 0, b = 0),
           hoverlabel = list(bgcolor = "#191919", bordercolor = "#191919", font = list(family = FONT, color = "white", size = 12)),
           scene = list(xaxis = list(title = "Driver age", gridcolor = "#e7e7e7"), yaxis = list(title = "BonusMalus", gridcolor = "#e7e7e7"),
                        zaxis = list(title = "Claim frequency", ticksuffix = "%", range = c(0, SURF_ZMAX), gridcolor = "#e7e7e7"),
                        camera = list(eye = list(x = 1.55, y = -1.55, z = 0.85)), aspectratio = list(x = 1.3, y = 1.1, z = 0.7))) |>
    config(displayModeBar = FALSE)
}
surface_summary <- function(slug) {
  z <- surf_z(slug)
  chart_summary(NULL, paste(
    sprintf("A 45-year-old with the best record: %.1f claims per 100 drivers a year in %s. At BonusMalus 125 and age 18: %.1f.",
            z["50", "45"], the_model(slug), z["125", "18"]),
    "The BonusMalus curve changes shape with age because trees combine factors. In the GLM and the GAM it keeps one shape at every age, only scaled up or down."))
}

### Top interactions: XGBoost and IBLM ----
xai_inter_data <- function(n = 8) {
  x <- XAI$ranking[, c("a", "b", "pair", "mean_abs_interaction")]; i <- XAI$iblm_interactions; key <- function(a, b) paste(pmin(a, b), pmax(a, b))
  x$iblm <- i$mean_abs_interaction[match(key(x$a, x$b), key(i$a, i$b))]
  x <- head(x[order(-pmax(x$mean_abs_interaction, x$iblm, na.rm = TRUE)), ], n)
  x$label <- paste0(sub(" \u00d7 ([A-Z][a-z])", " \u00d7 \\L\\1", x$pair, perl = TRUE), "  "); x
}
ch_xai_rank <- function() {
  d <- xai_inter_data(); d <- d[rev(seq_len(nrow(d))), ]; lab <- d$label
  tr <- function(p, y, nm, col) add_trace(p, x = xai_pct(y), y = lab, type = "bar", orientation = "h", name = nm, marker = list(color = col),
    text = sprintf("%.1f%%", xai_pct(y)), textposition = "outside", textfont = list(size = 11, color = PAL$ink), cliponaxis = FALSE,
    hovertext = sprintf("<b>%s</b><br>%s: together they move a typical price by about %.1f%%", trimws(lab), nm, xai_pct(y)), hoverinfo = "text")
  plot_ly() |> tr(d$iblm, "IBLM", CMP_COL[["iblm"]]) |> tr(d$mean_abs_interaction, "XGBoost", CMP_COL[["xgb"]]) |>
    eda_style() |> top_legend() |>
    layout(barmode = "group", bargap = 0.25, margin = list(l = 10, r = 40, t = 36, b = 10), legend = list(traceorder = "reversed"),
           xaxis = list(range = c(0, max(xai_pct(c(d$mean_abs_interaction, d$iblm)), na.rm = TRUE) * 1.15), visible = FALSE, fixedrange = TRUE),
           yaxis = list(type = "category", categoryorder = "array", categoryarray = lab, showgrid = FALSE, ticks = "", tickfont = list(size = 12, color = PAL$ink), fixedrange = TRUE))
}
xai_rank_summary <- function() {
  x <- XAI$ranking; i <- XAI$iblm_interactions; h1 <- XAI$h_all[XAI$h_all$a == XAI_TOP$a & XAI$h_all$b == XAI_TOP$b, ]; bt <- XAI$bootstrap
  same <- setequal(c(i$a[1], i$b[1]), c(XAI_TOP$a, XAI_TOP$b))
  chart_summary(NULL, paste(
    sprintf("%s BonusMalus \u00d7 time on cover first: together they move a typical price by about %.0f%% in XGBoost (%s its next pair) and %.0f%% in IBLM.",
            if (same) "Both tree models put" else "XGBoost puts", xai_pct(x$mean_abs_interaction[1]), much_word(x$mean_abs_interaction[1] / x$mean_abs_interaction[2]),
            xai_pct(i$mean_abs_interaction[match(TRUE, (i$a == XAI_TOP$a & i$b == XAI_TOP$b) | (i$a == XAI_TOP$b & i$b == XAI_TOP$a))])),
    sprintf("In XGBoost it %s and in %d of %d refits on resampled data, so it is not a fluke.",
            if (h1$rank_h_abs == 1) "also comes first by a second method" else "ranks high by a second method too", sum(bt$bm_time_on_cover_rank_all == 1), nrow(bt)),
    "The GLM and the GAM have no interactions by design: each factor acts on its own."))
}

### Claims over the year, every model side by side ----
ch_xai_toc <- function() {
  ann <- list(); nm <- names(XAI_MODELS); np <- length(XAI_MODELS); lab_panel <- which(nm == "XGBoost")
  panels <- lapply(seq_along(XAI_MODELS), function(i) {
    d <- XAI$toc_curves[XAI$toc_curves$model == XAI_MODELS[[i]], ]
    p <- plot_ly() |> add_trace(x = c(0, 12), y = c(0, 1), type = "scatter", mode = "lines", line = list(color = "#a3acb9", width = 1.2, dash = "dash"), hoverinfo = "skip")
    for (b in names(XAI_BM_COL)) { s <- d[d$bm == b, ]; s <- s[order(s$e), ]; col <- XAI_BM_COL[[b]]
      p <- p |>
        add_trace(x = 12 * s$e, y = s$rel, type = "scatter", mode = "lines", line = list(color = col, width = 2.2),
                  hovertemplate = paste0(nm[i], ", ", XAI_BM_LAB[[b]], "<br>%{x:.1f} months: %{y:.0%} of a full year<extra></extra>")) |>
        add_trace(x = 6, y = xai_half(XAI_MODELS[[i]], b), type = "scatter", mode = "markers",
                  marker = list(size = 8, color = col, line = list(color = "white", width = 1.5)), hoverinfo = "skip") }
    p })
  for (i in seq_along(XAI_MODELS)) {
    xr <- if (i == 1) "x" else paste0("x", i)   # the panels share one y axis
    hb <- xai_half(XAI_MODELS[[i]], "BonusMalus 50"); hm <- xai_half(XAI_MODELS[[i]], "BonusMalus 75"); same <- abs(hb - hm) < 0.005
    ann <- c(ann, list(
      list(xref = paste(xr, "domain"), x = 0.5, yref = "paper", y = 1.0, yanchor = "bottom", showarrow = FALSE, text = sprintf("<b>%s</b>", nm[i]), font = list(size = 13, color = PAL$ink)),
      list(xref = xr, yref = "y", x = 6, y = hb, text = sprintf("<b>%s</b>", pct0(hb)), showarrow = FALSE, xanchor = "right", yanchor = "bottom", xshift = -4, yshift = 4,
           font = list(size = 12, color = if (same) PAL$ink else XAI_BM_COL[[1]]))),
      if (!same) list(list(xref = xr, yref = "y", x = 6, y = hm, text = sprintf("<b>%s</b>", pct0(hm)), showarrow = FALSE, xanchor = "left", yanchor = "top", xshift = 4, yshift = -4,
                           font = list(size = 12, color = XAI_BM_COL[[2]])))) }
  # line names once, on the XGBoost panel where the two lines are apart: best record above, weaker record below
  xr <- paste0("x", lab_panel); d1 <- XAI$toc_curves[XAI$toc_curves$model == XAI_MODELS[[lab_panel]], ]
  for (b in names(XAI_BM_COL)) { s <- d1[d1$bm == b, ]; k <- which.min(abs(s$e - 0.8)); up <- b == "BonusMalus 50"
    ann[[length(ann) + 1]] <- list(xref = xr, yref = "y", x = 12 * s$e[k], y = s$rel[k], text = sub(" \\(", "<br>(", XAI_BM_LAB[[b]]), showarrow = FALSE,
                                   xanchor = if (up) "right" else "left", yanchor = if (up) "bottom" else "top", xshift = if (up) -4 else 4, yshift = if (up) 4 else -4,
                                   font = list(size = 10, color = XAI_BM_COL[[b]])) }
  ax <- list(range = c(0, 12.6), tickvals = c(3, 6, 9, 12), showgrid = FALSE, zeroline = FALSE, showline = FALSE, ticks = "", tickfont = list(size = 11), fixedrange = TRUE)
  axes <- setNames(rep(list(ax), np), c("xaxis", paste0("xaxis", 2:np)))
  ann[[length(ann) + 1]] <- list(xref = "paper", x = 0.5, yref = "paper", y = 0, yanchor = "top", yshift = -26, showarrow = FALSE,   # one x title, centred under all panels
                                 text = "Months on cover", font = list(size = 13, color = PAL$ink2))
  do.call(layout, c(list(subplot(panels, nrows = 1, shareY = TRUE, margin = 0.025) |> eda_style(),
                         margin = list(l = 10, r = 10, t = 30, b = 44), hovermode = "closest", annotations = ann,
                         yaxis = list(range = c(0, 1.08), tickvals = c(0.25, 0.5, 0.75, 1), tickformat = ".0%", gridcolor = "#eef0f3", zeroline = FALSE, showline = FALSE, ticks = "",
                                      title = list(text = "Share of a full year's claims", standoff = 8), fixedrange = TRUE)), axes))
}
xai_toc_summary <- function() {   # sits in the left panel, under the hint
  # Shares in words; the panels carry the exact percentages. The words hold only while the tree models give the best
  # record about two-thirds (62-71%) by month 6 and a weaker record just over half (50-58%), and the GLM equals the GAM.
  hv <- function(m, b) xai_half(XAI_MODELS[[m]], b); best <- c(hv("XGBoost", "BonusMalus 50"), hv("IBLM", "BonusMalus 50"))
  weak <- c(hv("XGBoost", "BonusMalus 75"), hv("IBLM", "BonusMalus 75"))
  stopifnot(all(best > 0.62 & best < 0.71), all(weak > 0.50 & weak < 0.58), pct0(hv("GLM", "BonusMalus 50")) == pct0(hv("GAM", "BonusMalus 50")))
  f <- xai_ae(TRUE, "1"); a <- xai_ae(FALSE, "1"); stopifnot(f$ae < 1, a$ae > 1)   # actual full-year claims against the GLM
  p(class = "ex-side-finding", sprintf(paste(
    "By month 6, the tree models give best-record drivers about two-thirds of a year's claims and weaker records just over half;",
    "the GLM and the GAM give everyone %s. Actual claims side with the trees: on a full year, best-record drivers claim %.0f%% less than the GLM expects and weaker records %.0f%% more."),
    pct0(hv("GLM", "BonusMalus 50")), 100 * (1 - f$ae), 100 * (a$ae - 1)))
}

### Local XAI: one test policy, every model's full-year prediction ----
LOCAL <- XAI$local[order(XAI$local$order), ]
LOCAL_MODELS <- c(glm_final = "GLM", gam = "GAM", xgb = "XGBoost", iblm = "IBLM")
LOCAL_COL <- c(glm_final = "#4a2545", gam = "#f0c3a8", xgb = PAL$second, iblm = PAL$main)   # as CMP_COL (11_mod_modelling.R)
local_choices <- function() setNames(LOCAL$order, sprintf("%d. %s", LOCAL$order, LOCAL$case))
local_profile <- function(i) {
  r <- LOCAL[LOCAL$order == i, ]
  row <- function(k, v) div(class = "pol-row", span(class = "pol-k", k), span(class = "pol-v", v))
  div(class = "pol-profile",
      row("Driver age", r$DrivAge), row("BonusMalus", sprintf("%d%s", r$BonusMalus, if (r$BonusMalus == 50) " (best record)" else "")),
      row("Vehicle age", sprintf("%d years", r$VehAge)), row("Vehicle power", r$VehPower), row("Brand", r$VehBrand),
      row("Fuel", if (r$VehGas == "Regular") "Petrol" else "Diesel"), row("Area", sprintf("%s (density %s)", r$Area, fnum(r$Density))),
      row("Time on cover", sprintf("%.2f years", r$Exposure)), row("Claims", r$ClaimNb))
}
ch_local <- function(i) {
  r <- LOCAL[LOCAL$order == i, ]; k <- names(LOCAL_MODELS); y <- 100 * unlist(r[k]); avg <- 100 * r$avg_full_year
  plot_ly(x = unname(LOCAL_MODELS), y = y, type = "bar", marker = list(color = unname(LOCAL_COL[k])),
          text = sprintf("%.1f%%", y), textposition = "outside", textfont = list(size = 12, color = PAL$ink), cliponaxis = FALSE,
          hovertext = sprintf("<b>%s</b><br>%.1f claims per 100 years of cover<br>%s the GLM", unname(LOCAL_MODELS), y,
                              ifelse(k == "glm_final", "", sprintf("%s against", spct(100 * (y / y[1] - 1))))), hoverinfo = "text") |>
    m_axes("", "Predicted claim frequency (full year)", xcat = unname(LOCAL_MODELS), yrange = c(0, max(y, avg) * 1.2)) |>
    layout(bargap = 0.45, yaxis = list(ticksuffix = "%"), margin = list(l = 10, r = 20, t = 16, b = 10),
           shapes = list(list(type = "line", xref = "paper", x0 = 0, x1 = 1, yref = "y", y0 = avg, y1 = avg, line = list(color = "#9aa4b2", width = 1.4, dash = "dash"))),
           annotations = list(list(xref = "paper", x = 1, yref = "y", y = avg, text = sprintf("Average policy %.1f%%", avg), showarrow = FALSE,
                                   xanchor = "right", yanchor = "bottom", font = list(size = 11, color = PAL$ink2))))
}
local_summary <- function(i) {
  r <- LOCAL[LOCAL$order == i, ]; k <- c("glm_final", "gam", "xgb", "iblm"); y <- 100 * unlist(r[k]); lo <- which.min(y); hi <- which.max(y)
  g <- y[["glm_final"]]; ib <- y[["iblm"]]; xg <- y[["xgb"]]; avg <- 100 * r$avg_full_year
  chart_summary(NULL, paste(
    sprintf("For a full year, the four models predict between %.1f%% (%s) and %.1f%% (%s), against %.1f%% for the average policy: by the GLM, this policy is %s.",
            y[lo], LOCAL_MODELS[[k[lo]]], y[hi], LOCAL_MODELS[[k[hi]]], avg,
            if (g > 1.3 * avg) "a higher risk" else if (g < avg / 1.3) "a lower risk" else "close to average"),
    if (xg / g > 1.5 || g / xg > 1.5) sprintf("XGBoost predicts %s the GLM; IBLM's correction is capped at %.0f%%, so it stays at %.1f%%.",
                                         if (xg < g) paste(r10(100 * (1 - xg / g)), "less than") else if (grepl("than$", much_word(xg / g))) much_word(xg / g) else paste(much_word(xg / g), "as much as"),
                                         100 * IBLM_SPEC$trim, ib)
    else if (y[hi] / y[lo] < 1.25) sprintf("The models agree closely: IBLM moves the GLM's price by %s.", spct(100 * (ib / g - 1)))
    else sprintf("The models differ by up to %.0f%%; IBLM, the GLM plus its correction, moves the GLM's price by %s.", 100 * (y[hi] / y[lo] - 1), spct(100 * (ib / g - 1))),
    sprintf("In the data this policy had %s in %s.",
            if (r$ClaimNb == 0) "no claims" else if (r$ClaimNb == 1) "1 claim" else sprintf("%d claims", r$ClaimNb),
            if (r$Exposure >= 1) "a full year of cover" else sprintf("%.2f years of cover", r$Exposure))))
}

### Local XAI, why: each factor's share of the chosen policy's full-year prediction ----
# Exact Shapley shares (step 27, section 3) against the model's typical full-year policy; they add up to the bar above.
LOCAL_WHY <- XAI$local_why[XAI$local_why$model %in% names(LOCAL_MODELS), ]   # the four models shown; their scale ignores any other
LOCAL_PILLS <- setNames(names(LOCAL_MODELS), unname(LOCAL_MODELS))
why_lab <- function(v, val, lower = FALSE) {
  l <- ifelse(v == "Fuel", val, paste(v, val)); l <- ifelse(v == "Vehicle age", paste(l, "years"), l)
  if (lower) ifelse(v == "BonusMalus", l, paste0(tolower(substr(l, 1, 1)), substr(l, 2, nchar(l)))) else l   # mid-sentence
}
why_data <- function(i, m) { d <- LOCAL_WHY[LOCAL_WHY$order == i & LOCAL_WHY$model == m, ]; d[order(-abs(d$phi)), ] }
ch_why <- function(i, m) {
  d <- why_data(i, m); d$pct <- xai_pct(d$phi); lab <- why_lab(d$variable, d$value); n <- nrow(d)
  r <- range(c(0, LOCAL_WHY$phi[LOCAL_WHY$order == i])) + c(-0.12, 0.12)       # one scale for all models of this policy
  tk <- c(0.25, 0.33, 0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 3, 4); tv <- log(tk); keep <- tv >= r[1] & tv <= r[2]
  txt <- ifelse(abs(d$pct) < 0.5, "0%", spct(d$pct))
  plot_ly(x = d$phi, y = n:1, type = "bar", orientation = "h", marker = list(color = ifelse(d$phi >= 0, PAL$main, PAL$second)),
          text = txt, textposition = "outside", textfont = list(size = 12, color = PAL$ink), cliponaxis = FALSE,
          hovertext = sprintf("<b>%s</b><br>%s on this policy's full-year prediction", lab, txt), hoverinfo = "text") |>
    eda_style() |>
    layout(bargap = 0.35, margin = list(l = 10, r = 30, t = 16, b = 10), showlegend = FALSE,
           xaxis = list(title = list(text = sprintf("Effect on the predicted claim frequency (%s)", LOCAL_MODELS[[m]]), standoff = 10),
                        tickvals = tv[keep], ticktext = ifelse(tk[keep] == 1, "0%", spct(100 * (tk[keep] - 1))), range = r,
                        showgrid = TRUE, gridcolor = "#eeeeee", zeroline = TRUE, zerolinecolor = "#4a4a4a", zerolinewidth = 1.2, ticks = "", fixedrange = TRUE),
           yaxis = list(tickvals = n:1, ticktext = paste0(lab, "  "), range = c(0.4, n + 0.6), showgrid = FALSE, zeroline = FALSE,
                        ticks = "", tickfont = list(size = 11, color = PAL$ink), fixedrange = TRUE))
}
why_summary <- function(i, m) {
  d <- why_data(i, m); up <- d[d$phi > 0, ]; dn <- d[d$phi < 0, ]
  other <- if (m == "glm_final") "xgb" else "glm_final"; o <- why_data(i, other); o <- o[match(d$variable, o$variable), ]
  g <- which.max(abs(d$phi - o$phi)); the <- function(k) if (k %in% c("xgb", "iblm")) LOCAL_MODELS[[k]] else paste("the", LOCAL_MODELS[[k]])
  nm <- the(m); on <- the(other); On <- paste0(toupper(substr(on, 1, 1)), substr(on, 2, nchar(on)))
  moves <- c(if (nrow(up)) sprintf("%s raises this policy's prediction most (%s)", why_lab(up$variable[1], up$value[1]), spct(xai_pct(up$phi[1]))),
             if (nrow(dn)) sprintf("%s lowers it most (%s)", why_lab(dn$variable[1], dn$value[1], lower = nrow(up) > 0), spct(xai_pct(dn$phi[1]))))
  chart_summary(NULL, paste(
    sprintf("In %s, a typical policy gets %.1f%% for a full year (the %.1f%% average is higher, pulled up by a few very risky drivers).",
            nm, 100 * d$base[1], 100 * LOCAL$avg_full_year[1]),
    sprintf("%s; together the factors bring it to %.1f%%.", paste(moves, collapse = "; "), 100 * d$pred[1]),
    if (abs(d$phi[g] - o$phi[g]) > log(1.1))
      sprintf("%s differs most on %s: %s there against %s here.", On, why_lab(d$variable[g], d$value[g], lower = TRUE), spct(xai_pct(o$phi[g])), spct(xai_pct(d$phi[g])))
    else sprintf("%s agrees with it on every factor, to within 10%%.", On)))
}

### UI and server ----
xai_ui <- function(id) {
  ns <- NS(id)
  global <- tagList(
    div(class = "pill-row xai-model", span(class = "pill-label", "Model"), model_pills(ns("shap_model"))),
    pair_row(
      half_block("SHAP: training data", "1,000 policies the models learned from. Each dot is one policy: right of 0%, the factor raises its predicted claims; colour is the factor's value.",
                 half_plot(ns("shap")), uiOutput(ns("shap_sum"))),
      half_block("SHAP: test data", "1,000 policies kept aside, rows in the same order. If the model learned real patterns, the two pictures match.",
                 half_plot(ns("shap_test")), uiOutput(ns("shap_test_sum")))),
    conditionalPanel(sprintf("['%s'].includes(input.shap_model)", paste(TREE_SLUGS, collapse = "','")), ns = ns,
      pair_row(
        half_block("3D interaction", "Full-year claim frequency by BonusMalus and driver age in the model picked above (300 policies averaged). Drag to turn; pinch or two-finger scroll to zoom.",
                   half_plot(ns("surf")), uiOutput(ns("surf_sum"))),
        half_block("Top interactions", "Top pairs of factors in the two tree models: how much the two together move a typical price, beyond each alone.",
                   half_plot(ns("rank")), xai_rank_summary()))),
    chart_block("Claims over the year", "Share of a full year's claims made after each month on cover. Plum: the best record (BonusMalus 50, most drivers); peach: a weaker record (75). Dashed: claims growing evenly.",
      controls = xai_toc_summary(), main = plotlyOutput(ns("toc"), height = CHART_H, fill = FALSE)))
  local <- chart_block("One policy, every model", "Pick a test policy. Each bar is one model's predicted claim frequency for it over a full year of cover, the basis of its price. Dashed: the average policy over a full year, lower than the 8% in EDA because short policies claim more per year.",
    controls = tagList(selectizeInput(ns("policy"), "Policy", local_choices(), options = DROP_BODY), uiOutput(ns("profile"))),
    main = plotlyOutput(ns("local"), height = CHART_H, fill = FALSE), summary = uiOutput(ns("local_sum")))
  local <- tagList(local,
    chart_block("Factor contributions", "For the policy picked above: how each factor moves its full-year prediction away from a typical policy in the chosen model. Plum raises it, peach lowers it; the bars add up to the model's bar above.",
      controls = model_pills(ns("why_model"), selected = "glm_final", slugs = LOCAL_PILLS),
      main = plotlyOutput(ns("why"), height = CHART_H, fill = FALSE), summary = uiOutput(ns("why_sum"))))
  div(class = "sub-switch", navset_pill(id = ns("view"), nav_panel("Global XAI", global), nav_panel("Local XAI", local)))
}

xai_server <- function(id) moduleServer(id, function(input, output, session) {
  output$shap <- renderPlotly({ req(input$shap_model); ch_shap(input$shap_model, "train") })
  output$shap_test <- renderPlotly({ req(input$shap_model); ch_shap(input$shap_model, "test") })
  output$shap_sum <- renderUI({ req(input$shap_model); shap_summary(input$shap_model) })
  output$shap_test_sum <- renderUI({ req(input$shap_model); shap_test_summary(input$shap_model) })
  output$surf <- renderPlotly({ req(input$shap_model %in% TREE_SLUGS); ch_surface(input$shap_model) })
  output$surf_sum <- renderUI({ req(input$shap_model %in% TREE_SLUGS); surface_summary(input$shap_model) })
  output$rank <- renderPlotly(ch_xai_rank())
  output$toc <- renderPlotly(ch_xai_toc())
  output$profile <- renderUI({ req(input$policy); local_profile(as.integer(input$policy)) })
  output$local <- renderPlotly({ req(input$policy); ch_local(as.integer(input$policy)) })
  output$local_sum <- renderUI({ req(input$policy); local_summary(as.integer(input$policy)) })
  output$why <- renderPlotly({ req(input$policy, input$why_model); ch_why(as.integer(input$policy), input$why_model) })
  output$why_sum <- renderUI({ req(input$policy, input$why_model); why_summary(as.integer(input$policy), input$why_model) })
})