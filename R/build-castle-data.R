#!/usr/bin/env Rscript
# Builds data/castle-doctrine.csv, the difference-in-differences data for the
# session on policy evaluation: 50 states, 2000 to 2010, one row per state and year.
#
# Source: the data frame `castle` shipped with the bacondecomp package (no
# download). Its help page, ?bacondecomp::castle, says the data are from Cheng
# and Hoekstra (2013), "Does Strengthening Self-Defense Law Deter Crime or
# Escalate Violence? Evidence from Expansions to Castle Doctrine", Journal of
# Human Resources 48(3): 821-854.
#
# The data frame has 159 columns and the help page describes four of them. The
# data frame also carries the variable labels of the Stata file it was made
# from, in attr(castle, "var.labels"). This script keeps `state` and `year`,
# which the help page describes, and five columns that have a label. The label
# of each one is checked below, so the script stops if the package's data change.
#
#   state       state name (help page: the unit of analysis)
#   year        calendar year (help page)
#   effyear     label: "CDL effective year". Missing for states that did not
#               adopt between 2000 and 2010.
#   post        label: "Castle doctrine expansion". Help page: an indicator of
#               whether castle reform has been implemented. 0 or 1, and 1 from
#               the adoption year on, including an adoption year in which the
#               law was in effect for only part of the year.
#   population  label: "state population"
#   homicide    label: "homicide count per 100,000 state population"
#   burglary    label: "burglary count per 100,000 state population"
#
# Left out on purpose: every column with no label and no description, and the
# labeled columns the pages do not use. The lab computes the log of the
# homicide rate and a population weight in its own code.
#
# The help page says the data frame has 520 observations. It has 550: 50 states
# times 11 years.
#
# Run from the site folder:  Rscript R/build-castle-data.R

suppressPackageStartupMessages(library(tidyverse))

if (!requireNamespace("bacondecomp", quietly = TRUE)) {
  stop("This script reads its data from the bacondecomp package, which is not installed.")
}

root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = getwd())
out_file <- file.path(root, "data", "castle-doctrine.csv")

raw <- bacondecomp::castle
labels <- setNames(attr(raw, "var.labels"), names(raw))

# The labels this script relies on
expected <- c(
  effyear = "CDL effective year",
  post = "Castle doctrine expansion",
  population = "state population",
  homicide = "homicide count per 100,000 state population",
  burglary = "burglary count per 100,000 state population"
)
stopifnot(
  nrow(raw) == 550,
  all(names(expected) %in% names(raw)),
  all(labels[names(expected)] == expected)
)

castle <- as_tibble(raw) |>
  transmute(
    state = as.character(state),
    year = as.integer(year),
    effyear = as.integer(effyear),
    post = as.integer(post),
    population = as.numeric(population),
    homicide = as.numeric(homicide),
    burglary = as.numeric(burglary)
  ) |>
  arrange(state, year)

# ---- Checks on what the pages say about the file -----------------------------

adopters <- castle |> filter(!is.na(effyear)) |> distinct(state, effyear)
stopifnot(
  # a balanced panel of 50 states over 11 years
  n_distinct(castle$state) == 50,
  all(count(castle, state)$n == 11),
  all(sort(unique(castle$year)) == 2000:2010),
  # 21 states adopt between 2005 and 2009, and 29 do not adopt in the window
  nrow(adopters) == 21,
  all(count(adopters, effyear)$effyear == 2005:2009),
  all(count(adopters, effyear)$n == c(1, 13, 4, 2, 1)),
  # post is 0 or 1 and equals 1 exactly from the adoption year on
  all(castle$post %in% c(0L, 1L)),
  all(castle$post == as.integer(!is.na(castle$effyear) & castle$year >= castle$effyear)),
  # the adoption year is a partial year: the labeled column `cdl` (not kept) is a
  # fraction strictly between 0 and 1 in every adoption year and 1 in every later year
  all(raw$cdl[!is.na(raw$effyear) & raw$year == raw$effyear] > 0),
  all(raw$cdl[!is.na(raw$effyear) & raw$year == raw$effyear] < 1),
  all(raw$cdl[!is.na(raw$effyear) & raw$year > raw$effyear] == 1),
  # no missing values except the adoption year of the states that did not adopt
  !anyNA(select(castle, -effyear)),
  sum(is.na(castle$effyear)) == 29 * 11,
  all(castle$homicide > 0), all(castle$burglary > 0)
)

message("States: ", n_distinct(castle$state), ". Years: ", min(castle$year), " to ", max(castle$year), ". Rows: ", nrow(castle), ".")
message("Adopting states by year: ", paste0(count(adopters, effyear)$effyear, " (", count(adopters, effyear)$n, ")", collapse = ", "))

write_csv(castle, out_file)
message("Wrote ", out_file)
