#!/usr/bin/env Rscript
# Builds data/pj-training-sample.csv, the homework data for the session on
# policy evaluation: a random sample of 4,000 Chicago police officers followed
# for 72 months, January 2011 to December 2016, with the month each was first
# trained in procedural justice. One row is one officer in one month.
#
# Source: the data frame `pj_officer_level_balanced` shipped with the staggered
# package (no download). It has 7,785 officers and 560,520 rows, about 47 MB in
# memory, which is too large to ship as a CSV. Read
# ?staggered::pj_officer_level_balanced for the package's documentation.
#
# What this script does:
#   1. draws 4,000 of the 7,785 officers at random, with set.seed(816)
#   2. keeps every month of each officer drawn, so the file is a balanced panel
#   3. replaces the package's officer identifier with a new number, 1 to 4,000,
#      assigned in the order of the package's identifier
#   4. keeps six columns
#
#   officer        officer number in this file, 1 to 4,000
#   period         month of the observation, 1 to 72. Period 1 is January 2011.
#   first_trained  package help page: "Time period first exposed to treatment".
#                  13 to 72. Checked below: it is the period of the package's
#                  column `assigned`, and `assigned` is `assigned_exact` (help
#                  page: "Exact date of first training assignment") rounded to
#                  the nearest first of the month.
#   complaints     package help page: "Number of complaints (setlled and sustained)"
#   sustained      package help page: "Number of sustained complaints"
#   force          package help page: "Number of times force was used"
#
# The homework page says how it reads `complaints` and `sustained`, which is
# not how the help page labels them, and why.
#
# Left out: the calendar month (period carries it), the dates of assignment,
# appointment, and resignation, and the year of birth.
#
# The estimates from this file are not the estimates from all 7,785 officers.
# So that the homework key can show both without the staggered package, this
# script also computes the main estimates from all 7,785 officers and writes
# them to data-raw/pj-training/full-data-estimates.csv. data-raw is the private
# folder (synced by iCloud, not in git). That step takes about three minutes,
# so it runs only when the file is absent or when asked for:
#
#   Rscript R/build-pj-training-data.R --full-estimates
#
# Run from the site folder:  Rscript R/build-pj-training-data.R

suppressPackageStartupMessages(library(tidyverse))

if (!requireNamespace("staggered", quietly = TRUE)) {
  stop("This script reads its data from the staggered package, which is not installed.")
}

root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = getwd())
out_file <- file.path(root, "data", "pj-training-sample.csv")
est_dir <- file.path(root, "data-raw", "pj-training")
est_file <- file.path(est_dir, "full-data-estimates.csv")
full_estimates <- "--full-estimates" %in% commandArgs(trailingOnly = TRUE) || !file.exists(est_file)
n_sample <- 4000

full <- as_tibble(staggered::pj_officer_level_balanced)

# ---- Checks on the package data ----------------------------------------------

stopifnot(
  nrow(full) == 560520,
  n_distinct(full$uid) == 7785,
  all(count(full, uid)$n == 72),
  all(sort(unique(full$period)) == 1:72),
  # period 1 is January 2011 and period 72 is December 2016
  all(full$month[full$period == 1] == as.Date("2011-01-01")),
  all(full$month[full$period == 72] == as.Date("2016-12-01")),
  # the first training period does not change within an officer, and no officer is never trained
  all(summarize(full, k = n_distinct(first_trained), .by = uid)$k == 1),
  !anyNA(full$first_trained), min(full$first_trained) == 13, max(full$first_trained) == 72,
  # first_trained is the period of `assigned`, and `assigned` is `assigned_exact`
  # rounded to the nearest first of the month
  all(full$first_trained == (year(full$assigned) - 2011) * 12 + month(full$assigned)),
  all(full$assigned == round_date(full$assigned_exact, "month")),
  !anyNA(full$complaints), !anyNA(full$sustained), !anyNA(full$force)
)

# ---- The sample -----------------------------------------------------------------

set.seed(816)
ids <- sort(unique(full$uid))
drawn <- sort(sample(ids, n_sample))

pj <- full |>
  filter(uid %in% drawn) |>
  transmute(
    officer = match(uid, drawn),
    period = as.integer(period),
    first_trained = as.integer(first_trained),
    complaints = as.integer(complaints),
    sustained = as.integer(sustained),
    force = as.integer(force)
  ) |>
  arrange(officer, period)

stopifnot(
  nrow(pj) == n_sample * 72,
  n_distinct(pj$officer) == n_sample,
  all(count(pj, officer)$n == 72),
  !anyNA(pj)
)

# ---- What the sample keeps and what it changes ---------------------------------

compare <- function(d, label) {
  d |>
    summarize(
      officers = n_distinct(pick(1)[[1]]),
      cohorts = n_distinct(first_trained),
      complaints = mean(complaints), sustained = mean(sustained), force = mean(force)
    ) |>
    mutate(data = label, .before = 1)
}
message("Means per officer-month:")
print(as.data.frame(bind_rows(compare(select(full, uid, first_trained, complaints, sustained, force), "all officers"), compare(pj, "sample"))))

rounded_up <- full |> distinct(uid, assigned, assigned_exact) |> summarize(share = mean(assigned > assigned_exact)) |> pull(share)
message("Officers whose month of first training is the month after the exact date: ", round(100 * rounded_up, 1), " percent")

write_csv(pj, out_file)
message("Wrote ", out_file, " (", round(file.size(out_file) / 1e6, 2), " MB)")

# ---- The same estimates from all 7,785 officers (private, for the key) -----------

if (full_estimates) {
  for (pkg in c("did", "fixest")) {
    if (!requireNamespace(pkg, quietly = TRUE)) stop("The full-data estimates need the ", pkg, " package.")
  }
  message("Computing the estimates from all 7,785 officers. This takes about three minutes.")
  est_data <- full |>
    transmute(officer = uid, period, first_trained, complaints, force, trained = as.integer(period >= first_trained)) |>
    as.data.frame()

  estimates_for <- function(outcome) {
    means <- tapply(est_data[[outcome]], est_data$trained, mean)
    twfe <- fixest::feols(as.formula(paste(outcome, "~ trained | officer + period")), data = est_data, cluster = ~officer)
    cs <- function(anticipation) {
      set.seed(816)
      fit <- suppressWarnings(did::att_gt(
        yname = outcome, tname = "period", idname = "officer", gname = "first_trained",
        data = est_data, control_group = "notyettreated", anticipation = anticipation
      ))
      set.seed(816)
      simple <- suppressWarnings(did::aggte(fit, type = "simple"))
      c(simple$overall.att, simple$overall.se)
    }
    cs0 <- cs(0)
    cs1 <- cs(1)
    tibble(
      outcome = outcome,
      estimator = c("mean_not_yet_trained", "mean_trained", "twfe", "cs_simple", "cs_simple_anticipation_1"),
      estimate = c(means[["0"]], means[["1"]], unname(coef(twfe)), cs0[1], cs1[1]),
      std_error = c(NA, NA, unname(fixest::se(twfe)), cs0[2], cs1[2])
    )
  }
  estimates <- bind_rows(estimates_for("force"), estimates_for("complaints")) |>
    mutate(officers = n_distinct(est_data$officer), .before = 1)
  print(as.data.frame(estimates))

  dir.create(est_dir, recursive = TRUE, showWarnings = FALSE)
  write_csv(estimates, est_file)
  message("Wrote ", est_file)
}
