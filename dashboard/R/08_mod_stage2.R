# 08_mod_stage2.R - Stage 2 panels: Model A (GAM) and Model B (XGBoost) extras, the head-to-head comparison, and the XAI tab.
# The challenger panels are registered in EXTRAS (02_registry.R), so each challenger tab = shared model view + these panels.
# Everything is read from assets/stage2.rds and the model bundles; nothing is refitted.

GAM_VARS <- c("BonusMalus", "Driver age", "Vehicle age", "Vehicle power", "Years on cover")
GAM_NOTES <- c(
  BonusMalus = "The GAM finds the same shape the GLM's hinges impose: a rise from 50 to about 65, a flat stretch to about 90, then a steady climb. Nobody told it where the hinges are.",
  `Driver age` = "Highest at 18 (1.50), falling steeply to the lowest point at 28-29 (0.58), rising to about 1.03 at 47-50, then easing down. The GLM's bands average over two slopes: 18-23 (1.50 down to 0.77) and 36-55 (0.76 at 36 up to 1.03). Beyond 80 the GAM keeps falling, on thin data.",
  `Vehicle age` = "A peak at 5-7 years (about 1.09) and a steady fall after, which the GLM's bands follow step by step. Past 15 years the GAM keeps falling (0.48 at 25) where the GLM's 15+ band stays at 0.71; old cars are few, hence the wide band.",
  `Vehicle power` = "Came out a straight line (edf 1.0): about 2-3% more per power step, from 0.95 at 4 to 1.17 at 12. The GLM only separates 10+ (1.16).",
  `Years on cover` = "Also a straight line on the log scale (edf 1.0): the GAM confirms the GLM's power curve for time on cover. It is fitted, not charged.")

### Shared head-to-head panel: one challenger against the final GLM ----
compare_ui <- function(id) {
  ns <- NS(id)
  tagList(
    uiOutput(ns("cmp_kpis")),
    layout_columns(col_widths = c(6, 6),
      chart_card(textOutput(ns("t_cmp_lift"), inline = TRUE), plotlyOutput(ns("cmp_lift"), height = "330px"),
                 card_footer(note("Each model ranks the test policies by its own prediction into 10 equal-exposure deciles. A steeper line separates low and high risks better."))),
      chart_card(textOutput(ns("t_cmp_lorenz"), inline = TRUE), plotlyOutput(ns("cmp_lorenz"), height = "330px"),
                 card_footer(note("Lorenz curves of all three models on the test data. The further below the diagonal, the better the ranking.")))),
    layout_columns(col_widths = c(6, 6),
      chart_card(textOutput(ns("t_cmp_ae"), inline = TRUE), plotlyOutput(ns("cmp_ae"), height = "330px"),
                 card_footer(note("Loss ratio by decile: actual over predicted claims, with 95% limits. 1.0 means the price is right for that decile."))),
      chart_card(textOutput(ns("t_cmp_dl"), inline = TRUE), plotlyOutput(ns("cmp_dl"), height = "330px"),
                 card_footer(note("Double lift: test policies sorted by how much dearer the challenger is than the GLM. Where the two disagree, the model whose line stays nearer 1.0 is pricing better.")))),
    layout_columns(col_widths = c(8, 4),
      card(card_header("All three models on the same test data"), dt_out(ns("cmp_table")),
           note("CV deviance: 10-fold cross-validation on the training data, the score used for every modelling choice. Test data were used only to report.")),
      card(card_header("How far the challenger's prices move from the GLM's"), dt_out(ns("cmp_price")),
           note("Full-year prices on the test policies, relative to the GLM, after rescaling both to the same overall level."))))
}

compare_server <- function(id, slug) moduleServer(id, function(input, output, session) {
  C <- STAGE2$compare; h <- C$head_to_head; me <- h[h$slug == slug, ]; glm <- h[h$slug == FINAL_SLUG, ]
  pm <- C$price_vs_glm[C$price_vs_glm$model == model_label(slug), ]
  output$cmp_kpis <- renderUI(kpi_row(
    kpi("CV deviance", fnum(me$cv_deviance, 1), sprintf("%s vs Final GLM · lower is better", fsigned(me$cv_deviance - glm$cv_deviance))),
    kpi("Test deviance", fnum(me$test_deviance, 1), sprintf("%s vs Final GLM · lower is better", fsigned(me$test_deviance - glm$test_deviance))),
    kpi("Test Gini", sprintf("%.3f", me$test_gini), sprintf("%s vs Final GLM · higher is better", fsigned(me$test_gini - glm$test_gini, 3))),
    kpi("Prices within 10% of the GLM", sprintf("%.0f%%", 100 * pm$within_10pct), sprintf("Rank correlation with GLM prices %.2f", pm$rank_correlation))))
  both <- c(FINAL_SLUG, slug)
  output$t_cmp_lift <- renderText(sprintf("Decile lift: top over bottom decile %.2f for %s, %.2f for the GLM", me$top_bottom_ratio, model_label(slug), glm$top_bottom_ratio))
  output$cmp_lift <- renderPlotly(ch_lift_overlay(both))
  output$t_cmp_lorenz <- renderText({ g <- h[order(-h$test_gini), ]; sprintf("Lorenz curves: Gini %s", paste(sprintf("%.3f %s", g$test_gini, sub(" \\(.*", "", g$model)), collapse = ", ")) })
  output$cmp_lorenz <- renderPlotly(ch_lorenz_overlay(h$slug))
  output$t_cmp_ae <- renderText(sprintf("Top decile actual / predicted: %.2f for %s, %.2f for the GLM", me$top_decile_ae, model_label(slug), glm$top_decile_ae))
  output$cmp_ae <- renderPlotly(ch_ae_overlay(both))
  dl <- C$double_lift[C$double_lift$challenger_model == model_label(slug), ]
  output$t_cmp_dl <- renderText(sprintf("Double lift: where %s is dearest, the GLM's actual / expected is %.2f against %.2f", model_label(slug), dl$ae_glm[10], dl$ae_challenger[10]))
  output$cmp_dl <- renderPlotly(ch_double_lift(dl, slug))
  output$cmp_table <- renderDT(dt_table(with(h, data.frame(Model = model, Size = size, `CV deviance` = fnum(cv_deviance, 1), `Test deviance` = fnum(test_deviance, 1),
    `Test Gini` = sprintf("%.3f", test_gini), `Actual / predicted` = sprintf("%.3f", test_actual_over_predicted), `Top / bottom decile` = sprintf("%.2f", top_bottom_ratio),
    `Top ventile A/E` = sprintf("%.2f (%.2f to %.2f)", top_ventile_ae, top_ventile_lo, top_ventile_hi),
    `Residual levels outside 95%` = sprintf("%d of %d", residual_levels_outside, residual_levels), check.names = FALSE))))
  output$cmp_price <- renderDT(dt_table(data.frame(Measure = c("Median change", "5th percentile", "95th percentile", "Within 10%", "Rank correlation"),
    Value = c(sprintf("%+.1f%%", pm$median_pct), sprintf("%+.1f%%", pm$p5_pct), sprintf("%+.1f%%", pm$p95_pct), sprintf("%.0f%%", 100 * pm$within_10pct), sprintf("%.3f", pm$rank_correlation)))))
})

### Model A: GAM ----
gam_panels_before <- function(id) {
  ns <- NS(id)
  list(nav_panel("Shapes",
    layout_columns(col_widths = c(3, 9),
      card(selectInput(ns("gam_var"), "Variable", GAM_VARS), uiOutput(ns("gam_note"))),
      chart_card(textOutput(ns("t_gam"), inline = TRUE), plotlyOutput(ns("gam_shape"), height = "400px"),
                 card_footer(note("Blue: the GAM's smooth curve with its 95% band. Dashed: the final GLM's multiplier for the same variable, relative to the same base.")))),
    card(card_header("Fitted terms"), dt_out(ns("gam_terms")),
         note("edf: effective degrees of freedom. 1.0 means the smooth came out a straight line; higher means more bend."))))
}
gam_panels_after <- function(id) {
  ns <- NS(id)
  list(nav_panel("Tuning",
         chart_card("Tuning, one stage at a time: the GAM kept the GLM's simple choices", plotlyOutput(ns("gam_tuning"), height = "520px"),
                    card_footer(note("Each stage changes one thing and keeps the rest. Options within 5 CV points of the best are a tie, and then the simpler one wins (the Stage 1 rule)."))),
         card(card_header("Is k large enough? (basis dimension check)"), dt_out(ns("gam_k")),
              note("edf well below k' and a k-index near 1 with a large p-value mean the curves are not being forced flat by too small a basis."))),
       nav_panel("Against the GLM", compare_ui(ns("cmp"))))
}
gam_server <- function(id) moduleServer(id, function(input, output, session) {
  G2 <- STAGE2$gam
  output$gam_note <- renderUI(note(GAM_NOTES[[input$gam_var]]))
  output$t_gam <- renderText({ tm <- c(BonusMalus = "s(BonusMalusCap)", `Driver age` = "s(DrivAge)", `Vehicle age` = "s(VehAge)", `Vehicle power` = "s(VehPowerC)", `Years on cover` = "s(LogExp)")
    e <- G2$terms$edf[G2$terms$term == tm[[input$gam_var]]]
    sprintf("%s: the GAM's smooth curve (%.1f effective parameters) against the final GLM", input$gam_var, e) })
  output$gam_shape <- renderPlotly(ch_gam_shape(G2$curves[G2$curves$variable == input$gam_var, ]))
  output$gam_terms <- renderDT(dt_table(with(G2$terms, data.frame(Term = term, Type = type, Estimate = ifelse(is.na(estimate), "", sprintf("%.4f", estimate)),
    edf = ifelse(is.na(edf), "", sprintf("%.2f", edf)), `p-value` = ifelse(p_value < 0.001, "<0.001", sprintf("%.3f", p_value)), check.names = FALSE))))
  output$gam_tuning <- renderPlotly(ch_tuning_stages(G2$tuning, PAL$blue))
  output$gam_k <- renderDT(dt_table(with(G2$kcheck, data.frame(Term = term, `k'` = `k'`, edf = sprintf("%.2f", edf), `k-index` = sprintf("%.2f", k_index),
    `p-value` = sprintf("%.2f", p_value), check.names = FALSE))))
  compare_server("cmp", "gam")
})

### Model B: XGBoost ----
xgb_panels_before <- function(id) {
  ns <- NS(id)
  list(nav_panel("What drives it",
    layout_columns(col_widths = c(6, 6),
      chart_card("Gain: BonusMalus and time on cover are used most", plotlyOutput(ns("xgb_gain"), height = "360px"),
                 card_footer(note("Share of the improvement in fit contributed by splits on each variable (brand columns added together)."))),
      chart_card(textOutput(ns("t_xgb_shap"), inline = TRUE), plotlyOutput(ns("xgb_shap"), height = "360px"),
                 card_footer(note("Average size of each variable's own TreeSHAP effect on the log rate, 8,000 training policies. The rest of the prediction comes from interactions (XAI tab)."))))))
}
xgb_panels_after <- function(id) {
  ns <- NS(id)
  list(nav_panel("Tuning",
         layout_columns(col_widths = c(7, 5),
           chart_card("Random search: 40 configurations, each scored by 10-fold CV", plotlyOutput(ns("xgb_tuning"), height = "340px"),
                      card_footer(note("Each configuration's number of trees was set by early stopping inside the folds. Hover a point for its settings; orange is the chosen one."))),
           chart_card(textOutput(ns("t_xgb_seed"), inline = TRUE), plotlyOutput(ns("xgb_seeds"), height = "340px"),
                      card_footer(note("The chosen settings refitted with 5 random seeds. Boosting with subsampling is random, so differences under about 10 CV points are noise.")))),
         card(card_header("Chosen settings"), dt_out(ns("xgb_params")))),
       nav_panel("Against the GLM", compare_ui(ns("cmp"))))
}
xgb_server <- function(id) moduleServer(id, function(input, output, session) {
  X2 <- STAGE2$xgb
  output$xgb_gain <- renderPlotly(ch_importance(X2$gain, "gain", "Share of gain"))
  output$t_xgb_shap <- renderText({ s <- X2$shap[order(-X2$shap$mean_abs_main), ]; sprintf("Main effects: %s and %s lead", s$label[1], tolower(s$label[2])) })
  output$xgb_shap <- renderPlotly(ch_importance(X2$shap, "mean_abs_main", "Mean |TreeSHAP main effect| (log scale)"))
  output$xgb_tuning <- renderPlotly(ch_xgb_tuning(X2$tuning, X2$tuning$config[which.min(X2$tuning$cv_deviance)]))
  output$t_xgb_seed <- renderText({ s <- X2$seed_summary; sprintf("Seed check: CV %s ± %.1f, Gini %.3f ± %.3f", fnum(s$cv_deviance_mean, 1), s$cv_deviance_sd, s$test_gini_mean, s$test_gini_sd) })
  output$xgb_seeds <- renderPlotly(ch_seeds(X2$seeds))
  output$xgb_params <- renderDT({ p <- X2$spec$params
    dt_table(data.frame(Setting = c("Tree depth", "Learning rate", "Trees", "Minimum split loss (gamma)", "Row subsample", "Column subsample", "Minimum child weight"),
      Value = c(p$max_depth, sprintf("%.3f", p$eta), X2$spec$nrounds, sprintf("%.1f", p$gamma), sprintf("%.2f", p$subsample), sprintf("%.2f", p$colsample_bytree), sprintf("%.1f", p$min_child_weight)),
      Meaning = c("Each tree can combine up to 6 variables", "Each tree adds 8% of its fit", "Set by early stopping on CV", "A split must improve the fit by at least this much",
                  "Share of policies each tree sees", "Share of columns each tree sees", "Smallest leaf, in expected claims"))) })
  compare_server("cmp", "xgb")
})
