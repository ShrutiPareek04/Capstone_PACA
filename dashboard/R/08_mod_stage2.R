# 08_mod_stage2.R - Stage 2 text used by the Modelling tab (11_mod_modelling.R): one sentence per variable for the GAM
# for XGBoost and for IBLM, read off the curves in 16_gam_curves.csv, 22_xgb_curves.csv and 25_iblm_curves.csv.

GAM_NOTES <- c(
  BonusMalus = "The GAM finds the same shape the GLM's hinges impose: a rise from 50 to about 65, a flat stretch to about 90, then a steady climb. Nobody told it where the hinges are.",
  `Driver age` = "Highest at 18 (1.50), falling steeply to 0.58 at 28-29, rising to about 1.03 at 47-50, then easing down; beyond 80 it falls further (0.53 at 90), on thin data. The GLM's bands average over two slopes: 18-23 (1.50 down to 0.77) and 36-55 (0.76 at 36 up to 1.03).",
  `Vehicle age` = "A peak at 5-7 years (about 1.09) and a steady fall after, which the GLM's bands follow step by step. Past 15 years the GAM keeps falling (0.48 at 25) where the GLM's 15+ band stays at 0.71; old cars are few, hence the wide band.",
  `Vehicle power` = "Came out a straight line: about 2-3% more per power step, from 0.95 at 4 to 1.17 at 12. The GLM only separates 10+ (1.16).",
  `Time on cover` = "Also a straight line on the log scale: the GAM confirms the GLM's power curve for time on cover. It is fitted, not charged.")
XGB_NOTES <- c(
  BonusMalus = "XGBoost finds the same three-part shape without being told, only jagged, as trees are: a rise to about 2 by 65 with peaks at 58 (2.1) and 62 (2.9) that the GLM smooths over, almost flat to 90, then a steep climb to 7.9 at the cap. The GLM's 6.6 there sits inside XGBoost's wide band.",
  `Driver age` = "Highest at 18-20 (1.08), lowest from 26 to 31 (about 0.70), back to about 1 from 43, then easing down to 0.83 from 80. The GLM's bands cut the corners: it charges 23-year-olds more than XGBoost does, and 35-year-olds less.",
  `Vehicle age` = "Close to flat up to 9 years (0.89 for new cars, about 0.97 at 3-9), then falling from 10 years, more steeply from 12, down to 0.57 from 21 years. The main disagreement is the GLM's 14% bump for cars aged 5-9, which XGBoost does not find.",
  `Vehicle power` = "Almost flat: from 0.93 at power 4 to 1.08 at 12, a gentle rise like the GAM's. The GLM's 16% step at power 10 sits just above XGBoost's band at 10 and inside it from 11.",
  `Time on cover` = "Like the GLM, claims grow less than in proportion to time on cover: half a year carries 63% of a full year's claims (GLM 59%). The GLM's curve stays inside XGBoost's band over the whole range.")
IBLM_NOTES <- c(
  BonusMalus = "Keeps the GLM's three-part shape (a rise to 65, flat to 90, then a climb) but sits about 13% higher above the best record: 2.0 on the flat stretch against the GLM's 1.77, and 7.3 at the cap against 6.6. The GLM's curve stays inside IBLM's band almost everywhere.",
  `Driver age` = "Close to the GLM's bands, which IBLM starts from: 1.17 at 18, 0.61 for 24-35, back to 1 for 36-55. The correction adds a small rise at 47-55 (up to 1.07) and lowers drivers over 80 to 0.76, on few drivers.",
  `Vehicle age` = "This is where the correction does the most. It removes the GLM's 14% bump for cars aged 5-9 (about 0.98, as XGBoost found) and makes older cars cheaper than the GLM does: 0.76 at 10-14 years (GLM 0.90), 0.59 at 15-20 (GLM 0.71) and 0.40 from 21. New cars come out at 0.80.",
  `Vehicle power` = "Almost unchanged: 0.97 at power 4-5, about 1 up to 9, and 1.14 from 10 (GLM 1.16). The correction finds nothing here that the GLM missed.",
  `Time on cover` = "Short policies claim a little more than the GLM says: half a year carries 62% of a full year's claims (GLM 59%, XGBoost 63%). Like the GLM's, this is fitted, not charged.")
