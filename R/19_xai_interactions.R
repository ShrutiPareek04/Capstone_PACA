# 19_xai_interactions.R - XAI Question A, part 1: which interaction has XGBoost found that the GLM does not have?
# The GLM has no interactions (step 8: the elastic net kept none), so any material interaction in XGBoost is "missing" from it.
# Two independent measures, both on the log scale, where the GLM's multipliers add up:
#  1. TreeSHAP interaction values (exact for trees): each prediction split into main effects and pairwise interaction effects.
#     Strength of a pair = average absolute size of its interaction effect across policies.
#  2. Friedman's H-statistic, from partial dependence: the share of the pair's joint effect that is not the sum of its two
#     main effects (H), and the same thing in absolute terms (H_abs, on the log scale, so 0.05 is roughly a 5% price effect).
# Then for the strongest pairs: the pure interaction surface on a 2D grid, and how many policies it moves materially.
source("R/00_helpers.R"); source("R/00_xgb_features.R")
train <- readRDS(file.path(DIR_DATA, "train.rds")); test <- readRDS(file.path(DIR_DATA, "test.rds"))
xgb <- xgb.load(file.path(DIR_DATA, "xgb_final.model")); xgb.parameters(xgb) <- list(nthread = 4)
cols <- colnames(x_matrix(train[1:2, ])); grp <- xgb_groups(cols); G <- unique(grp)
RATING <- setdiff(G, "LogExp")   # time on cover is fitted but not charged, so its interactions are not tariff interactions

### 1. TreeSHAP interaction values on a sample of training policies (actual cover) ----
set.seed(SEED); idx <- sample(nrow(train), 8000)
phi <- predict(xgb, dmat(train[idx, ]), predinteraction = TRUE)          # n x (p+1) x (p+1), last = bias
A <- sapply(G, function(g) c(as.numeric(grp == g), 0))                    # columns -> feature groups (bias dropped)
phig <- array(0, c(length(idx), length(G), length(G)), dimnames = list(NULL, G, G))
for (i in seq_along(idx)) phig[i, , ] <- t(A) %*% phi[i, , ] %*% A
pairs <- t(combn(G, 2)); colnames(pairs) <- c("a", "b")
shap_pairs <- as_tibble(pairs) %>% mutate(
  mean_abs_interaction = map2_dbl(a, b, ~mean(abs(phig[, .x, .y] + phig[, .y, .x]))),
  p90_abs_interaction = map2_dbl(a, b, ~unname(quantile(abs(phig[, .x, .y] + phig[, .y, .x]), 0.9))))
shap_main <- tibble(feature = G, mean_abs_main = map_dbl(G, ~mean(abs(phig[, .x, .x]))),
                    mean_abs_total = map_dbl(G, ~mean(abs(rowSums(phig[, .x, ])))))
interaction_share <- sum(abs(apply(phig, 1, function(m) sum(m) - sum(diag(m))))) / sum(abs(apply(phig, 1, sum)))

### 2. Friedman's H-statistic (full-year prices, log scale), 300 background policies ----
set.seed(SEED + 1); bg <- train[sample(nrow(train), 300), ]; Xb <- x_matrix(bg, full_year = TRUE); n <- nrow(Xb)
f_margin <- function(X) predict(xgb, xgb.DMatrix(X), outputmargin = TRUE)
pd_at_points <- function(groups) {               # partial dependence of the given groups, evaluated at each background policy's own values
  big <- Xb[rep(1:n, times = n), ]; who <- rep(1:n, each = n)
  for (g in groups) for (cc in which(grp == g)) big[, cc] <- Xb[who, cc]
  v <- tapply(f_margin(big), who, mean); v - mean(v)
}
pd1 <- map(setNames(RATING, RATING), pd_at_points)
h_stats <- as_tibble(t(combn(RATING, 2))) %>% setNames(c("a", "b")) %>% mutate(stats = map2(a, b, function(x, y) {
  pj <- pd_at_points(c(x, y)); d <- pj - pd1[[x]] - pd1[[y]]
  tibble(H = sqrt(sum(d^2) / sum(pj^2)), H_abs = sqrt(mean(d^2)))
})) %>% unnest(stats)

### Combine and rank ----
same_info <- function(a, b) (a == "AreaInt" & b == "LogDensity") | (a == "LogDensity" & b == "AreaInt")
ranking <- shap_pairs %>% left_join(h_stats, by = c("a", "b")) %>%
  mutate(pair = paste(GROUP_LABELS[a], "×", GROUP_LABELS[b]), involves_time_on_cover = a == "LogExp" | b == "LogExp", same_information = same_info(a, b),
         candidate = !involves_time_on_cover & !same_information) %>%
  arrange(desc(mean_abs_interaction)) %>% mutate(rank_shap = row_number()) %>% arrange(desc(H_abs)) %>% mutate(rank_h = ifelse(is.na(H_abs), NA, row_number())) %>%
  arrange(rank_shap)
save_tab("19_interaction_ranking", ranking)
save_tab("19_shap_main_effects", shap_main %>% mutate(label = GROUP_LABELS[feature]))
save_tab("19_interaction_share", tibble(share_of_log_prediction_from_interactions = interaction_share))
top <- ranking %>% filter(candidate) %>% dplyr::slice(1:3)

### Ranking chart ----
rk <- ranking %>% filter(candidate) %>% dplyr::slice(1:10) %>% mutate(pair = fct_reorder(pair, mean_abs_interaction))
p <- ggplot(rk, aes(mean_abs_interaction, pair)) + geom_col(fill = COL$orange, width = 0.65) +
  geom_text(aes(label = sprintf("H = %.2f", H)), hjust = -0.1, size = 3, colour = COL$ink2) + scale_x_continuous(expand = expansion(c(0, 0.25))) +
  labs(title = "Interaction strength in XGBoost, top 10 rating-factor pairs", subtitle = "Bar: average size of the TreeSHAP interaction effect (log scale; 0.01 is about 1%). Label: Friedman's H",
       x = "Mean |TreeSHAP interaction|", y = NULL, caption = "8,000 training policies (SHAP); 300 for H. Pairs with time on cover, and Area × density (the same information), shown in the table only.")
save_fig("19_interaction_ranking", p, w = 9, h = 5)

### 3. Pure interaction surface for the top 3 pairs: PD(a, b) - PD(a) - PD(b), as a multiplier ----
grid_for <- function(g) switch(g, BonusMalus = seq(50, 125, 5), DrivAge = seq(18, 90, 3), VehAge = 0:20, VehPower = 4:12, AreaInt = 1:5,
  LogDensity = log(c(10, 30, 100, 300, 1000, 3000, 10000, 25000)), FuelRegular = 0:1, Brand = xgb_brands())
set_group <- function(X, g, v) { if (g == "Brand") { X[, grp == "Brand"] <- 0; X[, paste0("Brand", v)] <- 1 } else X[, g] <- v; X }
pd_grid <- function(g, values) sapply(values, function(v) mean(f_margin(set_group(Xb, g, v))))
surface <- function(a, b) {
  va <- grid_for(a); vb <- grid_for(b); pa <- pd_grid(a, va); pb <- pd_grid(b, vb)
  joint <- outer(seq_along(va), seq_along(vb), Vectorize(function(i, j) mean(f_margin(set_group(set_group(Xb, a, va[i]), b, vb[j])))))
  inter <- joint - outer(pa, pb, `+`); inter <- inter - mean(inter) + 0
  expand_grid(i = seq_along(va), j = seq_along(vb)) %>% mutate(a = a, b = b, a_value = as.character(va[i]), b_value = as.character(vb[j]),
    a_num = suppressWarnings(as.numeric(va[i])), b_num = suppressWarnings(as.numeric(vb[j])), interaction = inter[cbind(i, j)], multiplier = exp(interaction))
}
surf <- map2_dfr(top$a, top$b, surface)
save_tab("19_interaction_surfaces", surf)

### 4. Materiality: how much does each top pair move individual test policies' full-year prices? ----
phit <- predict(xgb, dmat(test, full_year = TRUE), predinteraction = TRUE)
material <- map2_dfr(top$a, top$b, function(a, b) {
  ia <- which(grp == a); ib <- which(grp == b); v <- apply(phit, 1, function(m) sum(m[ia, ib]) + sum(m[ib, ia]))
  tibble(pair = paste(GROUP_LABELS[a], "×", GROUP_LABELS[b]), a, b, share_moved_over_5pct = mean(abs(exp(v) - 1) > 0.05),
         share_moved_over_10pct = mean(abs(exp(v) - 1) > 0.10), p5_pct = 100 * (exp(quantile(v, 0.05)) - 1), p95_pct = 100 * (exp(quantile(v, 0.95)) - 1))
})
save_tab("19_interaction_materiality", material)
saveRDS(list(top = top, interaction_share = interaction_share), file.path(DIR_DATA, "xai_interactions.rds"))

print(ranking %>% select(pair, mean_abs_interaction, H, H_abs, rank_shap, rank_h, candidate) %>% head(15), width = 200)
cat(sprintf("\nShare of the log prediction that comes from interactions: %.1f%%\n", 100 * interaction_share)); print(material, width = 200)
