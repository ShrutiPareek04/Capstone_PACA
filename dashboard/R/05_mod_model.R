# 05_mod_model.R - the generic model view used for every registered model (registry pattern).
# Works from the bundle alone (assets/models/<slug>.rds): metrics, card, deciles, ventiles, Lorenz, QQ, residuals.
# Stage 2 models reuse it unchanged; model-specific panels come from EXTRAS in 02_registry.R.

model_tab_ui <- function(id, slug) {
  ns <- NS(id); ex <- EXTRAS[[slug]]
  panels <- c(list(nav_panel("Model card", model_card_ui(id))),
              if (!is.null(ex)) ex$before(id),
              list(nav_panel("Validation", model_validation_ui(id)), nav_panel("Residuals", model_residuals_ui(id))),
              if (!is.null(ex)) ex$after(id))
  tagList(uiOutput(ns("kpis")), do.call(navset_card_underline, c(panels, list(id = ns("sub")))))
}

model_card_ui <- function(id) {
  ns <- NS(id)
  layout_columns(col_widths = c(8, 4),
    card(card_header("Model card"), uiOutput(ns("card"))),
    card(card_header("Performance metrics"), dt_out(ns("metrics")),
         note("Poisson deviance: lower is better. Gini: how well the model ranks policies from low to high risk; higher is better. Test data were never used to fit or choose the model.")))
}

model_validation_ui <- function(id) {
  ns <- NS(id)
  tagList(
    layout_columns(col_widths = c(6, 6),
      chart_card(textOutput(ns("t_dec"), inline = TRUE), plotlyOutput(ns("decile"), height = "330px"),
                 card_footer(note("Test policies ranked by predicted frequency into 10 groups of equal exposure. A steep rise means good separation of low and high risks."))),
      chart_card(textOutput(ns("t_lr"), inline = TRUE), plotlyOutput(ns("loss_ratio"), height = "330px"),
                 card_footer(note("Loss ratio by decile: actual claims over the claims the model prices for. 1.0 means the price is right for that decile; bars are 95% limits.")))),
    layout_columns(col_widths = c(6, 6),
      chart_card(textOutput(ns("t_ven"), inline = TRUE), plotlyOutput(ns("ventiles"), height = "360px"),
                 card_footer(note("Ventile actual against predicted: 20 equal-exposure groups. Points on the dashed line are perfectly calibrated."))),
      chart_card(textOutput(ns("t_lor"), inline = TRUE), plotlyOutput(ns("lorenz"), height = "360px"),
                 card_footer(note("Lorenz curve: the further it bows below the diagonal, the better the ranking. Gini is twice the area between them.")))),
    card(card_header("Decile table (test data)"), dt_out(ns("dec_table"))))
}

model_residuals_ui <- function(id) {
  ns <- NS(id)
  tagList(
    layout_columns(col_widths = c(5, 7),
      chart_card(textOutput(ns("t_qq"), inline = TRUE), plotlyOutput(ns("qq"), height = "340px"),
                 card_footer(note("Randomised quantile residuals on the training data. If the Poisson assumption holds they follow the dashed line with SD 1."))),
      chart_card(textOutput(ns("t_rp"), inline = TRUE), plotlyOutput(ns("res_pred"), height = "340px"),
                 card_footer(note("Training data in 40 equal-size groups by predicted frequency. A trend away from 1.0 would mean the model over- or under-reacts.")))),
    layout_columns(col_widths = c(8, 4),
      card(card_header(textOutput(ns("t_rv"), inline = TRUE)), selectInput(ns("rv_var"), NULL, choices = NULL, width = "40%"),
           plotlyOutput(ns("res_var"), height = "340px"),
           note("Actual over expected claims on the training data, by levels finer than the model uses. With about 90 levels, about 5 outside the 95% limits is expected by chance.")),
      card(card_header("Levels outside the 95% limits"), dt_out(ns("rv_flags")))))
}

model_server <- function(id, model_slug) moduleServer(id, function(input, output, session) {
  slug <- if (is.reactive(model_slug)) model_slug else local({ s <- model_slug; reactive(s) })
  b <- reactive({ req(slug() %in% names(MODELS)); MODELS[[slug()]] })
  accent <- reactive({ req(b()); a <- MODELS_INDEX$accent[MODELS_INDEX$slug == slug()]; if (length(a) && !is.na(a)) a else PAL$blue })
  ref_slug <- reactive(if (slug() == FINAL_SLUG) "glm_base" else FINAL_SLUG)

  output$kpis <- renderUI({
    m <- b()$info; r <- if (ref_slug() %in% names(MODELS)) MODELS[[ref_slug()]]$info else NULL; vs <- function(x) if (is.null(r) || ref_slug() == slug()) NULL else x
    kpi_row(
      kpi("Test Poisson deviance", fnum(m$test_deviance, 1), vs(sprintf("%s vs %s · lower is better", fsigned(m$test_deviance - r$test_deviance), r$model))),
      kpi("Test Gini", sprintf("%.3f", m$test_gini), vs(sprintf("%s vs %s · higher is better", fsigned(m$test_gini - r$test_gini, 3), r$model))),
      kpi("Actual / predicted claims", sprintf("%.3f", m$test_actual_over_predicted), sprintf("%s actual against %s predicted on test", fnum(m$test_actual), fnum(m$test_predicted, 0))),
      if (is.null(b()$card$size_value)) kpi("Parameters", m$parameters, vs(sprintf("%s has %d", r$model, r$parameters)))
      else kpi("Size", b()$card$size_value, sprintf("%s (%s has %d parameters)", b()$card$size_caption, r$model, r$parameters)))
  })

  output$card <- renderUI({
    cd <- b()$card; m <- b()$info
    val <- function(x, alt = "\u2014") if (is.null(x) || !nzchar(x)) alt else x
    tiles <- div(class = "kpi-row kpi-row-sm",
      kpi("Distribution", val(cd$distribution), cd$errors),
      kpi("Link", val(cd$link)),
      kpi("Exposure", val(cd$exposure), cd$exposure_detail),
      kpi("Dispersion (\u03c6)", val(cd$dispersion, "n/a"), if (!is.null(cd$dispersion)) "1.00 would be pure Poisson"))
    fac <- cd$factors
    factor_table <- if (!is.null(fac) && nrow(fac)) tags$table(class = "table table-sm factor-table",
      tags$thead(tags$tr(tags$th("Rating factor"), tags$th("How it enters"), tags$th("Levels"))),
      tags$tbody(lapply(seq_len(nrow(fac)), function(i) tags$tr(tags$td(fac$factor[i]), tags$td(fac$form[i]), tags$td(fac$levels[i])))))
    data_rows <- list(`Fitting and selection` = cd$method,
                      `Training data` = sprintf("%s records, %s claims", fnum(MANIFEST$training$records), fnum(MANIFEST$training$claims)),
                      `Test data` = sprintf("%s records, %s claims, held out until the end", fnum(MANIFEST$test$records), fnum(MANIFEST$test$claims)))
    data_rows <- data_rows[!vapply(data_rows, is.null, TRUE)]
    tagList(
      div(class = "card-title-block", div(class = "card-model", m$model), div(class = "note", sub("^[0-9]+\\. ", "Step: ", m$step))),
      tiles,
      div(class = "section-label", "Rating factors"), factor_table,
      div(class = "section-label", "Data and method"),
      tags$dl(class = "model-card", lapply(names(data_rows), function(n) tagList(tags$dt(n), tags$dd(data_rows[[n]])))))
  })
  output$metrics <- renderDT({
    m <- b()$info
    dt_table(data.frame(Metric = c("Poisson deviance", "Gini", "Predicted claims", "Actual claims", "Actual / predicted"),
                        Train = c(fnum(m$train_deviance, 1), sprintf("%.3f", m$train_gini), "", "", ""),
                        Test = c(fnum(m$test_deviance, 1), sprintf("%.3f", m$test_gini), fnum(m$test_predicted, 1), fnum(m$test_actual), sprintf("%.3f", m$test_actual_over_predicted))))
  })

  ### Validation ----
  output$t_dec <- renderText({ d <- b()$deciles; sprintf("Decile lift: the top decile claims %.1fx as often as the bottom", d$actual_freq[10] / d$actual_freq[1]) })
  output$decile <- renderPlotly(ch_decile_lift(b()$deciles, accent()))
  output$t_lr <- renderText({ d <- b()$deciles; sprintf("Loss ratio by decile: %d of 10 deciles have limits that include 1", sum(d$lo <= 1 & d$hi >= 1)) })
  output$loss_ratio <- renderPlotly(ch_loss_ratio(b()$deciles, accent()))
  output$t_ven <- renderText({ d <- b()$ventiles; sprintf("Ventiles: %d of 20 groups have limits that include the line", sum(d$lo <= 1 & d$hi >= 1)) })
  output$ventiles <- renderPlotly(ch_ventiles(b()$ventiles, accent()))
  output$t_lor <- renderText({ d <- b()$lorenz; top <- 1 - approx(d$x, d$y, 0.8, ties = mean)$y
    sprintf("Gini %.3f: the riskiest 20%% of exposure has %.0f%% of claims", b()$info$test_gini, 100 * top) })
  output$lorenz <- renderPlotly(ch_lorenz(b()$lorenz, b()$info$test_gini, accent()))
  output$dec_table <- renderDT(dt_table(with(b()$deciles, data.frame(Decile = g, `Policy-years` = fnum(exposure, 1), `Actual claims` = fnum(actual), `Predicted claims` = fnum(predicted, 1),
    `Actual frequency` = sprintf("%.4f", actual_freq), `Predicted frequency` = sprintf("%.4f", predicted_freq), `Actual / predicted` = sprintf("%.2f (%.2f to %.2f)", ae, lo, hi), check.names = FALSE))))

  ### Residuals ----
  output$t_qq <- renderText(sprintf("QQ plot: residual SD %.2f (1.00 expected)", b()$qq$residual_sd[1]))
  output$qq <- renderPlotly(ch_qq(b()$qq, accent()))
  output$t_rp <- renderText({ d <- b()$residual_vs_prediction; sprintf("Residuals against prediction: %d of 40 groups outside the 95%% limits", sum(d$lo > 1 | d$hi < 1)) })
  output$res_pred <- renderPlotly(ch_residual_prediction(b()$residual_vs_prediction, accent()))
  rv <- reactive(b()$residual_by_variable)
  observe({ v <- unique(rv()$variable); updateSelectInput(session, "rv_var", choices = v, selected = if (isTRUE(isolate(input$rv_var) %in% v)) isolate(input$rv_var) else "BonusMalus") })
  rv_one <- reactive({ req(input$rv_var); d <- rv()[rv()$variable == input$rv_var, ]; req(nrow(d) > 0); d })
  output$t_rv <- renderText({ d <- rv_one(); sprintf("Residuals by %s: %d of %d levels outside the 95%% limits", input$rv_var, sum(d$outside_95 %in% c(TRUE, "TRUE")), nrow(d)) })
  output$res_var <- renderPlotly(ch_residual_variable(rv_one(), accent()))
  output$rv_flags <- renderDT({
    d <- rv()[rv()$outside_95 %in% c(TRUE, "TRUE"), ]
    dt_table(data.frame(Variable = d$variable, Level = d$level, `Actual / expected` = sprintf("%.2f (%.2f to %.2f)", d$ae, d$lo, d$hi), check.names = FALSE))
  })
})
