# 11_mod_modelling.R - Modelling tab: a Summary page first, then one page per model (GLM, GAM, XGBoost, IBLM).
# Summary: three cards (recommended, challenger, most accurate), one table of train and test metrics with the GLM's row
# highlighted, and why the GLM was chosen over each of the others.
# Each model page: cards with the same headings for every model (Distribution and link, Size, Actual vs predicted; IBLM
# first adds How it works, as the one unfamiliar method), then "Relativities" in chart_block (01_utils.R:
# same size everywhere, finding directly below). The GLM's list also has "Overall": every factor's relativities at once.
# GAM, XGBoost and IBLM have no such list: a GAM curve is many basis coefficients that mean nothing one by one, XGBoost has
# no coefficients at all, and IBLM's coefficients are the GLM's own (its correction comes from trees).
# How well each model fits (lift, loss ratio, actual vs predicted, residuals) is on the Diagnostics tab (12_mod_diagnostics.R).
# Read from the saved assets (assets/models/*.rds, final_glm.rds, stage2.rds); nothing is refitted.

MOD_SLUGS <- c(glm = FINAL_SLUG, gam = "gam", xgb = "xgb", iblm = "iblm")
MODEL_SHORT <- c(glm_final = "GLM", gam = "GAM", xgb = "XGBoost", iblm = "IBLM")
CMP_COL <- c(glm_final = "#4a2545", gam = "#f0c3a8", xgb = PAL$second, iblm = PAL$main)   # fixed by model, never by rank (also used on the Explainable AI tab): plum shades = built on the GLM, peach shades = the other methods (validated)
H2H <- STAGE2$compare$head_to_head
REL_PICK <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Brand", "Fuel", "Area", "Time on cover")
# GAM, XGBoost and IBLM curves: shown name -> name in the saved curve tables; reference value of each (relativity 1)
SHAPE_VARS <- c(BonusMalus = "BonusMalus", `Driver age` = "Driver age", `Vehicle age` = "Vehicle age",
                `Vehicle power` = "Vehicle power", `Time on cover` = "Years on cover")
SHAPE_BASE <- c(BonusMalus = "50", `Driver age` = "45", `Vehicle age` = "2", `Vehicle power` = "6")
the_model <- function(slug) if (slug %in% c("xgb", "iblm")) MODEL_SHORT[[slug]] else paste("the", MODEL_SHORT[[slug]])

### Chart helpers (same look as the EDA charts) ----
m_axes <- function(p, x, y, xcat = NULL, yrange = NULL) p |> eda_style() |> layout(
  xaxis = c(list(title = list(text = x, standoff = 12), showgrid = FALSE, showline = FALSE, ticks = "", zeroline = FALSE, tickfont = list(size = 11)),
            if (!is.null(xcat)) list(type = "category", categoryorder = "array", categoryarray = xcat)),
  yaxis = c(list(title = list(text = y, standoff = 8), gridcolor = "#eef0f3", zeroline = FALSE, showline = FALSE, ticks = ""),
            if (!is.null(yrange)) list(range = yrange)))
top_legend <- function(p) layout(p, showlegend = TRUE, legend = list(orientation = "h", x = 0, xanchor = "left", y = 1.02, yanchor = "bottom",
                                                                     font = list(size = 12), traceorder = "normal"))
pad_range <- function(x, f = 0.03) { r <- range(x); r + c(-1, 1) * f * diff(r) }   # keeps the first x label clear of the y axis
MOD_BAND <- "rgba(217, 138, 98, 0.22)"   # likely ranges on this tab are peach, the lines plum
band_trace <- function(p, x, lo, hi, name = "Likely range") add_trace(p, x = c(x, rev(x)), y = c(hi, rev(lo)), type = "scatter", mode = "lines",
                                                                      fill = "toself", fillcolor = MOD_BAND, line = list(width = 0), hoverinfo = "skip", name = name)

### Model cards: Distribution and link, Size, Actual vs predicted (IBLM first adds How it works) ----
IBLM_SPEC <- STAGE2$iblm$spec
GAM_TERMS <- STAGE2$gam$terms   # intercept and plain terms (type parametric), smooth curves with their effective parameters (edf)
model_cards <- function(slug) {
  cd <- MODELS[[slug]]$card; m <- MODELS[[slug]]$info
  depth <- function(cap) as.integer(sub(".*depth (\\d+).*", "\\1", cap))
  trim <- IBLM_SPEC$trim
  how <- switch(slug,
    gam = c("A smooth curve per factor", "Like the GLM, but BonusMalus, ages, power and time on cover get smooth curves whose shape the data choose."),
    xgb = c("Small trees added up", "Each decision tree corrects what the trees before it got wrong; together they set the price."),
    iblm = c("The GLM, then a correction", if (is.finite(trim)) sprintf("Starts from the GLM's price; small trees then move it up or down, by at most %.0f%%.", 100 * trim)
                                          else "Starts from the GLM's price; small trees then move it up or down where the GLM misses."),
    c("A multiplier per factor", "Each rating factor is split into a few levels, and each level multiplies the base price by a fixed amount."))
  size <- switch(slug,
    gam = c(sprintf("%s parameters", cd$size_value),
            sprintf("%d plain ones (base price, brand, fuel, Area) + %.1f spent on %d smooth curves: the freedom each curve took.",
                    sum(GAM_TERMS$type == "parametric"), sum(GAM_TERMS$edf, na.rm = TRUE), sum(GAM_TERMS$type == "smooth"))),
    xgb = c(sprintf("%s trees", cd$size_value), sprintf("Each tree splits drivers on up to %d questions in a row.", depth(cd$size_caption))),
    iblm = c(sprintf("%d parameters + %d trees", IBLM_SPEC$glm_parameters, IBLM_SPEC$nrounds),
             sprintf("The GLM's %d, plus %d trees of up to %d questions each for the correction.", IBLM_SPEC$glm_parameters, IBLM_SPEC$nrounds, IBLM_SPEC$params$max_depth)),
    c(sprintf("%d parameters", as.integer(m$parameters)),
      sprintf("The base price plus the multipliers and slopes of the rating factors. %d interactions: the elastic net tested all %d pairs of rating factors and kept none.",
              sum(grepl(":", FINAL$coefficients$term)), choose(7L, 2L))))   # 7 rating factors (step 8, GLM_notes.md)
  stopifnot(!any(grepl(":", FINAL$coefficients$term)))   # the Size card says the elastic net kept no interactions
  # Actual vs predicted claims on the test data, for the model as a whole; chance: the Poisson spread of the predicted count
  act <- MANIFEST$test$claims; pred <- act / H2H$test_actual_over_predicted[H2H$slug == slug]; z <- (act - pred) / sqrt(pred)
  cards <- list(
    list(title = "Distribution and link", value = sprintf("%s, %s link", cd$distribution, tolower(cd$link)),
         text = if (slug == FINAL_SLUG) "Poisson because claims are counts; a Negative Binomial gave the same prices. The log link makes every effect a multiplier."
                else "Poisson because claims are counts; the log link turns every effect into a multiplier on the price."),
    list(title = "Size", value = size[1], text = size[2]),
    list(title = "Actual vs predicted", value = sprintf("%s actual, %s predicted", fnum(act), fnum(pred)),
         text = sprintf("Claims on the %s test policies: %.0f%% %s than predicted, %s.", fnum(MANIFEST$test$records), 100 * abs(act / pred - 1),
                        if (act > pred) "more" else "fewer", if (abs(z) < 1.96) "a gap chance can explain" else "more than chance explains")))
  if (slug == "iblm") cards <- c(list(list(title = "How it works", value = how[1], text = how[2])), cards)
  div(class = paste("mcards", if (length(cards) == 4) "four"), key_cards(cards))
}

### GLM: relativity per level of a rating factor, with its likely range from 500 refits ----
ch_rel <- function(f) {
  if (f == "BonusMalus") {
    d <- FINAL$bm_curve
    return(plot_ly() |> band_trace(d$BonusMalus, d$lo, d$hi) |>
      add_trace(x = d$BonusMalus, y = d$relativity, type = "scatter", mode = "lines", line = list(color = ACC, width = 2.5), name = "GLM",
                hovertemplate = "BonusMalus %{x}: <b>\u00d7%{y:.2f}</b><extra></extra>") |>
      m_axes("BonusMalus", "Relativity (BonusMalus 50 = 1)", yrange = c(0, max(d$hi) * 1.08)) |> top_legend() |>
      layout(xaxis = list(range = pad_range(d$BonusMalus))))
  }
  if (f == "Time on cover") {
    d <- FINAL$exposure_curve
    return(plot_ly() |>
      add_trace(x = d$exposure, y = d$fitted_share, type = "scatter", mode = "lines", line = list(color = ACC, width = 2.5), name = "GLM",
                hovertemplate = "%{x:.0%} of a year on cover: <b>%{y:.0%}</b> of a full year's claims<extra></extra>") |>
      add_trace(x = d$exposure, y = d$pro_rata, type = "scatter", mode = "lines", line = list(color = "#9aa4b2", width = 1.5, dash = "dash"),
                name = "In proportion to time on cover", hoverinfo = "skip") |>
      m_axes("Share of the year on cover", "Share of a full year's claims", yrange = c(0, 1.05)) |> top_legend() |>
      layout(xaxis = list(tickformat = ".0%"), yaxis = list(tickformat = ".0%")))
  }
  d <- glm_relativity_table(f); base <- is.na(d$b_lo); d$b_lo[base] <- 1; d$b_hi[base] <- 1; lv <- d$level; nominal <- f %in% c("Brand", "Fuel")
  hov <- sprintf("<b>%s %s</b><br>Relativity <b>\u00d7%.2f</b>%s", f, lv, d$relativity, ifelse(base, " (base level)", sprintf("<br>Likely range %.2f to %.2f", d$b_lo, d$b_hi)))
  if (nominal) {   # no natural order between the levels, so bars, not a line: pale for the base level, plum above it, peach below
    lab <- ifelse(base, sprintf("%s (base)", lv), lv)
    bar <- function(p, k, err) add_trace(p, x = lab[k], y = d$relativity[k], type = "bar", hovertext = hov[k], hoverinfo = "text", name = "GLM",
      marker = list(color = ifelse(base[k], PAL$pale, ifelse(d$relativity[k] >= 1, PAL$main, PAL$second))),
      text = ifelse(base[k], "\u00d71", sprintf("\u00d7%.2f", d$relativity[k])), textposition = "inside", insidetextanchor = "middle", textangle = 0,
      textfont = list(size = 13, color = ifelse(base[k], PAL$ink, "white")),
      error_y = if (err) list(type = "data", symmetric = FALSE, array = d$b_hi[k] - d$relativity[k], arrayminus = d$relativity[k] - d$b_lo[k],
                              color = PAL$deep, thickness = 1.5, width = 6) else list(visible = FALSE))
    return(bar(bar(plot_ly(), base, FALSE), !base, TRUE) |>
             m_axes(f, "Relativity (base level = 1)", xcat = lab, yrange = c(0, max(d$b_hi) * 1.2)) |> layout(bargap = 0.6, barmode = "overlay"))
  }
  p <- band_trace(plot_ly(), lv, d$b_lo, d$b_hi)
  p <- p |> add_trace(x = lv, y = d$relativity, type = "scatter", mode = "lines+markers", hovertext = hov, hoverinfo = "text", name = "GLM",
                 line = list(color = ACC, width = 2.5), marker = list(size = 9, color = ifelse(base, "white", ACC), line = list(color = ACC, width = 2))) |>
    m_axes(f, "Relativity (base level = 1)", xcat = lv, yrange = c(0, max(d$b_hi) * 1.15))
  top_legend(p)
}
rel_summary <- function(f) chart_summary(NULL, REL_NOTES[[f]])

### GLM, Overall: every rating factor in one chart, each level against its factor's base level (x1) ----
# Each bar is exp(beta) of a GLM coefficient. BonusMalus and Area are slopes, so a few levels stand for them (BonusMalus
# 65-90, 100 and 125; Area E). Time on cover is fitted but not charged, and the intercept only sets the level: neither is shown.
GLM_BASE <- function(f) { d <- RP$relativities; d$level[d$factor == f & abs(d$relativity - 1) < 1e-9][1] }
GLM_OVERALL <- local({
  rp <- RP$relativities; bm <- FINAL$bm_curve; co <- FINAL$coefficients
  r <- function(f, l) rp$relativity[rp$factor == f & rp$level == l]
  b <- function(v) bm$relativity[bm$BonusMalus == v]; e <- function(t) exp(co$estimate[co$term == t])
  d <- data.frame(
    label = c("BonusMalus 65-90", "BonusMalus 100", sprintf("BonusMalus %d", max(bm$BonusMalus)), "Driver age 18-23", "Driver age 24-35", "Driver age 56+",
              "Vehicle age 5-9", "Vehicle age 10-14", "Vehicle age 15+", "Vehicle power 10+", "Brands other than B12", "Regular fuel", "Area E (densest)"),
    rel = c(b(65), b(100), b(max(bm$BonusMalus)), r("Driver age", "18-23"), r("Driver age", "24-35"), r("Driver age", "56+"),
            r("Vehicle age", "5-9"), r("Vehicle age", "10-14"), r("Vehicle age", "15+"), r("Vehicle power", "10+"),
            e("VehBrandGrpOther"), e("VehGasRegular"), e("AreaInt")^4),
    base = c(rep("BonusMalus 50", 3), rep(paste("driver age", GLM_BASE("Driver age")), 3), rep(paste("vehicle age", GLM_BASE("Vehicle age")), 3),
             paste("power", GLM_BASE("Vehicle power")), "brand B12", "Diesel", "Area A"),
    vs = c(rep("50", 3), rep(GLM_BASE("Driver age"), 3), rep(GLM_BASE("Vehicle age"), 3), GLM_BASE("Vehicle power"), "B12", "diesel", "A"))
  d$axis <- sprintf("%s (vs %s)", sub(" (densest)", "", sub("Brands other than B12", "Other brands", d$label, fixed = TRUE), fixed = TRUE), d$vs)   # the base level on every bar
  d
})
ch_overall <- function() {
  d <- GLM_OVERALL; up <- d$rel >= 1; tv <- c(0.5, 0.75, 1, 1.5, 2, 3, 5, 8)
  hov <- sprintf("<b>%s: \u00d7%.2f</b><br>%s than %s", d$label, d$rel,
                 ifelse(up, sprintf("%.0f%% more", 100 * (d$rel - 1)), sprintf("%.0f%% less", 100 * (1 - d$rel))), d$base)
  plot_ly(type = "bar", orientation = "h", y = d$axis, x = d$rel - 1, base = 1, marker = list(color = ifelse(up, PAL$main, PAL$second)),
          text = sprintf("\u00d7%.2f", d$rel), textposition = "outside", textfont = list(size = 11, color = PAL$ink2), cliponaxis = FALSE,
          hovertext = hov, hoverinfo = "text") |>
    eda_style() |>
    layout(bargap = 0.3, margin = list(l = 10, r = 30, t = 16, b = 10),
           xaxis = list(type = "log", range = log10(c(0.42, 10)), tickvals = tv, ticktext = paste0("\u00d7", tv),
                        title = list(text = "Relativity (base level = \u00d71)", standoff = 10), gridcolor = "#eef0f3", zeroline = FALSE, showline = FALSE, ticks = ""),
           yaxis = list(type = "category", categoryorder = "array", categoryarray = rev(d$axis), title = "", ticks = "", showgrid = FALSE, tickfont = list(size = 11)),
           shapes = list(list(type = "line", xref = "x", x0 = 0, x1 = 0, yref = "paper", y0 = 0, y1 = 1, line = list(color = "#4a4a4a", width = 1.2))))
}
overall_summary <- function() {
  d <- GLM_OVERALL; y <- d[d$label == "Driver age 24-35", ]; top <- d[which.max(d$rel), ]
  chart_summary(NULL, sprintf(paste(
    "BonusMalus moves the price most: at %2$s a driver pays %1$.1f times the price at 50, the best record. The biggest discount is for drivers aged 24-35, who pay %4$.0f%% less than drivers aged %5$s (relativity %3$.2f).",
    "A driver's price is the base rate times one relativity per factor; each relativity is exp(\u03b2) of a GLM coefficient."),
    top$rel, sub("BonusMalus ", "", top$label), y$rel, 100 * (1 - y$rel), y$vs))
}
### GAM, XGBoost and IBLM: the relativity curve each model found for a variable, drawn against the GLM ----
shape_data <- function(model, f) { d <- STAGE2[[model]]$curves; d <- d[d$variable == SHAPE_VARS[[f]], ]; d$fit <- d[[model]]; d[order(d$x), ] }
ch_shape <- function(model, f) {
  d <- shape_data(model, f); toc <- f == "Time on cover"; nm <- MODEL_SHORT[[model]]; fmt <- if (toc) ".0%" else ".2f"
  plot_ly() |> band_trace(d$x, d$lo, d$hi, paste("Likely range of", the_model(model))) |>
    add_trace(x = d$x, y = d$fit, type = "scatter", mode = "lines", line = list(color = ACC, width = 2.5), name = nm,
              hovertemplate = paste0("<b>", nm, ": %{y:", fmt, "}</b><extra></extra>")) |>
    add_trace(x = d$x, y = d$glm, type = "scatter", mode = "lines", name = "GLM", line = list(color = "#5a6472", width = 1.8, dash = "dash",
              shape = if (f %in% c("Vehicle age", "Driver age", "Vehicle power")) "hv" else "linear"), hovertemplate = paste0("GLM: %{y:", fmt, "}<extra></extra>")) |>
    m_axes(if (toc) "Share of the year on cover" else f,
           if (toc) "Share of a full year's claims" else sprintf("Relativity (%s %s = 1)", f, SHAPE_BASE[[f]]),
           yrange = if (toc) c(0, max(1.05, max(d$hi) * 1.02)) else c(0, max(d$hi, d$glm) * 1.1)) |> top_legend() |>
    layout(hovermode = "x unified", xaxis = c(list(range = pad_range(d$x)), if (toc) list(tickformat = ".0%")), yaxis = if (toc) list(tickformat = ".0%"))
}
SHAPE_NOTES <- list(gam = GAM_NOTES, xgb = XGB_NOTES, iblm = IBLM_NOTES)
shape_summary <- function(model, f) chart_summary(NULL, SHAPE_NOTES[[model]][[f]])

### Summary page: three cards, one train / test table with the recommended GLM highlighted, and why the GLM ----
compare_cards <- function() {
  b <- H2H[which.min(H2H$test_deviance), ]; i <- H2H[H2H$slug == "iblm", ]
  div(class = "mcards", key_cards(list(
    list(title = "Recommended", value = "GLM", text = "A rate table that can be filed, explained and audited."),
    list(title = "Challenger", value = "IBLM", text = sprintf("The GLM plus a capped correction; best at ranking risk (Gini %.3f).", i$test_gini)),
    list(title = "Most accurate", value = MODEL_SHORT[[b$slug]], text = "Lowest test deviance, by a small margin, but the hardest to explain."))))
}
# Train and test side by side. Deviance is per policy, because the training data has four times as many policies as the
# test data. Train actual / predicted is read from the by-factor table (any one factor adds up to the whole training data).
cmp_metrics <- function() {
  s <- H2H$slug; info <- function(k) vapply(s, function(x) MODELS[[x]]$info[[k]], 0)
  tr_ap <- vapply(s, function(x) { r <- MODELS[[x]]$residual_by_variable; r <- r[r$variable == r$variable[1], ]; sum(r$actual) / sum(r$expected) }, 0)
  data.frame(slug = s, size = H2H$size,
             tr_dev = info("train_deviance") / MANIFEST$training$records, tr_gini = info("train_gini"), tr_ap = tr_ap,
             te_dev = info("test_deviance") / MANIFEST$test$records, te_gini = info("test_gini"), te_ap = info("test_actual_over_predicted"))
}
# Why the GLM and not each of the others, in one line each, every number read from the saved results
why_glm <- function() {
  g <- H2H[H2H$slug == FINAL_SLUG, ]; a <- H2H[H2H$slug == "gam", ]; i <- H2H[H2H$slug == "iblm", ]
  best <- H2H[which.min(H2H$test_deviance), ]; gap <- 100 * (g$test_deviance / best$test_deviance - 1)
  pv <- STAGE2$compare$price_vs_glm; moved <- function(pat) 100 * (1 - pv$within_10pct[grepl(pat, pv$model)])
  row <- function(slug, text, name = MODEL_SHORT[[slug]], col = CMP_COL[[slug]])
    div(class = "why-row", span(class = "why-name", span(class = "cmp-dot", style = sprintf("background:%s", col)), name), span(text))
  div(class = "why",
    div(class = "why-title", "Why the GLM, and not the others"),
    p(class = "why-lead", sprintf("On the test data the GLM is within %.1f%% of the most accurate model, and every price comes from %d parameters, set out as a rate table that can be filed, explained and checked.",
                                  gap, as.integer(MODELS[[FINAL_SLUG]]$info$parameters))),
    row("gam", sprintf("Draws the same shapes as the GLM, with no real gain on the test data (deviance %.1f%% lower, %s). Smooth curves are harder to file than a table.",
                       100 * (1 - a$test_deviance / g$test_deviance),
                       if (round(a$test_gini, 3) == round(g$test_gini, 3)) sprintf("the same Gini, %.3f", g$test_gini) else sprintf("Gini %.3f against %.3f", a$test_gini, g$test_gini))),
    row("xgb", sprintf("The most accurate, but only by %.1f%%. It has no rate table to show a regulator, and %.0f%% of prices would move more than 10%% away from the GLM's.",
                       gap, moved("XGBoost"))),
    row("iblm", sprintf("Ranks risk best (Gini %.3f against %.3f) and keeps the GLM as its base, but %.0f%% of prices move more than 10%%. It stays the challenger until a new year of data confirms the gain.",
                        i$test_gini, g$test_gini, moved("IBLM"))))
}
cmp_table <- function() {
  h <- cmp_metrics(); f4 <- function(x) sprintf("%.4f", x); f3 <- function(x) sprintf("%.3f", x)
  best <- list(te_dev = h$te_dev == min(h$te_dev), te_gini = h$te_gini == max(h$te_gini), te_ap = abs(h$te_ap - 1) == min(abs(h$te_ap - 1)))
  sub <- c("Deviance per policy", "Gini", "Actual \u00f7 predicted")
  card(card_header("All four models on the same data"),
       tags$table(class = "cmp-table",
         tags$thead(
           tags$tr(tags$th(rowspan = 2, "Model"), tags$th(rowspan = 2, "Size"),
                   tags$th(colspan = 3, class = "grp", sprintf("Train (%s policies)", fnum(MANIFEST$training$records))),
                   tags$th(colspan = 3, class = "grp", sprintf("Test (%s policies)", fnum(MANIFEST$test$records)))),
           tags$tr(lapply(c(sub, sub), function(x) tags$th(class = "num", x)))),
         tags$tbody(lapply(seq_len(nrow(h)), function(i) tags$tr(class = if (h$slug[i] == FINAL_SLUG) "reco",
           tags$td(span(class = "cmp-dot", style = sprintf("background:%s", CMP_COL[[h$slug[i]]])), MODEL_SHORT[[h$slug[i]]],
                   if (h$slug[i] == FINAL_SLUG) span(class = "reco-tag", "Recommended")),
           tags$td(h$size[i]),
           tags$td(class = "num sep", f4(h$tr_dev[i])), tags$td(class = "num", f3(h$tr_gini[i])), tags$td(class = "num", f3(h$tr_ap[i])),
           tags$td(class = paste("num sep", if (best$te_dev[i]) "best"), f4(h$te_dev[i])),
           tags$td(class = paste("num", if (best$te_gini[i]) "best"), f3(h$te_gini[i])),
           tags$td(class = paste("num", if (best$te_ap[i]) "best"), f3(h$te_ap[i])))))),
       why_glm())
}

### UI and server ----
LEARN_HINT <- c(
  overall = "Every rating factor in one chart: how much each level multiplies the price against its factor's base level (\u00d71), named in brackets. Plum pays more, peach pays less. Pick a factor to see all its levels.",
  glm = "Pick a variable. Each point (or bar, for brand and fuel) is a relativity: how much that level multiplies the price against the base level (open dot or pale bar). The shaded band, or the thin line on a bar, is its likely range from 500 refits on resampled data.",
  gam = "Pick a variable to see the GAM's smooth curve against the GLM's. A relativity of 1.2 means 20% more claims than the reference value.",
  xgb = "Pick a variable to see XGBoost's curve against the GLM's. A relativity of 1.2 means 20% more claims than the reference value.",
  iblm = "Pick a variable to see how far the correction moves the GLM. A relativity of 1.2 means 20% more claims than the reference value.")
model_page <- function(ns, key) {
  tagList(model_cards(MOD_SLUGS[[key]]),
    chart_block("Relativities", if (key == "glm") uiOutput(ns("glm_hint"), inline = TRUE) else LEARN_HINT[[key]],
      controls = selectizeInput(ns(paste0(key, "_var")), "Variable", if (key == "glm") c("Overall", REL_PICK) else names(SHAPE_VARS), options = DROP_BODY),
      main = plotlyOutput(ns(paste0(key, "_plot")), height = CHART_H), summary = uiOutput(ns(paste0(key, "_sum")))))
}
modelling_ui <- function(id) {
  ns <- NS(id)
  navset_pill(id = ns("model"), nav_panel("Summary", tagList(compare_cards(), cmp_table())),
              nav_panel("GLM", model_page(ns, "glm")), nav_panel("GAM", model_page(ns, "gam")),
              nav_panel("XGBoost", model_page(ns, "xgb")), nav_panel("IBLM", model_page(ns, "iblm")))
}

modelling_server <- function(id) moduleServer(id, function(input, output, session) {
  for (key in names(MOD_SLUGS)) local({
    k <- key; slug <- MOD_SLUGS[[k]]; v <- paste0(k, "_var")
    output[[paste0(k, "_plot")]] <- renderPlotly({ req(input[[v]])
      if (k != "glm") ch_shape(slug, input[[v]]) else if (input[[v]] == "Overall") ch_overall() else ch_rel(input[[v]]) })
    output[[paste0(k, "_sum")]] <- renderUI({ req(input[[v]])
      if (k != "glm") shape_summary(slug, input[[v]]) else if (input[[v]] == "Overall") overall_summary() else rel_summary(input[[v]]) })
  })
  output$glm_hint <- renderUI(if (identical(input$glm_var, "Overall")) LEARN_HINT[["overall"]] else LEARN_HINT[["glm"]])
})
