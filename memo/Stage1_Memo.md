---
title: "Modelling Memo: claim frequency, Provence-Alpes-Côte d'Azur (R93)"
subtitle: "Stage 1: GLM foundation"
lang: en-GB
pagetitle: "Modelling Memo - Stage 1 - PACA (R93)"
---

::: {.memo-meta}
|                |                                                                                                    |
|----------------|----------------------------------------------------------------------------------------------------|
| **Region**     | Provence-Alpes-Côte d'Azur (R93), freMTPL2 frequency data                                          |
| **Status**     | Stage 1 complete, 20 December 2026. Stage 2 sections will be appended to this memo                 |
| **Final model**| `glm_final`: Poisson GLM, log link, 14 parameters                                                  |
| **Dashboard**  | <https://shrutipareek42000.shinyapps.io/paca-claim-frequency/>                                     |
| **Repository** | <https://github.com/ShrutiPareek04/Capstone_PACA>                                                   |
| **Code**       | `R/01_data_prep.R` to `R/13_deploy_dashboard.R`; every number below comes from `outputs/tables/`   |
:::

This is an internal working memo. It records what was decided, why, and the evidence, including the ideas that did not work. All patterns and feature choices use the **training data only**. The test set (20%) was used only to score models. "CV deviance" is Poisson deviance summed over the same 10 cross-validation folds throughout; lower is better. A CV difference under about 5 points is treated as a tie.

# 1. Summary

- **Data.** 79,315 policy records, 35,749 policy-years and 2,985 claims. The claim frequency is 0.084 a year.
- **Final model.** A Poisson GLM with a log link and seven rating factors: vehicle power, vehicle age, driver age, BonusMalus, brand, fuel and Area. It also has a time-on-cover term, which is fitted but not charged.
- **Base model compared with the final model:**
  - Test deviance falls from 3,832.5 to 3,813.5.
  - Test Gini rises from 0.179 to 0.187.
  - CV deviance falls from 14,760.0 to 14,668.1.
  - The final model has 14 parameters, against 17.
  - On test, the top decile claims 3.8 times as often as the bottom decile.
- **Problem found in the residuals, and the fix.** Claims are not proportional to time on cover. Records shorter than 0.05 years produced 2.15 times the expected claims, and full-year records 0.84 times.
  - The fix is a log-exposure term that is fitted but not charged.
  - It cut CV deviance by 55 and test deviance by 8.6.
  - Residual levels outside their 95% limits fell from 7 of 93 to 3.
  - Overdispersion fell from φ = 1.45 to 1.15.
- **Dead ends, recorded honestly:**
  - The elastic net kept **no** interaction, and real interaction columns behaved like random noise.
  - A three-way brand grouping and a separate brand B11 both looked better in-sample, but failed out of sample.
  - The Negative Binomial fitted the counts better but did not change the prices.
- **Open points:**
  - The test set is under-predicted by 5% overall. The test set's own frequency is 5% higher, so this is not a model fault.
  - The top test ventile is over-predicted, with A/E 0.74.
  - The thin segments carry wide limits: drivers aged 18-23 and BonusMalus above 100.

# 2. Data and preparation

| Measure | Value | | Measure | Value |
|---|--:|---|---|--:|
| Policy records | 79,315 | | Drivers aged 60+ | 19.4% |
| Exposure (years) | 35,749 | | At BonusMalus floor of 50 | 57.8% |
| Claims | 2,985 | | Brand B12 | 35.6% |
| Claim frequency | 0.0835 | | Diesel | 45.6% |
| Records with a claim | 3.5% | | Median density | 883 |
| Mean exposure (years) | 0.45 | | Records under 0.1 years | 22.4% |

Table: Portfolio profile (all records, after caps).

**Caps.**

- Exposure is capped at 1 year (296 records, maximum 1.93).
- Claims are capped at 4 (1 record).
- Driver age is capped at 90 (37 records).
- Vehicle age is capped at 40 (11 records).

**Split records.** 13,717 records match the record before them on all eight rating factors. If the rows are shuffled, only 1 such match appears. In 99.8% of these groups the pieces add up to about one year of exposure or less, so they are one policy recorded in pieces. We kept the records, because splitting exposure does not change a Poisson fit. We grouped them into 65,598 policy groups and put whole groups on one side of the train/test split and in one CV fold. A random split would have let the test set see near-copies of training rows.

| Set | Records | Exposure | Claims | Frequency |
|---|--:|--:|--:|--:|
| Training (80%) | 63,468 | 28,606 | 2,365 | 0.0827 |
| Test (20%) | 15,847 | 7,143 | 620 | 0.0868 |

Table: Train/test split by policy group. The test frequency is 5% higher by chance, so a sound model will under-predict the test set by about 5%.

# 3. Exploratory analysis

## 3.1 Exposure, and every feature one way

::: {.grid2}
![Exposure distribution](outputs/figures/02_exposure_histogram.png)

![Annualised frequency by exposure band](outputs/figures/02_oneway_ExposureBand.png)

![Driver age](outputs/figures/02_oneway_DrivAge.png)

![BonusMalus](outputs/figures/02_oneway_BonusMalus.png)

![Vehicle age](outputs/figures/02_oneway_VehAge.png)

![Vehicle power](outputs/figures/02_oneway_VehPower.png)

![Brand](outputs/figures/02_oneway_VehBrand.png)

![Fuel](outputs/figures/02_oneway_VehGas.png)

![Area](outputs/figures/02_oneway_Area.png)

![Density](outputs/figures/02_oneway_Density.png)
:::

Each one-way chart shows the claim frequency with 95% Garwood limits (top) and the exposure (bottom). The dashed line is the portfolio average.

| Feature | What the one-way shows (training data) | Consequence |
|---|---|---|
| Exposure | 22% of records last under 0.1 years. Annualised frequency falls from 0.168 (under 0.05 years) to 0.069 (full year) | An offset cannot reproduce this. Expect it in the residuals (it was: §6.4) |
| Driver age | 0.281 at 18-20 and 0.182 at 21-23, down to 0.069 at 31-35; 0.083-0.094 at 36-55, then 0.059-0.072 from 56 | Clearly non-linear: bands (§4.5) |
| BonusMalus | 0.066 at 50, about 0.11 from 58 to 90, then 0.161 at 91-100, 0.249 at 101-112 and 0.422 at 113-125 | Strongest variable, curved, thin tail: cap (§4.2) and a curve (§6.2) |
| Vehicle age | 0.070 at 0-1 years, a peak of 0.118 at 7, falling to 0.045 at 20+ | A rise and fall: bands (§4.1) |
| Vehicle power | 0.068 (power 8) to 0.090 (power 6), with no trend; most limits cross the average | Weak. Kept for now; simplified in §6.5 |
| Brand | B12, the largest brand, is at 0.066; the others range from 0.074 to 0.135 | Credibility check (§3.2), grouping (§4.3) |
| Fuel | Diesel 0.087 (0.082-0.092) against Regular 0.080 (0.075-0.084); the limits just overlap | Weak. Kept for now |
| Area | A 0.058, B 0.058, C 0.071, D 0.079, E 0.100. This region has no Area F | Smooth rise: Area as a 1-5 scale (§4.4) |
| Density | 0.058 in the least dense band, rising to 0.102 above 3,000 | The same story as Area (§3.3) |

Table: One-way findings for every feature.

## 3.2 Brand credibility

![Brand frequency with 95% limits, and relativity to B12](outputs/figures/02_brand_credibility.png){.w75}

| Brand | Exposure | Claims | Frequency | SE as % of frequency | 95% limits | Overlaps B12? | Relativity to B12 (95%) |
|---|--:|--:|--:|--:|---|---|---|
| B12 | 8,687 | 572 | 0.066 | 4.2% | 0.061-0.072 | – | 1.00 |
| B2 | 5,722 | 477 | 0.083 | 4.6% | 0.076-0.091 | No | 1.24 (1.05-1.46) |
| B1 | 5,690 | 498 | 0.088 | 4.5% | 0.080-0.096 | No | 1.25 (1.06-1.48) |
| B3 | 2,386 | 230 | 0.096 | 6.6% | 0.084-0.110 | No | 1.36 (1.12-1.67) |
| B6 | 1,458 | 131 | 0.090 | 8.7% | 0.075-0.107 | No | 1.27 (0.99-1.62) |
| B5 | 1,309 | 113 | 0.086 | 9.4% | 0.071-0.104 | Yes | 1.23 (0.94-1.59) |
| B4 | 1,117 | 112 | 0.100 | 9.4% | 0.083-0.121 | No | 1.43 (1.10-1.86) |
| B10 | 900 | 87 | 0.097 | 10.7% | 0.077-0.119 | No | 1.41 (1.05-1.88) |
| B11 | 569 | 77 | 0.135 | 11.4% | 0.107-0.169 | No | 1.92 (1.42-2.61) |
| B13 | 539 | 51 | 0.095 | 14.0% | 0.070-0.124 | Yes | 1.39 (0.97-1.98) |
| B14 | 230 | 17 | 0.074 | 24.3% | 0.043-0.119 | Yes | 1.18 (0.65-2.14) |

Table: Brand credibility (training data). The standard error is shown as a share of frequency, so 10% means the estimate is good to about ±20%.

**Reading.**

- B12 is estimated precisely (SE 4.2%) and sits clearly below the rest. The three large brands B1, B2 and B3 do not overlap it.
- Below B10 in volume, the SE passes 10%.
- B14's limits run from 0.043 to 0.119, so it says almost nothing on its own.
- B11 is the one high outlier, but it rests on 77 claims.
- The other brands overlap one another. So the data support "B12 against the rest" but not a credible ranking within the rest.

**Credibility across all features.** We used classical limited-fluctuation credibility. Full credibility (a 90% chance of being within 5%) needs 1,082 claims, and Z = √(claims / 1,082) below that.

- 27 of the 87 raw levels in the one-way tables have Z < 0.3.
- After banding and grouping, only 2 of the model's 24 rating levels do: BonusMalus 101-125 and Area A. Both sit on fitted slopes, not free estimates.
- Grouping is what makes the rating levels credible. The dashboard's *Credibility* tab lists Z for every level.

## 3.3 Correlation

![Correlation between the rating variables (Spearman, training data)](outputs/figures/02_correlation.png){.w75}

| Pair | Pearson | Spearman | Above 0.8? |
|---|--:|--:|---|
| Area (1-5) × log density | 0.968 | 0.960 | **Yes** |
| Driver age × BonusMalus | −0.451 | −0.523 | No |
| Vehicle age × exposure | 0.138 | 0.161 | No |
| Vehicle age × BonusMalus | 0.121 | 0.139 | No |
| All other pairs | below 0.12 in absolute value | | No |

Table: Pairs ranked by Spearman correlation.

Only one pair is above 0.8: Area and density are almost the same variable. That forces the choice in §4.4. Driver age and BonusMalus overlap moderately, which is why the bivariate view below matters.

## 3.4 Two bivariate views

![Driver age × BonusMalus](outputs/figures/02_bivariate_DrivAge_BonusMalus.png){.w75}

**Driver age × BonusMalus.**

- Frequency rises with BonusMalus inside every age band. For drivers aged 36-55 it goes from 0.072 at 50 to 0.135 at 65-90 and 0.212 above 90.
- Few young drivers have reached the floor: 5% of drivers aged 18-23 are at 50, against 65% of drivers aged 36-55. So age and BonusMalus carry overlapping information.
- At the same BonusMalus, ages 24-35 are the lowest risk: 0.046 at 50, against 0.072 for 36-55 and 0.059 for 56+.
- This is why driver age is banded with 24-35 as its own group (§4.5).

![Vehicle age × brand](outputs/figures/02_bivariate_VehAge_Brand.png){.w75}

**Vehicle age × brand.**

- B12 is cheaper in every vehicle-age band: 0.064 against 0.090 at 0-4 years, 0.075 against 0.104 at 5-9, 0.079 against 0.085 at 10-14, and 0.057 against 0.067 at 15+.
- 82% of B12's exposure is in vehicles aged 0-4.
- So the brand gap is not just B12 owners driving newer cars. It is clear up to nine years. Beyond that, B12's volume (494 policy-years) is too thin to say.

# 4. The five feature decisions

![How each option scored in cross-validation (training data, 10 folds)](outputs/figures/03_feature_decisions.png){.w75}

Each decision was scored by CV deviance on the same 10 folds. The other factors were held in a flexible form (splines for the ages and BonusMalus), so each choice is judged after allowing for them. The tables give the deviance above the best option for that decision.

## 4.1 Vehicle age: four bands, 0-4 / 5-9 / 10-14 / 15+

Frequency rises to a peak at 5-9 years and then falls, so a straight line is wrong (+11.3 against the best option). These four bands score within 0.2 of a smooth spline and are far easier to put in a rating table. An alternative banding (0-1 / 2-5 / 6-10 / 11+) is no better than a straight line (+12.0), because it cuts across the peak.

| Option | Parameters | CV vs best |
|---|--:|--:|
| Left out | 18 | +32.6 |
| Straight line | 19 | +11.3 |
| Spline | 21 | best |
| Bands 0-1 / 2-5 / 6-10 / 11+ | 21 | +12.0 |
| **Bands 0-4 / 5-9 / 10-14 / 15+** | **21** | **+0.2** |

## 4.2 BonusMalus: cap at 125

Above 125 there are only 48 training records and 8 claims, too few to price, while the range 100 to 125 still separates risk strongly (frequency 0.25 to 0.42), so capping at 100 throws signal away (+17.6 to +50.0). With a curved BonusMalus term, 125 is the best cap: 150 is 11.0 worse and no cap 15.9 worse. 125 is also where a driver at 100 lands after one at-fault claim (100 × 1.25).

| Option | Linear | Curve |
|---|--:|--:|
| Cap 100 | +50.0 | +17.6 |
| **Cap 125** | +29.1 | **best** |
| Cap 150 | +28.6 | +11.0 |
| No cap | +29.2 | +15.9 |

## 4.3 Brand: B12 against Other

B12 is the only brand that stands clearly apart (§3.2), and the gap survives allowing for vehicle age and the other factors. A three-way grouping (B12 / core / higher-risk) looked 7.2 better at first. But when the groups were re-chosen inside each fold, it was 8.3 *worse* than B12/Other and won only 2 of 10 folds: the gain came from choosing the groups after seeing the data.

| Option | Parameters | CV vs best |
|---|--:|--:|
| Left out | 20 | +30.7 |
| **B12 / Other** | **21** | **+7.2** |
| B12 / core / higher (groups chosen with hindsight) | 22 | best |
| All 11 brands | 30 | +8.5 |
| *Nested check: three-way with groups re-chosen in each fold* | | *8.3 worse than B12 / Other* |

## 4.4 Area or density: Area, as a 1-5 scale

The two are almost the same variable (Pearson 0.97), the only pair above 0.8, and Area scores 5.1 better than log density while being easier to explain. With both in the model the density effect turns negative and neither is significant at 5%, which is the usual sign of collinearity. This region has no Area F, so the scale runs from 1 to 5.

| Option | Parameters | CV vs best | | Both in one model | Estimate (SE) | p |
|---|--:|--:|---|---|--:|--:|
| Left out | 20 | +43.9 | | Area (1-5) | 0.186 (0.097) | 0.056 |
| **Area as 1-5** | **21** | **best** | | Log density | −0.040 (0.072) | 0.58 |
| Area as a factor | 24 | +1.2 | | | | |
| Log density | 21 | +5.1 | | | | |
| Both | 22 | +1.7 | | | | |

## 4.5 Driver age: four bands, 18-23 / 24-35 / 36-55 / 56+

These bands score 31 better than seven finer bands and 19 better than a smooth spline, and splitting the oldest band at 70 did not help (+1.5). Once BonusMalus is allowed for, ages 24-35 become the *lowest*-risk group, about 30-40% below ages 41-45 (figure below), so they need their own band. A likely reason is that young drivers have not had time to earn a low BonusMalus: a value of 70 is normal at 28 but signals past claims at 50.

| Option | Parameters | CV vs best |
|---|--:|--:|
| Left out | 16 | +68.2 |
| Straight line | 17 | +66.7 |
| Spline | 21 | +18.8 |
| Seven finer bands | 22 | +31.2 |
| **Bands 18-23 / 24-35 / 36-55 / 56+** | **19** | **best** |
| Same, split again at 70 | 20 | +1.5 |

![Driver-age effect with and without BonusMalus in the model](outputs/figures/03_drivage_adjusted.png){.w75}

**Caveat for all five.** The bands were chosen on the same training data that scores them, so their CV gains are somewhat flattering. The brand test in §4.3 shows how large that effect can be. The untouched test set is the fair check, and it is used for every row of the Model Evolution table.

# 5. Distribution: Poisson or Negative Binomial

Both models were fitted with the same seven main effects and a log(exposure) offset.

| | Poisson | Negative Binomial |
|---|--:|--:|
| AIC (training) | 19,228 | 19,098 |
| Log-likelihood (test) | −2,501 | −2,479 |
| Poisson deviance (test) | 3,832.5 | 3,831.6 |
| Gini (test) | 0.179 | 0.178 |
| Predicted test claims (actual 620) | 593 | 596 |

Table: Distribution comparison. The Negative Binomial θ is 0.58 (SE 0.07).

- **The data are overdispersed.** The Pearson dispersion is φ = 1.45. The Negative Binomial fits the claim counts clearly better: AIC is 130 lower and the test log-likelihood 22 higher.
- **But it does not change the prices.** No relativity moves by more than 1.5%, and no test prediction by more than 3.6%. Test deviance and Gini agree to the first decimal place.
- **It does change the uncertainty.** Plain Poisson standard errors are about 20% too small (√φ = 1.20). Three effects that look significant under Poisson are not once that is corrected: vehicle power 7, vehicle age 10-14 and Regular fuel.

| Years on cover | 0-0.1 | 0.1-0.25 | 0.25-0.5 | 0.5-0.75 | 0.75-<1 | 1 |
|---|--:|--:|--:|--:|--:|--:|
| Dispersion φ | 2.30 | 1.41 | 1.32 | 1.19 | 1.05 | 0.82 |

Table: Dispersion by exposure band (base Poisson fit). The overdispersion sits in the short records, which is a first hint of the problem fixed in §6.4.

**Decision: Poisson for the mean, quasi-Poisson for the uncertainty.**

1. The prices are the same either way.
2. The elastic net (§6.3) supports a Poisson loss but not a Negative Binomial one.
3. All standard errors and limits use the quasi-Poisson correction. The bootstrap in §9 later confirmed that this correction is the right size.

# 6. Model building

## 6.1 Base GLM (Model Evolution row 1)

This is a Poisson GLM with the seven main effects in the forms chosen in §4, BonusMalus as a straight line, and a log(exposure) offset. It has 17 parameters. The same validation suite (`R/00_validation.R`) was run unchanged on every later model.

![Base GLM relativities with 95% quasi-Poisson limits](outputs/figures/06_base_glm_relativities.png)

- **Results.** Test deviance is 3,832.5 and Gini 0.179. The top test decile claims 3.2 times as often as the bottom one.
- **What the residuals showed** (A/E by levels finer than the model uses, training data). 93 levels were checked, so about 5 would fall outside their 95% limits by chance; 11 did:
  1. **BonusMalus.** 58-68 is under-predicted (A/E 1.22 to 1.34) and 86-90 over-predicted (0.72). A straight line cannot follow the curve. The same shape error makes the top test decile over-predicted (A/E 0.80, limits 0.65 to 0.97).
  2. **Exposure.** A/E falls steadily from 2.13 for records under 0.05 years to 0.84 for full-year records.
  3. **Brand B11** has A/E 1.45 (77 claims against 53 expected). It was noted, not acted on, because of the nested-CV result in §4.3.
  4. **Vehicle age 2** has A/E 1.18. It is an isolated level, consistent with chance.

Problem 1 is a shape problem, so it was handled by the automated feature search (§6.2). Problem 2 became the residual-driven fix (§6.4).

## 6.2 Automated feature engineering (Model Evolution row 2)

**Method.** Each numeric variable was offered in seven forms:

1. the current form
2. a straight line
3. a cubic
4. a 5-df spline
5. fine bins
6. lasso-selected step functions on a grid
7. lasso-selected hinge functions on a grid

Each form was fitted with glmnet (Poisson, offset) on the same 10 folds. Only the columns under test were penalised, and all other factors stayed in. For the step and hinge forms, the lasso chooses the breakpoints, not the analyst.

| Form | BonusMalus | Driver age | Vehicle age | Area |
|---|--:|--:|--:|--:|
| Current (base GLM) | +28.9 | **best** | +6.9 | +1.1 |
| Straight line | +28.9 | +59.9 | +18.3 | +1.1 |
| Polynomial (3) | +4.4 | +45.0 | +3.0 | +1.5 |
| Spline (5 df) | **best** | +12.4 | +3.2 | +1.3 |
| Fine bins | +17.2 | +14.6 | **best** | +2.1 |
| Lasso steps | +3.9 | +14.9 | +8.2 | +1.4 |
| Lasso hinges | +5.8 | +17.2 | +4.6 | **best** |

Table: CV deviance above the best form for each variable.

**Reading the results.**

- **BonusMalus** is the only variable whose shape is clearly wrong. Every flexible form finds the same curve: a fast rise from 50 to about 65, roughly flat from 65 to 90, and a steep climb above 90.
- **Driver age.** The §4 bands beat every automated form.
- **Vehicle age.** The fine-bin gain (6.9) comes from about 450 policy-years aged 20+, which is too thin to act on.
- **Area.** All its forms tie, which confirms the straight line.

**Decision: BonusMalus becomes a line plus hinges at 65 and 90, giving 19 parameters.**

- In plain GLMs on the same folds, this form was 30.4 better than the base, winning 7 of 10 folds. It also beat the 5-df spline (24.7) and the lasso's own four-knot set (26.3).
- The knots were read off the lasso, so part of the gain is optimism. But the spline, whose knots nobody chose, still gains 25.
- On test, deviance falls to 3,823.0 and Gini rises to 0.185.
- All four BonusMalus residual flags disappear, and the top decile is no longer significantly over-predicted (0.85, limits 0.70 to 1.03).

![The fitted BonusMalus curve against the straight line](outputs/figures/07_bonusmalus_curve.png){.w75}

## 6.3 Elastic net with pairwise interactions (Model Evolution row 3)

**Set-up.**

- Every pair of the 7 factors was offered: 21 pairs, which makes 94 columns once those non-zero on fewer than 100 policy-years were dropped.
- The numeric factors were centred.
- Main effects were left unpenalised and only interactions were penalised, across five alphas from ridge to lasso. Penalising everything was also tried.

**Result: no interaction was kept.**

- For every alpha, the best penalty was the strongest one tried, which sets every interaction to zero.
- Penalising the main effects as well was 59 worse, because it shrinks the real effects.
- Along the lasso path, CV and test deviance rise steadily as interactions enter.
- Added one at a time, no pair is significant at 5% (smallest p = 0.13), and only two improve CV, each by less than 2 points.

![Lasso path: deviance as interactions enter, CV and test](outputs/figures/08_lasso_path.png)

| Model | Parameters | Training deviance | CV deviance | Test deviance |
|---|--:|--:|--:|--:|
| Step 7 GLM, no interactions | 19 | 14,684.9 | 14,729.6 | 3,823.0 |
| + 94 real interaction columns, unpenalised | 113 | 14,591.2 | 14,875.7 | 3,856.0 |
| + 94 columns of random numbers | 113 | 14,567.1 | 14,843.1 | 3,865.8 |

Table: Noise benchmark. Real interactions lower the training deviance like noise does, and make unseen data worse like noise does.

**Decision: no interactions.** Row 3 records the elastic net as selected. Its predictions equal row 2 to four decimal places. This is a finding, not a failure: in this portfolio the main effects already describe how the factors combine. The pair most worth suspecting, driver age × BonusMalus, adds 8.9 to CV deviance (p = 0.80). The overlap seen in §3.4 is already handled by the main effects. B11 was not explained by any interaction.

## 6.4 The residual problem and the fix: time on cover (Model Evolution row 4)

**The problem.** After steps 6 to 8, one strong pattern was left. Actual over expected claims fall steadily with time on cover:

| Records lasting | Under 0.05 years | 0.05-0.1 | 0.1-0.25 | Full year |
|---|--:|--:|--:|--:|
| A/E | 2.15 | 1.38 | 1.26 | 0.84 |

The log(exposure) offset assumes claims are exactly proportional to time on cover, and the data say short records claim more per year than that. This is the same pattern as the high dispersion in short records (§5).

**First suspicion: the split records from §2. That was wrong.**

| Years on cover | Pieces of split policies | Single-record policies | Split policies merged back |
|---|--:|--:|--:|
| 0-0.1 | 1.76 | 1.40 | 1.44 |
| 0.1-0.25 | 1.33 | 1.23 | 1.25 |
| 0.25-0.5 | 1.11 | 1.09 | 1.11 |
| 0.5-<1 | 0.88 | 1.04 | 1.01 |
| Full year | – | 0.84 | 0.84 |

Table: A/E by time on cover, three views (step 7 model, training data).

- The pattern is just as clear in policies recorded once, and it survives merging the pieces back together. So it is a real time-on-cover effect.
- New business and mid-term cancellations (for example after a claim) are plausible causes, but the data cannot separate them.
- It matters for the rating factors because short records have a different mix: 32% of records under 0.25 years have a vehicle aged 0-1, against 22% of longer records.

![Where the exposure residual comes from](outputs/figures/10_exposure_diagnostics.png)

| Option | Parameters | CV vs step 7 | Folds better | Test vs step 7 |
|---|--:|--:|--:|--:|
| **+ log-exposure slope** | **20** | **−55.3** | **9 of 10** | **−8.6** |
| + log-exposure spline (3 df) | 22 | −56.5 | 9 of 10 | −9.6 |
| + exposure bands (5) | 23 | −50.2 | 8 of 10 | −5.0 |
| Brand B12 / B11 / Other | 20 | −8.1 | 7 of 10 | +0.6 |
| + log-exposure slope and brand B11 | 21 | −63.2 | 9 of 10 | −7.9 |

Table: Candidate fixes (plain GLMs, same folds; test on the untouched test set).

**Decision: add a log-exposure term, fitted but not charged.**

- **Why the slope.** One parameter gives almost all of the gain; the spline adds 1 point for 2 more parameters.
- **What the term means.** Its coefficient is −0.23 (p < 0.001), so expected claims grow as exposure^0.77^, not exposure^1^. Half a year of cover carries 0.59 of a year's claims.
- **Not charged.** The tariff is the prediction at one full year, where the term is zero, so it cleans the rating factors without entering the price.
- **Brand B11 rejected again.** Its CV gain does not appear on test (+0.6), and it makes the combined option worse on test. It is a watch item, not a rating factor.

**What it changed.**

- Test deviance is 3,814.4.
- Residual levels outside their limits fell from 7 to 3, fewer than chance would produce. The three left are vehicle age 2, density 1k-2k and B11, with no pattern across neighbouring levels.
- Every exposure band is now within its limits (figure below).
- φ fell from 1.45 to 1.15, because the term absorbed most of the overdispersion.
- The multipliers moved little: the largest change is brand Other, 1.29 → 1.35 (+4%). The rank correlation of full-year prices with step 7 is 0.995, so the fix *confirms* the step 7 rating factors rather than overturning them.
- Test Gini moved from 0.185 to 0.183. The models are now ranked by full-year tariff, and with prices this close the ranking barely changes.

![Exposure residuals before and after the fix](outputs/figures/10_exposure_residual_before_after.png)

**Two consequences for pricing, reported but not imposed by the model:**

1. The average full-year frequency is 12% lower than the blended rate (0.083 → 0.073). The overall rate level is set separately.
2. Short policies claim more than pro-rata, which supports a short-period premium scale.

## 6.5 Final simplification (Model Evolution row 5)

A first bootstrap of the step 10 model (§9) raised two points a reviewer would reject:

- **The BonusMalus middle segment.** Its free slope made a worse record slightly cheaper between 65 and 90 (1.83 → 1.69).
- **Vehicle power 5 to 9.** These levels were erratic: levels 5 and 8 fell on the other side of 1 in about 35% of refits.

**Rule, fixed before looking at the results:** take the option with the fewest parameters whose CV is within 5 of the best; on a tie, take the lower CV.

- **BonusMalus.** Written as min(BM, 65) plus a hinge at 90, the curve is flat from 65 to 90. This version is 3.3 *better* in CV with one parameter fewer; test is +0.6, the same within noise.
- **Vehicle power.** Every grouping beat keeping all seven levels, so the detail in powers 5 to 9 was noise.

| Vehicle power grouping | Parameters | CV vs best | Test deviance |
|---|--:|--:|--:|
| 4 / 5 / 6 / 7 / 8 / 9 / 10+ (step 10) | 19 | +4.2 | 3,815.0 |
| 4-5 / 6-7 / 8-9 / 10+ | 16 | +0.1 | 3,812.4 |
| 4-5 / 6-9 / 10+ | 15 | best | 3,812.4 |
| **4-9 / 10+** | **14** | **+1.3** | **3,813.5** |
| Left out | 13 | +4.5 | 3,816.0 |

Table: Vehicle power groupings, with the flat BonusMalus middle segment (selected rows).

**A deliberate exception to the rule.** Applied mechanically, the rule picks "Left out" (+4.5, just inside the threshold). We kept the factor and applied the rule among the groupings that keep it. The reasons:

1. The agreed change was to simplify vehicle power, not to remove a rating factor.
2. The 10+ effect is consistent: it is above 1 in 97% of refits, with p = 0.03.
3. Dropping a standard factor on a near-tie is a business decision.
4. Keeping it moves current prices less.

**Price movement against step 10** (full-year, test policies):

- The median change is +0.2%.
- 90% of policies move between −7.6% and +10.0%.
- The rank correlation is 0.988.

# 7. Model Evolution table

| Step | Model | Key change | Parameters | CV deviance | Test deviance | Test Gini |
|---|---|---|--:|--:|--:|--:|
| 1 | Base Poisson GLM | Main effects only, BonusMalus as a straight line | 17 | 14,760.0 | 3,832.5 | 0.179 |
| 2 | GLM + automated feature engineering | BonusMalus hinges at 65 and 90, found by the lasso search | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 3 | Elastic net + GLM refit | All 21 interaction pairs offered (94 columns); none kept | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 4 | Residual-driven fix | Log-exposure term, fitted but not charged | 20 | 14,674.2 | 3,814.4 | 0.183 |
| 5 | **Final** | **Flat BonusMalus 65-90; vehicle power 4-9 / 10+** | **14** | **14,668.1** | **3,813.5** | **0.187** |

Table: Model Evolution. Test deviance and Gini are on the untouched test set (15,847 records, 620 claims). From row 4, Gini ranks policies by full-year tariff.

- The final model is the best of the five on CV deviance, test deviance and test Gini, with the fewest parameters.
- The largest single improvement came from the residual-driven fix, not from adding variables or interactions.
- Every model predicts about 591-593 test claims against 620 actual (A/P 1.05). That matches the test set's 5% higher observed frequency, not a level error.

# 8. Validation of the final model {.newpage}

::: {.grid2}
![Decile lift (test)](outputs/figures/glm_final/decile_lift.png)

![Actual over predicted by decile: the loss ratio at a premium equal to the predicted frequency (test)](outputs/figures/glm_final/loss_ratio.png)

![Ventiles: actual against predicted (test)](outputs/figures/glm_final/ventiles.png)

![Lorenz curve (test)](outputs/figures/glm_final/lorenz.png)
:::

- **Decile lift.** Actual frequency rises from 0.039 in the lowest decile to 0.147 in the highest (3.8×). Predicted goes from 0.042 to 0.176. The only break in the actual series is decile 8 (0.081), which sits within noise.
- **Loss ratio by decile.** With the premium set at the predicted frequency, the loss ratio is A/E. It runs from 0.84 to 1.23, and **every decile's 95% limits include 1**. There is no slope across the deciles, so the model is neither too steep nor too flat.
- **Ventiles.** 2 of 20 fall outside their limits, against about 1 expected by chance:
  - **Ventile 12** has A/E 1.55 (limits 1.12 to 2.09), with no trend either side.
  - **Ventile 20**, the top 5%, has A/E 0.74 (limits 0.55 to 0.96). On training data the same ventile is exactly on target (1.00). Half of its test policies have BonusMalus above 90 and 27% are drivers aged 18-23: these are the model's thinnest, widest-limit segments (§9). This is the main open validation point. It is a natural first question for the Stage 2 models.
- **Lorenz / Gini.** The test Gini is 0.187 (training 0.231). The gap is the usual fall from training to unseen data, and it is the same size for every row of §7.

::: {.grid2}
![Randomised quantile residuals (training)](outputs/figures/glm_final/residual_qq.png)

![A/E across the range of predictions, 40 groups (training)](outputs/figures/glm_final/residual_vs_prediction.png)
:::

- **Residual distribution.** The randomised quantile residuals lie on the normal line with SD 1.00. This shows no sign of a wrong count distribution once the time-on-cover term is in.
- **Across the range of predictions,** the A/E ratios scatter around 1 with no trend.
- **By variable**, 3 of 93 levels are outside their 95% limits, against about 5 expected by chance. They are vehicle age 2 (1.20), density 1k-2k (0.88) and brand B11 (1.47), and none forms a pattern with its neighbours. All 93 charts are in `outputs/figures/glm_final/` and on the dashboard.

# 9. The final rating plan and its stability

| Factor | Level | Multiplier | 95% limits |
|---|---|--:|---|
| **Base rate** (full year) | Power 4-9, vehicle 0-4, driver 36-55, BM 50, B12, Diesel, Area A | **0.0359** | |
| Vehicle power | 10+ | 1.16 | 1.01-1.34 |
| Vehicle age | 5-9 / 10-14 / 15+ | 1.14 / 0.90 / 0.71 | 1.02-1.27 / 0.80-1.03 / 0.59-0.85 |
| Driver age | 18-23 / 24-35 / 56+ | 1.14 / 0.62 / 0.89 | 0.91-1.43 / 0.54-0.70 / 0.80-0.99 |
| BonusMalus | 55 / 60 / 65-90 / 100 / 110 / 125 | 1.21 / 1.46 / 1.77 / 2.58 / 3.76 / 6.61 | at 125: 4.85-8.66 |
| Brand | Other | 1.36 | 1.21-1.53 |
| Fuel | Regular | 0.93 | 0.85-1.02 |
| Area | B / C / D / E | 1.15 / 1.31 / 1.51 / 1.73 | +10% to +20% a step |
| Time on cover | | fitted (exposure^0.77^), not charged | |

Table: Final rating plan. Limits are quasi-Poisson; the BonusMalus limits are bootstrap. The plan reproduces the model's full-year prediction for every test policy to 10⁻¹⁵.

**Worked example.** A 28-year-old at BonusMalus 50, in Area C, driving a 7-year-old B2 car with power 6 on Regular fuel:

0.0359 × 1.14 × 0.62 × 1.36 × 0.93 × 1.31 ≈ **0.042 claims a year**.

**Bootstrap** (500 refits; whole policy groups resampled):

- **The quasi-Poisson correction is the right size.** Bootstrap standard errors match the quasi-Poisson ones (median ratio 1.01, range 0.96 to 1.05), and the bootstrap makes no Poisson assumption at all.
- **Multiplier direction.** The share of refits on the same side of 1 is:
  - 100% for both BonusMalus slopes, Area, brand, driver age 24-35, vehicle age 15+ and the exposure term;
  - 97-98% for vehicle age 5-9, driver age 56+ and power 10+;
  - 92-94% for Regular fuel and vehicle age 10-14;
  - 86% for driver age 18-23.
- **BonusMalus shape.** Both slopes are +3.8% a point and positive in every refit.
- **Price noise.**
  - Each policy's relative price moves by a median of 6.7% between refits (8.7% before the simplification in §6.5).
  - The overall level moves by 2.8%.
  - The thin segments move most: 13.1% for BonusMalus above 100 and 12.0% for drivers aged 18-23.

![Bootstrap BonusMalus curve: median and 95% band over 500 refits](outputs/figures/11_bootstrap_bonusmalus.png){.w75}

# 10. Limitations and open items

1. **Thin segments.** Drivers aged 18-23 (multiplier 1.14, limits 0.91 to 1.43) and BonusMalus above 100 carry the widest limits and the most price noise. They also drive the over-predicted top ventile. Their multipliers should be credibility-weighted or reviewed by judgement before use.
2. **Brand B11** is under-predicted by about 45% on 77 claims. Two attempts to rate it separately failed out of sample. It is a watch item.
3. **Time on cover** has two consequences: the full-year rate is 12% below the blended rate, and short periods claim more than pro-rata. Both are pricing decisions (rate level and a short-period scale) that sit outside this model.
4. **Selection optimism.** Bands, hinge knots and groupings were chosen on the training data, so the CV figures are slightly flattering. The test set was not used for any choice.
5. **The vehicle power rule exception** (§6.5) is a judgement and is recorded as such.
6. **Scope.** This is a frequency model only, on one region and one year of freMTPL2 data, with no severity and no external benchmark.

# Appendix: how to reproduce

The scripts run in order from the project folder with R 4.4.3. They use tidyverse, glmnet and MASS; the dashboard also uses shiny, bslib, plotly and DT. Every table and figure in this memo is written by one of these scripts to `outputs/`.

| Script | What it does | Memo section |
|---|---|---|
| `01_data_prep.R` | Region filter, caps, split records, policy-group split, folds | §2 |
| `02_eda.R` | One-way, brand credibility, correlation, bivariate views | §3 |
| `03_feature_decisions.R`, `04_build_features.R` | The five decisions; model features | §4 |
| `05_distribution.R` | Poisson against Negative Binomial; dispersion | §5 |
| `06_base_glm.R`, `00_validation.R` | Row 1; the shared validation suite | §6.1, §8 |
| `07_feature_search.R` | Row 2 | §6.2 |
| `08_elastic_net.R`, `08b_interaction_checks.R`, `08c_noise_benchmark.R` | Row 3 | §6.3 |
| `10_residual_fix.R` | Row 4 | §6.4 |
| `10b_simplify.R` | Row 5 (final) | §6.5 |
| `11_bootstrap.R` | Bootstrap stability | §9 |
| `12a_refresh_validation.R`, `12_dashboard_assets.R`, `13_deploy_dashboard.R` | Rating plan, dashboard assets, deployment | §9 |
| `14_render_memo.R` | Builds this PDF | – |
