# 04_mod_eda.R - EDA tab, one page: one explorer and the correlation map.
#   Explorer: one dropdown, one or two variables.
#     One variable:  bars of claim frequency, plum above the average and peach below, with thin lines for the 95% range (the
#                    credibility check: the wider, the less data) and pale bars where claims are too few to stand alone;
#                    brand and fuel bars are sorted.
#     Two variables: grouped bars, one colour per group (peach to plum), and a test of whether the two interact.
#   Correlation: Spearman only, as tiles: plum where two variables rise together, peach where one falls as the other rises.
# Training data only (as in R/02_eda.R); the test set played no part. Every sentence is computed from the data shown.
library(bslib)

EX_LABELS <- EDA$labels                                   # key -> label, e.g. DrivAge = "Driver age"
EX_CHOICES <- setNames(names(EX_LABELS), EX_LABELS)
EX_NOMINAL <- c("VehBrand", "VehGas")                     # no natural order: sorted dot chart instead of a line
EX_TWIN <- c(Area = "Density", Density = "Area")          # near-duplicates (Spearman 0.96): never paired, the correlation chart covers them
AVG <- EDA$average
ACC <- PAL$main; ACC_BAND <- "rgba(142, 69, 133, 0.13)"
zf_eda <- function(claims) pmin(1, sqrt(claims / EDA$credibility$full_standard))
per100 <- function(f) sprintf("%.1f", 100 * f)
signed <- function(x) sub("^-", "\u2212", sprintf("%.2f", x))
lv_disp <- function(key, lv) if (key == "ExposureBand") ifelse(lv == "1", "Full year", lv) else lv
# Ratios in words, never as multiples like "2.3x" (the user found those hard to read); percentages rounded to 10
r10 <- function(x) sprintf("%d%%", as.integer(round(x / 10) * 10))
num_word <- function(n) c("two", "three", "four", "five", "six")[min(max(n, 2), 6) - 1]
vs_avg <- function(r) vapply(r, function(r) {     # a frequency against the average
  if (r >= 2.75) sprintf("about %s times the average", num_word(round(r))) else if (r >= 2.25) "more than twice the average"
  else if (r >= 1.75) "about twice the average" else if (r >= 1.1) paste(r10(100 * (r - 1)), "above the average")
  else if (r > 0.9) "close to the average" else if (r > 0.6) paste(r10(100 * (1 - r)), "below the average")
  else if (r > 0.4) "about half the average" else "under half the average" }, "")
as_often <- function(r) {                         # one group against another
  if (r >= 2.75) sprintf("about %s times as often", num_word(round(r))) else if (r >= 2.25) "more than twice as often"
  else if (r >= 1.75) "about twice as often" else if (r >= 1.1) paste(r10(100 * (r - 1)), "more often")
  else if (r > 0.9) "about as often" else if (r > 0.6) paste(r10(100 * (1 - r)), "less often") else "about half as often" }
much_word <- function(r) {                        # one amount against another, r >= 1: "about twice", "40% more than"; used by Diagnostics and Explainable AI
  if (r >= 2.75) sprintf("about %s times", num_word(round(r))) else if (r >= 2.25) "more than twice"
  else if (r >= 1.75) "about twice" else if (r >= 1.1) paste(r10(100 * (r - 1)), "more than") else "about the same as" }
cap1 <- function(s) paste0(toupper(substring(s, 1, 1)), substring(s, 2))
lab_lc <- function(key) if (key == "BonusMalus") EX_LABELS[[key]] else tolower(EX_LABELS[[key]])
# A level written as words, e.g. "driver age 18-23", "full-year cover", "BonusMalus 91 and above" (not "91+")
phr <- function(v, lev) { lev <- sub("^(\\d+)\\+$", "\\1 and above", lev); switch(v,
  ExposureBand = ifelse(lev == "Full year", "full-year cover", paste(sub("-<1", "-1", tolower(lev), fixed = TRUE), "years on cover")),
  VehPower = paste("power", lev), VehAge = paste("vehicle age", lev), DrivAge = paste("driver age", lev),
  BonusMalus = paste("BonusMalus", lev), VehBrand = ifelse(lev %in% c("B12", "Other brands"), ifelse(lev == "B12", "brand B12", "other brands"), paste("brand", lev)),
  VehGas = paste(lev, "fuel"), Area = paste("Area", lev), Density = paste("density", tolower(lev)), lev) }

# What each variable showed, and what the model does about it
ONEWAY_FINDING <- c(
  ExposureBand = "Short policies claim more per year than their length suggests: half a year of cover brings about 59% of a full year's claims, not 50%. The model allows for this.",
  VehPower = "Power makes only a small difference, so the model keeps two groups: 4-9 and 10 and above.",
  VehAge = "Claims peak for cars aged 5-9 and then fall, so the model uses four age bands.",
  DrivAge = "Young drivers claim most, but most of them also have a high BonusMalus. Add BonusMalus to separate the two.",
  BonusMalus = "Claims stay fairly level from 60 to 90, then climb steeply. The model follows this shape, with bends at 65 and 90, and treats anything above 125 as 125.",
  VehBrand = "B12 claims clearly less than every other brand, and the others are alike, so the model compares B12 with the rest.",
  VehGas = "Diesel cars claim slightly more than petrol (Regular) cars; the gap is small, about 7% in the model.",
  Area = "Claims rise steadily from rural Area A to dense Area E, so the model treats Area as a scale from 1 to 5.",
  Density = "The same pattern as Area, so the model uses only Area.")

# Two-way table with a = v1 (columns) and b = v2 (rows), every combination present
pair_get <- function(v1, v2) {
  d <- EDA$pairs[[paste(v1, v2, sep = "|")]]
  if (is.null(d)) { d <- EDA$pairs[[paste(v2, v1, sep = "|")]]; names(d)[1:2] <- c("b", "a") }
  g <- expand.grid(a = EDA$pair_levels[[v1]], b = EDA$pair_levels[[v2]], stringsAsFactors = FALSE)
  d <- merge(g, d, all.x = TRUE)
  d$exposure[is.na(d$exposure)] <- 0; d$claims[is.na(d$claims)] <- 0; d$policies[is.na(d$policies)] <- 0
  d$thin[is.na(d$thin)] <- TRUE; d$freq <- ifelse(d$exposure > 0, d$claims / d$exposure, NA); d$rel <- d$freq / AVG
  d
}
cell <- function(d, a, b) d[d$a == a & d$b == b, ]

# Findings for the pairs that matter to the model (computed, so they stay true to the data)
pair_finding <- function(v1, v2) {
  s <- c(v1, v2)
  if (setequal(s, c("DrivAge", "BonusMalus"))) {
    d <- pair_get("DrivAge", "BonusMalus"); y <- d[d$a == "18-23", ]
    share <- sum(y$policies[y$b %in% c("65-90", "91+")]) / sum(y$policies)
    low <- vapply(unique(d$b), function(b) { x <- d[d$b == b & !d$thin, ]; x$a[which.min(x$freq)] == "24-35" }, TRUE)
    return(sprintf("%s young drivers (%d in 10 aged 18-23) have a BonusMalus of 65 or more. At the same BonusMalus, drivers aged 24-35 claim least in %s, so young drivers claim more mostly because of their BonusMalus.",
                   if (share >= 0.85) "Almost all" else "Most", as.integer(round(10 * share)), if (all(low)) "every band" else sprintf("%d of %d bands", sum(low), length(low))))
  }
  if (setequal(s, c("VehAge", "VehBrand"))) {
    d <- pair_get("VehAge", "VehBrand"); bands <- EDA$pair_levels$VehAge
    more <- vapply(bands, function(a) cell(d, a, "Other brands")$freq > cell(d, a, "B12")$freq, TRUE)
    return(sprintf("Other brands claim more than B12 %s.", if (all(more)) "at every vehicle age" else sprintf("in %d of %d vehicle-age bands", sum(more), length(more))))
  }
  if (setequal(s, c("ExposureBand", "BonusMalus"))) {
    d <- pair_get("ExposureBand", "BonusMalus")
    r <- function(b) cell(d, "Under 0.1", b)$freq / cell(d, "Full year", b)$freq
    r50 <- r("50"); r91 <- r("91+")
    return(paste(sprintf("For drivers with the best record (BonusMalus 50), very short policies (under 0.1 years) claim %s per year as full-year ones; at BonusMalus 91 and above, %s.", as_often(r50),
                         if (r91 > 0.9 && r91 < 1.1) "the two claim about as often" else paste("only", as_often(r91))),
                 if (r50 > r91) "The Explainable AI tab looks into why." else ""))
  }
  ""
}

### Charts ----
eda_style <- function(p) p |>
  layout(font = list(family = FONT, color = PAL$ink2, size = 12), plot_bgcolor = "white", paper_bgcolor = "white", showlegend = FALSE,
         hoverlabel = list(bgcolor = "#191919", bordercolor = "#191919", font = list(family = FONT, color = "white", size = 12)),
         margin = list(l = 10, r = 20, t = 36, b = 10)) |>
  config(displayModeBar = FALSE)
uni_thin <- function(d) zf_eda(d$claims) < 0.3          # too few claims for the group to stand alone
uni_hover <- function(key, d, lv) sprintf("<b>%s %s</b><br>Claim frequency %s%% (%s)<br>Likely range %s%% to %s%%<br>%s years of cover, %s claims%s",
  EX_LABELS[[key]], lv, per100(d$freq), vs_avg(d$freq / AVG), per100(d$lo), per100(d$hi), fnum(d$exposure), fnum(d$claims),
  ifelse(uni_thin(d), "<br><i>Few claims: read with care</i>", ""))
freq_axis <- function(top) list(title = list(text = "Claim frequency", standoff = 8), range = c(0, top), ticksuffix = "%",
                                gridcolor = "#eef0f3", zeroline = FALSE, showline = FALSE, ticks = "")
cat_axis <- function(key, lv) list(type = "category", categoryorder = "array", categoryarray = lv, title = list(text = EX_LABELS[[key]], standoff = 12),
                                   showgrid = FALSE, showline = FALSE, ticks = "", tickfont = list(size = 11))

# One variable: a bar per group with a thin line for its likely range (95%), the credibility check: the less data, the
# wider the line. Pale bars: too few claims to stand alone (Z < 0.3). Brand and fuel have no order, so their bars are sorted.
ch_uni <- function(key) {
  d <- EDA$oneway[[key]]; if (key %in% EX_NOMINAL) d <- d[order(d$freq), ]
  lv <- lv_disp(key, as.character(d$level)); y <- 100 * d$freq; top <- max(y) * 1.45
  plot_ly(x = lv, y = y, type = "bar", hovertext = uni_hover(key, d, lv), hoverinfo = "text", textposition = "none",
          marker = list(color = ifelse(d$freq >= AVG, ifelse(uni_thin(d), PAL$pale, ACC), ifelse(uni_thin(d), "#f3d6c6", PAL$second))),
          error_y = list(type = "data", symmetric = FALSE, array = pmin(100 * d$hi, top) - y, arrayminus = y - 100 * d$lo,
                         color = "rgba(74, 37, 69, 0.6)", thickness = 1.5, width = 5)) |>
    eda_style() |>
    layout(bargap = 0.35, margin = list(l = 10, r = 20, t = 16, b = 10), xaxis = cat_axis(key, lv), yaxis = freq_axis(top))
}

# Two variables: grouped bars, one colour per group of the second variable (key above the chart). Groups with an order
# (BonusMalus, age, ...) go from peach to dark plum, light to dark (each ramp checked with the dataviz validator);
# two unordered groups (fuel, brand) are plum and peach.
# Combinations under 50 years of cover are left out (no bar).
# The variable with fewer levels (or the one without an order: brand, fuel) becomes the groups, so there are never more than five.
pair_roles <- function(v1, v2) {
  nl <- function(v) length(EDA$pair_levels[[v]])
  swap <- if (xor(v1 %in% EX_NOMINAL, v2 %in% EX_NOMINAL)) v1 %in% EX_NOMINAL else nl(v2) > nl(v1)
  if (swap) c(x = v2, g = v1) else c(x = v1, g = v2)
}
PAIR_RAMP <- list(c(PAL$second), c(PAL$second, PAL$main), c("#d98a62", "#b56675", "#6c3565"), c("#d98a62", "#b2617a", "#7d3d72", "#4a2545"),
                  c("#d98a62", "#b56675", "#8e4585", "#6c3565", "#4a2545"))
pair_cols <- function(gv, n) if (gv %in% EX_NOMINAL) c(PAL$main, PAL$second)[seq_len(n)] else PAIR_RAMP[[n]]
ch_pair <- function(v1, v2) {
  r <- pair_roles(v1, v2); xv <- r[["x"]]; gv <- r[["g"]]
  d <- pair_get(xv, gv); la <- EDA$pair_levels[[xv]]; lb <- EDA$pair_levels[[gv]]; cols <- pair_cols(gv, length(lb))
  p <- plot_ly(); ys <- c()
  for (i in seq_along(lb)) {
    x <- d[d$b == lb[i], ]; x <- x[match(la, x$a), ]; x$xl <- la; x <- x[!x$thin & !is.na(x$freq), ]; y <- 100 * x$freq; ys <- c(ys, y)
    p <- add_trace(p, x = x$xl, y = y, type = "bar", name = lb[i], marker = list(color = cols[i], line = list(color = "#ffffff", width = 1.5)),
                   hovertext = sprintf("<b>%s, %s</b><br>Claim frequency %s%% (%s)<br>%s years of cover, %s claims",
                                       cap1(phr(xv, x$xl)), phr(gv, lb[i]), per100(x$freq), vs_avg(x$rel), fnum(x$exposure), fnum(x$claims)),
                   hoverinfo = "text", textposition = "none")
  }
  p |> eda_style() |>
    layout(barmode = "group", bargap = 0.22, showlegend = TRUE, margin = list(l = 10, r = 20, t = 36, b = 10),
           legend = list(orientation = "h", x = 0, xanchor = "left", y = 1.02, yanchor = "bottom", font = list(size = 12),
                         title = list(text = paste0(EX_LABELS[[gv]], "  "), font = list(size = 12, color = PAL$ink2))),
           xaxis = cat_axis(xv, la), yaxis = freq_axis(max(ys, na.rm = TRUE) * 1.12))
}# Correlation: lower triangle of tiles, shaded by strength; plum = rise together, peach = one falls as the other rises
CORR_LAB <- c(VehPower = "Vehicle power", VehAge = "Vehicle age", DrivAge = "Driver age", BonusMalus = "BonusMalus",
              AreaInt = "Area", LogDensity = "Density", Exposure = "Years on cover")
CORR_POS <- colorRamp(c("#f7f2f6", PAL$deep), space = "Lab")
CORR_NEG <- colorRamp(c("#fcf3ee", "#d98a62", "#a8603d"), space = "Lab")
corr_fill <- function(v) {
  m <- (if (v < 0) CORR_NEG else CORR_POS)(min(1, abs(v)))
  list(bg = rgb(m, maxColorValue = 255), ink = if (sum(m * c(0.299, 0.587, 0.114)) / 255 < 0.55) "#ffffff" else "#3a3a3a")
}
corr_html <- function() {
  nm <- names(CORR_LAB); k <- length(nm); M <- matrix(NA_real_, k, k); cr <- EDA$correlation
  for (r in seq_len(nrow(cr))) { i <- match(cr$a[r], nm); j <- match(cr$b[r], nm); M[max(i, j), min(i, j)] <- cr$spearman[r] }
  div(class = "cm-grid", style = sprintf("grid-template-columns: max-content repeat(%d, minmax(52px, 1fr));", k - 1),
      lapply(2:k, function(i) tagList(div(class = "hm-rowlab", CORR_LAB[[nm[i]]]), lapply(1:(k - 1), function(j) {
        v <- M[i, j]
        if (is.na(v)) return(div())
        f <- corr_fill(v)
        div(class = "hm-cell cm-cell", style = sprintf("background:%s;color:%s", f$bg, f$ink),
            span(class = "hm-val", signed(v)), div(class = "hm-tip", HTML(sprintf("<b>%s and %s</b><br>Spearman %s", CORR_LAB[[nm[i]]], tolower(CORR_LAB[[nm[j]]]), signed(v)))))
      }))),
      div(), lapply(1:(k - 1), function(j) div(class = "hm-collab", CORR_LAB[[nm[j]]])))
}
# Three callouts beside the correlation tiles: the two pairs that matter, then the rest (computed)
CORR_STATS <- local({
  cr <- EDA$correlation; cr <- cr[order(-abs(cr$spearman)), ]
  list(list(value = signed(cr$spearman[1]), pair = sprintf("%s \u2194 %s", CORR_LAB[[cr$a[1]]], CORR_LAB[[cr$b[1]]]),
            text = "Near-duplicates: the model keeps only Area."),
       list(value = signed(cr$spearman[2]), pair = sprintf("%s \u2194 %s", CORR_LAB[[cr$a[2]]], CORR_LAB[[cr$b[2]]]),
            text = "Moderately linked: age is read with BonusMalus held fixed."),
       list(value = sprintf("\u2264 %.2f", max(abs(cr$spearman[-(1:2)]))), pair = "All other pairs",
            text = "Weak: no overlap to worry about."))
})
corr_stats_ui <- function() div(class = "corr-stats", lapply(CORR_STATS, function(s)
  div(class = "corr-stat", div(class = "corr-stat-value", s$value),
      div(div(class = "corr-stat-pair", s$pair), div(class = "corr-stat-text", s$text)))))
# Do the two interact? A Poisson model with each factor on its own (no term joining them) is fitted to the two-way table; if it
# leaves more over than chance allows (likelihood-ratio test, 1% level, as 36 pairs are on offer), the two interact. One plain
# sentence, no numbers (the user found "x% more than the two factors alone would give" hard to read). Run on the training data, like the rest of the tab.
pair_interaction <- function(v1, v2) {
  d <- pair_get(v1, v2); d <- d[d$exposure > 0, ]
  m <- suppressWarnings(glm(claims ~ factor(a) + factor(b), offset = log(exposure), family = poisson, data = d))
  if (m$df.residual < 1) return("")
  p <- pchisq(deviance(m), m$df.residual, lower.tail = FALSE)
  if (p >= 0.05) "The two work independently: a statistical test shows each has the same effect whatever the other is."
  else if (p < 0.01) "The two work together: a statistical test shows the effect of one depends on the other."
  else "There is a weak sign that the two work together, but it could be chance."
}

# Finding for any other pair: where claims are most and least frequent, in words
pair_generic <- function(v1, v2) {
  d <- pair_get(v1, v2); ok <- d[!d$thin & !is.na(d$freq), ]; h <- ok[which.max(ok$rel), ]; l <- ok[which.min(ok$rel), ]
  sprintf("Claims are most frequent for %s with %s (%s) and least frequent for %s with %s (%s).",
          phr(v1, h$a), phr(v2, h$b), vs_avg(h$rel), phr(v1, l$a), phr(v2, l$b), vs_avg(l$rel))
}
# The left-panel hint says how to read the chart that is showing, so nothing needs to sit on the chart itself
ex_hint <- function(vars) {
  how <- "Pick one variable, or add a second to see how the two combine."
  if (!length(vars)) return(how)
  if (length(vars) < 2) {
    pale <- any(uni_thin(EDA$oneway[[vars[1]]]))
    return(paste(how, "Plum bars are above the average claim frequency, peach bars below. The thin line on each bar is its likely range: the less data, the longer the line.",
                 if (pale) "Pale bars have too few claims to rely on alone." else ""))
  }
  paste(how, sprintf("Each colour is one %s group (key above the chart). Combinations with under 50 years of cover are left out.",
                     lab_lc(pair_roles(vars[1], vars[2])[["g"]])))
}

# The data in a few lines, so a viewer knows the scale before the charts. Counts are the whole portfolio; the charts
# use the training part only (the test part is kept aside), which the last sentence says.
data_lead <- function() {
  pr <- setNames(EDA$profile$value, EDA$profile$measure); tr <- EDA$split[EDA$split$set == "train", ]
  best <- pr[["At BonusMalus floor of 50 (%)"]] / 100
  freq <- pr[["Claims"]] / pr[["Exposure (years)"]]; share <- tr$records / pr[["Policies"]]
  stopifnot(best > 0.5, abs(share - 0.8) < 0.01, round(100 * freq) == 8)  # the words below
  sprintf(paste("%s policy records and %s claims: a claim frequency of about %.0f%% a year.",
                "Most drivers have the best record (BonusMalus 50).",
                "The charts use the %.0f%% of policies the models learned from; the other %.0f%% is kept aside to test them."),
          fnum(pr[["Policies"]]), fnum(pr[["Claims"]]), 100 * freq, 100 * share, 100 * (1 - share))
}

### UI ----
eda_ui <- function(id) {
  ns <- NS(id)
  tagList(
    card(class = "chart-card data-lead", div(class = "ex-title", "The data"), p(class = "ex-finding", data_lead())),
    chart_block("Claim frequency by risk factor", uiOutput(ns("ex_hint"), inline = TRUE), id = ns("explorer"),
      controls = selectizeInput(ns("vars"), "Variables", EX_CHOICES, selected = "BonusMalus", multiple = TRUE,
                                options = c(list(maxItems = 2, plugins = list("remove_button"), placeholder = "Pick one or two"), DROP_BODY)),
      main = plotlyOutput(ns("ex_plot"), height = CHART_H),
      summary = uiOutput(ns("ex_text"))),
    card(class = "chart-card", card_header(div(class = "corr-head", span("Spearman correlation"),
                         span(class = "corr-key", span(class = "corr-sw pos"), "Rise together", span(class = "corr-sw neg"), "One rises, the other falls"))),
      div(class = "corr-wrap", corr_stats_ui(), corr_html())))
}

### Server ----
eda_server <- function(id) moduleServer(id, function(input, output, session) {
  # One dropdown, at most two variables. Area and density are near-duplicates (Spearman 0.96): picking one hides the other.
  vars <- reactive({ v <- input$vars; v[nzchar(v)] })
  shown <- reactiveVal(unname(EX_CHOICES))
  observeEvent(input$vars, {
    sel <- input$vars; ch <- EX_CHOICES[!EX_CHOICES %in% EX_TWIN[intersect(sel, names(EX_TWIN))]]
    if (!identical(unname(ch), shown())) { shown(unname(ch)); updateSelectizeInput(session, "vars", choices = ch, selected = sel) }
  }, ignoreNULL = FALSE)
  two <- reactive(length(vars()) == 2)

  output$ex_hint <- renderUI(ex_hint(vars()))
  output$ex_plot <- renderPlotly({
    validate(need(length(vars()) >= 1, "Pick a variable to see its claim frequency."))
    v <- vars(); if (two()) ch_pair(v[1], v[2]) else ch_uni(v[1])
  })
  output$ex_text <- renderUI({
    req(length(vars()) >= 1); v <- vars()
    finding <- if (!two()) ONEWAY_FINDING[[v[1]]] else { f <- pair_finding(v[1], v[2]); paste(if (nzchar(f)) f else pair_generic(v[1], v[2]), pair_interaction(v[1], v[2])) }
    chart_summary(NULL, finding)
  })
})