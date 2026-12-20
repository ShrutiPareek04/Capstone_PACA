# 04_mod_eda.R - EDA tab: portfolio, univariates (one-way), bivariates, credibility checks, the five feature decisions.
library(bslib); library(DT)

ONEWAY_CHOICES <- setNames(names(EDA$oneway), vapply(EDA$oneway, function(d) as.character(d$variable[1]), ""))
DECISION_CV_KEY <- c(`Vehicle age` = "VehAge", `BonusMalus cap` = "BonusMalus cap", Brand = "Brand", `Area or density` = "Area or density", `Driver age` = "DrivAge")
DECISION_CHOSEN <- c(VehAge = "Bands 0-4/5-9/10-14/15+", `BonusMalus cap` = "Curve, cap 125", Brand = "B12 / Other",
                     `Area or density` = "Area as 1-5", DrivAge = "Bands 18-23/24-35/36-55/56+")
ONEWAY_NOTES <- c(
  ExposureBand = "Short policies claim more per year on cover than pro rata would suggest. This pattern led to the residual-driven fix (the time-on-cover term).",
  VehPower = "Frequency moves unevenly across power levels (power 8 is the lowest). The final model keeps two groups, 4-9 and 10+, because levels 5 to 9 could not be told apart.",
  VehAge = "Risk rises to a peak at 5-9 years and then falls, so vehicle age enters as four bands rather than a straight line.",
  DrivAge = "Young drivers claim most here, but much of that is carried by BonusMalus. See Feature decisions for the age effect once BonusMalus is allowed for.",
  BonusMalus = "Frequency rises from the bonus floor (50) to about 60, stays roughly flat up to 90, then climbs steeply. That shape is why the GLM uses hinges at 65 and 90. Values above 125 are capped because too few policies sit there to price.",
  VehBrand = "B12 is clearly below every other brand; the others overlap. Brand enters as B12 against all others (see Credibility).",
  VehGas = "Regular cars claim less in the raw data. In the final model the gap is 7%, and its 95% limits just include 1.",
  Area = "Frequency rises steadily from A (rural) to E (dense), so Area enters as a scale from 1 to 5.",
  Density = "Density tells the same story as Area (correlation 0.97). Area is used because it scores better and is easier to explain.")

eda_ui <- function(id) {
  ns <- NS(id)
  navset_card_underline(
    nav_panel("Portfolio",
      uiOutput(ns("kpis")),
      layout_columns(col_widths = c(7, 5),
        chart_card("Most records cover less than half a year", plotlyOutput(ns("expo_hist"), height = "330px"),
                   card_footer(read_note("Each bar counts policy records by the share of a year they were on cover (exposure); 1.0 is a full year.",
                     "Most records are short: 22% cover under 0.1 years, with further peaks at half a year and a full year. Short records turn out to claim more per year than pro rata, which is why the GLM has a time-on-cover term (step 10)."))),
        card(card_header("Train / test split"), dt_out(ns("split")),
             note("Split 80/20 by policy group, so pieces of one policy never sit on both sides. Ten CV folds are drawn the same way inside the training data."),
             card_header("Caps applied"), dt_out(ns("caps")))),
      layout_columns(col_widths = c(6, 6),
        card(card_header("Portfolio profile"), dt_out(ns("profile"))),
        card(card_header("Split policies"), dt_out(ns("split_records")),
             note("Many records continue the previous record exactly (same driver, car and area). They are pieces of one policy split over time, so they are kept together in every split.")))),
    nav_panel("Univariate",
      layout_columns(col_widths = c(3, 9),
        card(selectInput(ns("ow_var"), "Variable", ONEWAY_CHOICES, selected = "BonusMalus"), uiOutput(ns("ow_note"))),
        chart_card(textOutput(ns("ow_title"), inline = TRUE), plotlyOutput(ns("ow_plot"), height = "460px"),
                   card_footer(read_note("Points: claims per policy-year at each level, with 95% limits (Garwood exact); the dashed line is the portfolio average. Bars below: the policy-years behind each level. Wide limits over a small bar mean too little data to trust that point. The conclusion for the chosen variable is on the left.")))),
      card(card_header("One-way table"), dt_out(ns("ow_table")))),
    nav_panel("Bivariate",
      chart_card("Within each BonusMalus band, drivers aged 24-35 claim least", plotlyOutput(ns("bv_age_bm"), height = "380px"),
                 card_footer(read_note("One panel per BonusMalus band; inside each, claim frequency by driver age band with 95% limits. Open circles are thin cells (under 50 policy-years) whose frequency is not credible.",
                     "Almost all young drivers (18-23) sit at BonusMalus 65 or above, so much of their high raw frequency is really a BonusMalus effect. With BonusMalus held fixed, drivers aged 24-35 claim least, which is what the GLM's driver-age multipliers show."))),
      layout_columns(col_widths = c(6, 6),
        chart_card("Other brands claim more than B12, most clearly on newer cars", plotlyOutput(ns("bv_veh_brand"), height = "340px"),
                   card_footer(read_note("Claim frequency by vehicle age band for B12 (blue) and all other brands (orange), with 95% limits.",
                     "Other brands claim more at every vehicle age, most clearly on cars under 10 years (0.090 against 0.064 at 0-4 years). Few B12 cars are older than 10, so the limits there are wide. Brand and vehicle age enter as separate factors; the elastic net (step 8) found no interaction worth keeping."))),
        card(card_header("Only Area and density move together"),
             radioButtons(ns("corr_method"), NULL, c(`Spearman (rank)` = "spearman", Pearson = "pearson"), inline = TRUE),
             plotlyOutput(ns("corr_heat"), height = "340px"),
             read_note("Correlation between each pair of rating variables on the training data: blue is positive, red negative, grey near zero. Switch between rank (Spearman) and Pearson above.",
                       "Area and density (0.96 rank, 0.97 Pearson) are near duplicates, so only Area is used. Driver age and BonusMalus (about −0.5) explain why the driver-age effect changes once BonusMalus is in the model. All other pairs are weak."),
             accordion(open = FALSE, accordion_panel("Table view", dt_out(ns("correlation"))))))),
    nav_panel("Credibility",
      uiOutput(ns("cred_kpis")),
      layout_columns(col_widths = c(4, 8),
        card(card_header("What credibility means here"),
             note(HTML(sprintf("Z is how much weight a level's own claims can carry on their own. Under the classical rule, <b>full credibility (Z = 1) needs %s claims</b>: enough for a 90%% chance that the observed frequency is within 5%% of the true one. Below that, Z = &radic;(claims / %s).", fnum(EDA$credibility$full_standard), fnum(EDA$credibility$full_standard)))),
             note("A low Z does not make a level wrong. It means its own data are too few to price it alone, which is why thin levels are grouped, banded or put on a slope in the model."),
             radioButtons(ns("cred_view"), "Levels", c(`The model's rating levels` = "model", `Raw EDA levels` = "raw")),
             selectInput(ns("cred_var"), "Variable", choices = NULL),
             uiOutput(ns("cred_note"))),
        chart_card(textOutput(ns("t_cred"), inline = TRUE), plotlyOutput(ns("cred_plot"), height = "380px"),
                   card_footer(read_note("Bars: the credibility factor Z of each level, from 0 to 1; the dotted line is full credibility. Z grows with the square root of the level's claims.",
                                         textOutput(ns("w_cred"), inline = TRUE))))),
      card(card_header("Credibility of every level"), dt_out(ns("cred_table"))),
      chart_card("B12 stands apart from the other brands", plotlyOutput(ns("brand_cred"), height = "380px"),
                 card_footer(read_note("Each brand's relativity to B12 (the diamond at 1.0), from a model with all other factors, with 95% limits; brands are ordered from lowest to highest.",
                     "B12 stands clearly below every other brand. Most other brands sit between 1.2 and 1.4 with overlapping limits. B11 looks higher but rests on only 569 policy-years, and a separate B11 level did not improve the test score (step 10). So brand enters as B12 against the rest."))),
      layout_columns(col_widths = c(6, 6),
        card(card_header("Brand credibility"), dt_out(ns("brand_table"))),
        card(card_header("Two-way cells"),
             radioButtons(ns("bv_pick"), NULL, c(`Driver age x BonusMalus` = "age_bm", `Vehicle age x brand` = "veh_brand"), inline = TRUE),
             dt_out(ns("bv_table")),
             note("Cells under 50 policy-years are flagged as thin and are not used to draw conclusions. Two-way cells are thinner than one-way levels, so their Z is lower.")))),
    nav_panel("Feature decisions",
      card(card_header("The five feature decisions"), dt_out(ns("decisions"))),
      layout_columns(col_widths = c(6, 6),
        card(card_header("Cross-validation evidence"),
             selectInput(ns("dec_pick"), NULL, names(DECISION_CV_KEY), width = "60%"),
             plotlyOutput(ns("dec_cv"), height = "300px"),
             read_note("For the decision picked above, the 10-fold cross-validation deviance of each option, measured from the best one (0); shorter bars are better. Blue is the option chosen.",
                       textOutput(ns("w_dec"), inline = TRUE))),
        chart_card("Once BonusMalus is allowed for, ages 24-35 are the lowest risk", plotlyOutput(ns("drivage_adj"), height = "360px"),
                   card_footer(read_note("Driver-age relativity to ages 41-45 (log scale), from a model without BonusMalus (grey) and one allowing for it (blue), with 95% limits.",
                     "Without BonusMalus, drivers aged 18-20 look 3.2 times as risky as 41-45; allowing for it, 1.6 times. Ages 24-35 become the cheapest (0.62-0.71). Age was picking up the BonusMalus effect, so the GLM's age bands are set with BonusMalus in the model."))))))
}

eda_server <- function(id) moduleServer(id, function(input, output, session) {
  prof <- setNames(EDA$profile$value, EDA$profile$measure)
  output$kpis <- renderUI(kpi_row(
    kpi("Policy records", fnum(prof[["Policies"]]), "Provence-Alpes-Côte d'Azur (R93)"),
    kpi("Policy-years", fnum(prof[["Exposure (years)"]]), sprintf("Mean %.2f years per record", prof[["Mean exposure (years)"]])),
    kpi("Claims", fnum(prof[["Claims"]]), sprintf("%.1f%% of records have a claim", prof[["Policies with a claim (%)"]])),
    kpi("Claim frequency", sprintf("%.4f", prof[["Claim frequency"]]), "Claims per policy-year")))
  output$expo_hist <- renderPlotly(ch_exposure_hist(EDA$exposure_hist))
  output$split <- renderDT(dt_table(with(EDA$split, data.frame(Set = tools::toTitleCase(set), Records = fnum(records), `Policy-years` = fnum(exposure),
                                                              Claims = fnum(claims), Frequency = sprintf("%.4f", freq), check.names = FALSE))))
  output$caps <- renderDT(dt_table(with(EDA$caps, data.frame(Variable = variable, Cap = cap, `Records changed` = fnum(rows_changed), `Largest value before` = max_before, check.names = FALSE))))
  fmt_measure <- function(m, v) ifelse(grepl("^Share", m), sprintf("%.1f%%", 100 * v), ifelse(grepl("frequency", m, ignore.case = TRUE), sprintf("%.4f", v), ifelse(abs(v) >= 100, fnum(v),
    ifelse(abs(v) < 1 & v != 0, sprintf("%.2f", v), ifelse(v == round(v), fnum(v), sprintf("%.1f", v))))))
  output$profile <- renderDT(dt_table(data.frame(Measure = EDA$profile$measure, Value = fmt_measure(EDA$profile$measure, EDA$profile$value))))
  output$split_records <- renderDT(dt_table(data.frame(Measure = EDA$split_records$measure, Value = fmt_measure(EDA$split_records$measure, EDA$split_records$value))))

  ow <- reactive(EDA$oneway[[input$ow_var]])
  output$ow_title <- renderText({
    d <- ow(); hi <- which.max(d$freq); lo <- which.min(d$freq)
    sprintf("%s: frequency ranges from %.3f (%s) to %.3f (%s)", d$variable[1], d$freq[lo], d$level[lo], d$freq[hi], d$level[hi])
  })
  output$ow_note <- renderUI(what_note(ONEWAY_NOTES[[input$ow_var]]))
  output$ow_plot <- renderPlotly(ch_oneway(ow(), as.character(ow()$variable[1])))
  output$ow_table <- renderDT(dt_table(with(ow(), data.frame(Level = level, Policies = fnum(policies), `Policy-years` = fnum(exposure, 1), Claims = fnum(claims),
                                                              Frequency = sprintf("%.4f", freq), `95% limits` = sprintf("%.4f to %.4f", lo, hi), check.names = FALSE))))

  output$bv_age_bm <- renderPlotly(ch_bivar_age_bm(EDA$bivariate_age_bm))
  output$bv_veh_brand <- renderPlotly(ch_vehage_brand(EDA$bivariate_vehage_brand))
  output$corr_heat <- renderPlotly(ch_correlation(EDA$correlation, input$corr_method))
  output$correlation <- renderDT({
    d <- EDA$correlation[order(-abs(EDA$correlation$spearman)), ]
    dt_table(data.frame(`Variable 1` = d$a, `Variable 2` = d$b, Pearson = sprintf("%.2f", d$pearson), Spearman = sprintf("%.2f", d$spearman),
                        `Above 0.8` = ifelse(d$above_0.8 %in% c(TRUE, "TRUE"), "Yes", ""), check.names = FALSE), page = 8)
  })

  output$brand_cred <- renderPlotly(ch_brand_credibility(EDA$brand_credibility))
  output$brand_table <- renderDT(dt_table(with(EDA$brand_credibility, data.frame(Brand = VehBrand, `Policy-years` = fnum(exposure), Claims = fnum(claims),
    Frequency = sprintf("%.4f", freq), `SE % of frequency` = sprintf("%.1f", se_pct_of_freq), `Relativity to B12` = ifelse(is.na(relativity), "1 (reference)",
    sprintf("%.2f (%.2f to %.2f)", relativity, rel_lo, rel_hi)), check.names = FALSE))))
  output$bv_table <- renderDT({
    d <- if (input$bv_pick == "age_bm") EDA$bivariate_age_bm else EDA$bivariate_vehage_brand
    lab <- if (input$bv_pick == "age_bm") c("Driver age", "BonusMalus") else c("Vehicle age", "Brand")
    out <- data.frame(d[[1]], d[[2]], fnum(d$exposure, 1), fnum(d$claims), sprintf("%.3f", d$freq), sprintf("%.2f", d$Z),
                      ifelse(d$credible %in% c(TRUE, "TRUE"), "", "Thin"))
    names(out) <- c(lab, "Policy-years", "Claims", "Frequency", "Z", "Flag")
    dt_table(out, page = 8)
  })

  ### Credibility of every level ----
  CR <- EDA$credibility
  output$cred_kpis <- renderUI(kpi_row(
    kpi("Full credibility standard", paste(fnum(CR$full_standard), "claims"), "90% chance of being within 5% of the true frequency"),
    kpi("Raw EDA levels with Z under 0.3", sprintf("%d of %d", sum(CR$raw$Z < 0.3), nrow(CR$raw)), "Fine levels: many are too thin to price alone"),
    kpi("Model rating levels with Z under 0.3", sprintf("%d of %d", sum(CR$model$Z < 0.3), nrow(CR$model)),
        paste(paste(with(CR$model[CR$model$Z < 0.3, ], paste(variable, level)), collapse = " and "), "- both on fitted slopes"))))
  cred_d <- reactive(CR[[input$cred_view]])
  observe({ v <- unique(cred_d()$variable); updateSelectInput(session, "cred_var", choices = v, selected = if (isTRUE(isolate(input$cred_var) %in% v)) isolate(input$cred_var) else "BonusMalus") })
  cred_one <- reactive({ req(input$cred_var); d <- cred_d()[cred_d()$variable == input$cred_var, ]; req(nrow(d) > 0); d })
  output$t_cred <- renderText({ d <- cred_one(); lo <- which.min(d$Z); hi <- which.max(d$Z)
    sprintf("%s: Z from %.2f (%s, %s claims) to %.2f (%s)", d$variable[1], d$Z[lo], d$level[lo], fnum(d$claims[lo]), d$Z[hi], d$level[hi]) })
  output$cred_plot <- renderPlotly(ch_credibility(cred_one(), CR$full_standard))
  output$w_cred <- renderText({ d <- cred_one()
    sprintf("%d of %d levels of %s are fully credible and %d %s Z under 0.3. A low-Z level cannot be priced from its own claims alone, which is why the model groups, bands or smooths such levels.",
            sum(d$Z >= 1), nrow(d), d$variable[1], sum(d$Z < 0.3), if (sum(d$Z < 0.3) == 1) "has" else "have") })
  output$cred_note <- renderUI({ h <- CR$handling[[input$cred_var]]; tagList(if (!is.null(h)) note(tags$b("In the model: "), h),
    if (input$cred_view == "model") note(CR$handling[["Model levels"]])) })
  output$cred_table <- renderDT({ d <- cred_d()
    dt_table(data.frame(Variable = d$variable, Level = d$level, Claims = fnum(d$claims), `Policy-years` = fnum(d$exposure, 1), Frequency = sprintf("%.4f", d$freq),
                        Z = sprintf("%.2f", d$Z), check.names = FALSE), page = 10) })

  output$decisions <- renderDT(dt_table(data.frame(Decision = EDA$decisions$decision, Chosen = EDA$decisions$chosen, Why = EDA$decisions$why)))
  output$dec_cv <- renderPlotly({
    key <- DECISION_CV_KEY[[input$dec_pick]]
    ch_decision_cv(EDA$decision_cv[EDA$decision_cv$decision == key, ], DECISION_CHOSEN[[key]])
  })
  output$w_dec <- renderText({
    key <- DECISION_CV_KEY[[input$dec_pick]]; d <- EDA$decision_cv[EDA$decision_cv$decision == key, ]; ch <- d[d$option == DECISION_CHOSEN[[key]], ]
    if (nrow(ch) == 0) return("Options within about 5 points of the best are a tie, and then the simpler one is preferred.")
    if (ch$vs_best < 0.05) sprintf("The chosen option, %s, scores best.", ch$option)
    else if (ch$vs_best <= 5) sprintf("The chosen option, %s, is %.1f points from the best: within about 5 points is a tie, and then the simpler option is preferred.", ch$option, ch$vs_best)
    else if (any(grepl("hindsight", d$option))) sprintf("The chosen option, %s, is %.1f points behind the best bar, but that option was built by looking at the same data (hindsight). When its groups were re-chosen inside each fold it lost, so the simpler grouping was kept.", ch$option, ch$vs_best)
    else sprintf("The chosen option, %s, is %.1f points behind the best; the decisions table above gives the reason.", ch$option, ch$vs_best) })
  output$drivage_adj <- renderPlotly(ch_drivage_adjusted(EDA$drivage_adjusted))
})
