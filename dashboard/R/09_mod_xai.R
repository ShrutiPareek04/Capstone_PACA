# 09_mod_xai.R - XAI tab: Question A, "The Hidden Interaction Hunt".
# Which interaction in XGBoost is most material and missing from the GLM, how strong is it, and what GLM change would carry it?
# All numbers come from assets/stage2.rds (written from the step 19, 19b, 19c, 19d and 20 tables).

xai_ui <- function(id) {
  ns <- NS(id)
  navset_card_underline(id = ns("sub"),
    nav_panel("The answer",
      uiOutput(ns("ans_kpis")),
      layout_columns(col_widths = c(5, 7),
        card(card_header("Question A: the hidden interaction"), uiOutput(ns("ans_text"))),
        chart_card(textOutput(ns("t_rank"), inline = TRUE), plotlyOutput(ns("rank"), height = "420px"),
                   card_footer(read_note("TreeSHAP splits every XGBoost prediction into one effect per variable plus one per pair of variables. Bars: the average size of each pair's effect (orange: pairs involving time on cover; blue: two rating factors). Hover a bar for the H-statistic, a second, independent measure.", textOutput(ns("w_rank"), inline = TRUE))))),
      card(card_header("Techniques used, and why"), dt_out(ns("techniques")))),
    nav_panel("BonusMalus × time on cover",
      layout_columns(col_widths = c(6, 6),
        chart_card("The claims show it: the GLM's single time-on-cover curve misprices both ends", plotlyOutput(ns("evidence"), height = "340px"),
                   card_footer(read_note("The final GLM's actual over expected claims on the training data, by years on cover, for policies at the bonus floor (blue) and above it (orange), with 95% limits. 1.0 means the GLM is right.", textOutput(ns("w_evidence"), inline = TRUE)))),
        chart_card(textOutput(ns("t_bm"), inline = TRUE), plotlyOutput(ns("bm_mult"), height = "340px"),
                   card_footer(read_note("Charged BonusMalus multipliers for a full year of cover, relative to BonusMalus 50 (log scale): final GLM (black), proposed GLM (blue) and XGBoost (orange dotted, partial dependence over 300 training policies).", textOutput(ns("w_bm"), inline = TRUE))))),
      chart_card("XGBoost gives bonus and malus drivers different time-on-cover curves; the GLM gives everyone one", plotlyOutput(ns("curves"), height = "330px"),
                 card_footer(read_note("Expected claims for part of a year as a share of a full year, at two BonusMalus levels (blue: lower, orange: higher), one panel per model. Above the dashed line, short policies claim more per day than pro rata.", textOutput(ns("w_curves"), inline = TRUE)))),
      layout_columns(col_widths = c(7, 5),
        chart_card("GLM candidates: letting the time-on-cover curve vary with one rating factor", plotlyOutput(ns("cands"), height = "320px"),
                   card_footer(read_note("Each bar adds one term to the final GLM that lets the time-on-cover curve vary with one rating factor; the bar is the change in cross-validation deviance (negative is better). Same 10 folds, test set and tie rule as Stage 1: fewest parameters within 5 CV points of the best. Blue is the proposal.", textOutput(ns("w_cands"), inline = TRUE)))),
        card(card_header("What the proposed term does"), dt_out(ns("power")), uiOutput(ns("move"))))),
    nav_panel("The proposed GLM",
      card(card_header("Proposed modification, not yet deployed"), uiOutput(ns("prop_text"))),
      layout_columns(col_widths = c(7, 5),
        card(card_header("Is it confirmed on the test set? Same direction, not yet significant"), dt_out(ns("holdout")), uiOutput(ns("holdout_text"))),
        card(card_header("Is it stable? 500 bootstrap refits"), dt_out(ns("toc_boot")))),
      model_tab_ui(ns("toc"), "glm_toc")),
    nav_panel("BonusMalus × driver age",
      layout_columns(col_widths = c(7, 5),
        card(card_header(textOutput(ns("t_surf"), inline = TRUE)),
             selectInput(ns("surf_pick"), NULL, choices = NULL, width = "45%"), plotlyOutput(ns("surface"), height = "380px"),
             read_note("XGBoost's pure interaction for the chosen pair: the multiplier on top of the two variables' own effects (2D partial dependence, double-centred). Red: charged more than the two effects add up to; blue: less; grey: no interaction.", textOutput(ns("w_surf"), inline = TRUE))),
        card(card_header("The strongest rating-factor pair does not carry over to the GLM"), uiOutput(ns("age_text")), dt_out(ns("materiality")))),
      layout_columns(col_widths = c(7, 5),
        card(card_header("GLM terms for BonusMalus × driver age, tested on the claims"), dt_out(ns("age_glm"))),
        card(card_header("Stability across 5 bootstrap refits of XGBoost"), dt_out(ns("boot"))))))
}

xai_server <- function(id) moduleServer(id, function(input, output, session) {
  X <- STAGE2$xai; tc <- X$toc_candidates; prop <- tc[tc$proposed %in% c(TRUE, "TRUE"), ]; ev <- X$evidence; pw <- X$exposure_power; bt <- X$bootstrap
  rk <- X$ranking; top <- rk[1, ]; h <- X$h_all; h_top <- h[h$a == top$a & h$b == top$b, ]
  bm_age <- rk[rk$a == "BonusMalus" & rk$b == "DrivAge", ]; mv <- setNames(X$price_movement$value, X$price_movement$measure)
  mult <- function(m, b) X$bm_multipliers$rel[X$bm_multipliers$model == m & X$bm_multipliers$bm == b]
  aeof <- function(g, b) ev[ev$group == g & ev$band == b, ]
  n_top <- sum(bt$bm_time_on_cover_rank_all == 1)

  ### The answer ----
  output$ans_kpis <- renderUI(kpi_row(
    kpi("Most material missing interaction", "BonusMalus × time on cover", sprintf("Rank 1 of %d pairs by TreeSHAP and by H-statistic", nrow(rk))),
    kpi("Stable under resampling", sprintf("%d of %d", n_top, nrow(bt)), "bootstrap refits rank it first of all pairs"),
    kpi("GLM gain from one parameter", fsigned(prop$cv_vs_glm, 1), sprintf("CV deviance; better in %d of 10 folds", prop$folds_better)),
    kpi("Share of XGBoost's prediction from interactions", sprintf("%.0f%%", 100 * X$share), "of the log rate, averaged over policies")))
  output$ans_text <- renderUI({
    a50 <- aeof(ev$group[1], "1"); a_hi <- aeof(ev$group[6], "1")
    tagList(
      p(HTML(sprintf("<b>Answer.</b> XGBoost's strongest interaction, and the clearest one the GLM misses, is <b>BonusMalus × time on cover</b> (mean TreeSHAP effect %.3f, about %.0f%% on the price; H-statistic rank %d of %d).",
                     top$mean_abs_interaction, 100 * (exp(top$mean_abs_interaction) - 1), h_top$rank_h_abs, nrow(h)))),
      p(sprintf("The final GLM assumes everyone's claims grow with time on cover to the power %.2f. XGBoost, and the claims themselves, say the curve depends on the bonus: at the bonus floor (BonusMalus 50) short policies claim well above pro rata (half a year carries about %.0f%% of a full year's claims), while malus drivers claim close to pro rata (about %.0f%%).",
                pw$final_glm_power[1], 100 * 0.5^pw$exposure_power[1], 100 * 0.5^pw$exposure_power[nrow(pw)])),
      p(sprintf("Because the time-on-cover term is fitted but not charged, the single curve leaks into the charged multipliers. Full-year policies at the bonus floor claim %.0f%% less than the GLM expects (actual / expected %.2f), full-year malus policies %.0f%% more (%.2f).",
                100 * (1 - a50$ae), a50$ae, 100 * (a_hi$ae - 1), a_hi$ae)),
      p(HTML(sprintf("<b>Proposed GLM change:</b> one term, BonusMalus (50-65 segment) × log time on cover. CV %s (better in %d of 10 folds), full-year Gini %.3f against %.3f. The BonusMalus 65 multiplier rises from %.2f to %.2f (XGBoost %.2f).",
                     fsigned(prop$cv_vs_glm, 1), prop$folds_better, prop$test_gini, tc$test_gini[1], mult("Final GLM", 65), mult("Proposed GLM", 65), mult("XGBoost (Model B)", 65)))),
      p(class = "note", sprintf("The strongest pair of two charged rating factors is BonusMalus × driver age (rank %d of %d), but it moves few prices and no GLM version of it improves CV: see its own panel.",
                                bm_age$rank_shap, nrow(rk))))
  })
  output$t_rank <- renderText({ n3 <- sum(head(rk$kind, 3) == "Involves time on cover")
    if (n3 == 3) "XGBoost's strongest interactions: the top three all involve time on cover" else sprintf("XGBoost's strongest interactions: %d of the top three involve time on cover", n3) })
  output$rank <- renderPlotly(ch_interaction_ranking(merge_h(rk, h)))
  output$techniques <- renderDT(dt_table(data.frame(Technique = X$techniques$technique, `Question it answers` = X$techniques$question, `Why this one` = X$techniques$why, check.names = FALSE)))

  ### BonusMalus x time on cover ----
  output$evidence <- renderPlotly(ch_evidence(ev))
  output$t_bm <- renderText(sprintf("Full-year BonusMalus multipliers: the proposal moves the GLM towards XGBoost (65: %.2f → %.2f; XGBoost %.2f)",
                                    mult("Final GLM", 65), mult("Proposed GLM", 65), mult("XGBoost (Model B)", 65)))
  output$bm_mult <- renderPlotly(ch_bm_multipliers(X$bm_multipliers))
  output$curves <- renderPlotly(ch_toc_curves(X$toc_curves))
  output$w_rank <- renderText(sprintf("Time on cover appears in the three strongest pairs, led by BonusMalus × time on cover (about %.0f%% on the price). The strongest pair of two charged rating factors, BonusMalus × driver age, ranks %d.",
    100 * (exp(top$mean_abs_interaction) - 1), bm_age$rank_shap))
  output$w_evidence <- renderText({ a50 <- aeof(ev$group[1], "1"); a_hi <- aeof(ev$group[6], "1")
    sprintf("Full-year policies at the bonus floor claim %.0f%% less than the GLM expects (%.2f) and full-year malus policies %.0f%% more (%.2f); short policies show the opposite. One time-on-cover curve for everyone misprices both ends.",
            100 * (1 - a50$ae), a50$ae, 100 * (a_hi$ae - 1), a_hi$ae) })
  output$w_bm <- renderText(sprintf("For a full year, the proposed GLM charges BonusMalus 65-90 %.2f times the bonus-floor rate instead of %.2f, close to XGBoost's %.2f. In the training data the current GLM under-charges malus drivers for a full year; the test set confirms this only weakly (see The proposed GLM).",
    mult("Proposed GLM", 65), mult("Final GLM", 65), mult("XGBoost (Model B)", 65)))
  output$w_curves <- renderText({ tcv <- X$toc_curves; bms <- sort(unique(tcv$bm))
    half <- function(m, b) { s <- tcv[tcv$model == m & tcv$bm == b, ]; 100 * approx(s$e, s$rel, 0.5)$y }
    sprintf("In XGBoost, half a year carries %.0f%% of a full year's claims at %s but %.0f%% at %s (pro rata is 50%%). The final GLM gives both the same curve (%.0f%%); the proposed GLM separates them (%.0f%% and %.0f%%), as XGBoost does.",
            half("XGBoost (Model B)", bms[1]), bms[1], half("XGBoost (Model B)", bms[2]), bms[2], half("Final GLM", bms[1]), half("Proposed GLM", bms[1]), half("Proposed GLM", bms[2])) })
  output$w_cands <- renderText(sprintf("Letting the curve vary with BonusMalus helps most: the proposed one-parameter term improves CV by %.1f, in %d of 10 folds. Vehicle age, driver age, brand and Area each gain under 5 points or make CV worse.",
    -prop$cv_vs_glm, prop$folds_better))
  output$cands <- renderPlotly(ch_candidates(tc))
  output$power <- renderDT(dt_table(data.frame(BonusMalus = pw$BonusMalus, `Final GLM power` = sprintf("%.2f", pw$final_glm_power), `Proposed GLM power` = sprintf("%.2f", pw$exposure_power),
    `Half a year carries` = sprintf("%.0f%% of a full year", 100 * 0.5^pw$exposure_power), check.names = FALSE)))
  output$move <- renderUI(note(sprintf("Full-year prices against the final GLM, rescaled to the same overall level: median %+.1f%%, 90%% of policies between %+.1f%% and %+.1f%%, %.0f%% within 10%%, rank correlation %.3f. Bonus-floor drivers get cheaper and malus drivers dearer.",
    mv[["Median change in relative price"]], mv[["Relative price: 5th percentile"]], mv[["Relative price: 95th percentile"]], 100 * mv[["Share within 10% (relative price)"]], mv[["Rank correlation of prices"]])))

  ### The proposed GLM ----
  output$prop_text <- renderUI(tagList(
    p(HTML(sprintf("<b>%s.</b> The final GLM (%d parameters) plus one: the slope of BonusMalus from 50 to 65 is allowed to change with log time on cover. Time on cover stays fitted, not charged, so the tariff is still a base rate times one multiplier per factor; only the multipliers change.",
                   model_label("glm_toc"), tc$parameters[1]))),
    p(class = "note", "Below is the same validation suite every model goes through. Deviance and actual / predicted use each policy's actual time on cover; the Gini ranks policies by their full-year price, the tariff. The Stage 1 GLM is unchanged.")))
  output$holdout <- renderDT({ ho <- X$toc_holdout
    dt_table(data.frame(Policies = paste0(ifelse(grepl("^BonusMalus 50", ho$group), "Bonus floor", "Above floor"), ", ", c(`under 0.25` = "under 0.25 years", `0.25 to under 1` = "0.25 to under 1 year", `1 (full year)` = "full year")[ho$band]),
      Claims = ho$actual, `Final GLM A/E (95% limits)` = sprintf("%.2f (%.2f-%.2f)", ho$ae_final_glm, ho$final_glm_lo, ho$final_glm_hi),
      `Proposed GLM A/E` = sprintf("%.2f", ho$ae_proposed_glm), `XGBoost A/E` = sprintf("%.2f", ho$ae_xgboost), check.names = FALSE)) })
  output$holdout_text <- renderUI({ dl <- X$toc_double_lift; g10 <- dl[dl$g == max(dl$g), ]
    note(sprintf("Test set (never used for choices). Full-year policies point the same way as in training, but every final-GLM interval includes 1. In the double lift against XGBoost, the group where XGBoost is much dearer has A/E %.2f under the final GLM, %.2f under the proposal and %.2f under XGBoost: the term does not explain XGBoost's edge at the extremes. Recommendation (pricing report): deploy the final GLM now and retest this term on the next year of data.",
      g10$ae_final_glm, g10$ae_proposed_glm, g10$ae_xgboost)) })
  output$toc_boot <- renderDT({ b <- X$toc_bootstrap
    dt_table(data.frame(Quantity = b$quantity, Fitted = sprintf("%.3g", b$fitted), `Bootstrap 95% range` = sprintf("%.3g to %.3g", b$boot_lo, b$boot_hi),
      `Same sign` = ifelse(is.na(b$share_same_sign_as_fitted), "", sprintf("%.0f%%", 100 * b$share_same_sign_as_fitted)), check.names = FALSE)) })
  model_server("toc", "glm_toc")

  ### BonusMalus x driver age ----
  pairs <- unique(paste(X$surfaces$a, X$surfaces$b, sep = "|")); lab <- c(BonusMalus = "BonusMalus", DrivAge = "Driver age", VehAge = "Vehicle age", Brand = "Brand")
  updateSelectInput(session, "surf_pick", choices = setNames(pairs, vapply(strsplit(pairs, "\\|"), function(x) paste(lab[x[1]], "×", lab[x[2]]), "")))
  surf <- reactive({ req(input$surf_pick); ab <- strsplit(input$surf_pick, "\\|")[[1]]; X$surfaces[X$surfaces$a == ab[1] & X$surfaces$b == ab[2], ] })
  output$t_surf <- renderText({ d <- surf(); sprintf("Interaction surface: %s × %s, multipliers from %.2f to %.2f", lab[d$a[1]], lab[d$b[1]], min(d$multiplier), max(d$multiplier)) })
  output$surface <- renderPlotly(ch_surface(surf()))
  output$w_surf <- renderText({ d <- surf(); m <- X$materiality[X$materiality$a == d$a[1] & X$materiality$b == d$b[1], ]
    paste0(sprintf("For %s × %s the interaction ranges from %.2f to %.2f times the price", lab[d$a[1]], lab[d$b[1]], min(d$multiplier), max(d$multiplier)),
           if (nrow(m)) sprintf(" and moves %.1f%% of test prices by more than 10%%.", 100 * m$share_moved_over_10pct[1]) else ".",
           if (d$a[1] == "BonusMalus" && d$b[1] == "DrivAge") " It is the strongest pair of two rating factors, yet no GLM version of it improved cross-validation (right): real inside XGBoost, too weak to earn a rating term." else " Weaker than BonusMalus × driver age, so not a candidate for the GLM.") })
  output$age_text <- renderUI({ g <- X$bm_age_glm[-1, ]; dt <- X$data_test
    tagList(
      p(sprintf("By TreeSHAP, BonusMalus × driver age is XGBoost's strongest interaction between two charged factors: young drivers are charged less for a malus in the 55-90 range and more above 100; drivers over 55 the reverse. It ranks first or second among rating pairs in %d of %d refits.",
                sum(bt$bm_age_rank_rating <= 2), nrow(bt))),
      p(sprintf("But it is small: it moves %.0f%% of test prices by more than 10%%. Every GLM version of it has worse CV (%s to %s), and even XGBoost's own pattern frozen into the GLM gains only %s CV, inside the tie margin. The data cannot support it as a rating term, so it is not the answer to Question A.",
                100 * X$materiality$share_moved_over_10pct[X$materiality$b == "DrivAge"], fsigned(min(g$cv_vs_glm), 1), fsigned(max(g$cv_vs_glm), 1), fsigned(dt$cv_vs_glm[2], 1))))
  })
  output$materiality <- renderDT(dt_table(with(X$materiality, data.frame(Pair = paste(lab[a], "×", lab[b]), `Moved > 5%` = sprintf("%.1f%%", 100 * share_moved_over_5pct),
    `Moved > 10%` = sprintf("%.1f%%", 100 * share_moved_over_10pct), `Middle 90%` = sprintf("%+.1f%% to %+.1f%%", p5_pct, p95_pct), check.names = FALSE))))
  output$age_glm <- renderDT({ g <- rbind(X$bm_age_glm[, c("option", "parameters", "cv_vs_glm", "folds_better", "test_vs_glm")],
                                          data.frame(option = X$data_test$option[-1], parameters = NA, cv_vs_glm = X$data_test$cv_vs_glm[-1], folds_better = X$data_test$folds_better[-1], test_vs_glm = X$data_test$test_vs_glm[-1]))
    dt_table(data.frame(Option = g$option, Parameters = ifelse(is.na(g$parameters), "", g$parameters), `CV vs final GLM` = fsigned(g$cv_vs_glm, 1),
                        `Folds better` = g$folds_better, `Test vs final GLM` = fsigned(g$test_vs_glm, 1), check.names = FALSE)) })
  output$boot <- renderDT(dt_table(with(bt, data.frame(Refit = refit, `BonusMalus × time on cover, rank of all 36` = bm_time_on_cover_rank_all,
    `BonusMalus × driver age, rank of rating pairs` = bm_age_rank_rating, `Surface correlation with the original` = sprintf("%.2f", bm_age_surface_correlation), check.names = FALSE))))
})

# Attach the all-pairs H-statistic (actual time on cover) to the TreeSHAP ranking for the hover text
merge_h <- function(rk, h) { m <- match(paste(rk$a, rk$b), paste(h$a, h$b)); rk$H <- h$H[m]; rk$H_abs <- h$H_abs[m]; rk }
