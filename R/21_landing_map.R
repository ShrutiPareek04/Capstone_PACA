# 21_landing_map.R - draws the France map for the dashboard's landing page (dashboard/www/france_map.svg).
# Boundaries: IGN Admin Express COG 2018, simplified to GeoJSON by github.com/gregoiredavid/france-geojson
# (Licence Ouverte / Etalab). Downloaded once into data/external/ (not in the repository).
# Departments are grouped into the 22 pre-2016 regions that freMTPL2 uses (R11 ... R94);
# Provence-Alpes-Côte d'Azur (R93) is the study region and is drawn highlighted.
# The map is static: run this script once; it uses no data or model output.
suppressPackageStartupMessages(library(jsonlite))

SRC_URL <- "https://raw.githubusercontent.com/gregoiredavid/france-geojson/master/departements-version-simplifiee.geojson"
SRC <- "data/external/departements-version-simplifiee.geojson"
OUT <- "dashboard/www/france_map.svg"
STUDY <- "R93"
if (!file.exists(SRC)) {
  dir.create(dirname(SRC), recursive = TRUE, showWarnings = FALSE)
  download.file(SRC_URL, SRC, mode = "wb")
}

# Pre-2016 regions (codes as in freMTPL2) and their departments
REGIONS <- list(
  R11 = list("Île-de-France", c("75", "77", "78", "91", "92", "93", "94", "95")),
  R21 = list("Champagne-Ardenne", c("08", "10", "51", "52")),
  R22 = list("Picardie", c("02", "60", "80")),
  R23 = list("Haute-Normandie", c("27", "76")),
  R24 = list("Centre", c("18", "28", "36", "37", "41", "45")),
  R25 = list("Basse-Normandie", c("14", "50", "61")),
  R26 = list("Bourgogne", c("21", "58", "71", "89")),
  R31 = list("Nord-Pas-de-Calais", c("59", "62")),
  R41 = list("Lorraine", c("54", "55", "57", "88")),
  R42 = list("Alsace", c("67", "68")),
  R43 = list("Franche-Comté", c("25", "39", "70", "90")),
  R52 = list("Pays de la Loire", c("44", "49", "53", "72", "85")),
  R53 = list("Bretagne", c("22", "29", "35", "56")),
  R54 = list("Poitou-Charentes", c("16", "17", "79", "86")),
  R72 = list("Aquitaine", c("24", "33", "40", "47", "64")),
  R73 = list("Midi-Pyrénées", c("09", "12", "31", "32", "46", "65", "81", "82")),
  R74 = list("Limousin", c("19", "23", "87")),
  R82 = list("Rhône-Alpes", c("01", "07", "26", "38", "42", "69", "73", "74")),
  R83 = list("Auvergne", c("03", "15", "43", "63")),
  R91 = list("Languedoc-Roussillon", c("11", "30", "34", "48", "66")),
  R93 = list("Provence-Alpes-Côte d'Azur", c("04", "05", "06", "13", "83", "84")),
  R94 = list("Corse", c("2A", "2B")))
dept_region <- unlist(lapply(names(REGIONS), function(r) setNames(rep(r, length(REGIONS[[r]][[2]])), REGIONS[[r]][[2]])))
# Labels shown once the map has zoomed into the study region (line breaks keep long names compact)
STUDY_LABELS <- c("04" = "Alpes-de-|Haute-Provence", "05" = "Hautes-|Alpes", "06" = "Alpes-|Maritimes",
                  "13" = "Bouches-|du-Rhône", "83" = "Var", "84" = "Vaucluse")

# Lambert conformal conic (standard parallels 44N and 49N, centred on 3E), as in the official Lambert-93 map of France
lambert <- function(lon, lat) {
  r <- pi / 180; p1 <- 44 * r; p2 <- 49 * r; p0 <- 46.5 * r; l0 <- 3 * r
  n <- log(cos(p1) / cos(p2)) / log(tan(pi / 4 + p2 / 2) / tan(pi / 4 + p1 / 2))
  F <- cos(p1) * tan(pi / 4 + p1 / 2)^n / n
  rho <- F / tan(pi / 4 + lat * r / 2)^n; rho0 <- F / tan(pi / 4 + p0 / 2)^n
  cbind(rho * sin(n * (lon * r - l0)), rho0 - rho * cos(n * (lon * r - l0)))
}

geo <- fromJSON(SRC, simplifyVector = FALSE)$features
rings_of <- function(g) {
  polys <- if (g$type == "Polygon") list(g$coordinates) else g$coordinates
  unlist(lapply(polys, function(p) lapply(p, function(ring) lambert(sapply(ring, `[[`, 1), sapply(ring, `[[`, 2)))), recursive = FALSE)
}
depts <- lapply(geo, function(f) list(code = f$properties$code, name = f$properties$nom, rings = rings_of(f$geometry)))
stopifnot(length(depts) == 96, all(vapply(depts, function(d) d$code, "") %in% names(dept_region)))

# Scale to a 1000-unit-wide drawing, y pointing down
all_xy <- do.call(rbind, unlist(lapply(depts, `[[`, "rings"), recursive = FALSE))
x0 <- min(all_xy[, 1]); y1 <- max(all_xy[, 2]); k <- 1000 / diff(range(all_xy[, 1]))
for (i in seq_along(depts)) depts[[i]]$rings <- lapply(depts[[i]]$rings, function(m) {
  m <- round(cbind((m[, 1] - x0) * k, (y1 - m[, 2]) * k), 1)
  m[c(TRUE, rowSums(abs(diff(m))) > 0), , drop = FALSE]                 # drop points that coincide after rounding
})
ring_area <- function(m) { x <- m[, 1]; y <- m[, 2]; j <- c(2:nrow(m), 1); sum(x * y[j] - x[j] * y) / 2 }
ring_centroid <- function(m) {
  x <- m[, 1]; y <- m[, 2]; j <- c(2:nrow(m), 1); cr <- x * y[j] - x[j] * y; a <- sum(cr) / 2
  c(sum((x + x[j]) * cr) / (6 * a), sum((y + y[j]) * cr) / (6 * a))
}
for (i in seq_along(depts)) {
  r <- Filter(function(m) nrow(m) >= 4, depts[[i]]$rings); depts[[i]]$rings <- r
  big <- r[[which.max(vapply(r, function(m) abs(ring_area(m)), 0))]]
  depts[[i]]$centroid <- ring_centroid(big); depts[[i]]$area <- sum(vapply(r, function(m) abs(ring_area(m)), 0))
  depts[[i]]$region <- dept_region[[depts[[i]]$code]]
}
path_d <- function(rings) paste(vapply(rings, function(m)
  paste0("M", m[1, 1], " ", m[1, 2], "L", paste(m[-1, 1], m[-1, 2], collapse = " "), "Z"), ""), collapse = "")

# Shades: neighbouring regions get different blues (greedy colouring on shared border points)
keys <- lapply(split(depts, vapply(depts, `[[`, "", "region")), function(ds)
  unique(unlist(lapply(ds, function(d) unlist(lapply(d$rings, function(m) paste(m[, 1], m[, 2])))))))
others <- setdiff(names(REGIONS), STUDY)
adj <- sapply(others, function(a) sapply(others, function(b) a != b && length(intersect(keys[[a]], keys[[b]])) >= 2))
BLUES <- c("#ecdfea", "#d9c1d5", "#c2a0bd", "#a77ca1")   # plum shades (dashboard palette)
shade <- setNames(rep(NA_character_, length(others)), others); used <- setNames(rep(0, length(BLUES)), BLUES)
for (r in others[order(-colSums(adj))]) {
  free <- setdiff(BLUES, shade[adj[, r]])
  pick <- free[which.min(used[free])]; shade[r] <- pick; used[pick] <- used[pick] + 1
}

# Region order for the entrance animation: west to east, the study region last
reg_cent <- sapply(names(REGIONS), function(r) {
  ds <- Filter(function(d) d$region == r, depts); w <- vapply(ds, `[[`, 0, "area")
  colSums(do.call(rbind, lapply(ds, `[[`, "centroid")) * w) / sum(w)
})
ord <- names(sort(reg_cent[1, others] + 0.35 * reg_cent[2, others]))
delay <- setNames(c(seq(0, by = 0.05, length.out = length(ord)), 0.05 * length(ord) + 0.25), c(ord, STUDY))

esc <- function(s) gsub("'", "&#39;", gsub("&", "&amp;", s, fixed = TRUE), fixed = TRUE)
bbox_of <- function(ds) { m <- do.call(rbind, unlist(lapply(ds, `[[`, "rings"), recursive = FALSE)); c(min(m[, 1]), min(m[, 2]), max(m[, 1]), max(m[, 2])) }
fr <- bbox_of(depts); st_depts <- Filter(function(d) d$region == STUDY, depts); st <- bbox_of(st_depts)
st_c <- reg_cent[, STUDY]
fmt <- function(v) paste(round(v, 1), collapse = " ")

region_g <- vapply(c(ord, STUDY), function(r) {
  ds <- Filter(function(d) d$region == r, depts); is_st <- r == STUDY
  paths <- vapply(ds, function(d) sprintf("<path class='dept' data-name='%s' d='%s'%s/>", esc(d$name), path_d(d$rings),
                                          if (is_st) "" else sprintf(" fill='%s'", shade[[r]])), "")
  attrs <- if (is_st) sprintf(" tabindex='0' role='button' aria-label='%s: open the dashboard'", esc(REGIONS[[r]][[1]])) else ""
  sprintf("<g class='region%s' data-region='%s' data-name='%s' style='--d:%.2fs'%s>%s</g>",
          if (is_st) " sel" else "", r, esc(REGIONS[[r]][[1]]), delay[[r]], attrs, paste(paths, collapse = ""))
}, "")

labels <- vapply(st_depts, function(d) {
  parts <- strsplit(STUDY_LABELS[[d$code]], "|", fixed = TRUE)[[1]]; n <- length(parts)
  tsp <- paste(sprintf("<tspan x='%.1f' dy='%s'>%s</tspan>", d$centroid[1], c(sprintf("%.2fem", -(n - 1) * 0.55), rep("1.1em", n - 1)), esc(parts)), collapse = "")
  sprintf("<text class='lp-lab' x='%.1f' y='%.1f'>%s</text>", d$centroid[1], d$centroid[2] + 2, tsp)
}, "")

callout_y <- st[4] + 34
svg <- c(
  sprintf("<svg id='fr-map' xmlns='http://www.w3.org/2000/svg' viewBox='%s' data-france='%s' data-zoom='%s' role='img' aria-label='Map of France by region, with Provence-Alpes-Côte d&#39;Azur highlighted'>",
          fmt(c(fr[1], fr[2], fr[3] - fr[1], fr[4] - fr[2])), fmt(c(fr[1], fr[2], fr[3] - fr[1], fr[4] - fr[2])), fmt(c(st[1], st[2], st[3] - st[1], st[4] - st[2]))),
  "<g class='regions'>", region_g, "</g>",
  sprintf("<circle class='lp-ring' cx='%.1f' cy='%.1f' r='46'/>", st_c[1], st_c[2]),
  sprintf("<g class='lp-callout'><line x1='%.1f' y1='%.1f' x2='%.1f' y2='%.1f'/><text x='%.1f' y='%.1f'>Provence-Alpes-Côte d&#39;Azur</text><text class='lp-callout-sub' x='%.1f' y='%.1f'>Click to explore</text></g>",
          st_c[1], st[4] - 4, st_c[1], callout_y - 16, st_c[1], callout_y, st_c[1], callout_y + 19),
  "<g class='lp-labs'>", labels, "</g>",
  "</svg>")
writeLines(enc2utf8(paste(svg, collapse = "\n")), con <- file(OUT, encoding = "UTF-8")); close(con)
cat(sprintf("%s: %.0f KB, %d departments, %d regions\n", OUT, file.size(OUT) / 1024, length(depts), length(REGIONS)))
print(table(shade))
