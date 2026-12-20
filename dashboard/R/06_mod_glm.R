# 06_mod_glm.R - panels specific to the final GLM: relativities, rating plan (with a price calculator), stability, model evolution.
# Registered for the final GLM in EXTRAS (02_registry.R); the shared panels come from 05_mod_model.R.

RP <- FINAL$rating_plan
REL_FACTORS <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Brand", "Fuel", "Area", "Time on cover")
REL_PREFIX <- c(`Vehicle power` = "VehPowerGrp", `Vehicle age` = "VehAgeBand", `Driver age` = "DrivAgeBand", Brand = "VehBrandGrp", Fuel = "VehGas")
REL_NOTES <- c(
  BonusMalus = "Rises 3.8% a point from 50 to 65, stays flat from 65 to 90, then rises 3.8% a point to the cap at 125 (6.6 times the 50 rate). The base GLM's single straight line misses the flat stretch.",
  `Driver age` = "Once BonusMalus is in the model, 24-35 is the cheapest group (0.62). 18-23 is 14% above 36-55, but with wide limits (0.91 to 1.43): there are few young drivers.",
  `Vehicle age` = "Cars aged 5-9 claim 14% more than cars under 5; older cars claim less, down to 29% less at 15 years and over.",
  `Vehicle power` = "Power 10 and over costs 16% more than 4-9. Levels 4 to 9 are one group because their differences were noise (step 10b).",
  Brand = "Brands other than B12 claim 36% more, a gap that holds in every bootstrap refit.",
  Fuel = "Regular cars are 7% cheaper than Diesel. The 95% limits just include 1; the multiplier keeps its direction in 94% of bootstrap refits.",
  Area = "Each step from A (rural) to E (dense) adds 15%, so E is 1.73 times A.",
  `Time on cover` = "Claims grow with exposure to the power 0.77, not in strict proportion: short policies claim more per day. The term is fitted so the other multipliers are right, but it is not charged; the tariff is a full-year price.")

glm_relativity_table <- function(f) {
  d <- RP$relativities[RP$relativities$factor == f, ]; bt <- FINAL$bootstrap
  if (f == "Area") {
    k <- 0:4; r <- bt[bt$term == "AreaInt", ]
    lim <- function(v) ifelse(k == 0, NA, v^k)
    d$q_lo <- lim(r$quasi_lo); d$q_hi <- lim(r$quasi_hi); d$b_lo <- lim(r$boot_lo); d$b_hi <- lim(r$boot_hi)
  } else {
    m <- match(paste0(REL_PREFIX[[f]], d$level), bt$term)
    d$q_lo <- bt$quasi_lo[m]; d$q_hi <- bt$quasi_hi[m]; d$b_lo <- bt$boot_lo[m]; d$b_hi <- bt$boot_hi[m]
  }
  d
}

glm_price <- function(power, vehage, drivage, bm, brand, fuel, area) {
  lk <- RP$lookups; clamp <- function(x, t) t$level[match(min(max(x, min(t$raw)), max(t$raw)), t$raw)]
  lv <- c(`Vehicle power` = clamp(power, lk$`Vehicle power`), `Vehicle age` = clamp(vehage, lk$`Vehicle age`), `Driver age` = clamp(drivage, lk$`Driver age`),
          BonusMalus = clamp(bm, lk$BonusMalus), Brand = lk$Brand$level[lk$Brand$raw == brand], Fuel = fuel, Area = area)
  raw <- c(power, vehage, drivage, bm, brand, fuel, area)
  rel <- vapply(names(lv), function(f) RP$relativities$relativity[RP$relativities$factor == f & RP$relativities$level == lv[[f]]], 0)
  data.frame(Factor = c("Base rate", names(lv)), `Policy value` = c("", raw), `Rating level` = c(paste(RP$base_profile, collapse = ", "), lv),
             Multiplier = c(NA, rel), Rate = RP$base_rate * cumprod(c(1, rel)), check.names = FALSE)
}

glm_panels_before <- function(id) {
  ns <- NS(id)
  list(
    nav_panel("Relativities",
      layout_columns(col_widths = c(3, 9),
        card(selectInput(ns("rel_pick"), "Rating factor", REL_FACTORS), uiOutput(ns("rel_note"))),
        chart_card(textOutput(ns("t_rel"), inline = TRUE), plotlyOutput(ns("rel_plot"), height = "400px"),
                   card_footer(how_note(textOutput(ns("w_rel_how"), inline = TRUE)))))
      , card(card_header("Coefficients (log scale) and multipliers"), dt_out(ns("coefs")))),
    nav_panel("Rating plan",
      layout_columns(col_widths = c(4, 8),
        card(card_header("Price a policy"),
             layout_columns(col_widths = c(6, 6),
               selectInput(ns("c_power"), "Vehicle power", RP$lookups$`Vehicle power`$raw, selected = 6),
               numericInput(ns("c_vehage"), "Vehicle age (years)", 7, min = 0, max = 40),
               numericInput(ns("c_drivage"), "Driver age", 28, min = 18, max = 90),
               numericInput(ns("c_bm"), "BonusMalus", 50, min = 50, max = 230),
               selectInput(ns("c_brand"), "Brand", RP$lookups$Brand$raw, selected = "B2"),
               selectInput(ns("c_fuel"), "Fuel", c("Diesel", "Regular"), selected = "Regular"),
               selectInput(ns("c_area"), "Area", LETTERS[1:5], selected = "C")),
             note("Defaults are the worked example from the notes.")),
        card(card_header("Expected claims for a full year"), uiOutput(ns("c_result")), dt_out(ns("c_table")))),
      card(card_header("Rating plan: base rate × multipliers"), uiOutput(ns("plan_base")),
           layout_columns(col_widths = c(6, 6), dt_out(ns("plan_main")), dt_out(ns("plan_bm"))),
           div(class = "mt-2", downloadButton(ns("plan_csv"), "Download the full rating plan (CSV)", class = "btn-sm btn-outline-primary")))))
}

glm_panels_after <- function(id) {
  ns <- NS(id)
  list(
    nav_panel("Stability",
      uiOutput(ns("stab_kpis")),
      layout_columns(col_widths = c(7, 5),
        chart_card("Thin segments move most between refits", plotlyOutput(ns("stab_plot"), height = "300px"),
                   card_footer(read_note("For each group of test policies, the median movement of a policy's price (relative to the portfolio average) across 500 bootstrap refits, as a coefficient of variation.",
                                         with(FINAL$price_stability, sprintf("A typical policy's relative price moves by about %.1f%% between refits; drivers aged 18-23 (%.1f%%) and BonusMalus above 100 (%.1f%%) move about twice as much, because they rest on few claims. These are the segments where credibility weighting or judgement should be applied.",
                                           median_cv_relative_pct[group == "All test policies"], median_cv_relative_pct[group == "Driver aged 18-23"], median_cv_relative_pct[group == "BonusMalus above 100"]))))),
        card(card_header("BonusMalus slopes across refits"), dt_out(ns("stab_slopes")),
             note("Both rising segments are positive in every refit. The 65-90 segment is flat by construction."))),
      card(card_header("Every multiplier under resampling"), dt_out(ns("stab_table")),
           note("Same side of 1: share of refits where the multiplier stays on the same side of 1.0 as the fitted value. SE ratio near 1 means the bootstrap confirms the model's own standard errors."))),
    nav_panel("Model evolution",
      card(card_header("Model Evolution table"), dt_out(ns("evo_table")),
           note("Every model goes through the same validation suite. CV deviance is the 10-fold cross-validation score used to make each choice; test data were used only to report.")),
      chart_card("CV deviance fell from 14,760 to 14,668; the final model is best on all three measures", plotlyOutput(ns("evo_plot"), height = "280px"),
                 card_footer(read_note("The three scores of each Model Evolution row: CV deviance and test deviance (lower is better) and test Gini (higher is better).",
                                       "The scores improved at every step except row 3, where the elastic net kept no interaction and the model stayed the same. The biggest single gain came from the time-on-cover fix (row 4, CV −55). The final simplification (row 5) removed 6 parameters and still improved all three scores."))),
      card(card_header("Evidence behind each step"),
        accordion(open = FALSE,
          accordion_panel("Row 2 · Automated feature search", dt_out(ns("ev_search")),
                          note("For each variable, 7 candidate shapes were offered to a lasso and scored by CV. BonusMalus gained most from a curved shape, which became hinges at 65 and 90.")),
          accordion_panel("Row 3 · Elastic net and the noise benchmark", dt_out(ns("ev_noise")), dt_out(ns("ev_pairs")),
                          note("94 columns of random numbers improve the training fit even more than the 94 real interaction columns, and both make CV and test worse. The interactions are fitting noise.")),
          accordion_panel("Row 4 · Residual-driven fix", dt_out(ns("ev_fix")), dt_out(ns("ev_expo")),
                          note("The residuals showed short policies claiming more than predicted, in single-record and merged policies alike. A log-exposure term fixed it (CV −55, test −8.6).")),
          accordion_panel("Row 5 · Final simplification", dt_out(ns("ev_simplify")), uiOutput(ns("ev_move")),
                          note("The rule: fewest parameters within 5 CV points of the best. It picked dropping vehicle power; the documented exception keeps it as 4-9 / 10+ (see the notes).")))),
      card(card_header("Diagnostics of any model in the table"),
           selectInput(ns("evo_pick"), NULL, setNames(FINAL$evolution$slug, paste0(seq_len(nrow(FINAL$evolution)), ". ", FINAL$evolution$model)), width = "40%"),
           uiOutput(NS(ns("evo"))("kpis")), model_validation_ui(ns("evo")))))
}

glm_server <- function(id) moduleServer(id, function(input, output, session) {
  ### Relativities ----
  output$rel_note <- renderUI(what_note(REL_NOTES[[input$rel_pick]]))
  output$w_rel_how <- renderText(switch(input$rel_pick,
    BonusMalus = "The BonusMalus multiplier at each value from 50 to the cap at 125, relative to 50. The blue band is the 95% range across 500 bootstrap refits; the dashed line is the base GLM's straight line.",
    `Time on cover` = "Expected claims for part of a year as a share of a full year's claims (curve), against strict pro rata (dashed line). Above the dashed line, short policies claim more per day of cover.",
    "Multipliers relative to the base level (1.0, dotted line), log scale. Grey: 95% limits from the model, scaled for overdispersion. Blue: 95% range across 500 bootstrap refits. Limits that cross 1.0 mean the level is not clearly different from the base."))
  output$t_rel <- renderText(switch(input$rel_pick,
    BonusMalus = "BonusMalus: the strongest factor, up to 6.6 times the best record",
    `Time on cover` = sprintf("Time on cover: half a year carries %.0f%% of a full year's expected claims", 100 * 0.5^RP$exposure_power),
    { d <- RP$relativities[RP$relativities$factor == input$rel_pick, ]; sprintf("%s: multipliers from %.2f to %.2f", input$rel_pick, min(d$relativity), max(d$relativity)) }))
  output$rel_plot <- renderPlotly(switch(input$rel_pick,
    BonusMalus = ch_bm_curve(FINAL$bm_curve),
    `Time on cover` = ch_exposure_curve(FINAL$exposure_curve, RP$exposure_power),
    ch_relativity(glm_relativity_table(input$rel_pick))))
  output$coefs <- renderDT(dt_table(with(FINAL$coefficients, data.frame(Term = term, Estimate = sprintf("%.4f", estimate), `Std. error` = sprintf("%.4f", se),
    `p-value` = ifelse(p < 0.001, "<0.001", sprintf("%.3f", p)), Multiplier = sprintf("%.4f", relativity), `95% limits` = sprintf("%.3f to %.3f", lo, hi), check.names = FALSE))))

  ### Rating plan and calculator ----
  quote <- reactive({
    req(input$c_power, input$c_brand, input$c_fuel, input$c_area)
    num <- function(x, lo) if (is.null(x) || is.na(x)) lo else x
    glm_price(as.numeric(input$c_power), num(input$c_vehage, 0), num(input$c_drivage, 18), num(input$c_bm, 50), input$c_brand, input$c_fuel, input$c_area)
  })
  output$c_result <- renderUI({
    r <- tail(quote()$Rate, 1)
    div(class = "quote", div(class = "quote-value", sprintf("%.4f", r)),
        div(class = "quote-caption", sprintf("claims a year: about one claim every %.0f years, %.2f times the base profile", 1 / r, r / RP$base_rate)))
  })
  output$c_table <- renderDT({ q <- quote(); q$Multiplier <- ifelse(is.na(q$Multiplier), "", sprintf("%.4f", q$Multiplier)); q$Rate <- sprintf("%.4f", q$Rate)
    names(q)[5] <- "Running rate"; dt_table(q) })
  output$plan_base <- renderUI(note(HTML(sprintf("<b>Base rate %.4f</b> claims a year for: %s. Multiply by one multiplier per factor. %s",
    RP$base_rate, paste(names(RP$base_profile), RP$base_profile, collapse = ", "), RP$note))))
  output$plan_main <- renderDT({ d <- RP$relativities[RP$relativities$factor != "BonusMalus", ]
    dt_table(data.frame(Factor = d$factor, Level = d$level, Multiplier = sprintf("%.4f", d$relativity))) })
  output$plan_bm <- renderDT({ d <- RP$relativities[RP$relativities$factor == "BonusMalus", ]; d <- d[as.numeric(d$level) %% 5 == 0, ]
    dt_table(data.frame(BonusMalus = d$level, Multiplier = sprintf("%.4f", d$relativity)), page = 8) })
  output$plan_csv <- downloadHandler(filename = "rating_plan_glm_final.csv", content = function(f) {
    write.csv(rbind(data.frame(factor = "Base rate (full year)", level = paste(names(RP$base_profile), RP$base_profile, collapse = ", "), relativity = RP$base_rate),
                    RP$relativities), f, row.names = FALSE)
  })

  ### Stability ----
  output$stab_kpis <- renderUI({ ps <- FINAL$price_stability; all <- ps[ps$group == "All test policies", ]
    kpi_row(kpi("Bootstrap refits", "500", "Whole policy groups resampled with replacement"),
            kpi("Bootstrap / model standard errors", sprintf("%.2f", median(FINAL$bootstrap$se_ratio)), "Median ratio: the overdispersion correction is the right size"),
            kpi("Typical price movement", fpct(all$median_cv_relative_pct), sprintf("Median per policy; 90%% under %s", fpct(all$p90_cv_relative_pct))),
            kpi("Overall level movement", fpct(all$overall_level_cv_pct), "Set separately through the base rate")) })
  output$stab_plot <- renderPlotly(ch_price_stability(FINAL$price_stability))
  output$stab_slopes <- renderDT(dt_table(with(FINAL$bm_slopes, data.frame(Segment = segment, `% per point` = sprintf("%+.2f", pct_per_point),
    `95% range` = sprintf("%.2f to %.2f", lo, hi), `Positive in refits` = sprintf("%.0f%%", 100 * share_positive), check.names = FALSE))))
  output$stab_table <- renderDT(dt_table(with(FINAL$bootstrap, data.frame(Term = term, Multiplier = sprintf("%.3f", relativity),
    `Bootstrap 95%` = sprintf("%.3f to %.3f", boot_lo, boot_hi), `Model 95%` = sprintf("%.3f to %.3f", quasi_lo, quasi_hi),
    `SE ratio` = sprintf("%.2f", se_ratio), `Same side of 1` = sprintf("%.1f%%", 100 * same_side_of_1), check.names = FALSE))))

  ### Model evolution ----
  output$evo_table <- renderDT(dt_table(with(FINAL$evolution, data.frame(Row = seq_along(slug), Model = model, Change = sub("^[0-9]+\\. ", "", step), Parameters = parameters,
    `CV deviance` = fnum(cv_deviance, 1), `Test deviance` = fnum(test_deviance, 1), `Test Gini` = sprintf("%.3f", test_gini),
    `Actual / predicted` = sprintf("%.3f", test_actual_over_predicted), check.names = FALSE))))
  output$evo_plot <- renderPlotly(ch_evolution(FINAL$evolution))
  output$ev_search <- renderDT(dt_table(with(FINAL$feature_search, data.frame(Variable = variable, Shape = shape, Columns = columns,
    `CV deviance` = fnum(cv_deviance, 1), `vs best shape` = fsigned(vs_best, 1), check.names = FALSE)), page = 7))
  output$ev_noise <- renderDT(dt_table(with(FINAL$interactions$noise, data.frame(Model = model, `Training deviance` = fnum(training_deviance, 1),
    `CV deviance` = fnum(cv_deviance, 1), `Test deviance` = fnum(test_deviance, 1), check.names = FALSE))))
  output$ev_pairs <- renderDT(dt_table(with(FINAL$interactions$single_pairs, data.frame(`Interaction tried alone` = pair, Columns = columns,
    `CV vs no interaction` = fsigned(cv_vs_glm, 1), `p-value` = sprintf("%.3f", p_value_quasi), check.names = FALSE)), page = 5))
  output$ev_fix <- renderDT(dt_table(with(FINAL$fix_candidates, data.frame(Option = option, Parameters = parameters, `CV deviance` = fnum(cv_deviance, 1),
    `CV change` = fsigned(cv_vs_step7, 1), `Folds better` = folds_better, `Test change` = fsigned(test_vs_step7, 1), check.names = FALSE))))
  output$ev_expo <- renderDT(dt_table(with(FINAL$exposure_diagnostics, data.frame(View = view, `Years on cover` = band, Records = fnum(records),
    `Actual claims` = fnum(actual), `Expected (no fix)` = fnum(expected, 1), `Actual / expected` = sprintf("%.2f (%.2f to %.2f)", ae, lo, hi), check.names = FALSE)), page = 5))
  output$ev_simplify <- renderDT({ d <- FINAL$simplify_candidates
    dt_table(data.frame(Stage = d$stage, Option = d$option, Parameters = d$parameters, `CV deviance` = fnum(d$cv_deviance, 1), `Test deviance` = fnum(d$test_deviance, 1),
      `vs best` = ifelse(is.na(d$vs_best), "", sprintf("%.1f", d$vs_best)),
      Decision = ifelse(d$chosen %in% c(TRUE, "TRUE"), "Chosen", ifelse(d$rule_pick %in% c(TRUE, "TRUE"), "Rule's pick", "")), check.names = FALSE)) })
  output$ev_move <- renderUI({ m <- FINAL$price_movement
    note(sprintf("Price movement against row 4: median %+.1f%%; 90%% of policies between %.1f%% and %+.1f%%; %.0f%% within 5%%; rank correlation %.3f.",
                 m$median_change_pct, m$p5_pct, m$p95_pct, 100 * m$share_within_5pct, m$rank_correlation)) })
  model_server("evo", reactive(input$evo_pick))
})
