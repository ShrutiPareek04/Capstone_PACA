---
title: "Plain-language guide to steps 1–20"
subtitle: "Claim frequency model for Provence-Alpes-Côte d'Azur (R93)"
---

This guide explains what we did, why we did it, and how to read the results. It is written to be re-read. Each step follows the same pattern:

- **The question**: what we were trying to find out
- **What we did**
- **What we found**
- **The decision**
- **Why it matters later**

The technical write-ups with every number are in `EDA_notes.md` and `GLM_notes.md`. This guide is the "why" behind them.

# 0. The big picture

## What are we building?

An insurer wants to charge each driver a fair price. Price is roughly *how often they claim* × *how much each claim costs*. Our project is the first half: **claim frequency**, the expected number of claims per year of cover.

The model gives every policy a predicted frequency built from a **base rate** and a set of **multipliers** (actuaries call them **relativities**):

> Predicted frequency = base rate × multiplier for area × multiplier for BonusMalus × multiplier for driver age × …

A multiplier of 1.31 means "31% more claims than the reference group". A multiplier of 0.63 means "37% fewer". This multiplying structure is what a **GLM** (generalised linear model) produces. It is also why regulators like GLMs: every multiplier can be printed in a table and explained.

## Two datasets: textbook and exam

- **Training data (80%)**: the model learns from this. Every decision in steps 1–7 used training data only.
- **Test data (20%)**: locked away and used only to score the finished model. It is like an exam paper the student has never seen. If a model does well on the training data but badly on the test data, it has *memorised* rather than *learned*. That is called **overfitting**.

## Practice exams: cross-validation (CV)

We often have to choose between options, for example "should vehicle age be a straight line or bands?". We cannot use the test data for that, or it stops being a fair exam. Instead we split the training data into 10 equal parts (**folds**):

1. Fit the model on 9 parts.
2. Score it on the 10th.
3. Repeat 10 times so each part is the "practice exam" once.
4. Add up the 10 scores.

The option with the best total wins. The same 10 folds are used for every comparison, so the comparisons are fair.

## Glossary

| Term | Plain meaning |
|---|---|
| **Exposure** | How long the policy was insured, in years. A policy covered for 3 months has exposure 0.25. |
| **Claim frequency** | Claims ÷ exposure. 0.084 means about 8.4 claims per 100 policy-years. |
| **Relativity / multiplier** | How much riskier a group is than the reference group (1.0). |
| **Reference (base) level** | The group every other level is compared to, usually the biggest one. |
| **Offset** | The way the model is told "a policy insured for half a year should have half the claims". |
| **Poisson deviance** | A score of how surprised the model is by what actually happened, added up over all policies. **Lower is better.** On its own the number means little; only differences between models matter. |
| **CV deviance** | The deviance added up over the 10 practice exams. Rule of thumb used in this project: a difference under about 5 is a tie, and 10 or more is a real difference. The number of folds won (out of 10) is a second check. |
| **Gini** | How well the model *ranks* policies from safest to riskiest. 0 = no better than random. **Higher is better.** |
| **A/E (actual ÷ expected)** | Real claims divided by the claims the model predicted for a group. 1.0 = spot on, 1.3 = model too low by 30%, 0.8 = model too high by 20%. |
| **95% limits** (the bars on charts) | The range the true value probably lies in. If the bars include 1.0, the difference could be luck. If they do not, it is probably real. |
| **Residuals** | What is left over after the model's prediction: the part the model failed to explain. We check them for patterns. |
| **Overfitting** | Learning the noise in the training data, so the model looks good in practice and worse in the exam. |

# Step 1. Choosing the region and preparing the data

## The question

Which region should we model, and is the data clean enough to trust?

## What we did and found

**The region.** We chose Provence-Alpes-Côte d'Azur (PACA). It has 79,315 policy records and 2,985 claims: enough claims for both a GLM and machine-learning models to be fitted and compared fairly. Its portfolio is distinctive: many experienced drivers (58% at the best BonusMalus of 50, 19% aged 60+) and a wide range from rural to very dense areas.

**Caps.** A few values are impossible or too rare to learn from, so we capped them:

- Exposure above 1 year → 1 (296 records). A one-year policy cannot run longer than a year.
- Driver age above 90 → 90 (37 records).
- Vehicle age above 40 → 40 (11 records).
- 5+ claims → 4 (1 record).

Capping means "treat the extreme value as the highest sensible value". It stops a handful of odd records from pulling the model around.

**The split-record discovery.** This is the most important finding of step 1. 13,717 records are identical to the record just before them on all eight rating factors. By chance, you would expect about 1 such match. In 99.8% of these groups the exposures add up to one year or less. So these are really **one policy cut into pieces**, for example when something on the policy changed mid-year.

A real example from the data (these three ended up in the test set together):

| IDpol | Exposure | Claims | Area | Power | Veh. age | Driver age | BonusMalus | Brand | Fuel | Density |
|---|---|---|---|---|---|---|---|---|---|---|
| 63495 | 0.16 | 0 | E | 5 | 6 | 42 | 50 | B1 | Regular | 4762 |
| 63496 | 0.08 | 0 | E | 5 | 6 | 42 | 50 | B1 | Regular | 4762 |
| 63497 | 0.74 | 1 | E | 5 | 6 | 42 | 50 | B1 | Regular | 4762 |

- The IDs are consecutive and all 8 rating factors are identical.
- The exposures add up to 0.98, about one year.

That is one driver, one car and one year, recorded in three pieces.

**How we know it isn't coincidence.** We shuffled the rows randomly and counted again: only 1 record matched its neighbour on all 8 factors, against 13,717 in the real order.

**Why it matters.** If one piece went into training and another into test, the exam would contain a near-copy of a textbook question. The test score would look better than the model really is. This matters most for the Stage 2 machine-learning models, which are good at memorising exact combinations.

**Why not merge the pieces into one row?** There's no need. For a Poisson model with an exposure offset, three pieces totalling 0.98 years and 1 claim carry the same information as one record with 0.98 years and 1 claim.

## The decision

Keep all records, but tie the pieces of each policy together (a `PolicyGroup`). The pieces always go to the same side of the train/test split and into the same CV fold.

The split is 80/20: 63,468 training records (2,365 claims) and 15,847 test records (620 claims). The test set happens to claim a little more often (0.087 against 0.083 per year). So a sound model will under-predict the test set by about 5%. **Remember this**: it explains a number we see in step 6.

Which policies land in the test set is random, like shuffling a deck, and this time the test set drew slightly more claim-prone policies. The model learns the claim level from training data (0.083), so on the test set it predicts about 5% too few claims: 593 predicted against 620 actual. That is a property of the draw, known before any model was fitted. It is not a model error.

# Step 2. Exploring the data (EDA)

## The question

How does claim frequency change with each rating factor? Which factors carry information, and which carry the *same* information?

## How to read a one-way chart

Each one-way chart has two panels:

- **Top panel:** claim frequency for each level of one variable, with 95% bars. The dashed line is the average.
- **Bottom panel:** how much exposure sits in each level. **Thin exposure = wide bars = don't trust that point much.**

![BonusMalus one-way chart](outputs/figures/02_oneway_BonusMalus.png)

## What we found

- **BonusMalus** is the strongest variable: flat-ish at the low end, then climbing steeply above 90.
- **Driver age:** young drivers (up to 23) claim the most; no rise for older drivers.
- **Vehicle age:** frequency rises up to about 5–9 years, then falls.
- **Brand:** B12 is clearly lower than the other big brands.
- **Area and density:** frequency rises with both, but the two are almost the same variable (correlation 0.97). Using both would be like counting the same evidence twice.
- **Driver age and BonusMalus overlap** (correlation −0.52). Young drivers have not had time to earn the best BonusMalus, so part of "young" is already captured by "high BonusMalus".
- **Short policies claim more per year.** 22% of records last under 0.1 years, and their annualised frequency is much higher. A standard model assumes claims are proportional to time insured, so we flagged this as something that would show up later.

![Exposure band one-way chart](outputs/figures/02_oneway_ExposureBand.png)

## Why it matters later

The EDA tells us what shapes to expect, for example "BonusMalus is curved" and "vehicle age goes up then down". Step 3 then tests those shapes properly.

# Step 3. The five feature decisions

## The question

The brief requires five justified decisions about how each variable enters the model. For each one we asked: which version predicts unseen data best? The judge was **CV deviance**.

![How each option scored in cross-validation](outputs/figures/03_feature_decisions.png)

*How to read it: each dot is one option. The further left, the better. 0 = the best option for that decision.*

## The five decisions

| Decision | Chosen | Main alternative | Why, in plain words |
|---|---|---|---|
| **Vehicle age** | 4 bands: 0-4 / 5-9 / 10-14 / 15+ | Straight line (+11.3 worse) | Risk goes *up then down*, and a straight line can't do that. The bands are as good as a smooth curve (+0.2) and easy to put in a rate table. |
| **BonusMalus cap** | Cap at 125 | No cap (+16 worse) | Only 48 policies (8 claims) are above 125, too few to price. 125 is also where a new driver at 100 lands after one claim (100 × 1.25). |
| **Brand** | B12 vs Other | 3 groups (B12 / core / higher) | See "the brand trap" below. |
| **Area vs density** | Area, as a scale 1–5 | Log density (5.1 worse) | They carry the same information. Area scores better and is easier to explain. With both in, density's effect flips sign, a classic sign of double counting. |
| **Driver age** | 4 bands: 18-23 / 24-35 / 36-55 / 56+ | 7 finer bands (31 worse) | More bands = more parameters chasing noise. The four bands capture the real pattern. |

## The brand trap: a lesson in overfitting

The 3-group brand version first looked better (7.2 lower deviance). But we had formed the "higher-risk" group *after looking at all the training data*, so the practice exams had already seen the answers.

We repeated it fairly: inside each fold, the groups were chosen using only that fold's training part. Then the 3-group version was *worse* (8.3 higher) and won only 2 of 10 folds. The apparent gain came from peeking.

This is called **nested cross-validation**. It is a good example to mention in your memo, because it shows the decisions were tested honestly.

## The driver-age surprise

In the raw data, young drivers are riskiest. But once BonusMalus is in the model, drivers **aged 24–35 come out as the lowest risk**. One explanation:

- A BonusMalus of 70 is normal for a 28-year-old, who simply hasn't had time to earn 50.
- The same 70 at age 50 suggests past claims.

So BonusMalus "over-charges" young drivers, and the age multiplier corrects it. This is an interpretation, not a proven fact; say so if you use it.

# Step 4. Building the features

This step only *applies* the step 3 decisions. It turns raw columns into model-ready ones: bands, caps, the B12/Other flag and the Area scale. Each banded variable gets a **reference level**, usually its biggest group (driver age 36-55, vehicle age 0-4, brand B12, fuel Diesel). Multipliers are then read relative to that group.

There are no decisions here, just bookkeeping. It is a separate step so that the same transformations are applied to the training data, the test data and, later, the dashboard.

# Step 5. Poisson or Negative Binomial?

## The question

A GLM needs an assumption about how claim counts vary. The two standard choices are:

- **Poisson**: assumes the spread (variance) of claim counts equals the average.
- **Negative Binomial (NB)**: allows extra spread.

Which should we use?

## Analogy

Imagine two drivers who look identical on paper: same age, car, area and BonusMalus. In reality one is careful and one is reckless. The model can't see the difference, so claims among "identical-looking" drivers vary *more* than Poisson expects. That extra variation is called **overdispersion**.

## What we found

| | Poisson | Negative Binomial |
|---|---|---|
| Fits the spread of claim counts | Worse | **Better** (AIC 130 lower) |
| Test deviance | 3,832.5 | 3,831.6 |
| Test Gini | 0.179 | 0.178 |
| Largest change in any multiplier | – | 1.5% |

![Relativities by distribution](outputs/figures/05_relativities_by_distribution.png)

- **The data are overdispersed.** The spread is about 1.45 times what Poisson assumes.
- **But the prices hardly change.** Every multiplier is within 1.5% between the two models, and the test scores are the same. The chart shows the estimates almost on top of each other.
- **What does change is how sure we are.** Under plain Poisson, the 95% bars are about 20% too narrow (√1.45 ≈ 1.20). Three effects look "significant" under Poisson but not once that is corrected: vehicle power 7, vehicle age 10-14, and Regular fuel.
- **The extra spread is mostly in short policies** (2.3 for records under 0.1 years, against 0.82 for full-year records). This is the same short-exposure pattern the EDA flagged.

## The decision

Use **Poisson for the predictions**, with the **quasi-Poisson correction** for the uncertainty. The correction widens every confidence bar by the √1.45 factor. Reasons:

1. The prices are the same either way, so the simpler model is enough.
2. The elastic net in step 8 supports Poisson but not NB. Staying with Poisson keeps every model on the same footing.
3. The correction keeps the confidence bars and significance tests honest.

The NB model stays as a back-up check.

# Step 6. The base GLM: the first model

## The question

How good is the simplest sensible model, with every factor in its step 3 form and BonusMalus as a straight line? Where does it go wrong?

This model is **row 1 of your Model Evolution table**: the baseline every later improvement is measured against.

## The multipliers

![Base GLM relativities](outputs/figures/06_base_glm_relativities.png)

*How to read it: each dot is a multiplier against the group sitting at 1.0. If the bar crosses 1.0, that difference could be luck.*

- **BonusMalus:** +2.1% per point. A driver at 100 is predicted to claim 2.9 times as often as one at 50.
- **Area:** +14.4% per step. Area E is 1.71 times Area A.
- **Brand:** other brands are 1.31 times B12.
- **Driver age:** 24–35 is 0.63 (the surprise from step 3); 56+ is 0.86; 18–23 is not significantly different from 36–55.
- **Vehicle age 15+:** 0.69. **Vehicle power 10+:** 1.25. Fuel is not significant.

## How to read the validation charts

Every model goes through the same set of checks, saved in its own folder (`outputs/figures/glm_base/`, `glm_fe/`, and so on). Here is what each one tells you.

**1. Decile lift: does the model separate safe from risky?** We sort test policies from lowest to highest predicted frequency and cut them into 10 groups with equal exposure. Bars show what actually happened; the line shows what the model predicted. A good model has bars rising from left to right, with the line close to the bars.

![Decile lift](outputs/figures/glm_base/decile_lift.png)

The riskiest 10% claim 3.2 times as often as the safest 10%. But in decile 10 the line is clearly above the bar, so the model over-predicts its riskiest group.

**2. A/E by decile: is each group priced right?** This is the same 10 groups, showing actual ÷ predicted. Ideal: every bar near 1.0, with its error bar crossing 1.0.

![Loss ratio by decile](outputs/figures/glm_base/loss_ratio.png)

- Deciles 1–9 sit a little above 1. That is the "test set claims 5% more" effect from step 1, not a model fault.
- Decile 10 is at 0.80, with bars not reaching 1.0. The riskiest group is over-predicted by about 20%, and that is unlikely to be luck.

**3. Lorenz curve and Gini: ranking power in one number.** Walk along the policies from safest to riskiest predicted, and track what share of the claims you've collected. A random model follows the diagonal. The more the curve bows below it, the better the ranking. Gini measures the size of that bow.

![Lorenz curve](outputs/figures/glm_base/lorenz.png)

The base GLM's Gini is 0.179. Motor claim frequency is largely random (most claims are accidents), so Ginis are modest. What matters is whether later models improve it.

**4. Residuals by variable: what has the model missed?** For each variable, split policies into fine groups and compute A/E. If the model has captured a variable properly, every point sits near 1.0. **Square markers** show groups whose 95% bars miss 1.0.

![Residuals by BonusMalus](outputs/figures/glm_base/residual_bonusmalus.png)

Here BonusMalus 58–68 is under-predicted (points above 1) and 86–90 over-predicted (below 1). A straight line cannot follow the real shape: risk rises fast just above 50, levels off, then climbs again. This is exactly what step 7 fixes.

![Residuals by exposure band](outputs/figures/glm_base/residual_exposure_band.png)

Short policies are under-predicted (A/E 2.1 for under 0.05 years) and full-year policies over-predicted (0.84). This is the same pattern the EDA and step 5 flagged. It will be the **residual-driven fix** in step 10. The brief requires at least one such fix.

**5. QQ plot: is the Poisson assumption reasonable?** If the points follow the diagonal line, the claim counts behave as the model assumes. Ours do (residual spread 1.01, expected 1.00).

## How many failed checks is "too many"?

We checked 93 groups across all variables. With 95% bars, about 1 in 20 groups will miss 1.0 by pure luck, so about **5 failures are expected even from a perfect model**. We had **11**, and 8 of them sit in just two variables (BonusMalus and exposure). That concentration is what tells us those failures are real problems, not luck.

# Step 7. Automated feature search

## The question

Step 6 showed BonusMalus has the wrong shape. Rather than guess a better shape by hand, can the data choose it? And while we're at it, are the other numeric variables (driver age, vehicle age, Area) in the right shape too?

## The candidate shapes

We tried seven ways to put each variable into the model:

| Shape | What it is |
|---|---|
| **Current** | Whatever the base GLM uses (bands, or a straight line). |
| **Straight line** | Each extra point changes risk by the same percentage. |
| **Polynomial** | A smooth curve that can bend once or twice. |
| **Spline** | A smooth, flexible curve made of joined pieces. |
| **Fine bins** | Many small bands, each with its own multiplier. |
| **Steps** | "Jump up or down at value X". We offer a jump at every point on a grid. |
| **Hinges** | "Change slope at value X": straight pieces joined at corners. We offer a corner at every grid point. |

## How the data choose: the lasso

The steps and hinges offer far too many jumps or corners, and most would just fit noise. So we fit them with a **lasso**, a fitting method that charges a penalty for every jump or corner it uses. A jump survives only if it improves the fit by more than its cost. The lasso therefore throws away the useless ones and keeps the few that matter.

We applied the penalty **only to the shape being tested**. All other variables stayed in the model as usual, so each shape was judged with everything else already allowed for. Everything was scored with the same 10 folds.

## What we found

![BonusMalus shapes](outputs/figures/07_shapes_bonusmalus.png)

**BonusMalus:** every flexible shape beat the straight line by 23–29 points, and they all drew **the same picture**:

1. a fast rise from 50 to about 65
2. roughly flat from 65 to 90
3. a steep climb above 90

When very different methods agree like this, the pattern is real. A sensible reason: 50 is the maximum bonus, so anyone above it has had a recent claim or is new to the system.

**Driver age:** our step 3 bands beat every automated shape by at least 12 points. Keep them.

**Vehicle age:** small possible gains (at most 6.9), mostly from vehicles aged 20+. That part has only about 450 policy-years and 20 claims, too little to trust. Keep the bands.

**Area:** every shape within 2 points of every other, a tie. Keep the straight line.

## From search to rating terms

A spline is hard to print in a rate table, so we turned the shape into something simple: a **straight line with two hinges, at 65 and 90**. That means three straight pieces with corners at 65 and 90. We then compared it with the alternatives using plain GLMs on the same folds:

| Option | Extra parameters | CV deviance vs base | Folds won |
|---|---|---|---|
| Spline | 4 | −24.7 | 7 of 10 |
| Hinges at 65, 90, 110, 120 | 4 | −26.3 | 7 of 10 |
| **Hinges at 65 and 90** | **2** | **−30.4** | **7 of 10** |

The simplest version was also the best.

![The new BonusMalus curve](outputs/figures/07_bonusmalus_curve.png)

*How to read it: the grey dots are what the data say, after allowing for the other factors. The grey line is the old straight line and the blue line is the new hinged one, which follows the dots much better.*

## An honest caveat

We picked 65 and 90 after seeing the lasso's results on the training data. That's a mild version of the brand trap, so part of the 30-point gain is optimism. But the spline, whose corners are placed automatically and not chosen by us, still gains 25. So most of the improvement is real.

## Did it work? Row 2 of the Model Evolution table

| | Base GLM | + BonusMalus hinges |
|---|---|---|
| Parameters | 17 | 19 |
| Test deviance (lower is better) | 3,832.5 | **3,823.0** |
| Test Gini (higher is better) | 0.179 | **0.185** |
| Riskiest decile A/E | 0.80 (significant) | 0.85 (not significant) |
| Failed residual checks (5 expected by luck) | 11 | **7** |

Yes. The improvement shows up on the **test data**, which the search never saw. All the BonusMalus residual problems disappeared.

**Still left over:**

- The short-exposure pattern, for step 10.
- Brand B11, which claims 45% more than predicted.
- A single vehicle-age blip (age 2).

# Step 8. Elastic net with interactions

## The question

So far every factor works on its own: being young adds the same percentage whatever car you drive. Is that true? Or does one factor's effect **depend on another**, for example "powerful cars are riskier, but mainly for young drivers"? That dependence is called an **interaction**.

## Why we can't just test them one by one

There are 7 rating factors, so 21 possible pairs. Because many factors have several levels, those 21 pairs become **94 extra model columns**. Testing them one at a time, you would find a few "significant" ones by luck alone. That's the same trap as the brand groups in step 3.

## What we did: the elastic net

The **elastic net** fits all 94 at once, with a penalty. It is a blend of two methods:

- **Lasso** (from step 7): throws useless terms away entirely.
- **Ridge**: shrinks terms towards zero but keeps them all.

A setting called **alpha** controls the mix: 1 = pure lasso, 0 = pure ridge. We tried five values, always with the same 10 folds.

We set it up so that only the interactions were penalised. The main effects (BonusMalus, Area, and so on) were already proven in steps 3–7, so they stayed in freely.

## What we found: no interaction earns its place

![Lasso path](outputs/figures/08_lasso_path.png)

*How to read it: moving right, the lasso lets more and more interactions in. Above 0 means worse than the model without interactions. Both lines only go up.*

- **The elastic net kept zero interactions**, at every alpha. Its best setting was "no interactions at all".
- **Letting them in one by one** made predictions worse every time, on the practice folds *and* on the untouched test set.
- **Adding each pair alone:** only 2 of 21 helped, both by less than 2 points (a tie), and none was statistically significant.
- **Adding all 94 at once with no penalty** gave a textbook picture of overfitting:

| | Training data (studied) | Practice folds | Test set (exam) |
|---|---|---|---|
| Without interactions | 14,685 | 14,730 | 3,823 |
| With all 94 | **14,591 (looks better!)** | 14,876 (worse) | 3,856 (worse) |

The model with 94 extra columns *looks* better on the data it learned from, but is worse on everything it didn't see. It memorised noise. **Keep this table: it is the clearest example of overfitting in your whole project.**

**How to read it.** Compare numbers *down* a column, not across. The test numbers are smaller only because the test set holds 20% of the policies. Lower is better.

**Why the training score always improves.** Adding columns can never make the training fit worse, because the model could always set a useless column to zero. Usually it finds a small use for each one: some small group (say, power-8 cars aged 5–9) claimed a little more or less *by chance*, and the extra column fits that luck. On new policies the luck doesn't repeat, so predictions get worse.

**Proof: random numbers do the same.** We added 94 columns of completely random numbers, which contain no information at all:

| | Training | Practice folds | Test |
|---|---|---|---|
| No extra columns | 14,685 | 14,730 | 3,823 |
| + 94 columns of random numbers | 14,567 ("better") | 14,843 (worse) | 3,866 (worse) |
| + 94 real interaction columns | 14,591 ("better") | 14,876 (worse) | 3,856 (worse) |

The real interactions behave just like random numbers. That is why the elastic net threw them all away.

**Everyday version.** A student who memorises last year's exam answers, typos included, would score 100% on last year's paper and learn nothing about this year's. A student who learns the method scores a bit lower on last year's paper but well on the new one. Our step 7 model is the second student.

## The decision

No interactions. The model stays as in step 7, and row 3 of the Model Evolution table records that the elastic net was run and kept nothing.

This is a *result*, not a failure. It means the main effects already explain how the factors combine in this portfolio. A rating plan without interactions is also simpler to file, explain and maintain.

## Why "everything penalised" did so badly

We also tried penalising the main effects. It was much worse (by 59+ points), because the penalty shrinks the strong, real effects like BonusMalus. That's why the penalty went on the interactions only.

# Step 9. Validation

There is nothing separate to show here. Every model (rows 1–5) goes through exactly the same validation charts automatically: decile lift, A/E by decile, Lorenz/Gini, QQ plot, and residuals by variable, as explained in step 6. Each model has its own folder in `outputs/figures/`. The table that collects their scores is the **Model Evolution table** at the end of step 10b.

# Step 10. The residual-driven fix: time on cover

## The question

The brief requires at least one fix that comes *from the residuals*: see a pattern the model missed, understand it, fix it, and show it worked. After step 7 one strong pattern was left.

![Exposure residual before and after](outputs/figures/10_exposure_residual_before_after.png)

*Left panel: policies insured for a short time claim far more than the model expects (A/E 2.15 for under 3 weeks), and full-year policies claim less (0.84).*

## Why it happens

The model was told: "half a year of cover = exactly half the claims" (the **offset** from the glossary). The data disagree. Short policies claim **more per month** than long ones.

We first checked whether this came from the split records of step 1. It doesn't: ordinary single-record policies show the same pattern, and so do split policies once merged back into one. So it's a real effect. Plausible reasons are new customers and mid-year cancellations, but the data can't say which.

Why it matters for prices even though we price per full year: short policies have a different mix (more new cars, for example). If the model ignores time on cover, it may wrongly blame those factors for the extra claims.

## The fix: fitted, not charged

We added one term that lets claims grow with time on cover at their own rate. The data say claims grow as **exposure to the power 0.77, not 1**:

| Time on cover | Share of a year's claims (old assumption) | Share of a year's claims (fixed model) |
|---|---|---|
| 1 year | 100% | 100% |
| 6 months | 50% | 59% |
| 3 months | 25% | 34% |

**How 0.77 was found: the data estimated it, we didn't choose it.**
- The usual model fixes the power at 1: the offset assumes claims are exactly proportional to time.
- We kept the offset and added log(exposure) as an ordinary variable, which the model fits like any other factor. Its fitted coefficient is −0.23.
- On the log scale the two add up: 1 × log(exposure) + (−0.23) × log(exposure) = 0.77 × log(exposure). So expected claims grow as exposure^0.77.
- The bootstrap (step 11) puts the power between about 0.71 and 0.84, so "exactly 1" is clearly ruled out.
- A flexible curve fitted only 1 point better than this single power, so one number is enough.

Example: a driver expected to make 0.10 claims in a full year, insured for 3 months. The old model expects 0.10 × 0.25 = 0.025 claims; the fitted model expects 0.10 × 0.34 = 0.034, about 38% more.

**Fitted, not charged** means the term sits in the model while it is estimated, so the other multipliers are measured cleanly. The price is then the model's prediction for **a full year**, where the term has no effect. It's like correcting for a known measuring error while doing the experiment, then reporting the clean result.

## What it changed

| Option | Practice folds vs step 7 | Test set vs step 7 |
|---|---|---|
| **Time-on-cover term (chosen)** | **−55** (better in 9 of 10 folds) | **−8.6** |
| Brand B11 as its own group | −8 | +0.6, worse, so rejected |

- **The residual pattern disappears** (right panel above). Only 3 of 93 checks now fail, fewer than the ~5 expected by luck.
- **The multipliers move by 4% at most**, and the ranking of policies is practically identical. Good news: the step 7 multipliers were not badly distorted.
- **Brand B11 was rejected.** It looked good on the practice folds, but did nothing on the test set. We had singled it out *by looking at* the training residuals, which is the brand trap again.
- **The overall full-year price level is 12% lower.** Full-year customers genuinely claim less than the blended average. In practice the overall level is set separately from the multipliers, so this is reported, not imposed.
- **A point for your memo:** charging short policies strictly pro-rata would under-price them. The data support a **short-period rate scale**, which many insurers already use.

## The Model Evolution table

| Row | What changed | Practice-fold deviance | Test deviance | Test Gini |
|---|---|---|---|---|
| 1 | Base GLM | 14,760 | 3,832.5 | 0.179 |
| 2 | BonusMalus hinges (step 7) | 14,730 | 3,823.0 | 0.185 |
| 3 | Elastic net, no interactions kept (step 8) | 14,730 | 3,823.0 | 0.185 |
| 4 | Time-on-cover term (step 10) | **14,674** | **3,814.4** | 0.183 |

Why didn't the Gini go up in row 4? Gini measures *ranking*, and the fix didn't change the ranking (correlation 0.995). It improved how well the model predicts claim *counts* (deviance) and how clean the multipliers are.

Row 5 is added in step 10b below.

# Step 10b. Tidying up: two simplifications

## The question

The first stability check (step 11, run on the row 4 model) and the first draft of the rating plan raised two problems:

1. **BonusMalus dipped between 65 and 90.** A driver at 90 paid slightly *less* than one at 65 (1.69 against 1.83). The dip was too small to be real, but a price list where a worse record costs less is hard to defend.
2. **Vehicle power 5 to 9 was noise.** Their multipliers jumped around (power 8 came out cheaper than power 4) and flipped direction in about a third of the refits.

## What we did

We set a rule **before looking at the results**: among the options, take the one with the fewest parameters whose practice-fold score is within 5 points of the best. A difference under 5 is a tie.

**1. Flat BonusMalus middle.** We forced the curve to stay level from 65 to 90. That is one fewer parameter, and the practice-fold score got *better* by 3 points. The dip was noise.

**2. Fewer vehicle power bands.** We tried six groupings:

| Grouping | Parameters | Practice-fold score vs best |
|---|---|---|
| All seven levels (as before) | 19 | +4.2 |
| 4-5 / 6-9 / 10+ | 15 | best |
| **4-9 / 10+** | **14** | **+1.3** |
| Vehicle power left out | 13 | +4.5 |

Every grouping beat keeping all seven levels. Taken literally, the rule picked "left out", which is 4.5 from the best and just inside the tie zone. You chose to **keep vehicle power as two bands, 4-9 and 10+**, and the notes record this as a deliberate exception. The reasons:
- The plan was to simplify the factor, not drop it.
- The 10+ effect is consistent: it stayed above 1 in 97% of refits.
- Removing a standard rating factor is a business decision. A near-tie in the scores is not enough to justify it.

## What it changed

- **Prices barely moved.** The median change is +0.2%. Half of policies moved less than 5%, and 90% moved between −8% and +10%. The ranking of policies is almost identical (correlation 0.988).
- **The model got simpler and slightly better.** It has 14 parameters instead of 20, and its scores improved both on the practice folds and on the test set.

## The Model Evolution table, final

| Row | What changed | Parameters | Practice-fold deviance | Test deviance | Test Gini |
|---|---|---|---|---|---|
| 1 | Base GLM | 17 | 14,760 | 3,832.5 | 0.179 |
| 2 | BonusMalus hinges (step 7) | 19 | 14,730 | 3,823.0 | 0.185 |
| 3 | Elastic net, no interactions kept (step 8) | 19 | 14,730 | 3,823.0 | 0.185 |
| 4 | Time-on-cover term (step 10) | 20 | 14,674 | 3,814.4 | 0.183 |
| 5 | **Flat BonusMalus middle, power 4-9 / 10+ (step 10b)** | **14** | **14,668** | **3,813.5** | **0.187** |

Row 5 is the final model. It is best on every measure, and simpler than any model since the base GLM.

# Step 11. Stability check: the bootstrap

## The question

Our multipliers come from one particular set of data. With a slightly different year of data, would they look the same? A regulator or reviewer will ask: **how much can I trust each number?**

## What we did

1. Make a new version of the training data by drawing policies **at random, with replacement**. It is the same size as the original, but some policies appear twice and some not at all, as if we'd been given a slightly different year.
2. Refit the final model on it, and record every multiplier.
3. Repeat **500 times**.

How much each multiplier moves across the 500 refits shows how reliable it is. This is called the **bootstrap**. Pieces of a split policy were always drawn together, the same rule as in step 1.

The results below are for the **final model (row 5)**. The first run, on the row 4 model, is what led to step 10b.

## What we found

![Bootstrap relativities](outputs/figures/11_bootstrap_relativities.png)

*How to read it: for each multiplier, grey is the 95% range from the model's own formula and blue is the 95% range from the 500 refits. They almost match.*

**1. Our uncertainty estimates were right.** The bootstrap doesn't use the Poisson assumption at all, yet it gives the same ranges as the overdispersion correction chosen in step 5. That is an independent confirmation of the step 5 decision.

**2. The core of the rating plan is rock solid.** BonusMalus, Area, brand, the 24–35 driver discount and the old-vehicle discount stay on the same side of 1.0 in **all 500** refits.

**3. Most of the rest is stable too.** Vehicle power 10+, vehicle age 5–9 and driver age 56+ keep their direction in 97–98% of refits, and Regular fuel and vehicle age 10–14 in 92–94%. Only driver age 18–23 is uncertain: it flips in 14% of refits, because there are few young drivers.

**4. The BonusMalus shape is real.** The rise from 50 to 65 and the climb above 90 are about +3.8% a point, positive in every refit.

![Bootstrap BonusMalus](outputs/figures/11_bootstrap_bonusmalus.png)

**5. How much does a policy's price wobble?** A typical policy's price, relative to the average, moves about **6.7%** between refits. Before step 10b it was 8.7%, so grouping vehicle power removed about a quarter of the noise. Thin groups move more: about 13% for BonusMalus above 100 and 12% for drivers aged 18–23.

## What it means

- The multipliers in the rating plan can be trusted.
- The simplification in step 10b made prices steadier without losing accuracy.
- Thin segments (high BonusMalus, very young drivers) deserve extra caution, for example a credibility adjustment, before their multipliers are used in full.

# Step 12. The rating plan and dashboard files

The final model can be written as a simple **price list**: a base rate multiplied by one number per factor. For example:

> A 28-year-old at BonusMalus 50 in Area C, driving a 7-year-old brand B2 car with power 6 on Regular fuel:
> 0.0359 (base) × 1.00 (power 4-9) × 1.14 (car age 5-9) × 0.62 (driver 24-35) × 1.36 (brand Other) × 0.93 (Regular) × 1.31 (Area C) ≈ **0.042 claims a year**, about one claim every 24 years.

The full price list is in `outputs/tables/12_rating_plan.csv`, and it reproduces the model's own predictions exactly. All the tables and charts the dashboard needs are saved in `dashboard/assets/` (190 KB), so the dashboard never has to load the raw data or refit a model.

# Step 13. The dashboard

The dashboard is a small website that shows everything above without anyone running R. Stage 1 built two tabs:

- **EDA:** the data and the five feature decisions, with charts you can hover over for exact numbers.
- **GLM:** the scores at the top, then the model card, multipliers, rating plan (with a calculator: type in a driver and car to see the expected claims), validation charts, residuals, stability and the Model Evolution table.

It shows only saved results, so it is fast and cannot give a different answer from the notes. Each model has a "bundle" of results in the same format. That is the **registry pattern**: Stage 2 added the **GAM**, **XGBoost** and **XAI** views to the same app at the same address, and each model view reuses the GLM's layout without rewriting the dashboard (step 19).
To try it on your computer, open RStudio in the project folder and run `shiny::runApp("dashboard")`. Publishing it to shinyapps.io is explained step by step in `R/13_deploy_dashboard.R`.

# Step 14. The Stage 1 memo

The memo is the document the course asks for: `memo/Stage1_Memo.pdf`, 19 pages. It is the record of the whole of Stage 1 in one place: the data, every EDA chart, the five decisions with their evidence, the distribution choice, each model step, the Model Evolution table, the validation charts, the rating plan, and what is still open.

The brief asks for an honest internal note, not a polished report, so the memo also records what did not work: the three-way brand grouping, rating brand B11 separately, the interactions, and the one time we overrode our own simplification rule (keeping vehicle power).

**One new finding came out of writing it.** The top 5% of test policies (ventile 20) claimed fewer claims than predicted: A/E 0.74. On the training data the same group is exactly on target (1.00). About half of that group has BonusMalus above 90, and 27% are drivers aged 18-23, the two thinnest segments. The memo lists this as the main open validation point and a good first question for the Stage 2 models.

**How it is built.** The text is in `memo/Stage1_Memo.md`, with its print style in `memo/memo.css`. Running `Rscript R/14_render_memo.R` turns it into `memo/Stage1_Memo.html` and then the PDF, using the Edge browser. Edit the markdown and re-run the script to rebuild. For Stage 2, add the new sections to the same markdown file.

# Step 15. The GitHub repository

The repository is the course's proof that the code reproduces the memo. Four files prepare the project for it:

- **`README.md`** is the front page on GitHub. It gives the region, the dashboard link, the memo, the Model Evolution table, and how to re-run everything.
- **`.gitignore`** lists what stays off GitHub:
  - the `data/` folder (93 MB of cleaned data and fitted models, which the scripts rebuild);
  - R's history file, which can contain anything typed in the Console, including tokens;
  - the shinyapps.io deployment record.
- **`R/00_run_all.R`** runs every script in order, so anyone can rebuild every result with one command.
- **`Capstone_PACA.Rproj`**: double-click it to open the project in RStudio with the right working folder.

About 250 files (13 MB) go to GitHub.

# Stage 2: can machine learning do better?

Stage 1 built one interpretable model, the GLM. Stage 2 asks the question the CEO will be asked by the board and the regulator: **how much accuracy are we giving up for that interpretability?** To answer it we built two machine-learning "challengers" (and later a third, IBLM), compared them with the GLM on the same test data, and then used explainability tools (XAI) to find out *what* the best challenger knows that the GLM does not.

The ground rules did not change. Every challenger was tuned on the **same 10 cross-validation folds** as the GLM, judged on the **same untouched test set**, and run through the **same validation suite**. The tie rule (within 5 CV points, the simpler option wins) applies too.

# Step 16. Model A: the GAM

## The question

The GLM forces every variable into a shape we chose: bands for ages, hinges for BonusMalus. What if we let the data draw the curves themselves?

## What a GAM is

A **GAM** (generalised additive model) is a GLM in which each variable gets a smooth, flexible curve instead of a fixed shape. It is still **additive**: the price is still a base rate times one multiplier per variable, so it stays almost as easy to explain as the GLM. A penalty stops the curves from wiggling more than the data justify. The **edf** (effective degrees of freedom) says how much a curve bends: 1.0 is a straight line.

## What we did

We tuned it in stages, one choice at a time: the type of curve, how flexible it may be (k), how to treat brand and location, whether to add interaction surfaces, and Poisson against Negative Binomial. Every option was scored by cross-validation and the tie rule.

## What we found

![GAM against the GLM](outputs/figures/16_gam_vs_glm_shapes.png)

*How to read it: blue is the GAM's curve with its 95% band; orange is the GLM's multiplier for the same variable.*

- **The GAM kept every simple choice.** Brand stays B12 against the rest, Area stays a 1-to-5 scale, the family stays Poisson, and **no interaction surface helped**: each one made cross-validation worse.
- **It drew the GLM's shapes on its own.** Nobody told it where the BonusMalus hinges are, yet it found a rise from 50 to 65, a flat stretch to 90 and a climb after. Time on cover came out a straight line on the log scale, exactly the GLM's power curve. That is strong independent support for the Stage 1 choices.
- **Where it differs:** driver age bends inside the GLM's bands. From 18 to 23 the risk falls steeply (1.50 down to 0.77), and from 36 to 47 it rises (0.76 up to 1.03). The GLM averages each band.
- **Scores:** cross-validation **11.8 worse** than the GLM, test deviance **3.7 better**, Gini the same (0.187). Its prices are close to the GLM's: 65% of policies within 10%.

## The decision

The GAM is a fair challenger but not a better model: it spends 21 effective parameters to match what the GLM does with 14. Its value is as a **check**: it confirms the GLM's shapes were not forced on the data.

# Step 17. Model B: XGBoost

## The question

What does a model with no shape assumptions at all find?

## What XGBoost is

**XGBoost** builds hundreds of small decision trees, each one correcting the mistakes of the ones before ("gradient boosting"). A tree can combine several variables in one split path, so XGBoost finds **interactions** by itself. The price is interpretability: there is no rate table, only 294 trees.

## What we did

- **Random search:** 40 combinations of settings (tree depth, learning rate, subsampling, and so on), each scored by 10-fold cross-validation, with the number of trees set by early stopping.
- **Seed check:** XGBoost uses random subsamples, so the same settings give slightly different scores with a different random seed. We refitted the chosen settings with 5 seeds to see how big that noise is.

![XGBoost tuning](outputs/figures/17_xgb_tuning.png)

## What we found

- **Chosen:** trees of depth 6, learning rate 0.08, 294 trees.
- **Best scores of the three models:** cross-validation **43 better** than the GLM, test deviance **19 better** (3,794.2), Gini 0.191 against 0.187.
- **The seed noise is small:** across 5 seeds the CV score moves by about ±5, so the gain over the GLM (43) is real.
- **What it uses most:** BonusMalus, then time on cover, then driver age and density.
- **Its prices are quite different:** only 39% of policies are within 10% of the GLM's price, and 5% are more than 43% dearer.

# Step 18. Head-to-head: GLM, GAM and XGBoost

All three models, the same test policies, the same charts.

![Lift](outputs/figures/18_lift_overlay.png)

![Double lift](outputs/figures/18_double_lift.png)

*How to read the double lift: policies are sorted by how much dearer the challenger is than the GLM. In group 10, where the challenger is much dearer, the GLM's actual / expected is 1.41 (against the GAM) and 1.50 (against XGBoost): the GLM under-charges those policies, and the challengers are much nearer 1.0. At the cheap end (group 1) the GLM is slightly closer.*

| | GLM | GAM | XGBoost |
|---|---|---|---|
| CV deviance | 14,668.1 | 14,679.9 | **14,624.9** |
| Test deviance | 3,813.5 | 3,809.8 | **3,794.2** |
| Test Gini | 0.187 | 0.187 | **0.191** |
| Top 5% of policies, actual / predicted | 0.74 | 0.87 | **0.93** |
| Residual levels outside limits (of 93) | 3 | 4 | **1** |

**What it means.** XGBoost is the most accurate, and it fixes the open point from the Stage 1 memo: the riskiest 5% of policies, where the GLM over-predicts (0.74), is much better priced (0.93). But the gain in ranking is small (Gini 0.191 against 0.187). Most of XGBoost's advantage is in pricing **specific groups** better, not in ranking everyone better. That raises the obvious question: *which groups, and why?* That is step 19.

# Step 19. XAI: the hidden interaction hunt (Question A)

## The question

The course offered three explainability questions. We chose **Question A**: *what is the single most important interaction XGBoost has found that the GLM is missing or getting wrong, how strong is it, and how would we change the GLM to capture it?*

An **interaction** means the effect of one variable depends on another. For example: "a high BonusMalus matters more for young drivers than for old ones".

## The tools

| Tool | What it does, in plain words |
|---|---|
| **TreeSHAP interaction values** | Splits each XGBoost price into one piece per variable plus one piece per *pair* of variables. The average size of a pair's piece is its interaction strength. |
| **H-statistic** | A second opinion, built a different way: how much of a pair's joint effect can't be explained by the two variables separately. |
| **Partial dependence** | "Hold everything else as it is, change just this variable (or pair): how does the price move?" Draws the shape of an effect. |
| **Actual / expected on the GLM** | Checks the claims themselves, so the finding doesn't rest on XGBoost alone. |
| **Bootstrap refits** | Refit XGBoost on 5 resampled datasets: does the same answer come out? |
| **Cross-validated GLM candidates** | Add the term to the GLM and score it exactly like every Stage 1 change. |

## What we found

![Interaction ranking](outputs/figures/19d_interaction_ranking_all.png)

**The answer: BonusMalus × time on cover.** It is the strongest of all 36 pairs by both TreeSHAP and the H-statistic, and it stays at the top in 4 of 5 bootstrap refits (second in the other).

**What it means.** In step 10 we found that short policies claim more per day than long ones, and gave the GLM one curve for everybody: claims grow with time on cover to the power 0.77. XGBoost says the curve is **different for bonus and malus drivers**:

![Time-on-cover curves](outputs/figures/19d_time_on_cover_curves.png)

- At the **bonus floor** (BonusMalus 50), short policies claim well above pro rata: half a year carries about 64% of a full year's claims.
- **Malus drivers** claim close to pro rata: half a year carries about 51%.

**The claims say the same, without XGBoost:**

![Evidence](outputs/figures/19d_evidence_ae.png)

Full-year policies at the bonus floor claim **20% less** than the GLM expects (actual / expected 0.80); full-year malus policies claim **16% more** (1.16). Short policies show the opposite.

**Why this matters for prices.** The time-on-cover term is fitted but not charged: the tariff is a full-year price. Because the GLM has only one curve, the gap leaks into the charged BonusMalus multipliers: **the GLM under-charges malus drivers for a full year.**

## The proposed GLM change

One extra parameter: let the slope of BonusMalus from 50 to 65 change with time on cover. We tried the same idea with every rating factor; this one won by the tie rule.

- Cross-validation **23.1 better**, in 7 of 10 folds; full-year Gini 0.194 against 0.187.
- The BonusMalus 65 multiplier rises from **1.77 to 2.17** (XGBoost: 1.93). The rating plan keeps the same form: a base rate times one multiplier per factor.
- Prices move: bonus-floor drivers (61% of policies) get about 8% cheaper relative to the average, and drivers at BonusMalus 65 and above about 13% dearer. 68% of policies move less than 10%.

![BonusMalus multipliers](outputs/figures/19d_bm_multipliers.png)

**Two more checks (step 20).**

- **Bootstrap:** refitted 500 times on resampled data, the new coefficient is positive **every time**. The pattern is stable in the training data.
- **Hold-out test set:** the pattern shows up **in the same direction, but weakly**. Full-year bonus-floor policies: actual / expected 0.92 now, 0.99 with the change. Full-year malus policies: 1.22 now, 1.12 with the change. Neither gap is big enough to be sure it is not chance (both 95% limits include 1). It also does **not** fix the riskiest 5% (0.71) or the gap to XGBoost in the double lift (1.49 against 1.50 now). XGBoost's advantage there comes from other patterns.

**The decision.** The change is **documented as a proposal**, and the Stage 1 GLM is unchanged. The report recommends: **deploy the current GLM now**, and adopt the change at the next rate review **if a fresh year of data confirms it**, with a cap on how much any one price can move. The reason: the evidence in the training data is strong, the hold-out evidence is weak, and the change would make 21% of policies about 13% dearer. (Adopting it now, with caps, is a defensible alternative. The report says so.)

## The strongest pair of two rating factors: BonusMalus × driver age

Among pairs of *charged* factors, the strongest is BonusMalus × driver age: XGBoost charges young drivers less for a malus between 55 and 90, and more above 100. We checked it carefully because it is the natural "textbook" answer. It is **not** the answer to Question A:

- It is small: it moves only 2.7% of prices by more than 10%.
- Every GLM version of it makes cross-validation **worse** (+4.7 to +11.8), and even XGBoost's own pattern, copied into the GLM, gains only 1.0, which is a tie.

So it is real inside XGBoost but too weak in this data to earn a place in a rate table. This agrees with step 8, where the elastic net kept no interaction.

## A third challenger: IBLM

XGBoost is more accurate, but it throws away the rate table. **IBLM** (interpretable boosted linear model) asks whether we can have part of that gain while keeping the table: the price is **the GLM's price times a correction** from small XGBoost trees, and the correction is capped, so it can move the GLM's price at most 50% up or down.

- **Built carefully.** The trees start from the GLM's prediction and are fitted to the claim counts, so time on cover is handled exactly as in the GLM. In cross-validation the GLM is refitted on each fold first, so the correction is never scored on data it has seen. The cap (the "trim") was chosen by the same tie rule as everything else: the tightest cap within 5 CV points of the best. Only 0.4% of policies hit it.
- **Result.** It gets about two-thirds of XGBoost's cross-validated gain, ranks risk best of all four models (Gini 0.199), and has no rating-factor level outside its residual band. 55% of its prices stay within 10% of the GLM's (XGBoost: 39%).
- **What the correction changes.** Mostly vehicle age (older cars cheaper) and BonusMalus above 50 (about 13% dearer).
- **It finds the same interaction.** Its correction, fitted separately from XGBoost, also ranks BonusMalus × time on cover first.

So IBLM replaces XGBoost as the **challenger**: it is the easier next step from the GLM. It is still not deployed: its gain is small, and the correction is itself made of trees.

## The dashboard

The same app (same link) is called **Pricing with AI**. It shows the **final results only**: the four final models, with no work in progress. That is why the proposed GLM term is not on it; it is in the memo and the report.

- **EDA.** A short overview of the data (79,315 records, 2,985 claims, a claim frequency of about 8% a year; the charts use the 80% training part), then claim frequency by one or two risk factors, with likely ranges (pale bars have too few claims to stand alone), and a correlation map.
- **Modelling.** A Summary page (recommended model, challenger, most accurate; all four models on training and test data; why the GLM), then one page per model: three cards (distribution and link, size, actual vs predicted) and the relativities by rating factor.
- **Diagnostics.** For one model at a time: decile lift, loss ratio by decile, actual vs predicted by rating factor, and residuals.
- **Explainable AI.** Global: SHAP on training and on test policies, the 3D BonusMalus × driver age surface and the top interactions (tree models only; the GLM and the GAM have no interactions by design), and how claims build up over the year. Local: one test policy priced by every model, and each factor's contribution.

The app opens on a map of France with Provence-Alpes-Côte d'Azur highlighted. Clicking the region zooms into its six departments and then shows the dashboard. The map is drawn from IGN's open boundary data, grouped into the pre-2016 regions the data uses (`R/21_landing_map.R`).

# What comes next

The regulatory report (`report/Pricing_Report.pdf`, 14 pages, in the style of CAS Monograph 16) brings it together for the Board and the ACPR: data, the GLM with a worked price example, the challengers, the comparison, interpretability, the hold-out check of the proposal, stability, fairness, and the deployment recommendation (deploy the current GLM; revisit the new term at the next review; keep IBLM as the challenger). Then the video.
# Questions you may be asked, and short answers

**Why not just use the model with the best training score?**
Because training scores reward memorising. We judge only on data the model didn't learn from: CV folds for choices, the test set for the final verdict.

**Why Poisson if the Negative Binomial fits better?**
They give the same prices (within 1.5%). We correct Poisson's uncertainty for overdispersion instead, and Poisson works with the elastic net.

**Why are 24–35-year-olds the cheapest when young drivers are riskiest?**
Because BonusMalus already charges young drivers more. Their BonusMalus is high because they are new, not because they have claimed. The age multiplier corrects that.

**Why Area instead of density?**
They are 97% correlated. Area scored better and is easier to explain. Using both double-counts the same effect.

**Why hinges for BonusMalus rather than a spline?**
The hinges scored better in cross-validation, use fewer parameters, and can be written in a rate table as a rise, a flat stretch and a second rise.

**Why does the model under-predict the test set by 5%?**
The test set simply has a 5% higher claim rate than the training set. That is a property of the random split, not a model error.

**How do you know the improvements aren't overfitting?**
1. Every choice was made with cross-validation on fixed folds.
2. The one choice that looked good only because we had peeked (three brand groups) was caught with nested cross-validation and rejected.
3. The BonusMalus fix also improved the untouched test set.

**Why are there no interactions in your model?**
We offered all 21 pairs (94 columns) to an elastic net, and it kept none. Every interaction made predictions on unseen data worse. Adding all of them improved the training fit but worsened both the cross-validation and the test score, which is overfitting.

**What was your residual-driven fix?**
Residuals showed short policies claiming more per year than the exposure offset allows. We added a time-on-cover term (claims grow as exposure^0.77), fitted but not charged. The residual pattern disappeared, test deviance improved by 8.6, and the multipliers moved by at most 4%.

**Why did you reject a separate B11 brand group?**
It improved the cross-validation score but not the test score. We had chosen it after looking at the training residuals, so its apparent gain was partly selection.

**How reliable are your multipliers?**
We refitted the model 500 times on resampled data (bootstrap). The main factors keep their direction in every refit, and the ranges match the model's own. Only the young-driver (18–23) multiplier is clearly uncertain, because there are few young drivers.

**Which model is the most accurate?**
XGBoost: test deviance 3,794 against 3,814 for the GLM, and the best-calibrated top 5% of policies. But its ranking (Gini) is only slightly better, 0.191 against 0.187.

**Why not just deploy XGBoost?**
It has no rate table and its prices differ a lot from the GLM's (only 39% within 10%). Every price would need explaining policy by policy to customers and the regulator. Step 19 shows that its biggest advantage, BonusMalus × time on cover, can be written as one extra GLM parameter, though the test set confirms it only weakly so far.

**What did the GAM add?**
Independent confirmation. Without being told, it drew the same BonusMalus shape and time-on-cover curve as the GLM, and no interaction surface helped it.

**What interaction is the GLM missing?**
BonusMalus × time on cover: short policies at the bonus floor claim well above pro rata, while malus drivers claim close to pro rata. The GLM uses one curve for everyone, so it under-charges malus drivers for a full year. One extra GLM parameter captures it in training (CV 23 better). On the test set the effect points the same way but is not yet significant, so the report recommends retesting it on next year's data before adopting it.

**Why not adopt the new parameter straight away?**
Because the test set, the only data it was not chosen on, supports it only weakly (deviance 0.4 better; the key groups within their 95% limits). Yet it would make 21% of policies about 13% dearer. A price change that size should rest on evidence confirmed on new data. Adopting it now with caps is a defensible alternative.

**Why isn't BonusMalus × driver age the answer?**
It is XGBoost's strongest interaction between two charged factors, but it moves few prices, and every GLM version of it makes cross-validation worse.

**Why is IBLM the challenger and not XGBoost?**
IBLM keeps the GLM's rate table underneath and only corrects it, within a cap of ±50%. It gets about two-thirds of XGBoost's gain, ranks risk best (Gini 0.199) and moves far fewer prices. If the Board ever moves away from the plain GLM, IBLM is the smaller step.

**Then why not deploy IBLM now?**
Its gain over the GLM is small (Gini 0.199 against 0.187, test deviance 0.4% lower), and the correction is made of trees, so it cannot be filed as a table. Running it alongside the GLM shows whether its gain holds on new data.

**Why is the proposed GLM change not on the dashboard?**
The dashboard shows the final models. The proposal is not adopted yet, and showing it in some charts but not others would confuse more than help. It is in the report (§6.3-§6.4) and the memo (§14.3), with its full validation.

**Why does every model rank better on training data than on test data?**
Every model has seen its training data, so it fits it a little too well. The gap is widest for XGBoost (Gini 0.287 against 0.191) and narrowest for the GLM (0.231 against 0.187). That is why the comparison uses the test set.

**The loss ratio chart has no premium. What is it?**
The data has no premium column, and the brief puts severity out of scope. So it is the claim-count loss ratio: claims that happened ÷ claims the model predicted, which is the loss ratio you get when the premium is the model's own price. 100% means priced right.

**Why is the average policy 7.3% in Local XAI when the claim frequency is about 8%?**
The 8% counts claims against the time actually on cover, and short policies claim more per year. The 7.3% is the average price over a full year of cover, so that extra does not apply. The Local XAI hint says this.

**Do the models learn real patterns or just the training data?**
The SHAP picture on 1,000 test policies matches the one on 1,000 training policies: BonusMalus and time on cover at the top in every model, with almost the same typical effect.