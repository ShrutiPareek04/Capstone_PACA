# Video outline: 3–5 minute screen recording

**Target: about 4 minutes 20 seconds** (roughly 600 spoken words). The brief asks for one EDA tab, both ML model tabs and one XAI deep-dive.

**Before recording**

- Open <https://shrutipareek42000.shinyapps.io/paca-claim-frequency/> and wait for it to load fully. The free tier sleeps, so open it a minute early, then reload it so the map intro plays from the start when you begin recording.
- Close other tabs. Zoom the browser to 90% so whole cards fit on screen.
- Make sure no token, password or email is visible anywhere on screen: no RStudio console, no shinyapps.io account page.
- Hover over chart points as you speak; the tooltips show the numbers.

---

## 0:00–0:25 Opening on the map

> "This is Pricing with AI, my claim-frequency dashboard for Provence-Alpes-Côte d'Azur, built on the freMTPL2 data: 79,000 policy records and about 3,000 claims."

Click the region; the map zooms in and the dashboard opens (about 4 seconds). Keep talking:

> "Stage 1 built an interpretable GLM. Stage 2 asks how much accuracy that costs, by challenging it with a GAM, XGBoost and IBLM, and then uses explainability to see what the GLM is missing. The tabs follow that story: EDA, Modelling, Diagnostics and Explainable AI."

## 0:25–1:05 EDA tab

The EDA tab opens with **The data** (one short card) above **Claim frequency by risk factor**, with **BonusMalus** selected. No need to read the card aloud; the opening already gave the numbers.

> "BonusMalus is the strongest factor. Claims stay fairly level from 60 to 90 and then climb steeply, and most of the portfolio sits at the bonus floor of 50. That shape is why the GLM uses a piecewise line with bends at 65 and 90."

In **Variables**, add **Years on cover** (BonusMalus stays).

> "Now the two together. For the best record, very short policies claim more than twice as often per year as full-year ones; at BonusMalus 91 and above the two claim about as often. Keep that in mind: the Explainable AI tab comes back to it."

## 1:05–1:35 Modelling → Summary

Click **Modelling**. The **Summary** page opens: point at the three cards, then at the table.

> "Four models on the same folds and the same test set. The GLM is the recommendation; on the test data it is within half a percent of the most accurate model, with 14 parameters in a rate table. XGBoost is the most accurate by a small margin; IBLM, the GLM plus a capped correction, ranks risk best and is the challenger."

## 1:35–2:05 Modelling → GAM (Model A)

Pick **GAM** in the model switch; **Relativities** shows **BonusMalus**.

> "Model A is a GAM. It keeps the GLM's one-effect-per-factor form but lets each curve bend freely. Without being told, it found the same BonusMalus shape: a rise to 65, flat to 90, then a climb. So the GAM's value is confirmation: the GLM's shapes are right, and it gains nothing on the test data."

## 2:05–2:45 Modelling → XGBoost (Model B)

Pick **XGBoost**; point at the **Size** card, then at **Relativities**.

> "Model B is XGBoost: 294 trees of depth 6, tuned with a 40-configuration random search on the same ten folds. It finds the same three-part shape, only jagged, as trees are, and the GLM's curve sits inside its band. Its gain is real but small, and the cost is that there is no rate table: 61% of its prices would move more than 10% from the GLM's."

## 2:45–3:55 Explainable AI: Question A, the hidden interaction (deep-dive)

Click **Explainable AI** (Global). In the **Model** switch pick **XGBoost**. Point at the SHAP pair briefly.

> "SHAP shows what drives each model: BonusMalus and time on cover at the top in all four, and the picture on unseen test policies matches training, so the models learned real patterns."

Scroll to **Top interactions**.

> "Question A: what does XGBoost use that the GLM misses? Its strongest interaction is BonusMalus times time on cover, about twice its next pair. It comes first by a second method and in four of five refits, and IBLM, fitted separately, also puts it first."

Point at the **3D interaction** next to it and turn it once.

> "Here you can see trees combining factors: the BonusMalus curve changes shape with age. In the GLM it is one shape at every age."

Scroll to **Claims over the year**.

> "This is what the interaction means. The GLM gives everyone one curve: 59% of a year's claims by month six. The trees give the best record about two-thirds and weaker records just over half. And the actual claims side with the trees: on a full year, best-record drivers claim 20% less than the GLM expects, weaker records 16% more."

Say, without changing screen:

> "In the report I propose one extra GLM parameter for this: it improves cross-validation by 23 in seven of ten folds, but on the test set it is only directional, so it waits for next year's data."

## 3:55–4:20 Close: the recommendation

> "So my recommendation is: deploy the current GLM; run IBLM alongside it as the challenger, because it keeps the GLM's rate table underneath; and retest the one-parameter term on fresh data before adopting it. Code, memo and report are on GitHub. Thank you."

---

**If you are running long**, cut the Summary page and the 3D chart (saves about 35 seconds). **If you have time**, open **Explainable AI → Local**, pick **7. Where XGBoost and the GLM disagree most**: the GLM predicts 3.5% a year, XGBoost 12.9%, and IBLM 5.2%, because its correction is capped. Or open **Diagnostics** with the GLM: every decile's loss ratio is within the range chance allows.
