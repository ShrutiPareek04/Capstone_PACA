# Claim frequency model: Provence-Alpes-Côte d'Azur (R93)

Pricing capstone. A motor claim-frequency model built on the French MTPL portfolio `freMTPL2freq` (CASdatasets), for one region.

| | |
|---|---|
| **Region assigned** | **Provence-Alpes-Côte d'Azur (R93)**: 79,315 policy records, 35,749 policy-years, 2,985 claims |
| **Dashboard** | **<https://shrutipareek42000.shinyapps.io/paca-claim-frequency/>**: opens on a map of France; clicking Provence-Alpes-Côte d'Azur zooms into the region and opens the dashboard. It shows the final results, in four tabs. **EDA:** the data in three sentences (size, claim frequency, the training/test split), then claim frequency by one or two risk factors, with likely ranges, and a Spearman correlation map. **Modelling:** a Summary page (recommended model, challenger, most accurate; all four models on training and test data; why the GLM and not the others), then one page each for the GLM, the GAM, XGBoost and IBLM, with three cards (distribution and link, size, actual vs predicted) and the relativities by rating factor. **Diagnostics:** decile lift, loss ratio by decile, actual vs predicted by rating factor, residuals, for one model at a time. **Explainable AI:** Global (SHAP on training and test data, the 3D BonusMalus × driver age surface and the top interactions for the two tree models, and how claims build up over the year) and Local (one test policy priced by every model, and each factor's contribution). Every chart has a short finding below it, calculated from the data shown |
| **Repository** | <https://github.com/ShrutiPareek04/Capstone_PACA> |
| **Modelling memo** | [`memo/Modelling_Memo.pdf`](memo/Modelling_Memo.pdf) (Stages 1 and 2). The Stage 1 memo as submitted: [`memo/Stage1_Memo.pdf`](memo/Stage1_Memo.pdf) |
| **Pricing report** | [`report/Pricing_Report.pdf`](report/Pricing_Report.pdf): the regulatory report (14 pages) with the deployment recommendation |
| **Stage 2 models** | **Model A: GAM** (mgcv, penalised smooths). **Model B: XGBoost** (gradient-boosted trees, Poisson). **IBLM**, added later: the final GLM times a capped correction from boosted trees |
| **XAI question** | **Question A, the hidden interaction hunt:** the most material interaction in XGBoost that the GLM misses, and a concrete GLM change to capture it |
| **Status** | Stage 1 (GLM) and Stage 2 (challengers, comparison, XAI, dashboard, regulatory report) complete |

## Stage 1 result

The final model is a Poisson GLM with a log link and 14 parameters. It has seven rating factors: vehicle power, vehicle age, driver age, BonusMalus, brand, fuel and Area. It also has a time-on-cover term that is fitted but not charged.

| Step | Model | Key change | Parameters | CV deviance | Test deviance | Test Gini |
|---|---|---|--:|--:|--:|--:|
| 1 | Base Poisson GLM | Main effects only | 17 | 14,760.0 | 3,832.5 | 0.179 |
| 2 | GLM + automated feature engineering | BonusMalus hinges at 65 and 90 | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 3 | Elastic net + GLM refit | All 21 interaction pairs offered; none kept | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 4 | Residual-driven fix | Log-exposure term, fitted but not charged | 20 | 14,674.2 | 3,814.4 | 0.183 |
| 5 | **Final** | **Flat BonusMalus 65-90; vehicle power 4-9 / 10+** | **14** | **14,668.1** | **3,813.5** | **0.187** |

Lower deviance is better; higher Gini is better.

- **CV deviance** is summed over 10 folds of the training data.
- **Test figures** come from a 20% hold-out set that was never used for any modelling choice (15,847 records, 620 claims).

**The problem found in the residuals.** Short policy records claimed more per year of cover than the exposure offset allows. Records under 0.05 years had actual/expected 2.15, and full-year records 0.84. A log-exposure term fixed this. The full story, including what did not work, is in the memo.

## Stage 2 result

All four models were tuned on the same 10 folds and scored on the same test set.

| Model | Size | CV deviance | Test deviance | Test Gini | Top 5% of policies, A/E |
|---|---|--:|--:|--:|--:|
| Final GLM | 14 parameters | 14,668.1 | 3,813.5 | 0.187 | 0.74 |
| Model A: GAM | 21.4 effective parameters | 14,679.9 | 3,809.8 | 0.187 | 0.87 |
| Model B: XGBoost | 294 trees, depth 6 | **14,624.9** | **3,794.2** | 0.191 | **0.93** |
| IBLM | GLM + 141 trees, depth 4, trim 50% | 14,640.6 | 3,797.0 | **0.199** | 0.80 |

- **The GAM** independently drew the GLM's shapes (the BonusMalus hinges and the time-on-cover curve) and kept none of the interaction surfaces it was offered. It confirms the GLM rather than beating it.
- **XGBoost** fits the claims best, mainly by pricing particular groups better: where it is much dearer than the GLM, the GLM's actual/expected is 1.50 against its 1.15. But only 39% of its prices are within 10% of the GLM's, and it has no rate table.
- **IBLM** keeps the GLM's rate table and adds a correction capped at ±50%. It gets about two-thirds of XGBoost's cross-validated gain, ranks risk best (Gini 0.199), has no residual level outside its limits, and keeps 55% of prices within 10% of the GLM's.

**XAI answer (Question A): BonusMalus × time on cover.** It is XGBoost's strongest interaction of all 36 pairs, by TreeSHAP and by the H-statistic, and stays on top in 4 of 5 bootstrap refits. IBLM's correction, fitted separately, also ranks it first.
- The GLM gives every policy one time-on-cover curve (claims grow with exposure^0.77). In XGBoost, and in the GLM's own residuals, the curve depends on BonusMalus: at the bonus floor, short policies claim well above pro rata, while malus drivers claim close to pro rata.
- Full-year policies at the bonus floor claim 20% less than the GLM expects, and full-year malus policies 16% more.
- **Proposed GLM change:** one extra parameter, BonusMalus (50-65) × log exposure. It improves CV deviance by 23.1 (7 of 10 folds) and the full-year Gini from 0.187 to 0.194. It is documented as a proposal (`glm_toc`); the Stage 1 GLM is unchanged. Its sign holds in all 500 bootstrap refits, but on the test set it is only directional (deviance −0.4; key groups within their 95% limits), and it does not close the gap to XGBoost at the extremes.

**Recommendation (pricing report §8):** deploy the current GLM; adopt the BonusMalus × time-on-cover term at the next rate review if a fresh year of data confirms it, with a cap per renewal; keep IBLM as the challenger, run alongside the GLM; XGBoost is the accuracy benchmark, not for pricing. The dashboard shows the final models only; the proposed term is in the report and the memo.

The strongest pair of two rating factors, BonusMalus × driver age, moves few prices, and no GLM version of it improves CV.

## What is in the repository

| Path | Contents |
|---|---|
| `R/` | The analysis, one script per step, numbered in run order. `00_run_all.R` runs them all |
| `report/` | The regulatory pricing report, markdown source and PDF |
| `outputs/tables/`, `outputs/figures/` | Every table and chart the scripts produce, including the validation suite for each model in its own subfolder |
| `memo/` | The modelling memo `Modelling_Memo.pdf` (Stages 1 and 2) and the Stage 1 memo as submitted, `Stage1_Memo.pdf`, with their markdown sources and print style `memo.css` |
| `dashboard/` | The Shiny app. It reads only `dashboard/assets/` (results saved by `R/12_dashboard_assets.R`) and fits nothing itself |
| `EDA_notes.md`, `GLM_notes.md` | Working notes with every number, step by step |
| `Explained.md` | A plain-language guide to each step |

**Excluded:** the `data/` folder is not in the repository. It holds the cleaned data and fitted models, which are large, and `R/00_run_all.R` rebuilds it from CASdatasets.

## How to reproduce

**Requirements**

- R 4.4 (developed on R 4.4.3).
- CRAN packages: `install.packages(c("tidyverse", "glmnet", "MASS", "mgcv", "xgboost"))` (developed with mgcv 1.9.1 and xgboost 1.7.10.1).
- For the dashboard: `install.packages(c("shiny", "bslib", "plotly", "rsconnect"))`.
- For the memo PDF: `install.packages("chromote")`, plus pandoc (it ships with RStudio) and Chrome or Edge.
- CASdatasets 1.2-0. It is not on CRAN; see the [CASdatasets page](http://cas.uqam.ca/) for installation.

**Run**

1. Open `Capstone_PACA.Rproj` in RStudio, or set the working directory to this folder.
2. Run the pipeline:

```r
system("Rscript R/00_run_all.R")          # every modelling step, then the dashboard assets
system("Rscript R/00_run_all.R --docs")   # the same, plus the memo PDF and the notes HTML
```

Each script can also be run on its own, in number order, because each one reads only what earlier scripts saved. The random seed is fixed (`SEED <- 2026` in `R/00_helpers.R`), so the split, the folds and the bootstrap repeat exactly. The cross-validation and bootstrap steps take several minutes each; the XGBoost random search (step 17) takes one to two hours and resumes from its cache if interrupted.

**Dashboard**

- Run it locally with `shiny::runApp("dashboard")`.
- Publish it with `R/13_deploy_dashboard.R`, which has step-by-step instructions. Account credentials are entered in the R Console only and are never stored in the project.

## Method in brief

1. **Data.** We capped the extreme values: exposure at 1 year, claims at 4, driver age at 90 and vehicle age at 40. Records that are pieces of one split policy were grouped, so each group sits on one side of the train/test split and in one fold.
2. **Exploratory analysis.**
   - One-way frequency with 95% limits for every feature, and an exposure histogram.
   - Brand credibility.
   - Correlations: only Area and density are above 0.8.
   - Two bivariate views.
3. **Five feature decisions, each tested by cross-validation:**
   - vehicle age in 4 bands;
   - BonusMalus capped at 125;
   - brand as B12 against the rest;
   - Area as a 1-5 scale, rather than density;
   - driver age in 4 bands.
4. **Distribution.** Poisson for the mean, with quasi-Poisson standard errors. The Negative Binomial fitted the counts better but did not change the prices.
5. **Model evolution.** The base GLM was followed by:
   - an automated feature search (lasso over seven shapes per variable);
   - an elastic net over all pairwise interactions;
   - the residual-driven fix;
   - a final simplification.
6. **Validation.** Decile lift, loss ratio by decile, ventiles, the Lorenz curve and Gini, randomised quantile residuals, and residuals by variable. A 500-refit bootstrap checked the stability of the multipliers and prices.
7. **Stage 2 challengers.** A GAM tuned in stages (basis, flexibility, brand, location, interactions, family) and XGBoost tuned by a 40-configuration random search with early stopping, both by the same cross-validation, plus a 5-seed stability check. IBLM: a 20-configuration search for the correction, with the GLM refitted in each fold, then the trim chosen by the same tie rule.
8. **Comparison.** Deviance, Gini, decile lift, loss ratio, Lorenz curves and double lift against the GLM, on the same test set.
9. **Explainability.** TreeSHAP interaction values, Friedman's H-statistic, partial dependence, the GLM's own residuals, bootstrap refits and cross-validated GLM candidate terms. Then, for all four models: SHAP on training and test policies, interaction rankings for the tree models, time-on-cover curves, and exact Shapley values for single policies.

## Sources

- **Data:** `freMTPL2freq` and `freMTPL2sev`, French motor third-party liability (CASdatasets). Regions are as coded in the data (pre-2016).
- **Map:** IGN Admin Express 2018, Licence Ouverte (Etalab). The landing page carries a short credit, "Map: IGN, Licence Ouverte".
