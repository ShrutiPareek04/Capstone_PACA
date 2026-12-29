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

**Step 22: XGBoost's curves for the dashboard (`22_xgb_curves.R`).** Partial dependence for the GAM's five variables (BonusMalus, driver age, vehicle age, vehicle power, time on cover): 1,000 background training policies priced at each value (full year), log predictions averaged, relative to the GAM's reference (BonusMalus 50, age 45, vehicle 2 years, power 6, a full year). 95% band from 200 refits on bootstrap samples (policy groups whole, chosen settings and 294 trees). Results (`22_xgb_curves.csv`): BonusMalus 1.92 at 65, 2.16 at 90, 7.92 at 125 [4.58, 12.35] against the GLM's 6.61, jagged with peaks at 58 (2.12) and 62 (2.94); driver age 1.08 at 18, 0.70 at 27, 0.83 at 80; vehicle age 0.89 at 0, about 0.97 at 3-9, 0.57 from 21, so no 5-9 bump (GLM 1.14 outside the band at 5-9); vehicle power 0.93 at 4 to 1.08 at 12; half a year carries 63% of a full year's claims (GLM 59%, inside the band everywhere). The GLM curve is inside XGBoost's band over 95% of the BonusMalus range, 96% of driver age, 42% of vehicle age, 89% of vehicle power.

Status: proposal; `glm_final` unchanged. Report recommendation: deploy `glm_final`; adopt the term at the next review if out-of-time data confirm it, with a ±10% per-renewal cap; XGBoost stays a monitoring challenger.

**BonusMalus × driver age (`19b`, `19c`).** Strongest rating pair by TreeSHAP. Moves 19.8% of test prices by more than 5% and 2.7% by more than 10%. GLM versions (slopes by age band, under 36 vs 36+): CV +4.7 to +11.8, F-test p 0.33-0.94. XGBoost's own pattern, fitted on its log prices (surrogate lm) and fixed as an offset: CV −1.0, test −0.7 (a tie). Not adopted.

## Dashboard (single app, steps 13 and 19)

One app at https://shrutipareek42000.shinyapps.io/paca-claim-frequency/ with tabs EDA · GLM · GAM · XGBoost · XAI. New files: `07_charts_stage2.R`, `08_mod_stage2.R` (GAM and XGBoost panels and the head-to-head panel, registered in `EXTRAS`), `09_mod_xai.R`. Assets: `stage2.rds` and bundles for `gam`, `xgb`, `glm_toc`. Roles: `glm_final` final, `gam`/`xgb` challenger, `glm_toc` proposal, the rest evolution. Checks: `testServer` on every output of every new module, `plotly_build` on every new chart (0 warnings), headless-browser screenshots of every panel locally and on the live app.

Reorganised later into three tabs: **EDA · Modelling** (a switch for GLM / GAM / XGBoost, each keeping its own sub-tabs) **· Explainable AI**, with the header title "Pricing with AI". The app opens on a landing page (`10_landing.R`, `www/landing.js`, `www/landing.css`): a map of France by pre-2016 region, drawn by `R/21_landing_map.R` from IGN Admin Express 2018 boundaries (Licence Ouverte, via github.com/gregoiredavid/france-geojson, Lambert conformal projection). Clicking Provence-Alpes-Côte d'Azur zooms into its departments, then reveals the dashboard; Esc goes straight in, and reduced-motion settings skip the animation. The About box links to the GitHub repository and the author's LinkedIn profile. The EDA tab was then reduced to one page for an interview audience: a "what we did" line, three compact key findings (a click opens the chart), an explorer over the nine variables ("What drives claims"), with its controls in a left panel and, under the chart, the riskiest and safest level or combination as two labelled boxes plus one finding sentence (one variable: claims per 100 policy-years as a line with a shaded 95% range and open dots where Z < 0.3, which keeps the credibility check; brand and fuel as sorted dots; two variables: one group of the variable with fewer levels drawn in bold blue against the other groups in grey and all drivers dashed, with buttons to switch the group (default: the group that claims most), combinations under 50 policy-years left out, from the 36 pair tables added to `12_dashboard_assets.R`; Area and density are not offered as a pair, the correlation map covers them), and the Spearman correlation map as tiles beside three callouts (0.96 Area and density, −0.52 driver age and BonusMalus, at most 0.16 for the rest). The "what we did" sentence was dropped. Every chart in the app now uses one layout (`chart_block` in `01_utils.R`): a 300px panel on the left with the title, a one-line hint and any controls, a 360px chart on the right, and its summary directly below (riskiest/safest or key-value boxes, one finding sentence, a grey footnote). The Modelling tab was then rebuilt the same way (`11_mod_modelling.R`), with a switch for GLM (final) · GAM · XGBoost · Compare. Each model page has three headline cards (test Gini, riskiest against safest tenth, actual / predicted), then one chart titled "What the model learned" and a model card of four facts (type, size, distribution, link function). On screen, "95% range" is worded as "likely range" for a non-technical viewer. GLM: multipliers per rating factor with 500-refit bootstrap ranges. GAM: its smooth curves against the GLM. XGBoost: its curve per variable with a 200-refit bootstrap band (step 22), drawn the same way as the GAM's. All three model pages share one summary format: the highest and lowest multiplier, a footnote saying what the multiplier furthest from 1 means, and for time on cover the share of a full year's claims carried by 6 and 3 months. Compare: the recommendation, predicted against actual claims for the 10 test deciles, one model at a time: predicted as a line, actual as dots, and a shaded band where actual claims land by chance 19 times in 20 if the prediction is right (Poisson range around the predicted count), and one small table of test metrics. A price waterfall and a chart of how far GAM and XGBoost prices move from the GLM's were tried and dropped as adding little. The Explainable AI tab was then rebuilt as one page (`09_mod_xai.R`): a Summary banner (the question, what we found, what to do), three key cards (#1 of 36 pairs, 69% vs 53% of a full year's claims for half a year at BonusMalus 50 and 75 in XGBoost, one extra term), and four charts in the same layout: 1. the top 8 interaction pairs by TreeSHAP as a typical % effect on the price; 2. time-on-cover curves for BonusMalus 50 and 75 with a switch for XGBoost / final GLM / proposed GLM; 3. the final GLM's actual ÷ expected by time on cover, at and above the bonus floor; 4. full-year BonusMalus multipliers of the final GLM, the proposed GLM and XGBoost. A line of method names closed the page. After review it was simplified again: the banner became one "In short" paragraph (what we found, what to do), the key cards, the method line and the grey footnotes went, the chart panels turned white across the app, and the four charts became story steps with plain headings: 1. Find: the strongest interactions (thicker bars); 2. See: claims over the policy year, with XGBoost, the final GLM and the proposed GLM side by side instead of a switch, months on the x axis and the 6-month value marked; 3. Confirm: the GLM's errors, as grouped bars of % more or fewer claims than expected by time on cover; 4. Fix: the median change in relative full-year price per BonusMalus group if the term is added (`19d_price_movement_by_bm.csv`, now in `stage2.rds`). BonusMalus 50 and 75 are kept for the curves because 50 is the bonus floor, where most cover sits, and the proposed term treats every level from 65 up alike. A last pass dropped the step words from the headings ("1. XGBoost's strongest interactions", "2. How claims build up over the year", "3. The fix and its effect on prices"), renamed the lead "Summary", and removed the actual ÷ expected chart: it was hard to read, and its point (full-year claims 20% below the GLM's expectation at BonusMalus 50, 16% above it higher up) is one sentence in the summary and under chart 2. On screen, BonusMalus 50 is called "best record" and higher levels "weaker record" instead of bonus floor and malus. The summary boxes under every chart now share one style (no red or blue arrows; the tag says what each box is). The whole app, landing map included, moved to a plum and muted peach palette set in one place (`PAL` in `01_utils.R`, plus `styles.css` and `landing.css`): a deep plum top bar, plum for the first series and accents, peach (#d98a62) for the second, pale plum for background bars, all checked for colour-blind separation. The Compare recommendation banner became the same slim one-paragraph strip as the Explainable AI summary (the decision in bold, then accuracy and pricing); its "Next" box was dropped, since the Explainable AI tab covers the retest. The techniques, hold-out, stability, candidate and BonusMalus × driver age tables and the interaction heatmap were dropped from the app, and with them the generic model view (`05_mod_model.R`) and the old chart files (`03_charts.R`, `07_charts_stage2.R`). Coefficient, stability, model-evolution, tuning, ventile, Lorenz and residual views were dropped from the app; they remain in the memo, the report and `outputs/`. Each chart has one paragraph computed from the data instead of the two-part notes. Pair labels in the summary boxes are written in words ("BonusMalus 91 and above, under 0.1 years on cover") instead of "91+" and a "·" separator. The EDA text follows the same rule ("65 or more", "91 and above"), and its first key finding now says "the best record (BonusMalus 50)" instead of "the bonus floor of 50", matching the Explainable AI tab. The landing page was made smoother: the map now fades in as one layer (which the browser animates off the main thread, so it stays smooth while the page is still loading the chart library and drawing the first chart), and the pulse and the "Click to explore" label start only once the first chart has rendered (or 3 seconds after load). The About links use small inline SVG icons instead of the Font Awesome icon font, one file fewer to download. Measured live: map fully visible at 3.1 s, no frame over 17 ms once loading is done. The first visit after a quiet spell is slower because the free shinyapps.io tier puts the app to sleep. The EDA tab was then revised again for a lay viewer. The three key cards now say everything in their bold line, since a viewer reads only that: "8 claims per 100 drivers" (every year, the baseline for every other number), "5× as many claims" (poor driving record, BonusMalus above 100, against the best record) and "75% more claims" (city drivers, Area E, against the countryside, Areas A and B), with a peach outline. Bare multiples such as 5.0× and 1.9× were dropped as meaningless at a glance. The short-policy fact (1.9× the yearly rate under 0.1 years) needs a "per year" explanation, so it stays in the explorer and the Explainable AI tab. The young-driver fact (18-20 claim 3.4× the average) was not used as a card because it is mostly their BonusMalus; it is the finding under the driver age × BonusMalus chart. The explorer has one dropdown that takes one or two variables (picking Area hides density and the other way round). One variable is drawn as bars of claim frequency with a thin line for the 95% range, the credibility check the brief asks for, and pale bars where claims are too few to stand alone (Z < 0.3). Two variables are now grouped bars too, one colour per group of the variable with fewer levels (light to dark plum for ordered groups, plum and peach for fuel and brand), with a key above the chart; the group buttons went. Average severity was considered for the first card and not added: the brief puts severity out of scope, and nothing in the project models it. The y axis is "Claim frequency" in %. The grey key above the chart, the dotted average line, the dashed all-drivers line and the riskiest/safest boxes went; how to read each chart is now in the left panel, and one finding sentence sits under it. The correlation tiles now use plum for pairs that rise together and peach where one falls as the other rises.

The EDA key cards were then removed altogether: once bare multiples were ruled out, none of the remaining facts read at a glance, and average severity is out of scope. The EDA tab is now the explorer and the correlation map only.

**IBLM (`R/23_iblm.R`).** A third challenger was added, from the brief's model menu: the final GLM with a boosted correction on top. The price is the GLM's price times a correction from XGBoost trees, trimmed to between 1 − trim and 1 + trim, as the IBLM package does. The package itself was not used: it needs a newer xgboost (3.1; the project uses 1.7), and it fits the trees to the ratio actual ÷ GLM without weights, so a policy on cover for a few days with one claim would count as much as a full year. Here the trees are fitted to the claim counts, Poisson, starting from log(GLM expected claims) (the base margin), so exposure is handled exactly as in the GLM. In cross-validation the GLM is refitted on each fold first (its fold scores add up to 14,668.1, the GLM's own CV), so the correction never sees the fold it is scored on. Tuning: 20 random settings (depth 1-4, learning rate 0.02-0.1, gamma 0-2, row and column sampling, minimum child weight 5-100), with all ten folds grown together and stopped when the total CV deviance had not improved for 100 rounds. The trim was then chosen on out-of-fold predictions with the tie rule used elsewhere (the tightest trim within 5 CV points of the best): 0.5, so the correction can move the GLM's price at most halfway up or down; only 0.4% of policies reach that cap. Final model: the GLM's 14 parameters plus 141 trees of depth 4. CV 14,640.6, against 14,668.1 for the GLM and 14,624.9 for XGBoost, so IBLM gets about two thirds of XGBoost's gain. On the test data: deviance 3,797.0 (GLM 3,813.5, XGBoost 3,794.2), Gini 0.199 (the best of the four) and no rating-factor level outside its residual band. Its full-year prices have a median of −5% against the GLM, 55% stay within 10% of it (XGBoost 39%), rank correlation 0.95. The correction leans most on time on cover and density. One setting's CV moves by several points between random seeds (14,629.5 in tuning, 14,638 untrimmed when refitted), so settings a few points apart are equally good.

The recommendation is now: deploy the GLM, and keep IBLM as its challenger (it was XGBoost). XGBoost is still the most accurate by a hair, but IBLM is close, ranks drivers best, keeps the GLM's rate table underneath and moves fewer prices, so it is the easier next step from the GLM. The gains of both are small, so the GLM stays the tariff.

**Modelling tab rebuilt.** All four model pages (GLM, GAM, XGBoost, IBLM; "GLM (final)" is now "GLM") follow one pattern. First, three cards with the same headings for every model, in words rather than bare numbers: How it works ("A multiplier per factor", "A smooth curve per factor", "Small trees added up", "The GLM, then a correction"), Size ("14 parameters", "21.4 parameters", "294 trees", "14 parameters + 141 trees") and Distribution and link ("Poisson, log link"). They replace the Gini, riskiest-versus-safest and actual-over-predicted cards and the separate model card (its Type row went). Then "What the model learned", with plain axis titles ("Relativity (base level = 1)", the variable's name), a legend instead of the grey key above the chart, no dotted line at 1, and one finding sentence below instead of the boxes. The chart still shows relativities, not "beta coefficients": a coefficient is on the log scale, and the relativity (its exponential) is the multiplier a tariff uses. Last, a new chart, "How the model prices one driver" (`R/24_price_waterfall.R`): a waterfall that starts at a reference driver (the GLM's base levels, full year) and changes one variable at a time to one of four made-up drivers, ending at that driver's claim frequency. Each step is the variable's exact Shapley value against the reference driver (all 128 combinations of the 7 variables). For the GLM and the GAM that is exactly the relativity of the driver's level; for XGBoost and IBLM an effect two variables share is split fairly between them. The steps multiply to the model's prediction (checked in the script). The "best record, countryside" driver was given an old car, brand B12 and petrol, so that every model prices it below the reference driver. IBLM's curves (R/25_iblm_curves.R) are drawn like XGBoost's: partial dependence over the same 1,000 training policies, with a likely range from 200 refits (GLM and correction refitted on resampled data). The correction changes vehicle age the most: it removes the GLM's 14% bump for cars aged 5-9 and makes cars over 10 years cheaper (0.76 at 10-14 against the GLM's 0.90). It leaves vehicle power and driver age almost as they are, and lifts BonusMalus above 50 by about 13%.

**Second Modelling pass and a Diagnostics tab.** The driver waterfall was removed again: the viewer found it confusing, with too many axis labels (`R/24_price_waterfall.R` and its table stay in the project, but it is no longer in the app). Each model page is now the three cards and one chart, renamed "Relativities by rating factor". A new top-level tab, Diagnostics (`dashboard/R/12_mod_diagnostics.R`), shows four charts for one model at a time (pills at the top): a decile lift chart (test policies in 10 equal groups by predicted risk, actual against predicted frequency), the loss ratio by decile (actual ÷ predicted claims with the range chance allows), actual against predicted by rating factor (training data) and the residuals (randomised quantile residuals against a normal distribution, training data). The data has no premium column, and claim amounts (in freMTPL2sev) are not modelled because the brief puts severity out of scope, so the loss ratio here is the claim-count one: claims that happened ÷ claims predicted, the loss ratio you get when the premium is the model's own price; 100% means priced right. A money loss ratio was considered and not used: it would need a made-up premium (predicted frequency × average claim cost), and with the top 1% of claims carrying 29% of the money, one large claim would swing a decile more than any pricing error. The old "Predicted vs actual" chart from the Compare page is folded into the lift chart and the loss ratio chart (the same deciles, drawn as frequency and as a ratio). The Compare page is now three cards (Recommended: GLM; Challenger: IBLM; Most accurate: XGBoost) and one table with Train and Test side by side: deviance per policy (the training data has four times as many policies, so totals would not compare), Gini, and actual ÷ predicted to three decimals. Riskiest-versus-safest was dropped. On the training data actual ÷ predicted is 1.000 for the GLM and the GAM (a Poisson model with an intercept matches the total exactly on the data it is fitted to), 1.003 for XGBoost and 1.001 for IBLM. On the test data it is 1.049 to 1.051 for all four: about 5% more claims than predicted (620 against about 590), a gap chance alone can explain. Every model ranks risk better on its training data than on the test data; the gap is widest for XGBoost (Gini 0.287 against 0.191) and narrowest for the GLM (0.231 against 0.187).

**Explainable AI for every model (`R/26_xai_all_models.R`).** The Explainable AI tab now covers the GLM, the GAM, XGBoost and IBLM, and has no cards: they were removed at the viewer's request, since the charts and their findings carry the story. (Briefly it opened with three finding cards, each readable from its bold line: "Driving record" (moves the price the most in all four models), "20% fewer claims" (best-record drivers, against what the GLM expects over a full year) and "8% cheaper" (best-record drivers, with one extra GLM term). A first version with method cards (Why / How / Finding) was dropped as meaningless to a viewer.) The 3D chart zooms with a touchpad pinch or a two-finger scroll (checked: the chart zooms and the page neither scrolls nor zooms). The 3D surface runs from light peach (few claims) through peach and plum to deep plum (most claims). Two charts were added in front of the interaction story. (1) SHAP, as a beeswarm: one dot per policy and factor (1,000 training policies, claim frequency per year at their actual time on cover), coloured by the factor's value. For the GLM and the GAM, which add their effects on the log scale, SHAP is exact: each term minus its average over the sample. XGBoost uses exact TreeSHAP; IBLM is the GLM's terms plus TreeSHAP of its correction, scaled where the correction is trimmed. In every model the shares add up to the prediction (checked). All four models rank BonusMalus first and time on cover second. (2) A rotatable 3D surface of full-year claim frequency over BonusMalus and driver age (partial dependence over the same 300 background policies as step 19). For the GLM and the GAM the surface is the same curve scaled at every age; for the tree models it bends. The interaction chart now shows XGBoost and IBLM side by side. IBLM's correction, found independently, also puts BonusMalus × time on cover first (about 4% on a typical price, against 9% in XGBoost). The time-on-cover chart has five panels: GLM and GAM (59% of a full year's claims after 6 months for both records), XGBoost (69% best record, 53% weaker), IBLM (65% and 54%) and the GLM with the proposed term (64% and 51%). Model colours are now fixed across the app: XGBoost peach, IBLM plum, GAM pale plum, GLM near-black.

### Dashboard: short titles, top-bar icons, byline (2026-12-24)

- Explainable AI chart titles shortened: 1. SHAP · 2. 3D interaction · 3. Top interactions · 4. Claims over the year · 5. Price impact.
- The About popover is gone. LinkedIn and GitHub now sit as icons on the right of the top bar, always visible.
- Landing page: "by Shruti Pareek" under the title, linked to LinkedIn (opens a new tab; clicking it does not start the map zoom). The long data/map source line was removed. A small "Map: IGN, Licence Ouverte" credit stays in the bottom-right corner because the map's licence (Licence Ouverte) requires attribution. The full sources are now in the README.

### Dashboard: peach and plum everywhere, Summary page, GLM coefficients (2026-12-24)

- **EDA colours.** One variable: bars above the average claim frequency are plum, below are peach (pale when claims are too few). Two variables with ordered groups: a peach-to-plum ramp, light to dark (3, 4 and 5 steps, each passed the dataviz validator: lightness in order, light end 2.7:1 against white). Fuel and brand pairs stay plum and peach.
- **EDA interactions.** No separate interaction chart: the two-variable view is the interaction chart, and a ranking would repeat Explainable AI chart 3. Instead, each two-variable summary now ends with a test. A Poisson model with the two factors acting separately is fitted to the two-way table (training data). If the leftover deviance is beyond chance (likelihood-ratio test, 1% level because 36 pairs are on offer; 1-5% is reported as a weak sign), the sentence names the combination furthest from the separate-factors fit. Only two pairs interact clearly: time on cover x BonusMalus (deviance 57.0 on 12 df, p 8e-8) and time on cover x vehicle age (47.1 on 12, p 4e-6). These are the same top two as XGBoost's SHAP interactions. Driver age x BonusMalus: p 0.27.
- **Modelling.** Compare is renamed Summary and comes first. The GLM's row in the table is highlighted, with a "Why the GLM, and not the others" block below: within 0.5% of the best test deviance. GAM: deviance 0.1% lower, same Gini. XGBoost: 61% of prices move more than 10% from the GLM's. IBLM: best Gini 0.199, but 45% of prices move more than 10%, so it stays the challenger.
- **Model cards.** Distribution and link, Size, Actual vs predicted (test: 620 actual, 591 predicted for the GLM; 5% more, within chance). IBLM also has How it works, first, so four cards.
- **GLM "Overall".** All 13 coefficients (beta, intercept left out) as bars against each factor's base level, with likely ranges from the 500 bootstrap refits. The BonusMalus and Area betas are per point or step, which the summary explains. There is no Overall for the GAM (a smooth is many basis coefficients with no meaning alone), XGBoost (no coefficients) or IBLM (its betas are the GLM's own). For the trees, the all-factors view is the SHAP chart on the Explainable AI tab.
- **More peach on Modelling.** The likely-range bands are peach. The open model pill is peach (shared with Diagnostics).

### Dashboard: Overall as relativities, Diagnostics in pairs (2026-12-24)

- **Modelling.** The model-page chart is now titled "Relativities". The GLM's "Overall" view no longer shows betas, because per-point slopes beside level effects confused the reading. It shows relativities (exp(beta)) on a log scale, with x1 as each factor's base level, plum above and peach below, and the multiplier at each bar's end. BonusMalus and Area stand in as levels: BonusMalus 65-90 x1.77, 100 x2.58, 125 x6.61; Area E x1.73. Time on cover (not charged) and the intercept are left out. A waterfall was not used: it explains one driver, not the model, and in a multiplicative model its step sizes depend on the order of the factors.
- **Diagnostics.** Six charts in three pairs of equal size (654x360): lift | loss ratio (test); actual vs predicted by factor | QQ plot (training); residuals vs predicted | Lorenz curve. Actual claims are peach, the model plum.
  - The QQ plot is now square (equal scales, y = x line), with axes "Standard normal quantile" and "Residual quantile".
  - New: residuals vs predicted, the actual/predicted ratio in 40 training groups by predicted frequency, with chance ranges. The summary checks for a trend with a weighted regression of log(A/E) on the linear predictor (|t| > 2). Groups within chance: GLM 40 of 40, no trend; GAM 38 of 40; XGBoost 30 of 40, drifting up, so it under-prices its riskiest training policies (shrinkage from regularisation); IBLM 34 of 40, the same drift, from the trim.
  - New: Lorenz curve (test). For the GLM, the safest half of cover makes 37% of claims and the riskiest 10% makes 17%.

### Dashboard: actual vs predicted Overall, plum bars, peach outlines (2026-12-24)

- **Diagnostics, "Actual vs predicted"** (renamed from "... by rating factor"). The list now starts with Overall: every level of all 9 variables (93 levels, density and time on cover included), actual against predicted claims on equal log scales, with the levels outside chance in peach. Levels within chance: GLM 90 of 93 (outside: vehicle age 2, density 1k-2k, brand B11); GAM 89; XGBoost 92; IBLM 93. Chance alone puts about 5 outside.
- **Colours.** Bars in the lift, loss-ratio and actual-vs-predicted charts are plum again; the predicted line and the chance ranges are peach. Every chart card in the app (EDA, Modelling, Diagnostics, Explainable AI) now has a 1.5px peach outline, like the summary cards.
- **GAM size, 21.35 effective parameters.** 4 plain parameters (intercept; brand, other vs B12, x1.37; Regular fuel, x0.94; Area per step, x1.15, almost exactly the GLM's), plus 17.35 spent on the five smooth curves: driver age 7.08, BonusMalus 4.69, vehicle age 3.58, vehicle power 1.00 and time on cover 1.00. The last two came out straight lines. The Modelling list shows only the five curves, because those are where the GAM differs from the GLM.
- **Size cards (2026-12-24).** GLM: "0 interactions: each factor acts on its own" (counted from the coefficient names). GAM: "4 plain ones (base price, brand, fuel, Area) + 17.4 spent on 5 smooth curves", read from the GAM's term table.

### Dashboard: Explainable AI split into Global and Local (2026-12-24)

- **New script `R/27_xai_test_and_local.R`** (added to `00_run_all.R` with steps 23, 25 and 26). It computes SHAP values on 1,000 test policies with the same method as step 26, then predicts a full year of cover (Exposure = 1) for every test policy with all five models (GLM, GAM, XGBoost, IBLM and the proposed GLM with the time-on-cover term). The SHAP values add up to the prediction on test data too (sd of the gap about 1e-7).
- **Global XAI (5 charts).**
  - SHAP on training | SHAP on test, side by side, with a shared x scale per model and a vertical colour legend.
  - 3D interaction | Top interactions. The 3D chart shows only XGBoost and IBLM, because the GLM and the GAM have no interaction terms, so their surface is the same shape at every age.
  - Claims over the year, at full width.
- **SHAP, training vs test.** The GAM and IBLM keep the same top three factors. The GLM and XGBoost swap places in their top three, but BonusMalus's typical effect barely moves (XGBoost: 24% on both). The models are not finding patterns that only exist in the training data.
- **Price impact chart removed.** Its numbers moved into the "Claims over the year" summary: with the extra term, the GLM would move full-year prices by -8% for the best record and +13% from BonusMalus 65 up.
- **Local XAI.** You pick one of 7 test policies; one bar per model shows its predicted full-year claim frequency, against the average policy (7.3%, the exposure-weighted full-year GLM average). The policies follow fixed rules, each taking the member closest to its group's median GLM rate: a typical policy; best record, middle-aged, full year; a young driver with a weaker record; a malus driver; an old car in the countryside; a powerful car in a dense town; and the policy where XGBoost and the GLM disagree most (35, BonusMalus 62, Area A, 0.60 years: GLM 3.5%, XGBoost 12.9%, IBLM 5.2%, because its correction is capped at 50%).
- **Local XAI, "Factor contributions" (2026-12-24; first called "Why this prediction", renamed 2026-12-27).** A second chart under the policy bars: for the chosen policy and model (buttons; GLM by default), how much each of the 7 factors moves the full-year prediction away from the model's typical policy. Plum bars raise it, peach bars lower it, and every model of one policy shares a scale.
  - Method (step 27, section 3): exact Shapley values, the same for all five models. The background is 500 test policies, all at a full year, and Area and density count as one factor. Each factor's share is averaged over all 128 orders of switching the factors from the background's values to the policy's. The shares add up exactly to the log of the model's prediction minus the log of its typical full-year policy; the script checks this and that the prediction equals the bar above. Time on cover is a full year for everyone, so it has no share.
  - Typical full-year policy (geometric mean): GLM 6.5%, GAM 6.5%, XGBoost 6.4%, IBLM 6.2%, proposed GLM 6.5%. That is below the 7.3% average, which a few very risky drivers pull up.
  - Policy 7 (35, BonusMalus 62, Area A): BonusMalus 62 adds +29% in the GLM but +130% in XGBoost, and the countryside lowers the GLM's prediction by 32% against 10% in XGBoost. Those two factors explain the 3.7-times gap.
  - Why not the TreeSHAP from steps 26 and 27 here: it compares each policy with the training data at its own time on cover, so its shares would not add up to the full-year bars.

### Dashboard: relativity charts checked against the curves (2026-12-27)

- **GLM, Overall.** Every bar now names its base level in brackets, e.g. "BonusMalus 125 (vs 50)", "Other brands (vs B12)", "Regular fuel (vs diesel)", "Area E (vs A)". The summary says it in words: at 125 a driver pays 6.6 times the price at 50; drivers aged 24-35 pay 38% less than drivers aged 36-55.
- **GLM, Brand and Fuel** are now bars (pale for the base level, plum above it, peach below, with a thin likely-range line), because their levels have no order and a line would suggest one.
- **GLM, Driver age.** "Once BonusMalus is in the model" is now explained: the model compares drivers with the same BonusMalus, and most young drivers have a high one, which already carries most of their extra risk. So 18-23 pays only 14% more than 36-55.
- **Notes corrected against the curve data:** XGBoost driver age is lowest from 26 to 31 (about 0.70; it said 27-30), back to about 1 from 43. XGBoost vehicle age is close to flat up to 9, then falls from 10 years, more steeply from 12, down to 0.57 from 21. IBLM driver age rises at 47-55 (up to 1.07; it said 1.04 around 50). IBLM vehicle age is 0.59 at 15-20 (it said 0.60). The other GAM, XGBoost and IBLM notes match their curves.

## Dashboard: layout pass (2026-12-27)

- **One model switch in Global XAI (2026-12-28).** The switch drives the whole page. For XGBoost and IBLM: the SHAP pair, the 3D interaction for that model next to Top interactions, then Claims over the year. For the GLM and the GAM, the interaction charts are left out (the Top interactions summary already says the GLM and the GAM have no interactions by design).
- **Compare table.** The footnote under it was removed. The policy counts moved into the group headings: Train (63,468 policies) and Test (15,847 policies). As a check: in the GLM, BonusMalus 125 is 6.61 times 50 at every age, while in XGBoost the multiple runs from 7.2 to 9.1 with age.
- **No early line breaks.** Hints and findings run to the edge of their card.
- **Headings.** Bold and unnumbered on every tab.
- **Claims over the year.** The chart has no controls, so its finding sits in the left panel under the hint. The chart stays 360px tall.
- **Plain ratios.** The Diagnostics lift, Top interactions and Local XAI summaries write ratios in words ("about four times as often").
- **Smaller changes.**
  - Every card gap is 16px.
  - Dropdowns open above the cards.
  - The paragraph under the Compare table was removed, because it repeated the table's numbers.
- **The proposed GLM is off the dashboard (2026-12-28).** It was briefly introduced as a fourth row of "Why the GLM, and not the others", then removed completely: the dashboard shows final results only, and a model that appears in some charts and not others raises more questions than it answers. It is gone from Claims over the year (now four panels), from Local XAI (four bars, four factor-contribution models) and from the Modelling summary. The line at the end of Global XAI saying the GLM and the GAM have no interactions was also removed. The proposal (`glm_toc`) stays fully documented in the modelling memo (§14.3) and the pricing report (§6.3-§6.4, §8), where Question A asks for it. `R/27_xai_test_and_local.R` still predicts with `glm_toc`; the dashboard just does not show it.
- **GLM cards answer two likely questions.** Distribution and link: "Poisson because claims are counts; a Negative Binomial gave the same prices." Size: "0 interactions: the elastic net tested all 21 pairs of rating factors and kept none."

## Documents brought up to date (2026-12-28)

- **Modelling memo.** IBLM added throughout: meta table, §11 (why it was added), a new §12.3 (build, tuning, trim table, what the correction uses and changes, result, seed noise), an IBLM column in the §13 head-to-head (with a note that the four overlay charts show the first three models), and a new §14.5 on explainability for all four models (SHAP on training and test, IBLM's interaction ranking, claims over the year, one policy priced by every model). §14.3's recommendation now names IBLM as the challenger; §15 adds IBLM and local-explanation limits; the appendix lists scripts 21 and 23-27. The credibility line now points to the pale EDA bars (there is no Credibility tab any more).
- **SHAP on test, checked against the tables.** On the training policies all four models put BonusMalus first and time on cover second. On the test policies the GAM and IBLM keep the same top three; in the GLM driver age and brand swap third place; in XGBoost time on cover edges ahead of BonusMalus (mean |SHAP| 0.225 against 0.213). The memo and report say exactly this.
- **Pricing report** (14 pages, dated 28 December). IBLM in the executive summary and its table, a new §4.3, the §5 and §6.1 tables, §6.2 (IBLM confirms the interaction), §7 stability and limitations, and §8: deploy the GLM, IBLM is the challenger (replacing XGBoost), XGBoost is the accuracy benchmark, "Deploy IBLM" added to the alternatives. The appendix no longer says the dashboard shows every chart in the report.
- **README and video outline** rewritten for the current dashboard: four tabs (EDA, Modelling with Summary and four model pages, Diagnostics, Explainable AI with Global and Local), IBLM in the Stage 2 table, the new recommendation. The video's XAI deep-dive is Top interactions, the 3D surface and Claims over the year; the proposed term is mentioned in words, from the report.

## Data overview on EDA (2026-12-29)

- **New card "The data"** at the top of the EDA tab, above the explorer, styled like the chart cards (peach outline, bold heading, 16px gap). Text, computed from the EDA assets with checks that the words still fit the numbers: "79,315 policy records and 2,985 claims: a claim frequency of about 8% a year. Most drivers have the best record (BonusMalus 50). The charts use the 80% of policies the models learned from; the other 20% is kept aside to test them." The counts are the whole portfolio (frequency 0.0835); the charts use the training part (0.0827), which the last sentence says. A clause on short records ("one record in five covers less than a tenth of a year") was removed at the user's request.
- **Local XAI hint.** Because the overview now shows 8%, the dashed average in "One policy, every model" (7.3%) explains itself: "the average policy over a full year, lower than the 8% in EDA because short policies claim more per year."
- **Not added:** a "How the GLM was built" chart (the Stage 1 build steps). The user chose to leave it out; the build is in the memo (§6) and the README table.

## Faster Explainable AI (2026-12-29)

- **The lag was the SHAP charts' size.** Each beeswarm (8,000 dots) sent 1.5 MB to the browser, and every model switch sends two, so a switch moved about 3 MB: about 2.5 seconds on the live app (1 second locally). Half of each chart was plotly's unbuilt copy of the data (`attrs`), which the browser never uses; most of the rest was a hover sentence written out for every dot. Scrolling was already smooth (17 ms frames).
- **Fix, in `ch_shap`:** the copy is dropped, the hover uses one shared template (`%{text}`, `%{customdata}`) instead of 8,000 sentences, and positions are rounded to well below a pixel. Each chart is now 331 KB (−79%); a switch on the live app takes about 1 second. The chart, its 1,000 policies and its hover text are unchanged (checked with a real mouse hover).
