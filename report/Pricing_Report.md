---
title: "Motor Claim Frequency Rating Model: Provence-Alpes-Côte d'Azur (R93)"
subtitle: "Model documentation, machine-learning challenger review and deployment recommendation"
lang: en-GB
pagetitle: "Pricing Report - Claim frequency - PACA (R93)"
---

::: {.memo-meta}
|                  |                                                                                                   |
|------------------|---------------------------------------------------------------------------------------------------|
| **Prepared for** | The Board, and the Autorité de contrôle prudentiel et de résolution (ACPR) on request              |
| **Date**         | 28 December 2026                                                                                  |
| **Scope**        | Claim frequency (not severity), motor third-party liability, region R93; freMTPL2 data             |
| **Models**       | GLM (incumbent design), GAM (Model A), XGBoost (Model B), IBLM (the GLM with a boosted correction), and a proposed GLM modification |
| **Dashboard**    | <https://shrutipareek42000.shinyapps.io/paca-claim-frequency/>                                     |
| **Code and data lineage** | <https://github.com/ShrutiPareek04/Capstone_PACA>: every figure is produced by a numbered script |
:::

# 1. Executive summary

**Purpose.** This report documents the claim-frequency model for Provence-Alpes-Côte d'Azur and answers one question for the Board: *how much accuracy do we give up by pricing with an interpretable GLM rather than a machine-learning model, and what should we deploy?*

**What we built.** A Poisson GLM with seven rating factors (the incumbent design), and three challengers tuned under identical rules: a GAM, which keeps the GLM's structure but lets curves bend freely; XGBoost, which assumes nothing about shapes or interactions; and IBLM, which keeps the GLM's rate table and multiplies it by a capped correction from boosted trees. All four were chosen on the same 10-fold cross-validation and scored once on the same 20% hold-out set.

**What we found.**

- **The accuracy gap is real but small.** XGBoost predicts the hold-out claims best (Poisson deviance 3,794 against the GLM's 3,814) but ranks risks only slightly better (Gini 0.191 against 0.187). IBLM ranks risks best (Gini 0.199) and keeps the GLM's rate table underneath. The GAM matches the GLM.
- **The gap is concentrated, and explainable.** Explainability tools (TreeSHAP, H-statistic, partial dependence) show that XGBoost's strongest advantage is one interaction the GLM misses: **BonusMalus × time on cover**. The GLM assumes all drivers' claims scale with time on cover in the same way; in fact drivers at the bonus floor and malus drivers behave differently, and the GLM's own residuals and IBLM's correction confirm it. As a result the current GLM **under-prices malus drivers on a full-year basis**.
- **One GLM parameter captures it in training.** Adding BonusMalus × time on cover improves cross-validated deviance by 23 (in 7 of 10 folds), raises the full-year Gini from 0.187 to 0.194, and keeps its sign in all 500 bootstrap refits. The tariff keeps the same form: a base rate times one multiplier per factor.
- **The hold-out set supports it only weakly.** Hold-out deviance improves by 0.4; the pattern appears in the same direction but within its 95% limits; and the term does not close the gap XGBoost shows at the extremes (§6.4).

**Recommendation (§8).** **Deploy the current GLM.** Approve the BonusMalus × time-on-cover term in principle and adopt it at the next rate review **if fresh data confirm it**. It would move bonus-floor drivers by about −8% and BonusMalus 65 and above by about +13% relative to the average: too large a re-rating for evidence the hold-out set confirms only weakly. Do not deploy XGBoost for pricing. Keep IBLM as the challenger, run alongside the GLM, with XGBoost as the accuracy benchmark. Apply credibility or judgement to the two thin segments (drivers aged 18-23, BonusMalus above 100), and monitor actual against expected by BonusMalus and time on cover each quarter.

| | **GLM (current, recommended)** | GAM | XGBoost | IBLM | GLM + proposed term |
|---|--:|--:|--:|--:|--:|
| Hold-out Poisson deviance (lower is better) | 3,813.5 | 3,809.8 | 3,794.2 | 3,797.0 | 3,813.0 |
| Hold-out Gini (higher is better) | 0.187 | 0.187 | 0.191 | 0.199 | 0.194 |
| Cross-validated deviance | 14,668.1 | 14,679.9 | 14,624.9 | 14,640.6 | 14,644.9 |
| Can be written as a rate table | Yes | Nearly (curves) | No | GLM part only | Yes |

Table: Headline comparison. IBLM is the recommended challenger. The Gini of GLM models with a time-on-cover term ranks the full-year tariff.

# 2. Data scope and processing {.newpage}

**Source and scope.** French motor third-party liability portfolio `freMTPL2freq` (CASdatasets 1.2-0), filtered to region R93. One record is a policy period with its exposure (years on cover) and claim count. No severity data, no external data, and no protected characteristics: the data contain no gender, nationality or similar fields, so none can enter the model directly.

| Measure | Value | | Measure | Value |
|---|--:|---|---|--:|
| Policy records | 79,315 | | Drivers aged 60+ | 19.4% |
| Exposure (policy-years) | 35,749 | | At BonusMalus floor (50) | 57.8% |
| Claims | 2,985 | | Brand B12 | 35.6% |
| Claim frequency | 0.0835 | | Diesel | 45.6% |
| Records with a claim | 3.5% | | Records under 0.1 years | 22.4% |

Table: Portfolio profile after caps.

**Processing decisions.**

1. **Caps** for implausible or extreme values: exposure at 1 year (296 records), claims at 4 (1), driver age at 90 (37), vehicle age at 40 (11). BonusMalus is capped at 125 for rating (48 training policies above it).
2. **Split policies.** 13,717 records exactly match the record before them on all rating factors and together add up to about one year: one policy recorded in pieces. They were grouped into 65,598 policy groups. Whole groups were assigned to the training or test set and to one cross-validation fold, so the test set never contains near-copies of training rows.
3. **Train / test split.** 80% training (63,468 records, 2,365 claims, frequency 0.0827) and 20% hold-out (15,847 records, 620 claims, frequency 0.0868). The hold-out frequency is 5% higher by chance, so every model under-predicts it by about 5%; this is a property of the split, not a model error.
4. **Feature engineering** was decided on training data only, each choice tested by cross-validation: vehicle age in four bands (risk peaks at 5-9 years); driver age in four bands; brand as B12 against the rest (the only brand clearly different after credibility weighting); Area as a 1-5 scale rather than population density (correlation 0.97; Area scored better and is easier to explain).

::: {.grid2}
![Time on cover per record (training data)](outputs/figures/02_exposure_histogram.png)

![Claim frequency and exposure by BonusMalus (training data)](outputs/figures/02_oneway_BonusMalus.png)
:::

**Two features of the data shape the whole model.** Most records cover only part of a year, so the model must handle time on cover carefully (§3, §6). Most exposure sits at the bonus floor, while the highest BonusMalus levels are thin and uncertain.

**Data limitations.** One region and one observation period; no claim amounts; limited data for young drivers (18-23) and high BonusMalus, which carry the widest uncertainty (§7).

# 3. GLM baseline

**Specification.** Poisson GLM, log link, offset log(exposure). The Poisson distribution was kept for the mean, with standard errors scaled for overdispersion (quasi-Poisson, φ = 1.15). A Negative Binomial fitted the counts better but changed predicted frequencies by at most 3.6% and did not improve hold-out deviance.

**How the model was built.** Each step was accepted only if it improved cross-validated deviance by more than 5 points; within 5 points the simpler option wins.

| Step | Change | Parameters | CV deviance | Hold-out deviance | Hold-out Gini |
|---|---|--:|--:|--:|--:|
| 1 | Main effects | 17 | 14,760.0 | 3,832.5 | 0.179 |
| 2 | Automated feature search: BonusMalus hinges at 65 and 90 | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 3 | Elastic net over all 21 pairwise interactions: none kept | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 4 | Residual-driven fix: time-on-cover term (fitted, not charged) | 20 | 14,674.2 | 3,814.4 | 0.183 |
| 5 | **Simplification: flat BonusMalus 65-90, power 4-9 / 10+** | **14** | **14,668.1** | **3,813.5** | **0.187** |

Table: Model evolution of the GLM.

**Time on cover.** Residuals showed that short policies claim more per year of cover than strict proportionality allows (records under 0.05 years: actual / expected 2.15). The model therefore includes log(exposure) as a fitted term (claims grow with exposure^0.77^). It is **fitted but not charged**: the tariff is a full-year rate, and the term exists so that the charged multipliers are estimated correctly. §6 shows that this single curve is the GLM's main weakness.

| Factor | Level | Multiplier | 95% limits |
|---|---|--:|---|
| **Base rate** (full year) | Power 4-9, vehicle 0-4, driver 36-55, BonusMalus 50, B12, Diesel, Area A | **0.0359** | |
| Vehicle power | 10+ | 1.16 | 1.01-1.34 |
| Vehicle age | 5-9 / 10-14 / 15+ | 1.14 / 0.90 / 0.71 | 1.02-1.27 / 0.80-1.03 / 0.59-0.85 |
| Driver age | 18-23 / 24-35 / 56+ | 1.14 / 0.62 / 0.89 | 0.91-1.43 / 0.54-0.70 / 0.80-0.99 |
| BonusMalus | 55 / 60 / 65-90 / 100 / 125 | 1.21 / 1.46 / 1.77 / 2.58 / 6.61 | at 125: 4.85-8.66 |
| Brand | Other than B12 | 1.36 | 1.21-1.53 |
| Fuel | Regular | 0.93 | 0.85-1.02 |
| Area | B / C / D / E | 1.15 / 1.31 / 1.51 / 1.73 | +10% to +20% a step |

Table: Current GLM rating plan. The plan reproduces the model's full-year prediction for every hold-out policy exactly.

**Worked example: explaining one customer's price.** A 30-year-old driver at the bonus floor (BonusMalus 50), with a 7-year-old, 6-horsepower petrol car of a brand other than B12, living in Area C:

| Step | Factor | Multiplier | Running full-year frequency |
|---|---|--:|--:|
| Base rate | Power 4-9, vehicle 0-4, driver 36-55, BonusMalus 50, B12, Diesel, Area A | | 0.0359 |
| × | Vehicle age 5-9 | 1.14 | 0.0409 |
| × | Driver age 24-35 | 0.62 | 0.0252 |
| × | Brand other than B12 | 1.36 | 0.0344 |
| × | Fuel: regular | 0.93 | 0.0320 |
| × | Area C | 1.31 | **0.0420** |

Table: Worked example (unrounded multipliers carried through).

The model expects 0.042 claims a year, about one claim every 24 years, or half the portfolio average of 0.084. The same customer with BonusMalus 80 would be charged 1.77 times as much (0.074). Every price in the tariff can be explained to a customer or supervisor in this way.

::: {.grid2}
![GLM decile lift (hold-out)](outputs/figures/glm_final/decile_lift.png)

![GLM loss ratio by decile (hold-out)](outputs/figures/glm_final/loss_ratio.png)
:::

**Validation.** The riskiest decile claims 3.8 times as often as the safest. Every decile's actual / predicted has 95% limits that include 1. 3 of 93 residual levels fall outside their 95% limits (about 5 expected by chance). The one weakness: the riskiest 5% of hold-out policies claim less than predicted (actual / expected 0.74), concentrated in BonusMalus above 90 and drivers aged 18-23.

# 4. Machine-learning challengers

All three challengers used the same data, features, folds, hold-out set and validation suite as the GLM.

## 4.1 Model A: Generalised additive model (GAM)

A GAM keeps the GLM's multiplicative form (one effect per factor) but lets each continuous factor follow a smooth curve whose flexibility is penalised and chosen from the data. Tuned in six stages by cross-validation: basis (thin-plate), flexibility (k = 10), brand (B12 against the rest), location (Area), interactions (none: every tensor-product surface made cross-validation worse) and distribution (Poisson).

![GAM curves (blue, 95% band) against the GLM's multipliers (orange)](outputs/figures/16_gam_vs_glm_shapes.png){.w75}

- **It confirms the GLM's design.** Without being told, the GAM found the BonusMalus shape the GLM imposes (rise to 65, flat to 90, climb), a straight-line time-on-cover effect on the log scale, and no interactions worth keeping.
- **Result:** 21.4 effective parameters; cross-validated deviance 11.8 *worse* than the GLM, hold-out deviance 3.7 better, Gini unchanged. 65% of prices within 10% of the GLM's.

## 4.2 Model B: Gradient-boosted trees (XGBoost)

XGBoost adds several hundred small decision trees, each correcting the errors of the previous ones, with a Poisson objective and log(exposure) as offset. Trees can combine factors, so interactions are learned automatically.

- **Tuning:** 40 random configurations of depth, learning rate, regularisation and subsampling, each scored by 10-fold cross-validation with early stopping. Chosen: trees of depth 6, learning rate 0.08, 294 trees.
- **Noise check:** refitting the chosen settings with 5 random seeds moves cross-validated deviance by ±4.9, against a 43-point advantage over the GLM.
- **Result:** the best hold-out and cross-validated deviance (§5). It uses BonusMalus most, then time on cover, driver age and density.
- **Cost:** no rate table. Its prices differ substantially from the GLM's: only 39% within 10%, and the middle 90% of policies range from −26% to +43%.

## 4.3 IBLM: the GLM with a boosted correction

IBLM (interpretable boosted linear model) prices each policy as the current GLM's price times a correction from boosted trees, trimmed so that it can move the GLM's price at most by a set fraction up or down. The GLM part is exactly the current GLM, so the model reads as "our rate table, plus a bounded correction".

- **Build:** the trees are fitted to the claim counts, starting from the GLM's prediction, so time on cover is handled exactly as in the GLM. The GLM was refitted inside each cross-validation fold, so the correction was never scored on data it had seen.
- **Tuning:** 20 random tree configurations, then the trim, chosen by the build rule (the tightest within 5 deviance points of the best): ±50%. Only 0.4% of policies reach the cap. Final model: the GLM's 14 parameters plus 141 trees of depth 4.
- **Result:** cross-validated deviance 27.5 better than the GLM (about two-thirds of XGBoost's gain), the best hold-out Gini (0.199) and no residual level outside its limits. The correction mostly reshapes vehicle age (older cars cheaper) and lifts BonusMalus above 50 by about 13%.
- **Cost:** smaller than XGBoost's. 55% of prices within 10% of the GLM's; the middle 90% range from −20% to +21%.
# 5. Performance comparison

All figures are on the 20% hold-out set, which was not used for any modelling choice.

| | GLM | GAM | XGBoost | IBLM |
|---|--:|--:|--:|--:|
| Size | 14 parameters | 21.4 effective parameters | 294 trees, depth 6 | GLM + 141 trees, depth 4 |
| Cross-validated deviance | 14,668.1 | 14,679.9 | **14,624.9** | 14,640.6 |
| Hold-out Poisson deviance | 3,813.5 | 3,809.8 | **3,794.2** | 3,797.0 |
| Hold-out Gini | 0.187 | 0.187 | 0.191 | **0.199** |
| Actual / predicted claims | 1.049 | 1.049 | 1.051 | 1.051 |
| Top / bottom decile claim frequency | 3.75 | 3.17 | 3.77 | **3.90** |
| Riskiest 5%: actual / predicted | 0.74 (0.55-0.96) | 0.87 (0.67-1.11) | **0.93** (0.72-1.18) | 0.80 (0.61-1.03) |
| Residual levels outside 95% limits | 3 / 93 | 4 / 93 | 1 / 93 | **0 / 93** |
| Prices within 10% of the GLM | | 65% | 39% | 55% |

Table: Hold-out performance. The four charts below were drawn for the first three models; IBLM's versions are in the repository (`outputs/figures/iblm/`) and on the dashboard.

::: {.grid2}
![Decile lift by each model's own ranking](outputs/figures/18_lift_overlay.png)

![Lorenz curves](outputs/figures/18_lorenz_overlay.png)

![Loss ratio by decile](outputs/figures/18_loss_ratio_overlay.png)

![Double lift against the GLM](outputs/figures/18_double_lift.png)
:::

**Reading the comparison.**

- **Ranking power is almost the same.** The Lorenz curves nearly overlap; the Gini advantage is 0.004 for XGBoost and 0.012 for IBLM.
- **XGBoost prices the extremes better.** In the double lift, policies are sorted by how much dearer the challenger is than the GLM. In the group where XGBoost is much dearer, the GLM's actual / expected is 1.50 against XGBoost's 1.15: the GLM under-prices these policies. At the cheap end the GLM is slightly closer (0.90 against 1.14).
- **XGBoost largely fixes the GLM's one validation weakness:** the riskiest 5% go from 0.74 to 0.93 (IBLM 0.80).

The business question is therefore not "which model ranks better" but "what does XGBoost know about specific groups that the GLM does not, and can the GLM learn it?" §6 answers that.

# 6. Interpretability assessment {.newpage}

## 6.1 Interpretability of each model

| | GLM | GAM | XGBoost | IBLM |
|---|---|---|---|---|
| Form of the price | Base rate × one multiplier per factor | Base rate × one curve per factor | Sum of 294 trees | GLM price × a correction from 141 trees, capped at ±50% |
| Can be published as a rate table | Yes | Yes, as tabulated curves | No | The GLM part only |
| Effect of one factor, all else equal | Exact, one number | Exact, one curve | Approximate (partial dependence, SHAP) | GLM part exact; correction approximate |
| Uncertainty of each effect | Standard errors and bootstrap | Credible bands | Refits only | GLM errors; refits for the correction |
| Explaining one customer's price | Multiply the factors | Read the curves | SHAP values per policy | Multiply the factors, then SHAP of the correction |
| Monotonicity / plausibility review | Direct | Direct | Needs constraints or post-hoc checks | GLM direct; correction post-hoc, bounded by the cap |

Table: Interpretability by model.

## 6.2 What XGBoost knows that the GLM does not

We used a sequence of explainability techniques, each chosen for a specific question:

| Technique | Question | Why this technique |
|---|---|---|
| TreeSHAP interaction values | Which pairs of factors interact in XGBoost, and how strongly? | Exact for tree models; splits each prediction into one effect per factor and per pair, on the log scale the GLM uses |
| Friedman's H-statistic | Does an independent method agree? | Built from partial dependence, not the trees |
| Partial dependence (1D and 2D) | What shape does the interaction take? | Shows the effect in a form a GLM term can copy |
| Actual / expected of the GLM | Is the pattern in the claims themselves? | Independent of XGBoost |
| Bootstrap refits of XGBoost | Is the finding stable? | Resampled policy groups |
| Cross-validated GLM candidates | Does the GLM gain from the term? | Same folds and decision rule as the GLM build |

Table: Explainability techniques.

![XGBoost's strongest interactions, top 12 of 36 pairs](outputs/figures/19d_interaction_ranking_all.png){.w75}

**Finding.** The strongest interaction, by TreeSHAP (0.087 on the log scale, about 9% on the price) and by the H-statistic (0.235), is **BonusMalus × time on cover**. It is first of all 36 pairs in 4 of 5 bootstrap refits and second in the fifth. Interactions as a whole account for 39% of XGBoost's prediction on the log scale.

::: {.grid2}
![Expected claims for part of a year relative to a full year, at BonusMalus 50 and 75](outputs/figures/19d_time_on_cover_curves.png)

![Current GLM's actual / expected by time on cover, bonus floor against the rest](outputs/figures/19d_evidence_ae.png)
:::

**What it means.** The GLM gives all drivers one time-on-cover curve. XGBoost, and the GLM's own residuals, show two: at the bonus floor a short policy carries well above its pro-rata share of a year's claims (half a year ≈ 64%), while malus drivers are close to pro rata (≈ 51%). Full-year policies at the bonus floor claim 20% less than the GLM expects (actual / expected 0.80, limits 0.71-0.89); full-year malus policies 16% more (1.16, limits 1.03-1.30).

**A second tree model agrees.** IBLM's correction was fitted separately from XGBoost, on top of the GLM, and it also ranks BonusMalus × time on cover first of all pairs (about 4% on a typical price; smaller than in XGBoost because the GLM underneath already carries the main effects). Across all four models, SHAP values put BonusMalus and time on cover at the top, on hold-out policies as on training policies.

**Why it matters for prices.** Time on cover is fitted, not charged. Because the GLM blends the two curves, the error leaks into the **charged** BonusMalus multipliers: in the training data, on a full-year basis, the GLM under-charges malus drivers and over-charges drivers at the bonus floor.

## 6.3 The proposed GLM modification

One term is added: the BonusMalus slope between 50 and 65 may change with log(time on cover). The same idea was tested for every rating factor; this term won under the build rule.

| Added term | Parameters | CV deviance vs GLM | Folds better | Hold-out deviance vs GLM | Full-year Gini |
|---|--:|--:|--:|--:|--:|
| **BonusMalus (50-65) × log time on cover** | **15** | **−23.1** | **7 of 10** | **−0.4** | **0.194** |
| BonusMalus (above 90) × log time on cover | 15 | −10.2 | 6 | −2.0 | 0.189 |
| Vehicle age × log time on cover | 17 | −3.6 | 5 | −1.9 | 0.187 |
| Driver age × log time on cover | 17 | +4.7 | 4 | −0.6 | 0.187 |
| Brand / Area × log time on cover | 15 | +0.3 / −0.2 | 6 | −1.4 / −0.6 | 0.188 / 0.184 |

Table: Candidate terms added to the current GLM.

![Full-year BonusMalus multipliers: current GLM, proposed GLM and XGBoost](outputs/figures/19d_bm_multipliers.png){.w75}

**Effect on the tariff.** The rate table keeps its form. The full-year base rate falls from 0.0359 to 0.0327 and the BonusMalus 65-90 multiplier rises from 1.77 to 2.17 (XGBoost 1.93); other multipliers move by less than 2%. Relative to the portfolio average, bonus-floor drivers (61% of exposure) move by a median −8.4%, BonusMalus 51-64 by +1.0%, and BonusMalus 65 and above by about +13%. 68% of policies move by less than 10%.

## 6.4 Hold-out check of the proposal

The term was chosen on training data only. The hold-out set gives an independent but small check (620 claims):

| Hold-out policies | Claims | Current GLM A/E (95% limits) | Proposed GLM A/E | XGBoost A/E |
|---|--:|---|--:|--:|
| Bonus floor, under 0.25 years | 32 | 0.98 (0.67-1.38) | 0.79 | 0.90 |
| Bonus floor, 0.25 to under 1 year | 182 | 1.15 (0.99-1.33) | 1.16 | 1.09 |
| Bonus floor, full year | 94 | 0.92 (0.74-1.13) | 0.99 | 1.04 |
| Above floor, under 0.25 years | 41 | 0.88 (0.63-1.19) | 1.06 | 1.02 |
| Above floor, 0.25 to under 1 year | 198 | 1.03 (0.89-1.19) | 1.02 | 1.03 |
| Above floor, full year | 73 | 1.22 (0.96-1.54) | 1.12 | 1.14 |

Table: Actual / expected on the hold-out set by BonusMalus and time on cover.

::: {.grid2}
![Proposed GLM: decile lift (hold-out)](outputs/figures/glm_toc/decile_lift.png)

![Proposed GLM: loss ratio by decile (hold-out)](outputs/figures/glm_toc/loss_ratio.png)
:::

- **Same direction, but not significant.** As in training, the current GLM over-prices full-year bonus-floor policies (0.92) and under-prices full-year malus policies (1.22), but neither cell is outside its limits. The proposal moves both towards 1 (0.99 and 1.12). It moves short bonus-floor policies away from 1 (0.79, on 32 claims).
- **Overall validation is unchanged.** Hold-out deviance −0.4; full-year Gini 0.194 against 0.187; 9 of 10 deciles include 1. Deciles 5 and 6 swap places (0.76 and 1.47); together their actual / expected is 1.13, against 1.17 for the current GLM. 3 of 93 residual levels fall outside their limits, as before.
- **It does not explain XGBoost's other advantages.** In the double lift against XGBoost (§5), the group where XGBoost is much dearer has actual / expected 1.49 under the proposal, against 1.50 for the current GLM and 1.15 for XGBoost. The riskiest 5% stay over-predicted (0.71). XGBoost's edge at the extremes comes from patterns this term does not carry, and which no GLM interaction tested so far captures reliably.

**Interactions that were examined and rejected.** The strongest interaction between two *charged* factors, BonusMalus × driver age, was tested in six GLM forms; all made cross-validation worse (+4.7 to +11.8). It changes only 2.7% of prices by more than 10%. The GLM build had already found no pairwise interaction worth keeping (elastic net, step 3).

![Best GLM version of BonusMalus × driver age (not adopted): multiplier on top of the main effects](outputs/figures/19b_interaction_surface.png)

# 7. Stability and assumptions

### Bootstrap of the GLM (500 refits, policy groups resampled whole)

- Bootstrap standard errors match the model's quasi-Poisson ones (median ratio 1.01), an independent check of the overdispersion correction.
- BonusMalus, Area, brand, driver age 24-35, vehicle age 15+ and the time-on-cover term keep their direction in 100% of refits; vehicle power 10+, vehicle age 5-9 and driver age 56+ in 97-98%; fuel and vehicle age 10-14 in 92-94%; driver age 18-23 in 86%.
- A policy's relative price moves by a median of 6.7% between refits; 13.1% for BonusMalus above 100 and 12.0% for drivers aged 18-23.

![GLM multipliers: model-based (grey) and bootstrap (blue) 95% limits](outputs/figures/11_bootstrap_relativities.png){.w75}

### Bootstrap of the proposed GLM (500 refits, same method)

| Quantity | Fitted | Bootstrap 95% range |
|---|--:|---|
| New coefficient: BonusMalus (50-65) × log time on cover | 0.0221 | 0.0128 to 0.0313 (positive in 100% of refits) |
| Time-on-cover power at BonusMalus 50 | 0.63 | 0.56 to 0.72 |
| Time-on-cover power at BonusMalus 65+ | 0.96 | 0.86 to 1.08 |
| Full-year multiplier, BonusMalus 65-90 | 2.17 | 1.89 to 2.47 (current GLM: 1.77) |
| Full-year multiplier, BonusMalus 125 | 8.09 | 5.75 to 10.9 |
| Median price movement between refits | 7.0% | 90% of policies under 9.6% |

Table: Stability of the proposed GLM. The current multiplier for BonusMalus 65-90 lies outside the proposal's 95% range.

**Stability of the challengers and the XAI finding.** XGBoost: ±4.9 cross-validated deviance and ±0.005 Gini across seeds. IBLM: one configuration's cross-validated deviance moves by several points between seeds, so its 27.5-point lead over the GLM is real but its exact size is not; its curves' bands come from 200 refits. GAM: basis checks show every curve has enough flexibility (k-index 0.90-0.93, p ≥ 0.29). The interaction ranking held in 4 of 5 bootstrap refits of XGBoost.

### Key assumptions and how they were checked

| Assumption | Check | Status |
|---|---|---|
| Claim counts are Poisson given the factors | Randomised quantile residuals: SD 1.00, on the normal line | Holds once the time-on-cover term is in |
| Variance proportional to the mean | Overdispersion φ = 1.15; quasi-Poisson errors; bootstrap agrees | Corrected |
| Records independent | Split pieces of one policy grouped; groups kept together in folds and split | Addressed |
| Log-linear effects in the chosen shapes | GAM finds the same shapes; residuals by factor level | Holds; driver age bends inside its bands |
| Time on cover affects all drivers alike | Residuals by BonusMalus × time on cover; XGBoost; hold-out (§6.4) | **Fails in training**, same direction on hold-out but not significant: proposal for the next review |
| No interactions between rating factors | Elastic net, GAM surfaces, XAI search | Holds at this data volume |
| Hold-out representative | Hold-out frequency 5% above training by chance | Level set separately; relative prices unaffected |

Table: Assumptions.

**Limitations.** One region and period; frequency only; thin data for young drivers and high BonusMalus; feature choices made on training data (cross-validation results slightly optimistic; the hold-out was never used for choices); XGBoost's search reached the edge of its depth range; IBLM was built directly in xgboost rather than with the published package, for weighting reasons; the XAI rankings come from samples of 300 to 8,000 policies.

# 8. Deployment recommendation {.newpage}

**Recommendation: deploy the current GLM.** Approve the BonusMalus × time-on-cover term in principle, for adoption at the next rate review if fresh data confirm it. Keep IBLM as the challenger, run alongside the GLM; do not use XGBoost for pricing.

**Reasoning.**

1. **The accuracy gap does not justify a black box.** XGBoost's hold-out gain is real (deviance −19) but its ranking gain is small (Gini +0.004). Its prices cannot be written as a table and differ from the current GLM's by −26% to +43% for the middle 90% of policies. Each price would need a policy-level explanation to customers, the Board and the ACPR, and the transition would be large.
2. **The GLM is sound and transparent.** Every price is a base rate times published multipliers with confidence limits. Its shapes were confirmed independently by the GAM, its uncertainty by a 500-refit bootstrap, and it passes the validation suite, with one documented weakness (the riskiest 5%, A/E 0.74).
3. **The proposed term is promising but not yet proven.** For it: four lines of evidence in the training data (the GLM's residuals, XGBoost's top interaction, a 23-point cross-validation gain in 7 of 10 folds, a sign stable in all 500 refits), and a better-ranked full-year tariff on hold-out (Gini 0.194). Against: the hold-out set confirms the direction but not the size (deviance −0.4; key cells within their limits), and it would re-rate 21% of exposure (BonusMalus 65 and above) by about +13%. A change of that size should rest on evidence confirmed out of time.
4. **IBLM is the right challenger, not yet the tariff.** It gets about two-thirds of XGBoost's cross-validated gain, ranks risk best (Gini 0.199) and has no residual level outside its limits, while every price is still the GLM's rate table times a correction capped at ±50%. It moves fewer prices than XGBoost (55% within 10% of the GLM). But its gains are small, and the correction is itself made of trees, so it cannot be published as a table.
5. **The GAM** offers no accuracy gain over the GLM; its value was to confirm the GLM's shapes.

**Constraints and conditions.**

| Area | Condition |
|---|---|
| Rate level | Set the overall level separately (base-rate off-balance), using the latest experience; this model sets relative prices. |
| Thin segments | Apply credibility weighting or underwriting judgement to drivers aged 18-23 (multiplier limits 0.91-1.43) and BonusMalus above 100, which also drive the over-predicted riskiest 5%. |
| Adoption test for the new term | At the next review, refit on the new year of data and re-run the hold-out check of §6.4 out of time. Adopt if full-year bonus-floor and malus policies again differ in the same direction and the term improves out-of-time deviance. If adopted, cap each policy's change at ±10% per renewal. |
| Short periods | How short periods are charged (short-period scale) remains a separate pricing decision. |
| Monitoring | Quarterly actual / expected by BonusMalus band × time on cover, by decile, and for the riskiest 5%. Review if any band's limits exclude 1 for two consecutive quarters. |
| Challenger | Run IBLM alongside the GLM and report its quarterly actual / expected next to the GLM's. Refit IBLM and XGBoost each year with the same procedure and re-run the interaction search. A new material, GLM-expressible interaction triggers a GLM review. |
| Scope | Frequency only. Combine with a severity model before setting premiums. Revalidate before use in other regions. |

Table: Deployment conditions.

**Alternatives considered.**

- **Deploy the GLM with the new term now** (phased in with caps). Defensible on the training evidence and the full-year ranking, and the fallback if the Board prefers to act on the training evidence; rejected for now because the hold-out confirmation is weak relative to the size of the re-rating.
- **Deploy IBLM.** Keeps the GLM's table underneath and ranks best, but its correction cannot be published as a table and its gain over the GLM is small; retained as the challenger.
- **Deploy XGBoost.** Most accurate on deviance, but not explainable as a tariff and highly disruptive; retained as the accuracy benchmark.

### Regulatory and fairness considerations {.newpage}

- **Gender.** The data contain no gender field, so the tariff is gender-neutral by construction, as EU law requires since the Test-Achats judgment (CJEU, C-236/09, 2011).
- **Age.** Driver age is a permitted rating factor where it is backed by actuarial evidence. Each driver-age band is supported by cross-validation and has published limits. The young-driver band (18-23) is the least certain (limits 0.91-1.43) and is therefore subject to the credibility condition above.
- **Location.** Area enters as a 1-5 density scale. It may correlate with characteristics that are not rated on, so actual / expected by Area is part of the quarterly monitoring.
- **Bonus-malus.** In France the reduction-increase coefficient (*coefficient de réduction-majoration*, Code des assurances, art. A121-1) is applied by regulation to the reference premium. This model uses BonusMalus as a rating factor, as is standard for this data set. Before deployment, pricing must confirm how the BonusMalus multipliers combine with the statutory coefficient, so that claims history is not charged twice.
- **Explainability.** Every price can be explained to a customer or supervisor by the multiplication in §3. XGBoost, and IBLM's correction, would need a per-policy SHAP explanation, which is harder to audit; this is a further reason neither is deployed.

# Appendix: reproducibility

All results come from numbered R scripts (R 4.4.3) in the repository; `R/00_run_all.R` rebuilds everything from the raw data with a fixed seed. Key scripts: `01`-`11` data, GLM and bootstrap; `16` GAM; `17`, `17b` XGBoost; `18` comparison; `19`-`19d` explainability and the proposed term; `20` bootstrap of the proposal; `23`, `25` IBLM; `26`, `27` explainability for all four models. The interactive dashboard shows the data, the four final models, their diagnostics and their explainability; the proposed term is documented in this report and the modelling memo only.
