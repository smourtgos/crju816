#!/usr/bin/env Rscript
# Builds data/mpls-neighborhoods.csv, the homework data for the counts session.
#
# Sources, both shipped with the carData package (no download):
#   carData::MplsStops  police stops in Minneapolis in 2017, one row per stop
#   carData::MplsDemo   2015 American Community Survey measures, one row per neighborhood
# Read ?carData::MplsStops and ?carData::MplsDemo for the documentation.
#
# The script counts the stops in each neighborhood and joins the counts to the
# demographic rows. Three neighborhoods in the stop data have no demographic
# row and are left out. The script prints how many stops that removes.
#
# MplsDemo also has a `poverty` column. Its documented meaning and its values
# do not agree (see the note at the bottom), so it is not carried into the file.
#
# Run from the site root:  Rscript R/build-mpls-neighborhoods.R

suppressPackageStartupMessages(library(tidyverse))

stops <- as_tibble(carData::MplsStops)
demo <- as_tibble(carData::MplsDemo)

counts <- stops |>
  mutate(neighborhood = as.character(neighborhood)) |>
  summarize(
    stops = n(),
    stops_traffic = sum(problem == "traffic"),
    stops_suspicious = sum(problem == "suspicious"),
    .by = neighborhood
  )

neighborhoods <- demo |>
  mutate(neighborhood = as.character(neighborhood)) |>
  inner_join(counts, by = "neighborhood") |>
  transmute(
    neighborhood,
    population,
    stops,
    stops_traffic,
    stops_suspicious,
    median_income = hhIncome,
    pct_black = round(black * 100, 1),
    pct_white = round(white * 100, 1),
    pct_foreign_born = round(foreignBorn * 100, 1),
    pct_college = round(collegeGrad * 100, 1)
  ) |>
  arrange(neighborhood)

stopifnot(
  nrow(neighborhoods) == nrow(demo),
  !anyNA(neighborhoods),
  all(neighborhoods$stops == neighborhoods$stops_traffic + neighborhoods$stops_suspicious)
)

left_out <- anti_join(counts, demo |> mutate(neighborhood = as.character(neighborhood)), by = "neighborhood")
message("Stops in the source data: ", nrow(stops))
message("Neighborhoods written: ", nrow(neighborhoods), ", with ", sum(neighborhoods$stops), " stops")
message("Left out (no demographic row): ", paste0(left_out$neighborhood, " (", left_out$stops, ")", collapse = ", "))

write_csv(neighborhoods, "data/mpls-neighborhoods.csv")

# Note on `poverty`. ?carData::MplsDemo describes it as the "estimated fraction
# earning less than twice the poverty level". Its values run from about 0.03 to
# 0.14, and neighborhoods with median household incomes under $20,000 have
# values near 0.05. A fraction below twice the poverty level could not be that
# low in those neighborhoods, so the column is left out.
