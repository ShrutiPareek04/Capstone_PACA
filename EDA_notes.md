# Stage 1 EDA and feature engineering: Provence-Alpes-Côte d'Azur (R93)

Working notes for the Modelling Memo. Every claim pattern and feature choice below uses the **training data only**. "CV deviance" is Poisson deviance summed over 10 cross-validation folds; lower is better. Figures are in `outputs/figures`, tables in `outputs/tables`.

## 1. The portfolio

| Measure | PACA (R93) |
|---|---|
| Policy records | 79,315 |
| Exposure (years) | 35,749 |
| Claims | 2,985 |
| Claim frequency | 0.084 |
| Records with at least one claim | 3.5% |
| Drivers aged 60+ | 19.4% |
| At the BonusMalus floor of 50 | 57.8% |
| Brand B12 | 35.6% |
| Diesel | 45.6% |
| Median population density | 883 |

Claims are rare: 96.5% of records have none. The book leans towards experienced drivers: more than half are at the best BonusMalus and nearly one in five is 60 or older. B12 is the largest brand but covers only about a third of policies.

## 2. Data preparation

**Caps.** Exposure at 1 year (296 records), driver age at 90 (37), vehicle age at 40 (11), claims at 4 (1).

**Split records.** 13,717 records match the record before them on all eight rating factors. Only 1 match appears if the rows are shuffled. In 99.8% of these groups the exposures add up to about one year or less, so they look like one policy recorded in several pieces. We keep the records, because splitting exposure does not change a Poisson fit, but put all pieces of a policy on the same side of the train/test split and in the same fold. A random split would let the test set see near-copies of training rows.

**Split.** 80/20 by policy group: 63,468 training records (2,365 claims) and 15,847 test records (620 claims). Test frequency is a little higher (0.087 against 0.083), so a model fitted on the training data should slightly under-predict on the test set even if it is sound.

**Short exposures.** 22% of records last under 0.1 years, and annualised frequency falls steadily as exposure rises (`02_oneway_ExposureBand`). A model with a log(exposure) offset cannot reproduce this. Expect it to appear in the residual analysis.

## 3. The five required decisions

### VehAge: four bands, 0-4 / 5-9 / 10-14 / 15+
Frequency rises to a peak at 5-9 years and then falls, so a straight line is wrong (CV deviance +11.3 against the best option). These bands match a spline almost exactly (+0.2) and are far easier to put in a rating plan. An alternative banding (0-1, 2-5, 6-10, 11+) is no better than a straight line (+12.0), because it cuts across the peak.
*Evidence: `02_oneway_VehAge`, `03_feature_decisions`.*

### BonusMalus: cap at 125
Above 125 there are only 48 training records and 8 claims, too few to price separately, while the 100-125 range still separates risk strongly and must be kept. Capping at 100 loses that signal (+21 with a straight line). Between 125, 150 and no cap, a straight line cannot tell the difference, but a curve fits best at 125 (+11 at 150, +16 with no cap). 125 is also the value a new driver at 100 reaches after one at-fault claim (100 × 1.25).
*Evidence: `02_oneway_BonusMalus`, `03_bm_tail.csv`, `03_feature_decisions`.*

### Brand: B12 against Other
B12 is the only brand that clearly stands apart: frequency 0.066 (95% limits 0.061-0.072), with the larger brands B1, B2 and B3 all above it and not overlapping. The gap remains after allowing for vehicle age and the other factors. Most other brands overlap one another; B11 is the one high outlier, but with only 77 claims. A three-way grouping (B12 / core / higher-risk) looked better at first (7.2 lower), but when the groups were re-chosen inside each fold it did worse than B12/Other (8.3 higher, winning 2 of 10 folds). The apparent gain came from choosing the groups after seeing the data.
*Evidence: `02_brand_credibility`, `03_brand_nested_cv.csv`.*

### Area or density: Area, as an ordinal 1-5
The two are almost the same variable (Pearson 0.97, Spearman 0.96), the only pair above 0.8. Area scores better than log density (5.1 lower) and is easier to explain. With both in the model, the density effect turns negative and neither is significant at 5%, which is the usual sign of collinearity. PACA has no Area F, so the scale runs from 1 to 5.
*Evidence: `02_correlation`, `03_area_density_collinearity.csv`.*

### DrivAge: four bands, 18-23 / 24-35 / 36-55 / 56+
These four bands score 31 better than seven finer bands (18-20, 21-25, 26-30, 31-40, 41-50, 51-70, 71+) and 19 better than a smooth spline. The raw data show high risk up to age 23 and no rise for older drivers. Once BonusMalus is allowed for, ages 24-35 become the *lowest* risk, about 30-40% below ages 41-45. Splitting the oldest band at 70 did not help (+1.5).
*Evidence: `02_oneway_DrivAge`, `03_drivage_adjusted`.*

A likely reason for the 24-35 result: young drivers have not had time to earn a low BonusMalus, so a value such as 70 is normal at 28 but suggests past claims at 50. This is an interpretation, not something the data prove.

## 4. Interactions

* **DrivAge × BonusMalus** (`02_bivariate_DrivAge_BonusMalus`). The two are correlated at -0.52 (Spearman). Few drivers aged 18-23 are at 50, so age and BonusMalus carry overlapping information.
* **VehAge × Brand** (`02_bivariate_VehAge_Brand`). B12 is lower at every vehicle age, clearly so up to nine years. Beyond that its volume is too thin to say.

In an exploratory check of twelve pairwise interactions, none was significant once main effects were in the model (smallest p-value 0.11). The elastic net may therefore keep few interactions. That run used a slightly different train/test split and is not part of the saved scripts.

## 5. What to carry into the GLM

1. BonusMalus is clearly curved: a spline beats a straight line by 29. The first GLM uses the straight line as the simple baseline, and the residual analysis should confirm whether the curve is the fix.
2. The bands were chosen on the training data, so their CV scores are somewhat flattering, as the brand test showed. The test set is the fair check.
3. Vehicle power and fuel are weak on their own. They stay in for now and the elastic net decides.

## 6. How the model metrics are calculated

* **Poisson deviance** uses the full formula, including the term for policies with no claims. Lower is better.
* **Gini** ranks policies by predicted claim *rate* (claims per year), not predicted count. Ranking by count would mostly sort policies by how long they were insured, not by how risky they are. Higher is better.
