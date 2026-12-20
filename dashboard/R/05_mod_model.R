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
                 card_footer(read_note("Test policies ranked by predicted frequency into 10 groups of equal exposure. Bars: actual claim frequency; line: predicted. A steep rise means low and high risks are well separated.", textOutput(ns("w_dec"), inline = TRUE)))),
      chart_card(textOutput(ns("t_lr"), inline = TRUE), plotlyOutput(ns("loss_ratio"), height = "330px"),
                 card_footer(read_note("Actual claims over the claims the model prices for, in each decile, with 95% limits. 1.0 means the price is right; above 1 the decile is under-priced, below 1 over-priced.", textOutput(ns("w_lr"), inline = TRUE))))),
    layout_columns(col_widths = c(6, 6),
      chart_card(textOutput(ns("t_ven"), inline = TRUE), plotlyOutput(ns("ventiles"), height = "360px"),
                 card_footer(read_note("Actual against predicted frequency in 20 equal-exposure groups, with 95% limits. Points on the dashed line are priced exactly right.", textOutput(ns("w_ven"), inline = TRUE)))),
      chart_card(textOutput(ns("t_lor"), inline = TRUE), plotlyOutput(ns("lorenz"), height = "360px"),
                 card_footer(read_note("Policies sorted from lowest to highest predicted risk: the curve shows the share of claims against the share of exposure. The further it bows below the diagonal, the better the ranking; Gini is twice the area between them.", textOutput(ns("w_lor"), inline = TRUE))))),
    card(card_header("Decile table (test data)"), dt_out(ns("dec_table"))))
}

model_residuals_ui <- function(id) {
  ns <- NS(id)
  tagList(
    layout_columns(col_widths = c(5, 7),
      chart_card(textOutput(ns("t_qq"), inline = TRUE), plotlyOutput(ns("qq"), height = "340px"),
                 card_footer(read_note("Randomised quantile residuals on the training data against a normal distribution. If the claim-count assumption holds, the points follow the dashed line and their SD is 1.", textOutput(ns("w_qq"), inline = TRUE)))),
      chart_card(textOutput(ns("t_rp"), inline = TRUE), plotlyOutput(ns("res_pred"), height = "340px"),
                 card_footer(read_note("Training data in 40 equal-size groups by predicted frequency: actual over expected claims, with 95% limits. A trend away from 1.0 would mean the model over- or under-reacts.", textOutput(ns("w_rp"), inline = TRUE))))),
    layout_columns(col_widths = c(8, 4),
      card(card_header(textOutput(ns("t_rv"), inline = TRUE)), selectInput(ns("rv_var"), NULL, choices = NULL, width = "40%"),
           plotlyOutput(ns("res_var"), height = "340px"),
           read_note("Actual over expected claims on the training data, by levels finer than the model uses, with 95% limits. 1.0 means the model is right for that level; 1 level in 20 outside its limits is expected by chance.", textOutput(ns("w_rv"), inline = TRUE))),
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
  output$w_dec <- renderText({ d <- b()$deciles; r <- d$actual_freq[10] / d$actual_freq[1]
    sprintf("The riskiest tenth of policies claims %.1f times as often as the safest tenth, so the model separates low and high risks %s.", r,
            if (r >= 3) "clearly" else if (r >= 2) "reasonably well" else "only weakly") })
  output$w_lr <- renderText({ d <- b()$deciles; out <- which(d$lo > 1 | d$hi < 1)
    if (!length(out)) "Every decile's limits include 1: within statistical noise, each risk group is priced right."
    else sprintf("%d of 10 deciles include 1. Outside: %s. The rest are priced right within statistical noise.", 10 - length(out),
                 paste(sprintf("decile %d (%.2f, %s)", d$g[out], d$ae[out], ifelse(d$ae[out] > 1, "under-priced", "over-priced")), collapse = "; ")) })
  output$w_ven <- renderText({ d <- b()$ventiles; n <- sum(d$lo <= 1 & d$hi >= 1); top <- d[nrow(d), ]
    sprintf("%d of 20 groups sit on the line within their limits. The riskiest 5%% claim %.2f times what is predicted%s", n, top$ae,
            if (top$hi < 1) ": the model over-predicts the very top, so its highest prices are too high." else if (top$lo > 1) ": the model under-predicts the very top, so its highest prices are too low." else ", within statistical noise.") })
  output$w_lor <- renderText({ d <- b()$lorenz; top <- 1 - approx(d$x, d$y, 0.8, ties = mean)$y
    sprintf("The riskiest 20%% of exposure produces %.0f%% of the claims, against 20%% for a model that cannot rank. Claims are rare and largely random, so even a good frequency model has a modest Gini: compare models on the same data rather than against a fixed target.", 100 * top) })
  output$w_qq <- renderText({ s <- b()$qq$residual_sd[1]
    if (abs(s - 1) <= 0.05) sprintf("SD %.2f and points on the line: claim counts behave as the Poisson model assumes.", s)
    else sprintf("SD %.2f, %s 1: claim counts vary %s than the model assumes, so its uncertainty needs adjusting or something is missing from it.", s, if (s > 1) "above" else "below", if (s > 1) "more" else "less") })
  output$w_rp <- renderText({ d <- b()$residual_vs_prediction; d <- d[order(d$lp), ]; n <- sum(d$lo > 1 | d$hi < 1); k <- floor(nrow(d) / 4)
    trend <- mean(log(tail(d$ae, k))) - mean(log(head(d$ae, k)))   # top quarter against bottom quarter of predictions
    if (n <= 3) sprintf("%d of 40 groups fall outside their limits, about what chance gives (2): no sign that the model over- or under-reacts across its range.", n)
    else if (trend > 0.15) sprintf("%d of 40 groups fall outside their limits, more than chance gives (about 2). Low predictions come in below the actual claims' level and high ones above it: on the training data the predictions are flatter than the claims. The test-set charts (Validation) are the fairer check of pricing.", n)
    else if (trend < -0.15) sprintf("%d of 40 groups fall outside their limits, more than chance gives (about 2). High predictions come in above the actual claims and low ones below: the predictions are more spread out than the claims (over-reacting).", n)
    else sprintf("%d of 40 groups fall outside their limits, a little more than chance gives (about 2), but scattered both ways with no trend: no sign of systematic over- or under-reaction.", n) })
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
  output$w_rv <- renderText({ d <- rv_one(); o <- d[d$outside_95 %in% c(TRUE, "TRUE"), ]
    if (!nrow(o)) sprintf("All %d levels of %s are within their limits: the model fits this variable well.", nrow(d), input$rv_var)
    else sprintf("%d of %d levels of %s %s outside %s limits: %s. %s", nrow(o), nrow(d), input$rv_var, if (nrow(o) == 1) "is" else "are", if (nrow(o) == 1) "its" else "their",
                 paste(sprintf("%s (%.2f, %s)", o$level, o$ae, ifelse(o$ae > 1, "more claims than expected", "fewer than expected")), collapse = "; "),
                 if (nrow(o) <= ceiling(nrow(d) / 20) + 1) "That is about what chance gives." else "That is more than chance gives, so this variable deserves a closer look.") })
  output$rv_flags <- renderDT({
    d <- rv()[rv()$outside_95 %in% c(TRUE, "TRUE"), ]
    dt_table(data.frame(Variable = d$variable, Level = d$level, `Actual / expected` = sprintf("%.2f (%.2f to %.2f)", d$ae, d$lo, d$hi), check.names = FALSE))
  })
})
