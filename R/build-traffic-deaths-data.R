#!/usr/bin/env Rscript
# Builds data/traffic-deaths.csv, the fixed effects data for the grouped data session.
#
# Source, shipped with the crimedatasets package (no download):
#   crimedatasets::Fatality_df   48 states, 1982 to 1988, one row per state and year
# Read ?crimedatasets::Fatality_df for the package's documentation. The license
# notes inside the package say the data frame is `Fatality` from the Ecdat
# package under a new name, with the content unchanged.
#
# The script copies the data frame as it is: the same 10 columns, the same
# names, the same values. `jaild` and `comserd` are factors in the package and
# are written as the text "yes" and "no". Nothing is added or dropped, and no
# value is rounded beyond the 15 significant digits that write_csv() writes.
#
# Two things the package help page gets wrong or leaves out are noted at the
# bottom of this file: the unit of `mrall` and the meaning of the state codes.
#
# Run from the site root:  Rscript R/build-traffic-deaths-data.R

suppressPackageStartupMessages(library(tidyverse))

deaths <- as_tibble(crimedatasets::Fatality_df) |>
  mutate(
    jaild = as.character(jaild),
    comserd = as.character(comserd)
  ) |>
  arrange(state, year)

# The 48 contiguous states have these FIPS codes. The set of codes in the data
# is the same set. No documentation says the codes are FIPS codes.
fips_48 <- c(1, 4, 5, 6, 8, 9, 10, 12, 13, 16:42, 44:51, 53:56)

stopifnot(
  nrow(deaths) == 336,
  identical(
    names(deaths),
    c("state", "year", "mrall", "beertax", "mlda", "jaild", "comserd", "vmiles", "unrate", "perinc")
  ),
  !anyNA(deaths),
  n_distinct(deaths$state) == 48,
  identical(sort(unique(deaths$year)), 1982:1988),
  all(count(deaths, state)$n == 7),
  !any(duplicated(select(deaths, state, year))),
  setequal(deaths$state, fips_48),
  all(deaths$jaild %in% c("yes", "no")),
  all(deaths$comserd %in% c("yes", "no"))
)

write_csv(deaths, "data/traffic-deaths.csv")

# Read the file back and compare it with the package data. write_csv() writes
# numbers to 15 significant digits, so a value can differ from the package's
# value in the 16th digit. The check allows for that and for nothing larger.
check <- read_csv("data/traffic-deaths.csv", show_col_types = FALSE)
same <- function(a, b) isTRUE(all.equal(a, b, tolerance = 1e-14))
stopifnot(
  nrow(check) == nrow(deaths),
  all(check$state == deaths$state),
  all(check$year == deaths$year),
  identical(check$jaild, deaths$jaild),
  identical(check$comserd, deaths$comserd),
  same(check$mrall, deaths$mrall),
  same(check$beertax, deaths$beertax),
  same(check$mlda, deaths$mlda),
  same(check$vmiles, deaths$vmiles),
  same(check$unrate, deaths$unrate),
  same(check$perinc, deaths$perinc)
)

message("State-years written: ", nrow(deaths), " (", n_distinct(deaths$state), " states, ", min(deaths$year), " to ", max(deaths$year), ")")
message("Mean of mrall: ", round(mean(deaths$mrall), 3))
message("State-years with a mandatory jail sentence: ", sum(deaths$jaild == "yes"))
message("State-years with mandatory community service: ", sum(deaths$comserd == "yes"))

# Note on `mrall`. ?crimedatasets::Fatality_df describes it as the motor
# vehicle fatality rate per 100,000 population. The documentation of the source
# data (the Ecdat help page for `Fatality`) says deaths per 10,000. The mean of
# the column is about 2, which fits a rate per 10,000. The course pages use
# per 10,000. The file has no death count and no population column, so the
# rate cannot be recomputed from it.
#
# Note on `state`. The help pages call it a state identifier and do not say
# what the integers are. The check above confirms that the 48 values are the
# FIPS codes of the 48 contiguous states. That is a match in the pattern, not
# a documented fact. The file has no state names.
