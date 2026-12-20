# Claim frequency model: Provence-Alpes-Côte d'Azur (R93)

Pricing capstone. A motor claim-frequency model built on the French MTPL portfolio `freMTPL2freq` (CASdatasets), for one region.

| | |
|---|---|
| **Region assigned** | **Provence-Alpes-Côte d'Azur (R93)**: 79,315 policy records, 35,749 policy-years, 2,985 claims |
| **Dashboard (Stage 1)** | **<https://shrutipareek42000.shinyapps.io/paca-claim-frequency/>** |
| **Repository** | <https://github.com/ShrutiPareek04/Capstone_PACA> |
| **Modelling memo (Stage 1)** | [`memo/Stage1_Memo.pdf`](memo/Stage1_Memo.pdf) |
| **Status** | Stage 1 (GLM) complete. Stage 2 (machine-learning models and explainability) to follow |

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

## What is in the repository

| Path | Contents |
|---|---|
| `R/` | The analysis, one script per step, numbered in run order. `00_run_all.R` runs them all |
| `outputs/tables/`, `outputs/figures/` | Every table and chart the scripts produce, including the validation suite for each model in its own subfolder |
| `memo/` | The Stage 1 modelling memo: `Stage1_Memo.pdf`, with its source `Stage1_Memo.md` and print style `memo.css` |
| `dashboard/` | The Shiny app. It reads only `dashboard/assets/` (results saved by `R/12_dashboard_assets.R`) and fits nothing itself |
| `EDA_notes.md`, `GLM_notes.md` | Working notes with every number, step by step |
| `Explained.md` | A plain-language guide to each step |

**Excluded:** the `data/` folder is not in the repository. It holds the cleaned data and fitted models, which are large, and `R/00_run_all.R` rebuilds it from CASdatasets.

## How to reproduce

**Requirements**

- R 4.4 (developed on R 4.4.3).
- CRAN packages: `install.packages(c("tidyverse", "glmnet", "MASS"))`.
- For the dashboard: `install.packages(c("shiny", "bslib", "DT", "plotly", "rsconnect"))`.
- For the memo PDF: `install.packages("chromote")`, plus pandoc (it ships with RStudio) and Chrome or Edge.
- CASdatasets 1.2-0. It is not on CRAN; see the [CASdatasets page](http://cas.uqam.ca/) for installation.

**Run**

1. Open `Capstone_PACA.Rproj` in RStudio, or set the working directory to this folder.
2. Run the pipeline:

```r
system("Rscript R/00_run_all.R")          # every modelling step, then the dashboard assets
system("Rscript R/00_run_all.R --docs")   # the same, plus the memo PDF and the notes HTML
```

Each script can also be run on its own, in number order, because each one reads only what earlier scripts saved. The random seed is fixed (`SEED <- 2026` in `R/00_helpers.R`), so the split, the folds and the bootstrap repeat exactly. The cross-validation and bootstrap steps take several minutes each.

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
