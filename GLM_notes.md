# Stage 1 GLM: working notes for the Modelling Memo

## Step 5. Distribution: Poisson or Negative Binomial?

All three candidates use the same seven main effects, fitted on the training data with a log(exposure) offset. Scores use the untouched test set. Script: `R/05_distribution.R`.

| | Poisson | Negative Binomial |
|---|---|---|
| AIC (training) | 19,228 | 19,098 |
| Log-likelihood (test) | -2,501 | -2,479 |
| Poisson deviance (test) | 3,832.5 | 3,831.6 |
| Gini (test) | 0.179 | 0.178 |
| Predicted claims (test, actual 620) | 593 | 596 |

**The data are overdispersed.** The Poisson model assumes the variance equals the mean; here it is about 1.45 times larger (Pearson dispersion φ = 1.45). The Negative Binomial estimates θ = 0.58 (standard error 0.07) and fits the claim-count distribution clearly better: AIC is 130 lower and test log-likelihood 22 higher.

**But it does not change the prices.** No relativity moves by more than 1.5% between the two (`05_coefficients_by_distribution.csv`). No test prediction moves by more than 3.6%. Test deviance and Gini are the same to the first decimal place, and the figure `05_relativities_by_distribution` shows the three sets of estimates almost on top of each other.

**It does change the uncertainty.** Plain Poisson standard errors are about 20% too small (√φ = 1.20). Three effects are significant at 5% under Poisson but not once that is corrected (quasi-Poisson): vehicle power 7, vehicle age 10-14, and Regular fuel (`05_significance_by_distribution.csv`). The Negative Binomial barely widens the standard errors (about 5%), because its extra variance, μ²/θ, is tiny when the expected claim count μ is as small as it is here.

**Where the overdispersion comes from.** It is concentrated in short records: dispersion is 2.3 for records under 0.1 years and 0.82 for full-year records (`05_dispersion_by_exposure.csv`). Merging the split policies back into single records does not remove it (1.48). Short records claim more per year of cover than the exposure offset allows, so this is partly a fit problem, not only random variation, and the residual analysis should look at it.

**Decision: Poisson for the mean, quasi-Poisson for the uncertainty.**
1. The predictions and relativities, which are what the rating plan uses, are the same either way, so the simpler model is enough.
2. The elastic net in step 8 supports a Poisson loss but not a Negative Binomial one, so Poisson keeps every stage on the same footing.
3. The overdispersion is real, so standard errors, significance tests and confidence limits use the quasi-Poisson correction (φ = 1.45), not plain Poisson.
4. The Negative Binomial stays as a sensitivity check, and is revisited if the residual-driven fix changes the dispersion.

**Also noticed.** Once BonusMalus is in the model, drivers aged 18-23 are no longer significantly riskier than 36-55 (relativity 1.08, 95% limits roughly 0.87 to 1.35). Most of the young-driver risk is already carried by their higher BonusMalus. Keep the band for now; the elastic net and residuals will show whether it earns its place.

## Step 6. Base GLM (Model Evolution row 1)

Poisson GLM, seven main effects, log(exposure) offset, 17 parameters. Standard errors use the quasi-Poisson correction from step 5. Scripts: `R/06_base_glm.R` for the model and `R/00_validation.R` for the validation suite, which every later model reuses unchanged. Outputs: `outputs/tables/06_base_glm_coefficients.csv`, `outputs/figures/06_base_glm_relativities.png`, and `outputs/figures/glm_base/` and `outputs/tables/glm_base/` for the validation.

**Relativities**

| Factor | Effect (95% limits) | Reading |
|---|---|---|
| BonusMalus | +2.1% a point (1.8% to 2.5%) | Strongest variable. A driver at 100 is predicted 2.9x one at 50 |
| Area | +14.4% a step (9.1% to 20.0%) | Area E is 1.71x Area A |
| Brand: Other vs B12 | 1.31 (1.15 to 1.50) | |
| Driver age 24-35 vs 36-55 | 0.63 (0.55 to 0.73) | Lowest-risk group once BonusMalus is known |
| Driver age 56+ | 0.86 (0.76 to 0.97) | |
| Driver age 18-23 | 1.08 (0.83 to 1.41) | Not significant |
| Vehicle age 15+ vs 0-4 | 0.69 (0.56 to 0.85) | 5-9 is 1.10 and 10-14 is 0.88; neither significant |
| Vehicle power 10+ vs 4 | 1.25 (1.04 to 1.51) | Powers 5 to 9 are 0.97 to 1.15; none significant |
| Fuel: Regular vs Diesel | 0.92 (0.83 to 1.01) | Not significant |

**Performance**

| | Training | Test |
|---|---|---|
| Poisson deviance | 14,720 | 3,833 |
| Gini | 0.228 | 0.179 |
| Actual / predicted claims | 1.00 | 1.05 (620 vs 593) |

Ranked by predicted frequency, the top test decile claims 3.2 times as often as the bottom one (0.140 against 0.043).

**Calibration.** The test set under-predicts by 5% overall. That is not a model fault: the test set's observed frequency is itself 5% higher than the training set's (0.0868 against 0.0827), and the policy groups were split at random. Across deciles 1 to 9, A/E runs from 1.04 to 1.27, and every one of their 95% limits includes 1.

**The top decile is over-predicted** (A/E 0.80, limits 0.65 to 0.97). The cause is BonusMalus entering as a straight line. Inside the top decile, policies with BonusMalus 80-99 come out at A/E 0.70 on test and 0.82 on training. So the shape is wrong in both datasets, and the test set only makes it more visible. On training, the top decile is at 0.95.

**Residuals.** These are on training data, A/E by finer levels than the model uses. 93 levels were checked, so about 5 would fall outside the 95% limits by chance alone. 11 do, and 8 of them belong to two variables:

1. **BonusMalus.** 58-68 are under-predicted (A/E 1.22 to 1.34) and 86-90 over-predicted (0.72). A single straight line cannot follow the curve seen in the EDA, where frequency is flat-ish from 50 to 90 and then climbs. Step 3 already found that a curve beats a straight line by 29 CV deviance points. **Step 7 (automated feature search) addresses this.**
2. **Exposure.** A/E falls steadily from 2.13 for records under 0.05 years to 0.84 for full-year records. The offset assumes claims are proportional to time on cover; here they are not. This is the same pattern that showed up as high dispersion on short records in step 5. **This is the leading candidate for the residual-driven fix (step 10).** It needs care: prices are set per full year, so any exposure adjustment must be fitted but not charged.
3. **Brand B11** (A/E 1.45, 77 claims against 53 expected) is riskier than the rest of the "Other" group. The nested CV in step 3 rejected a three-way brand grouping, so this is noted, not acted on yet. It is a candidate for the interaction / residual review.
4. **Vehicle age 2** (A/E 1.18) is an isolated level with no pattern either side, consistent with chance.

**Clean:** driver age, density, area, vehicle power and fuel show no level outside its limits. Density being clean confirms that Area alone carries the urban effect. The quantile-residual QQ plot is straight with SD 1.01, so there is no sign of a wrong count distribution once overdispersion is allowed for.

## Step 7. Automated feature search (Model Evolution row 2)

Script: `R/07_feature_search.R`. Tables `07_feature_search.csv`, `07_feature_confirm.csv` and `07_glm_fe_coefficients.csv`. Figures `07_shapes_*.png` and `07_bonusmalus_curve.png`, plus the validation suite in `glm_fe/`.

**Method.** Each of the four numeric variables (BonusMalus, driver age, vehicle age, Area) was tried in seven forms:
1. the base GLM's current treatment
2. straight line
3. cubic polynomial
4. natural spline with 5 df
5. fine bins
6. step functions at every point of a grid
7. hinge (piecewise-linear) functions at every point of a grid

Each form was fitted with glmnet (Poisson, log-exposure offset) on the same 10 folds as before. The lasso penalty applied only to the columns of the form under test; all other rating factors stayed in, unpenalised. For the step and hinge forms the lasso decides which grid points matter, so the breakpoints are chosen by the data, not by hand.

**Part A: cross-validated deviance above the best form for that variable (lower is better)**

| Form | BonusMalus | Driver age | Vehicle age | Area |
|---|---|---|---|---|
| Current (base GLM) | +28.9 | **best** | +6.9 | +1.1 |
| Straight line | +28.9 | +59.9 | +18.3 | +1.1 |
| Polynomial (3) | +4.4 | +45.0 | +3.0 | +1.5 |
| Spline (5 df) | **best** | +12.4 | +3.2 | +1.3 |
| Fine bins | +17.2 | +14.6 | **best** | +2.1 |
| Lasso steps | +3.9 | +14.9 | +8.2 | +1.4 |
| Lasso hinges | +5.8 | +17.2 | +4.6 | **best** |

**Reading it**
- **BonusMalus is the only variable whose shape is clearly wrong.** Every flexible form beats the straight line by 23 to 29 points, and they all find the same shape:
  - a fast rise from 50 to about 60–65
  - roughly flat from 65 to 90
  - a steep climb above 90

  This matches the step 6 residuals, which were under-predicted at 58–68 and over-predicted at 86–90. A plausible reading: 50 is the maximum bonus, so any driver above it has had a recent claim or is new to the bonus system.
- **Driver age.** The four bands from step 3 beat every automated form by at least 12 points. Keep them.
- **Vehicle age.** Fine bins are 6.9 better, mostly from a further drop for vehicles aged 20+. But that part has only about 450 policy-years and 20 claims.
- **Area.** Every form is within 2.1 points of every other, which confirms the straight line.

**Part B: turning the result into rating terms.** A spline is hard to put in a rating table, so explicit versions were compared using plain GLMs on the same folds:

| Option | Parameters | CV deviance vs base | Folds better than base |
|---|---|---|---|
| BonusMalus: spline, 5 df | 21 | −24.7 | 7 of 10 |
| BonusMalus: hinges at 65, 90, 110, 120 (lasso set) | 21 | −26.3 | 7 of 10 |
| **BonusMalus: hinges at 65 and 90** | **19** | **−30.4** | **7 of 10** |
| BonusMalus: above-50 flag + line + hinge at 90 | 19 | −25.4 | 7 of 10 |
| Vehicle age: bands with 15–19 and 20+ split | 18 | −1.3 | 6 of 10 |
| Vehicle age: spline, 3 df | 17 | −4.7 | 5 of 10 |

**Decision: BonusMalus becomes a straight line plus hinges at 65 and 90. Everything else is unchanged.**
- The hinged form is the best option and also one of the simplest: two extra parameters, three slopes that are easy to explain.
- The 65 and 90 knots were read off the lasso output, so a little of the 30-point gain is optimism from choosing on the same data. However, the spline, whose knots are placed automatically and not chosen, still gains 25, so most of the improvement is real.
- The vehicle-age gains are too small for the parameters they cost, and the spline wins only half the folds.

**The new BonusMalus curve** (relativity to BonusMalus 50):
- 50 to 65: +4.3% a point, reaching 1.89 at 65.
- 65 to 90: about flat (−0.2% a point).
- Above 90: +4.0% a point, from 1.81 at 90 to about 7.0 at 125. The straight line gave 4.8 at 125.

All three slopes are significant with the quasi-Poisson standard errors (p < 0.001).

**Engineered GLM against the base GLM**

| | Base GLM | GLM + BonusMalus hinges |
|---|---|---|
| Parameters | 17 | 19 |
| Training deviance | 14,720 | 14,685 |
| Test deviance | 3,832.5 | 3,823.0 |
| Test Gini | 0.179 | 0.185 |
| Test actual / predicted | 1.05 | 1.05 |
| Top-decile A/E (test) | 0.80 (0.65 to 0.97) | 0.85 (0.70 to 1.03) |
| Residual levels outside 95% limits | 11 of 93 | 7 of 93 |

**What changed**
- All four BonusMalus residual flags disappear.
- The top decile is no longer significantly over-predicted.
- Test deviance and Gini both improve, on data the search never saw.

**What is left over:** the exposure gradient (A/E from 2.15 down to 0.84), Brand B11 (1.45) and vehicle age 2 (1.18). The exposure gradient is the residual-driven fix for step 10. One test decile (the 6th) now sits at A/E 1.42 with limits of 1.12 to 1.77. With only about 62 claims per decile and no trend either side, this looks like noise: across 10 deciles, about one is expected outside its limits by chance.

## Step 8. Elastic net with pairwise interactions (Model Evolution row 3)

Scripts: `R/08_elastic_net.R` (the search) and `R/08b_interaction_checks.R` (three confirmation checks and the row 3 validation). Tables: `08_elastic_net_grid.csv`, `08_lasso_path.csv`, `08_lasso_entry_order.csv`, `08_single_pairs.csv`, `08_all_interactions_unpenalised.csv`. Figures: `08_elastic_net_grid.png` and `08_lasso_path.png`.

**Set-up.**
- Starting point: the step 7 GLM, which has the 7 rating factors plus the BonusMalus hinges.
- Every pair of the 7 factors was offered as an interaction: 21 pairs, which makes 99 columns. 5 were dropped because they are non-zero on fewer than 100 policy-years, leaving 94.
- BonusMalus (per 10 points above 50) and Area (steps from C) were centred, so an interaction changes a slope, not the level at the base.
- Fitted with glmnet (Poisson, log-exposure offset) on the same 10 folds.
- Two penalty set-ups: (a) main effects unpenalised, only interactions penalised; (b) everything penalised.
- Five alpha values each, from 0 (ridge) to 1 (lasso).
- Scored at the best lambda and at the simpler "1 standard error" lambda.
- Reference: the step 7 GLM, CV deviance 14,729.6.

**Result: the elastic net keeps no interaction.**

| Set-up | Best CV deviance vs step 7 GLM | Interactions kept |
|---|---|---|
| Main effects free, interactions penalised (any alpha) | −0.0 to +1.5 | **0** |
| Everything penalised (best alpha = 1) | +59 | 14 columns, but 11 of the 18 main-effect columns are dropped |

- **Set-up (a).** For every alpha, the best penalty is the strongest one tried, which sets every interaction to zero. Allowing any interaction in only makes cross-validated predictions worse.
- **Set-up (b).** This is much worse. Penalising the main effects shrinks the strong, real effects (BonusMalus, driver age, Area), and that loss outweighs anything the interactions add. This supports keeping the main effects unpenalised.

**Check 1: the lasso path.** We followed the lasso as it lets interactions in one by one, scoring each point on the CV folds and on the untouched test set (figure `08_lasso_path`). Deviance rises steadily on both: +18 CV and +3 test after 13 interaction columns, +143 CV and +32 test with all 94. No point on the path is better than having no interactions. The first terms to enter are Power 8 × vehicle age 5-9, vehicle age 5-9 × Area, and driver age 18-23 × Area. Even these make CV worse (+2.8).

The lasso's own no-interaction point sits 1.5 above the GLM in CV. This is a small numerical difference in how glmnet fits; on the test set the two agree to 0.002.

**Check 2: each pair added alone** to the step 7 GLM, unpenalised, with a quasi-Poisson F-test:

| Pair | Columns | CV deviance vs step 7 GLM | p-value |
|---|---|---|---|
| Driver age × Area | 3 | −1.7 | 0.20 |
| Vehicle age × Area | 3 | −1.2 | 0.13 |
| BonusMalus × Fuel | 1 | +0.8 | 0.43 |
| … 15 more … | | +1.2 to +14.9 | 0.26 to 0.94 |
| Power × vehicle age | 18 | +20.3 | 0.90 |
| Power × driver age | 14 | +31.2 | 0.85 |

Only two pairs improve CV at all, both by less than 2 points, which is a tie. No pair is significant at 5% (smallest p = 0.13). This agrees with the exploratory EDA check (smallest p = 0.11). Driver age × BonusMalus, the most correlated pair, is +8.9 with p = 0.80. Their overlap is already handled by the main effects.

**Check 3: all interactions at once, no penalty.** This is what overfitting looks like:

| | Parameters | Training deviance | CV deviance | Test deviance |
|---|---|---|---|---|
| Step 7 GLM | 19 | 14,685 | 14,730 | 3,823 |
| GLM + all 94 interaction columns | 113 | **14,591** (looks better) | 14,876 (+146) | 3,856 (+33) |

Adding 94 columns lowers the training deviance by 94, while predictions on unseen data get clearly worse.

**Noise benchmark** (`R/08c_noise_benchmark.R`, `08_noise_benchmark.csv`). Adding 94 columns of pure random numbers instead gives the same picture: training deviance 14,567 (−118), CV 14,843 (+114), test 3,866 (+43). The real interaction columns behave like random noise, so they carry no usable information in this portfolio.

**Decision: no interactions.** The model stays as in step 7. Row 3 of the Model Evolution table records the elastic net exactly as selected. Its predictions are the step 7 GLM's to four decimal places: test deviance 3,823.0, test Gini 0.185.
- **Why this is a result, not a failure.** In this portfolio, the main effects already capture how the factors combine. Every interaction tested, whether selected automatically, one pair at a time, or all together, makes predictions on unseen data worse. A simpler rating structure is also easier to file, explain and maintain.
- **Brand B11**, which is under-predicted by 45%, was not resolved by any interaction. It stays a candidate for the residual review.

## Step 10. Residual-driven fix: time on cover (Model Evolution row 4)

Script: `R/10_residual_fix.R`. Tables: `10_exposure_diagnostics.csv`, `10_short_record_mix.csv`, `10_fix_candidates.csv`, `10_glm_fix_coefficients.csv`, `10_relativity_changes.csv`. Figures: `10_exposure_diagnostics.png`, `10_exposure_residual_before_after.png`, `10_relativity_changes.png`, and the validation suite in `glm_fix/`.

**The residual.** After steps 6 to 8, one strong pattern remained in the residuals. Actual over expected claims fall steadily with time on cover: 2.15 for records under 0.05 years, 1.38 for 0.05–0.1, 1.26 for 0.1–0.25, and 0.84 for full-year records. The log(exposure) offset assumes claims are exactly proportional to time on cover. The data say short records claim more per year than that.

**Where it comes from** (figure `10_exposure_diagnostics`):

| Years on cover | Pieces of split policies | Single-record policies | Split policies merged back |
|---|---|---|---|
| 0–0.1 | 1.76 | 1.40 | 1.44 |
| 0.1–0.25 | 1.33 | 1.23 | 1.25 |
| 0.25–0.5 | 1.11 | 1.09 | 1.11 |
| 0.5–<1 | 0.88 | 1.04 | 1.01 |
| Full year | – | 0.84 | 0.84 |

- **It is not caused by the split records from step 1.** It is just as clear in single-record policies, and it survives merging the pieces back into one record.
- **So it is a real "time on cover" effect.** Policies on the books for only part of the year claim more per month of cover. Plausible reasons are new business and mid-term cancellations, for example after a claim, but the data cannot separate them.
- **Short records have a different mix.** 32% of records under 0.25 years have a vehicle aged 0–1, against 22% of longer records. So leaving the effect out could distort the vehicle-age and brand multipliers. That is why it matters for a rating plan quoted per full year.

**Candidates** (plain GLMs, same 10 folds; test deviance on the untouched test set):

| Option | Parameters | CV deviance vs step 7 | Folds better | Test deviance vs step 7 |
|---|---|---|---|---|
| **+ log-exposure slope** | **20** | **−55.3** | **9 of 10** | **−8.6** |
| + log-exposure spline (3 df) | 22 | −56.5 | 9 of 10 | −9.6 |
| + exposure bands (5) | 23 | −50.2 | 8 of 10 | −5.0 |
| Brand B12 / B11 / Other | 20 | −8.1 | 7 of 10 | +0.6 |
| + log-exposure slope and brand B11 | 21 | −63.2 | 9 of 10 | −7.9 |

**Decision: add a log-exposure term, fitted but not charged.**
- **Why the slope.** It gives almost all of the gain (−55 CV, −8.6 test) for one parameter. The spline adds only 1 more CV point for 2 more parameters.
- **What it means.** Its coefficient is −0.23 (p < 0.001), so expected claims grow as exposure to the power 0.77, not 1. Half a year of cover carries 0.59 of a year's expected claims, and three months carries 0.34, not 0.25.
- **Fitted, not charged.** The term is in the model so the rating factors are estimated cleanly. The tariff is the model's prediction for a full year of cover (exposure = 1), where the term is zero.
- **Brand B11 rejected.** Its CV gain (−8.1) does not appear on the test set (+0.6), and it makes the combined model worse on test (−7.9 against −8.6). B11 was picked out by looking at the training residuals, which is the same selection effect the nested CV caught in step 3. With 77 claims, it is noted as a watch item, not a rating factor.

**What changed in the model**
- **The multipliers barely move.** The largest change is brand Other vs B12 at +4.2% (1.29 → 1.35). Vehicle age moves +2.0% to +2.4%, driver age 56+ +2.4%, and everything else under 1.5%. The BonusMalus slopes and Area move under 0.5% (figure `10_relativity_changes`). Rank correlation between the old and new full-year prices is 0.995. So the step 7 multipliers were not materially distorted. The fix confirms them rather than overturning them.
- **The overall full-year level falls by 12%** (average full-year frequency 0.083 → 0.073). The step 7 model blended short and full-year policies into one rate. The fixed model says a policyholder covered for the whole year claims about 0.073 times a year. The overall rate level is set separately in pricing, through the base rate and any off-balance adjustment. This finding is reported for that decision, not imposed by the model.
- **Pricing implication.** Short policies claim more than pro-rata. The fitted curve (exposure^0.77) supports a short-period premium scale, rather than charging strictly pro-rata for policies of less than a year.

**Validation** (policies ranked by their full-year tariff, so ranking reflects the price, not policy length):

| | Step 7 GLM | + exposure term |
|---|---|---|
| Parameters | 19 | 20 |
| Training deviance | 14,685 | 14,628 |
| Test deviance | 3,823.0 | **3,814.4** |
| Test Gini (ranked by tariff) | 0.185 | 0.183 |
| Residual levels outside 95% limits (of 93; about 5 expected by chance) | 7 | **3** |

- The exposure residuals are now flat, with every band within its limits (figure `10_exposure_residual_before_after`).
- The 3 levels still flagged are vehicle age 2 (1.20), density 1k–2k (0.88) and brand B11 (1.44). That is fewer than chance alone would produce, with no pattern across neighbouring levels.
- Test Gini is unchanged within noise. The fix improves how well expected claim counts are predicted (deviance) and how clean the multipliers are. It does not change how policies are ranked, as you would expect from a rank correlation of 0.995.

## Step 10b. Final simplification (Model Evolution row 5)

Script: `R/10b_simplify.R`. Tables: `10b_simplify_candidates.csv`, `10b_glm_final_coefficients.csv`, `10b_price_movement.csv`. Validation suite in `glm_final/`. The chosen specification is saved in `data/final_spec.rds` and the model in `data/glm_final.rds`.

**Why.** A first bootstrap of the step 10 model and its rating plan raised two review points:
- **BonusMalus.** The free middle slope (−0.3% a point, 95% −1.2% to +0.5%) made a worse record slightly cheaper between 65 and 90 (1.83 → 1.69). A rating plan like that is hard to defend.
- **Vehicle power.** Levels 5 to 9 had uncertain, erratic multipliers: 8 was below the base, and 5 and 8 flipped direction in about 35% of refits.

**Rule, fixed before the results were seen.** Among the options, take the one with the fewest parameters whose CV deviance is within 5 points of the best option; on ties, take the lower CV.

**1. BonusMalus: flat middle segment.** Written as min(BonusMalus, 65) plus a hinge at 90, the curve rises from 50 to 65, is flat from 65 to 90, and climbs above 90.

| Option | Parameters | CV deviance | Test deviance |
|---|---|---|---|
| Middle slope free (step 10) | 20 | 14,674.2 | 3,814.4 |
| **Flat 65-90** | **19** | **14,671.0** | 3,815.0 |

The flat version is 3.3 points better in CV with one fewer parameter. Test deviance is the same within noise (+0.6).

**2. Vehicle power groupings** (with the flat BonusMalus):

| Grouping | Parameters | CV deviance vs best | Test deviance |
|---|---|---|---|
| 4 / 5 / 6 / 7 / 8 / 9 / 10+ (step 10) | 19 | +4.2 | 3,815.0 |
| 4-5 / 6-7 / 8-9 / 10+ | 16 | +0.1 | 3,812.4 |
| 4-5 / 6-9 / 10+ | 15 | best (14,666.8) | 3,812.4 |
| 4 / 5-9 / 10+ | 15 | +1.5 | 3,812.9 |
| 4-6 / 7-9 / 10+ | 15 | +2.2 | 3,813.7 |
| **4-9 / 10+** | **14** | **+1.3** | **3,813.5** |
| Left out | 13 | +4.5 | 3,816.0 |

Every grouping beats keeping all seven levels. The detail in powers 5 to 9 was noise.

**Decision: vehicle power 4-9 / 10+.** This is a deliberate exception to the rule, recorded here. Applied mechanically, the rule picks "Left out", which removes vehicle power entirely: it is 4.5 from the best, just inside the threshold. We kept the factor and applied the rule among the groupings that keep it. The simplest of those within the threshold is 4-9 / 10+. The reasons:
1. The agreed change was to simplify vehicle power, not to remove a rating factor.
2. The 10+ effect is consistent: above 1 in 98.6% of refits in the first bootstrap, 97% in the final one, and p = 0.03 now.
3. Removing a standard rating factor is a business decision that needs more than a near-tie in CV.
4. Keeping the factor moves current prices less.

**The final model.** It has 14 parameters, against 20 in step 10.
- **New multipliers:** vehicle power 10+ is 1.16 (95% 1.01 to 1.34). BonusMalus rises +3.9% a point from 50 to 65, stays flat at 1.77 from 65 to 90, then climbs +3.9% a point.
- **Everything else is within 1% to 3% of step 10.** For example, brand Other is 1.36, driver age 24-35 is 0.62, and Area is +14.7% a step.
- **Price movement against step 10** (full-year, test policies): median +0.2%, 90% of policies between −7.6% and +10.0%, 54% within 5%, rank correlation 0.988.
- **Residuals:** the same 3 isolated levels as step 10 (vehicle age 2, density 1k–2k, brand B11), fewer than the about 5 expected by chance.

### Model Evolution table

| Row | Step | Change | Parameters | CV deviance | Test deviance | Test Gini |
|---|---|---|---|---|---|---|
| 1 | Base GLM | Main effects, BonusMalus straight | 17 | 14,760.0 | 3,832.5 | 0.179 |
| 2 | Feature search | BonusMalus hinges at 65 and 90 | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 3 | Elastic net | All 21 interaction pairs offered, none kept | 19 | 14,729.6 | 3,823.0 | 0.185 |
| 4 | Residual fix | Log-exposure term, fitted not charged | 20 | 14,674.2 | 3,814.4 | 0.183 |
| 5 | **Final simplification** | **Flat BonusMalus 65-90, vehicle power 4-9 / 10+** | **14** | **14,668.1** | **3,813.5** | **0.187** |

The final model is the best on all three measures and has the fewest parameters since the base GLM.

## Step 11. Bootstrap stability of the final GLM

Script: `R/11_bootstrap.R`. Tables: `11_bootstrap_relativities.csv`, `11_bootstrap_bm_slopes.csv`, `11_bootstrap_bonusmalus.csv`, `11_bootstrap_price_stability.csv`. Figures: `11_bootstrap_relativities.png`, `11_bootstrap_bonusmalus.png`, `11_bootstrap_price_stability.png`. The 500 refits are saved in `data/bootstrap_coefs.rds`.

**Method.**
- 500 bootstrap samples of the training data, each the same size as the original.
- Whole policy groups are drawn with replacement, so the pieces of a split policy stay together, as in the train/test split and the CV folds.
- The final model (step 10b, 14 parameters) is refitted on each sample. The 500 refits took about 3 minutes.
- For every refit we record each multiplier, the BonusMalus curve, and the full-year price of every test policy.

(A first run of this step on the step 10 model raised the two review points that step 10b resolved. The numbers below are for the final model.)

**1. The overdispersion correction is the right size.** The bootstrap standard errors match the quasi-Poisson ones (median ratio 1.01; range 0.96 to 1.05). The bootstrap and model-based 95% limits are almost identical (figure `11_bootstrap_relativities`). This independently confirms the step 5 decision. The bootstrap makes no Poisson assumption at all, yet it gives the same uncertainty as the overdispersion correction. For the final model φ is 1.15, lower than the 1.45 measured on the step 5 model. Step 5 traced most of the extra variation to short policies, and the time-on-cover term now models them.

**2. How stable each multiplier is.** "Same side of 1" is the share of the 500 refits where the multiplier stays on the same side of 1.0 as the fitted value.

| Stability | Multipliers | Same side of 1 |
|---|---|---|
| **Rock solid** | BonusMalus (both slopes), Area (1.15 a step), brand Other vs B12 (1.36), driver age 24-35 (0.62), vehicle age 15+ (0.71), log-exposure term | 100% |
| **Stable** | Vehicle age 5-9 (1.14), driver age 56+ (0.89), vehicle power 10+ (1.16) | 97% to 98% |
| **Mostly stable** | Regular fuel (0.93), vehicle age 10-14 (0.90) | 92% to 94% |
| **Uncertain direction** | Driver age 18-23 (1.14) | 86% |

No multiplier is now indistinguishable from 1. Before step 10b, vehicle power 5 and 8 fell on the other side of 1 in about 35% of refits.

**3. The BonusMalus shape is real.** Across the refits, the slope is:
- 50 to 65: +3.8% a point (95%: 3.1% to 4.7%), positive in every refit
- 65 to 90: flat by construction (step 10b)
- above 90: +3.8% a point (2.8% to 4.7%), positive in every refit

The curve keeps its shape in every refit (figure `11_bootstrap_bonusmalus`). Its widest band is at the top: at 125 the relativity is 6.6, with 95% limits of 4.8 to 8.7, because so few policies are above 100.

**4. How much a policy's price moves.**
- **Overall level:** the average full-year price moves by 2.8% between refits (coefficient of variation). Pricing sets this level separately, through the base rate.
- **Relative prices:** each policy's price relative to the portfolio average moves by a median of 6.7%; 90% of policies are under 9.4%. For the step 10 model these were 8.7% and 11.3%. Grouping vehicle power removed about a quarter of the price noise.
- **Thin segments:** policies with BonusMalus above 100 move by 13.1%, and drivers aged 18-23 by 12.0%.

**What this means**
1. **The rating plan is stable.** BonusMalus, Area, brand, the 24-35 driver discount and the old-vehicle discount barely move under resampling. Vehicle power 10+ is now clearly above the base.
2. **The simplification paid off.** The final model has fewer parameters, fits slightly better in CV and on test, and its prices are steadier.
3. **Thin segments carry more price uncertainty** (high BonusMalus, young drivers). That is expected, and it is a reason to apply credibility or judgement before using their multipliers in full. The 18-23 multiplier in particular rests on 302 test policies and has wide limits (0.92 to 1.47).
4. **Uncertainty is reported, not hidden.** The model-based limits used throughout the notes are confirmed by a method that does not rely on the model's distributional assumptions.

## Step 12. Dashboard assets and the rating plan

Scripts:
- `R/12a_refresh_validation.R` re-runs the validation suite for every registered model from its saved predictions, after the suite was extended to save its Lorenz and QQ data.
- `R/12_dashboard_assets.R` writes `dashboard/assets/` (190 KB in total).

The dashboard reads only these files. It loads no raw data and no CASdatasets, and it refits no models.

| File | Contents |
|---|---|
| `eda.rds` | Portfolio profile, split summary, caps, all one-way tables, exposure histogram, correlations, the two bivariate tables, brand credibility, the five decisions with their reasons and CV scores |
| `final_glm.rds` | Rating plan, coefficients, bootstrap limits, BonusMalus curve with bootstrap band, time-on-cover curve, price stability, step 7/8/10/10b evidence, price movement, Model Evolution table |
| `models/<slug>.rds` | One bundle per registered model (5 so far) with an identical structure: metrics, deciles, ventiles, Lorenz, QQ, residuals vs prediction, residuals by variable |
| `models_index.rds`, `manifest.rds` | The list of models and their roles (`glm_final` is "final", the rest "evolution"); build date and file list |

**Registry pattern.** A new model (for example a Stage 2 GBM) is added by running `validate_model()` and then re-running `12_dashboard_assets.R`. Its bundle has the same structure, so the dashboard can show it without new loading code.

**The rating plan** (`outputs/tables/12_rating_plan.csv`). This is the final GLM written as a base rate × multipliers, priced at a full year of cover. It reproduces the model's full-year prediction for all 15,847 test policies to 10⁻¹⁵.

- **Base rate:** 0.0359 claims a year, for vehicle power 4-9, vehicle age 0-4, driver age 36-55, BonusMalus 50, brand B12, Diesel, Area A.
- **Multipliers:**

| Factor | Multipliers |
|---|---|
| Vehicle power | 10+: 1.16 |
| Vehicle age | 5-9: 1.14, 10-14: 0.90, 15+: 0.71 |
| Driver age | 18-23: 1.14, 24-35: 0.62, 56+: 0.89 |
| BonusMalus | 55: 1.21, 60: 1.46, 65 to 90: 1.77 (flat), 100: 2.58, 110: 3.76, 125: 6.61 |
| Brand | Other: 1.36 |
| Fuel | Regular: 0.93 |
| Area | B: 1.15, C: 1.31, D: 1.51, E: 1.73 |

The plan never charges a better record more than a worse one: BonusMalus rises, holds, then rises again.

**Worked example.** A 28-year-old at BonusMalus 50, in Area C, driving a 7-year-old brand B2 car with power 6 on Regular fuel:

> 0.0359 × 1.00 (power 4-9) × 1.14 (age 5-9) × 0.62 (driver 24-35) × 1.00 (BM 50) × 1.36 (Other) × 0.93 (Regular) × 1.31 (Area C) ≈ **0.042 claims a year**.

**Review points.** The two points raised by the first bootstrap (the BonusMalus dip between 65 and 90, and the noisy vehicle power levels) were resolved in step 10b. What remains for judgement is the thin segments: young drivers and BonusMalus above 100 have wide limits.

## Step 13. Shiny dashboard v1

Folder: `dashboard/` (252 KB including assets). Deploy script: `R/13_deploy_dashboard.R`.

The app reads only `dashboard/assets/`. It loads no raw data or CASdatasets, and it fits no models. It uses shiny, bslib, plotly and DT.

**Code layout.** Shiny loads the files in `dashboard/R/` in name order:

| File | Role |
|---|---|
| `01_utils.R` | Colours, number formats, plotly styling, tables, KPI tiles |
| `02_registry.R` | Loads the assets; decides which models get a tab |
| `03_charts.R` | Plotly chart builders, one per chart type, each taking a saved table |
| `04_mod_eda.R` | EDA tab |
| `05_mod_model.R` | Generic model tab: KPI tiles, model card, metrics, validation suite, residuals |
| `06_mod_glm.R` | Final-GLM panels: relativities, rating plan and calculator, stability, Model Evolution |

**Tabs.**
- **EDA:**
  - *Portfolio:* profile, split, caps, exposure and split policies.
  - *Univariate:* one-way frequency with 95% limits and exposure for 9 variables.
  - *Bivariate:* driver age × BonusMalus, vehicle age × brand, and a correlation heatmap (Spearman or Pearson, table view underneath).
  - *Credibility:* the classical credibility factor Z for every level, for both the raw EDA levels and the model's rating levels. Full credibility needs 1,082 claims (90% chance of being within 5%), and Z = √(claims / 1,082) below that. 27 of 87 raw levels have Z under 0.3, against 2 of the model's 24 levels (BonusMalus 101-125 and Area A, both on fitted slopes). Grouping and banding are what make the rating levels credible. The tab also has brand relativities with limits, and both two-way tables with Z and thin-cell flags.
  - *Feature decisions:* the five decisions with CV evidence and the age effect with and without BonusMalus.
- **Final GLM:**
  - KPI tiles.
  - *Model card* and metrics.
  - *Relativities:* each factor with model and bootstrap limits; the BonusMalus curve; time on cover.
  - *Rating plan:* calculator, full plan, CSV download.
  - *Validation:* decile lift, loss ratio by decile, ventiles, Lorenz.
  - *Residuals:* QQ, residuals against prediction, residuals by variable.
  - *Stability:* bootstrap.
  - *Model evolution:* the table, a chart, the evidence for each step, and diagnostics for any registered model.

**Registry pattern.** `models_index.rds` gives each model a role:
- A model with role `final` or `challenger` gets its own tab, built by the same generic code.
- `evolution` models can be viewed inside the Model evolution panel.

To add a Stage 2 model, take four steps:
1. Run `validate_model()`.
2. Add its card in `12_dashboard_assets.R` and set its role to `challenger`, with a tab label such as "Model A".
3. Re-run the assets script.
4. Optionally, add model-specific panels to `EXTRAS` in `02_registry.R`.

No existing code changes.

**Checks.**
- Every output of every module was rendered with `shiny::testServer` for all 5 models, with no errors.
- Every tab was screenshotted in a headless browser and inspected.
- The calculator's defaults reproduce the worked example (0.0420), and out-of-range inputs are clamped to the plan's limits.

## Step 14. Stage 1 memo

Source `memo/Stage1_Memo.md`, print style `memo/memo.css`, built by `R/14_render_memo.R` (pandoc → self-contained HTML → A4 PDF through headless Edge via chromote, with page numbers). Output: `memo/Stage1_Memo.pdf` (19 pages) and `memo/Stage1_Memo.html`.

Every number in the memo was checked against `outputs/tables/`. One check was new while writing it: the top test ventile of `glm_final` has A/E 0.74 (limits 0.55 to 0.96), against 1.00 for the same ventile on training. 50% of its test policies have BonusMalus above 90 and 27% are aged 18-23. Recorded in the memo as the main open validation point and a Stage 2 question. Ventile 12 (A/E 1.55, limits 1.12 to 2.09) is the other ventile outside its limits; 2 of 20 against about 1 expected.

## Step 15. Repository

`README.md` (region, dashboard URL, memo, Model Evolution table, how to reproduce), `.gitignore`, `R/00_run_all.R` and `Capstone_PACA.Rproj`.

- **`R/00_run_all.R`** runs steps 01 to 12 in order (Stage 2 scripts 16-19d added later, before 12a and 12), each in its own `Rscript` session, and stops at the first failure. With `--docs` it also builds the memo and notes.
- **`.gitignore`** excludes `data/` (93 MB, rebuilt by the scripts), `.Rhistory`/`.RData`/`.Renviron`, the `rsconnect/` deployment record and the memo HTML intermediate.
- **What gets committed:** 249 files, 12.6 MB.
- **Scripts 13 and 14** now use the current folder when it is the project, so they work from a fresh clone.
- **Credentials:** a scan of every text file in the project found none.

# Stage 2

Same data, folds (`train$Fold`, by policy group), test set, seed (2026), validation suite (`validate_model()`) and tie rule (within 5 CV deviance, fewest parameters) as Stage 1. Models with a time-on-cover term are ranked for Gini by their full-year rate (`full_year()`: Exposure 1, LogExp 0).

## Step 16. Model A: GAM (`R/16_gam.R`)

mgcv 1.9.1, `bam(method = "fREML", discrete = TRUE)`, Poisson log link, offset log(Exposure). Smooths: s(BonusMalusCap), s(DrivAge), s(VehAge) with k = K; s(VehPowerC = pmin(VehPower, 12)) and s(LogExp) with k = min(K, 6). Parametric: VehBrandGrp, VehGas, AreaInt.

Staged tuning (`16_gam_tuning.csv`), each stage scored by 10-fold CV:

| Stage | Options | Chosen | Note |
|---|---|---|---|
| Basis | tp, cr | tp | 0.2 apart: tie, first listed |
| k | 5, 10, 20 | 10 | k = 5 is 35 worse; 20 within the tie |
| Brand | B12/Other, random effect on 11 brands | B12/Other | random effect 0.1 better: tie, fewer edf |
| Location | Area 1-5, s(log density) | Area | density 4.7 worse |
| Interaction | none, ti(BM, age), te(BM, age), ti(VehAge, age), ti(age, Area) | none | all worse (+1.2 to +19.1) |
| Family | Poisson, Negative Binomial | Poisson | NB 1.3 worse |

Result (`gam`): edf 21.4; CV 14,679.9 (GLM +11.8); test 3,809.8 (−3.7); Gini 0.187 (0.000); A/P 1.049; top test ventile A/E 0.87 (0.67 to 1.11); 4 of 93 residual levels outside limits (vehicle age 2 and 7, density 1k-2k, B11); QQ SD 1.00. `k.check`: k-index 0.90-0.93, p ≥ 0.29 for every smooth. s(VehPowerC) and s(LogExp) are linear (edf 1.00). The BonusMalus smooth reproduces the hinge shape (rise to 65, flat to 90, climb). Price movement against the GLM (full-year, level-matched): median +0.6%, p5 −19.0%, p95 +20.5%, 65% within 10%, rank correlation 0.952.

## Step 17. Model B: XGBoost (`R/17_xgboost.R`, `R/17b_xgb_seed_check.R`)

xgboost 1.7.10.1, `count:poisson`, `hist`. Features (`R/00_xgb_features.R`): BonusMalusCap, DrivAge, VehAge, VehPower, AreaInt, log Density, FuelRegular, LogExp and 11 brand indicators; base margin log(Exposure).

Random search, 40 configurations (seed 2026): depth 2-6, eta 0.02-0.10 (log-uniform), gamma {0, 0.1, 0.5, 1, 2}, subsample 0.6-1, colsample 0.5-1, min_child_weight 1-50 (log-uniform). Each configuration: 10 folds, early stopping (patience 150, maximum 4,000 rounds) on the summed exact fold deviance (converted from xgboost's Poisson log-likelihood), seed SEED + config. Cached per configuration in `data/xgb_tuning_cache.rds`.

Chosen (config 22): depth 6, eta 0.080, gamma 2.0, subsample 0.62, colsample 0.57, min_child_weight 24.3, 294 trees. CV 14,624.9. The second best (depth 4) is 2.6 behind, so the choice is a near-tie. Depth 6 and gamma 2 are at the edge of the search range; deeper trees were not tried.

Seed check (5 seeds, `17b_*`): CV 14,623.3 (SD 4.9, range 14,618-14,630); test 3,791.3 (SD 3.4); Gini 0.194 (SD 0.005). Differences below about 10 CV points are seed noise.

Result (`xgb`): training deviance 14,162 (GLM 14,636); test 3,794.2 (−19.2); Gini 0.191 (+0.004); A/P 1.051; top ventile A/E 0.93 (0.72 to 1.18); 1 of 93 residual levels outside limits (vehicle age 7). Gain: BonusMalus 0.285, LogExp 0.195, DrivAge 0.145, density 0.133, VehAge 0.103, brand 0.076, VehPower 0.026, Area 0.023, fuel 0.014. Price movement against the GLM: median −3.1%, p5 −26.0%, p95 +42.7%, 39% within 10%, rank correlation 0.869.

## Step 18. Head-to-head (`R/18_compare_models.R`)

| | GLM | GAM | XGBoost |
|---|---|---|---|
| Size | 14 parameters | 21.4 edf | 294 trees, depth 6 |
| CV deviance | 14,668.1 | 14,679.9 | 14,624.9 |
| Test deviance | 3,813.5 | 3,809.8 | 3,794.2 |
| Test Gini | 0.187 | 0.187 | 0.191 |
| Top / bottom decile frequency | 3.75 | 3.17 | 3.77 |
| Top ventile A/E | 0.74 (0.55-0.96) | 0.87 (0.67-1.11) | 0.93 (0.72-1.18) |
| Residual levels outside 95% | 3 / 93 | 4 / 93 | 1 / 93 |

Double lift (`18_double_lift.csv`), test policies in 10 equal-exposure groups of challenger / GLM price: in group 10 (challenger much dearer), GLM A/E 1.41 against GAM 1.16, and GLM 1.50 against XGBoost 1.15. In group 1, GLM 0.90 against GAM 1.13 and XGBoost 1.14. Where the models disagree most, the challengers are much closer to the claims at the dear end; at the cheap end the GLM is slightly closer (0.90 against 1.13-1.14).

## Step 19. XAI Question A: the hidden interaction (`R/19*.R`)

**Ranking (`19_xai_interactions.R`, `19d`).** TreeSHAP interaction values (`predinteraction = TRUE`) on 8,000 training policies, brand columns summed into one group (9 groups, 36 pairs). Interactions account for 38.6% of the absolute log prediction. Friedman's H from partial dependence on 300 background policies: on full-year prices for the rating pairs (step 19), and for all 36 pairs with actual time on cover (`19d_h_statistic_all_pairs.csv`).

| Pair | Mean \|TreeSHAP\| | H | Absolute H | Rank |
|---|---|---|---|---|
| BonusMalus × time on cover | 0.087 | 0.235 | 0.086 | 1 / 1 |
| Vehicle age × time on cover | 0.042 | 0.165 | 0.041 | 2 / 2 |
| Time on cover × brand | 0.035 | 0.152 | 0.039 | 3 / 3 |
| BonusMalus × driver age | 0.031 | 0.127 | 0.033 | 4 / 6 |

Bootstrap (`19c`, 5 XGBoost refits on resampled policy groups, 4,000 policies): BonusMalus × time on cover ranks 1, 1, 1, 1, 2 of all pairs. BonusMalus × driver age ranks 2, 1, 1, 1, 3 among rating pairs; its surface correlates 0.60-0.86 with the original.

**Answer: BonusMalus × time on cover.** Evidence independent of XGBoost (`19d_evidence_ae.csv`, final GLM, training data):

| Years on cover | BonusMalus 50 | BonusMalus above 50 |
|---|---|---|
| 0-0.1 | 1.18 (0.89-1.52) | 0.77 (0.59-0.98) |
| 0.1-0.25 | 1.26 (1.03-1.53) | 0.77 (0.61-0.95) |
| 0.25-0.5 | 1.14 (1.01-1.29) | 0.95 (0.85-1.05) |
| 0.5-<1 | 1.00 (0.91-1.10) | 1.11 (1.01-1.22) |
| 1 | 0.80 (0.71-0.89) | 1.16 (1.03-1.30) |

**GLM candidates (`19d_time_on_cover_candidates.csv`)**, each adding one rating factor × LogExp to `glm_final`:

| Option | Parameters | CV vs GLM | Folds better | Test vs GLM | Full-year Gini |
|---|---|---|---|---|---|
| BM_rise:LogExp | 15 | −23.1 | 7 | −0.4 | 0.194 |
| BM_h90:LogExp | 15 | −10.2 | 6 | −2.0 | 0.189 |
| both | 16 | −24.9 | 6 | −1.6 | 0.194 |
| VehAgeBand:LogExp | 17 | −3.6 | 5 | −1.9 | 0.187 |
| DrivAgeBand:LogExp | 17 | +4.7 | 4 | −0.6 | 0.187 |
| VehBrandGrp:LogExp | 15 | +0.3 | 6 | −1.4 | 0.188 |
| AreaInt:LogExp | 15 | −0.2 | 6 | −0.6 | 0.184 |

Tie rule picks BM_rise:LogExp (coefficient 0.0221, quasi-z 4.9). Registered as `glm_toc` (role `proposal`). Exposure power 0.63 at BonusMalus 50, 0.74 at 55, 0.85 at 60, 0.96 at 65+ (GLM: 0.77 for all). Full-year BonusMalus multipliers: 65-90 1.77 → 2.17 (XGBoost PD 1.93); 125 6.61 → 8.09 (7.85). Relative full-year price change on test (`19d_price_movement_by_bm.csv`): BonusMalus 50 (61% of exposure) median −8.4%; 51-64 +1.0%; 65-90 +12.7%; 91-125 +12.8%; 68% of policies within 10%; rank correlation 0.983. Validation (`glm_toc`, test): 9 of 10 deciles include 1 (deciles 5 and 6 swap, 0.76 / 1.47); 2 ventiles outside; top ventile 0.71; 3 of 93 residual levels outside; QQ SD 1.00.

**Step 20: checks of the proposal (`20_proposal_bootstrap.R`).** Bootstrap, 500 refits by policy group (`20_proposal_bootstrap.csv`): coefficient 0.0221 [0.0128, 0.0313], positive in 100%; exposure power at 50 0.633 [0.560, 0.715], at 65+ 0.965 [0.858, 1.08]; full-year multiplier 65-90 2.17 [1.89, 2.47], 100 3.16 [2.66, 3.65], 125 8.09 [5.75, 10.9]; median policy price CV 7.0%, p90 9.6%. Hold-out A/E by BonusMalus 50 / above × exposure band (`20_proposal_holdout_evidence.csv`, final / proposal / XGBoost): BM50 full year 0.92 (0.74-1.13) / 0.99 / 1.04; BM50 <0.25 0.98 / 0.79 / 0.90; BM50 0.25-<1 1.15 / 1.16 / 1.09; above-floor full year 1.22 (0.96-1.54) / 1.12 / 1.14; above-floor <0.25 0.88 / 1.06 / 1.02; above-floor 0.25-<1 1.03 / 1.02 / 1.03. Double lift sorted by XGBoost / final GLM (`20_proposal_double_lift.csv`): group 10 1.50 / 1.49 / 1.15; group 1 0.90 / 0.91 / 1.14.

Status: proposal; `glm_final` unchanged. Report recommendation: deploy `glm_final`; adopt the term at the next review if out-of-time data confirm it, with a ±10% per-renewal cap; XGBoost stays a monitoring challenger.

**BonusMalus × driver age (`19b`, `19c`).** Strongest rating pair by TreeSHAP. Moves 19.8% of test prices by more than 5% and 2.7% by more than 10%. GLM versions (slopes by age band, under 36 vs 36+): CV +4.7 to +11.8, F-test p 0.33-0.94. XGBoost's own pattern, fitted on its log prices (surrogate lm) and fixed as an offset: CV −1.0, test −0.7 (a tie). Not adopted.

## Dashboard (single app, steps 13 and 19)

One app at https://shrutipareek42000.shinyapps.io/paca-claim-frequency/ with tabs EDA · GLM · GAM · XGBoost · XAI. New files: `07_charts_stage2.R`, `08_mod_stage2.R` (GAM and XGBoost panels and the head-to-head panel, registered in `EXTRAS`), `09_mod_xai.R`. Assets: `stage2.rds` and bundles for `gam`, `xgb`, `glm_toc`. Roles: `glm_final` final, `gam`/`xgb` challenger, `glm_toc` proposal, the rest evolution. Checks: `testServer` on every output of every new module, `plotly_build` on every new chart (0 warnings), headless-browser screenshots of every panel locally and on the live app.