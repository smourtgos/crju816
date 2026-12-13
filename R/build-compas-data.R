#!/usr/bin/env Rscript
# Builds the data files for the session on predictive models:
#
#   data/compas-broward.csv          7,214 people scored with COMPAS in Broward County,
#                                    Florida, in 2013 and 2014, with the "Risk of
#                                    Recidivism" score and ProPublica's two-year outcome
#   data/compas-broward-violent.csv  4,743 people from the same county and years, with
#                                    the "Risk of Violence" score and ProPublica's
#                                    two-year violent outcome
#
# Source: ProPublica's repository for the story "Machine Bias",
# github.com/propublica/compas-analysis. Two files, taken at the repository's
# latest commit (bafff5da3f2e45eca6c2d5055faad269defd135a, dated June 13, 2017):
#
#   compas-scores-two-years.csv
#   compas-scores-two-years-violent.csv
#
# They were downloaded on November 14, 2026 with plain GET requests (no account,
# no token, no personal information) from the URLs built below. The repository's
# README was saved with them. The methodology is "How We Analyzed the COMPAS
# Recidivism Algorithm" (Larson, Mattu, Kirchner, and Angwin, ProPublica,
# May 23, 2016), and the analysis notebook is "Compas Analysis.ipynb" in the
# same repository. What the lab and homework pages say about these files comes
# from those two documents and from the files themselves.
#
# THE RAW FILES HOLD THE NAMES AND DATES OF BIRTH OF REAL PEOPLE. This script
# keeps none of that. It drops the name columns, the date of birth, the id,
# every case number, every date, and every charge description. It keeps the
# year of the COMPAS screening and nothing finer. It also puts the rows in a
# random order, so that a row's position does not point back to the raw file.
#
# Raw files are read from data-raw/compas/ (gitignored) and reused on every
# run. To download them again from the pinned commit:
#
#   Rscript R/build-compas-data.R --refresh
#
# The commit is pinned, so a refresh should return the same bytes. The script
# stops if the files are not what it expects.
#
# Run from the site folder:  Rscript R/build-compas-data.R

suppressPackageStartupMessages(library(tidyverse))

root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = getwd())
raw_dir <- file.path(root, "data-raw", "compas")
out_dir <- file.path(root, "data")
refresh <- "--refresh" %in% commandArgs(trailingOnly = TRUE)

commit <- "bafff5da3f2e45eca6c2d5055faad269defd135a"
source_url <- paste0("https://raw.githubusercontent.com/propublica/compas-analysis/", commit, "/")
raw_files <- c(
  general = "compas-scores-two-years.csv",
  violent = "compas-scores-two-years-violent.csv",
  readme = "README"
)

# ---- Download (only with --refresh, or when a raw file is absent) -----------

dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
for (f in raw_files) {
  path <- file.path(raw_dir, f)
  if (file.exists(path) && !refresh) next
  message("GET ", source_url, f)
  download.file(paste0(source_url, f), path, mode = "wb", quiet = TRUE)
}

# ---- Read ---------------------------------------------------------------------

# Two column names appear twice in the general file (decile_score, priors_count)
# and three in the violent file (the same two and two_year_recid). read.csv()
# renames the second copy with ".1". The checks below confirm that each copy is
# identical to the first, so the second is dropped.
general_raw <- read.csv(file.path(raw_dir, raw_files[["general"]]), check.names = TRUE)
violent_raw <- read.csv(file.path(raw_dir, raw_files[["violent"]]), check.names = TRUE)

stopifnot(
  nrow(general_raw) == 7214, ncol(general_raw) == 53,
  nrow(violent_raw) == 4743, ncol(violent_raw) == 54,
  !anyDuplicated(general_raw$id), !anyDuplicated(violent_raw$id),
  identical(general_raw$decile_score, general_raw$decile_score.1),
  identical(general_raw$priors_count, general_raw$priors_count.1),
  identical(violent_raw$decile_score, violent_raw$decile_score.1),
  identical(violent_raw$priors_count, violent_raw$priors_count.1),
  identical(violent_raw$two_year_recid, violent_raw$two_year_recid.1),
  all(general_raw$type_of_assessment == "Risk of Recidivism"),
  all(violent_raw$v_type_of_assessment == "Risk of Violence"),
  all(format(as.Date(general_raw$compas_screening_date), "%Y") %in% c("2013", "2014")),
  all(format(as.Date(violent_raw$compas_screening_date), "%Y") %in% c("2013", "2014"))
)

# ---- Which column is the violent outcome --------------------------------------

# The violent file has two columns named two_year_recid. They are identical in
# all 4,743 rows (checked above), so there is one outcome in the file, not two.
# Three things show that it is the two-year violent outcome and not the general
# one:
#   1. ProPublica's notebook reads this file, applies its filter with
#      v_score_text, and counts two_year_recid == 1. It prints 4,020 rows and
#      652 with the outcome. The methodology reports the same sample as 4,020
#      defendants and 652 violent recidivists. The same filter here gives the
#      same two numbers.
#   2. Every row with two_year_recid == 1 in this file has is_violent_recid == 1.
#   3. For the people in both files, the general file's two_year_recid is 1
#      whenever this file's is 1, and no one is in this file with the general
#      outcome 1 and this outcome 0.
# The tidy file calls the column two_year_violent_recid so that it cannot be
# mistaken for the outcome in the general file.
violent_filtered <- violent_raw |>
  filter(
    days_b_screening_arrest <= 30, days_b_screening_arrest >= -30,
    is_recid != -1, c_charge_degree != "O", v_score_text != "N/A"
  )
in_both <- inner_join(
  general_raw |> select(id, general_outcome = two_year_recid),
  violent_raw |> select(id, violent_outcome = two_year_recid),
  by = "id"
)
stopifnot(
  nrow(violent_filtered) == 4020, sum(violent_filtered$two_year_recid) == 652,
  all(violent_raw$is_violent_recid[violent_raw$two_year_recid == 1] == 1),
  all(in_both$general_outcome == in_both$violent_outcome)
)

# Who is in the general file and not in the violent file: 2,476 people, every
# one of them with the general outcome 1 and is_violent_recid 0. The violent
# file leaves out everyone recorded as rearrested within two years without a
# violent charge. ProPublica's documentation does not say so. It follows from
# comparing the two files.
general_only <- general_raw |> filter(!id %in% violent_raw$id)
stopifnot(
  nrow(in_both) == 4738, nrow(general_only) == 2476,
  all(general_only$two_year_recid == 1), all(general_only$is_violent_recid == 0)
)

# ---- ProPublica's filter, checked against its published counts ----------------

general_filtered <- general_raw |>
  filter(
    days_b_screening_arrest <= 30, days_b_screening_arrest >= -30,
    is_recid != -1, c_charge_degree != "O", score_text != "N/A"
  )
stopifnot(
  nrow(general_filtered) == 6172, sum(general_filtered$two_year_recid) == 2809,
  sum(general_filtered$race == "African-American") == 3175,
  sum(general_filtered$race == "Caucasian") == 2103
)

# ---- Tidy files -----------------------------------------------------------------

# Charge degree of the violent rearrest, for the homework's description of the
# outcome. Codes that begin with M are misdemeanors and codes that begin with F
# are felonies (the methodology labels M "Misdemeanor" for the original charge).
violent_charge <- function(degree, description) {
  letter <- substr(degree, 2, 2)
  case_when(
    degree == "" ~ NA_character_,
    letter == "F" ~ "Felony",
    description == "Battery" ~ "Misdemeanor battery",
    letter == "M" ~ "Other misdemeanor"
  )
}

set.seed(816)
general <- general_raw |>
  transmute(
    sex, age, age_cat, race,
    juv_fel_count, juv_misd_count, juv_other_count, priors_count,
    c_charge_degree, days_b_screening_arrest, is_recid,
    screening_year = as.integer(format(as.Date(compas_screening_date), "%Y")),
    decile_score, score_text, v_decile_score,
    two_year_recid,
    in_violent_file = id %in% violent_raw$id
  ) |>
  slice_sample(prop = 1)

violent <- violent_raw |>
  transmute(
    sex, age, age_cat, race,
    juv_fel_count, juv_misd_count, juv_other_count, priors_count,
    c_charge_degree, days_b_screening_arrest, is_recid,
    screening_year = as.integer(format(as.Date(compas_screening_date), "%Y")),
    v_decile_score, v_score_text,
    two_year_violent_recid = two_year_recid,
    vr_charge = if_else(two_year_recid == 1, violent_charge(vr_charge_degree, vr_charge_desc), NA_character_)
  ) |>
  slice_sample(prop = 1)

# Checks on what is written: the row counts, no identifying column, no dates,
# and no value that looks like a date or a case number.
identifying <- c(
  "id", "name", "first", "last", "dob", "compas_screening_date", "screening_date", "v_screening_date",
  "c_jail_in", "c_jail_out", "c_case_number", "c_offense_date", "c_arrest_date", "c_charge_desc",
  "r_case_number", "r_offense_date", "r_charge_desc", "r_jail_in", "r_jail_out",
  "vr_case_number", "vr_offense_date", "vr_charge_desc", "in_custody", "out_custody"
)
looks_identifying <- function(d) {
  text <- unlist(lapply(d, as.character), use.names = FALSE)
  any(grepl("[0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{2}/[0-9]{2}/[0-9]{2,4}|[0-9]{6,}", text))
}
stopifnot(
  nrow(general) == 7214, nrow(violent) == 4743,
  !any(identifying %in% names(general)), !any(identifying %in% names(violent)),
  !looks_identifying(general), !looks_identifying(violent),
  sum(general$in_violent_file) == 4738,
  !anyNA(violent$vr_charge[violent$two_year_violent_recid == 1]),
  all(general$score_text %in% c("Low", "Medium", "High")),
  all(violent$v_score_text %in% c("Low", "Medium", "High"))
)

write_csv(general, file.path(out_dir, "compas-broward.csv"))
write_csv(violent, file.path(out_dir, "compas-broward-violent.csv"))

# ---- Report ---------------------------------------------------------------------

size_kb <- function(f) round(file.size(file.path(out_dir, f)) / 1024)
cat("\nSource commit:", commit, "\n")
cat("compas-broward.csv:", nrow(general), "rows,", ncol(general), "columns,", size_kb("compas-broward.csv"), "KB\n")
cat("  after ProPublica's filter:", nrow(general_filtered), "rows,", sum(general_filtered$two_year_recid), "with the outcome\n")
cat("compas-broward-violent.csv:", nrow(violent), "rows,", ncol(violent), "columns,", size_kb("compas-broward-violent.csv"), "KB\n")
cat("  after ProPublica's filter:", nrow(violent_filtered), "rows,", sum(violent_filtered$two_year_recid), "with the outcome\n")
cat("  in the general file and not in the violent file:", nrow(general_only), "\n")
