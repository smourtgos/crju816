#!/usr/bin/env Rscript
# Builds two files for the forecasting session:
#   data/chicago-monthly.csv               monthly counts of reported incidents in Chicago by offense type
#   data/chicago-monthly-late-records.csv  the check on records added after a month ends (see below)
#
# Source: Chicago Police Department, "Crimes - 2001 to Present", on the City of
# Chicago data portal (dataset ijzp-q8t2).
#   https://data.cityofchicago.org/Public-Safety/Crimes-2001-to-Present/ijzp-q8t2
#
# Pulled November 14, 2026. The portal revises its records every day, so a
# later pull returns different counts. The pull log written by this script
# (data-raw/chicago-monthly/pull-log.txt) records the time and the exact URL of
# every request.
#
# The counts are added up on the portal's server (SoQL), so the download is a
# few thousand rows of counts and not 8.7 million incident records. Requests
# are plain GET requests with no account and no token. The portal returns at
# most 1,000 rows unless $limit is set, so every query sets $limit and pages
# with $offset.
#
# Run from the site root:
#   Rscript R/build-chicago-monthly.R             use the saved responses in data-raw/ if they exist
#   Rscript R/build-chicago-monthly.R --refresh   pull again (a new snapshot; the numbers will change)
#
# Four pulls, and the portal's own description of the dataset
# (https://data.cityofchicago.org/api/views/ijzp-q8t2.json), which is saved
# with the raw responses. That description says the dataset holds reported
# incidents "minus the most recent seven days", that `date` is the "Date when
# the incident occurred" and "is sometimes a best estimate", that murders have
# one record for each victim, and that classifications are preliminary and may
# change.
#   0. the latest incident date on the portal and the number of records
#        $select=max(date) as latest_date, count(*) as records
#   1. monthly counts by offense type, January 2001 to the latest date on the portal
#        $select=date_trunc_ym(date) as month, primary_type, count(*) as n
#        $group=month, primary_type
#   2. the smallest and largest record id for each day of occurrence since June 2024
#        $select=date_trunc_ymd(date) as day, min(id) as min_id, max(id) as max_id, count(*) as n
#        $where=date >= '2024-06-01T00:00:00' AND id > 1000000
#        $group=day
#   3. for each month from July 2025 to September 2026, the number of records
#      whose id was assigned 13 or more days after the month ended
#        $select=primary_type, count(*) as n
#        $where=date >= [month start] AND date < [next month start] AND id >= [id]
#        $group=primary_type
# Pulls 2 and 3 are the check on late records described below. Their summary is
# written to data/chicago-monthly-late-records.csv so the course pages can
# report it.
#
# Decisions made here (the numbers are printed when the script runs):
#
# - Last month kept: September 2026. On the day of the pull the portal's latest
#   incident date was November 6, 2026, so October 2026 is a whole calendar
#   month. It is left out because records keep arriving after a month ends.
#   Record ids rise with the day of occurrence (the smallest id for a day was
#   above the previous day's on all but 4 of 889 days), so an id far above the
#   ids of a record's own day marks a record that was added later. (The portal
#   does not document how ids are assigned. This reading is an inference from
#   that pattern.) For the
#   months July 2025 to January 2026, 1.6 percent of violent, 3.4 percent of
#   property, and 6.3 percent of other incidents carry an id assigned 13 or more
#   days after the month ended. The pull was 13 days after October ended, so
#   October is short by about that much. September 2026 and the months before it
#   are also still growing, by less: the shares assigned 44 or more days after
#   the month ended were 0.9, 1.5, and 3.7 percent.
#
# - Two spellings of one category. "CRIM SEXUAL ASSAULT" is on records through
#   February 2020 and "CRIMINAL SEXUAL ASSAULT" on all records after, and on a
#   minority of earlier ones. They are combined under the second spelling.
#   Whether any offense codes moved between categories at that time cannot be
#   seen in counts by primary type.
#
# - Categories kept as they are. Some are rare or stop partway through (for
#   example RITUALISM, NON-CRIMINAL, DOMESTIC VIOLENCE, and CONCEALED CARRY
#   LICENSE VIOLATION, which has almost no records before 2014). They are all
#   in the "Other" group and stay in the file so that the monthly totals equal
#   the portal's totals.
#
# - crime_category is the grouping the course already uses (resources.qmd):
#   Violent  = HOMICIDE, CRIMINAL SEXUAL ASSAULT, ROBBERY, BATTERY, ASSAULT
#   Property = BURGLARY, THEFT, MOTOR VEHICLE THEFT, ARSON
#   Other    = everything else
#
# - A month in which an offense type has no records has no row for that type.

suppressPackageStartupMessages(library(tidyverse))

refresh <- "--refresh" %in% commandArgs(trailingOnly = TRUE)
base <- "https://data.cityofchicago.org/resource/ijzp-q8t2.json"
raw_dir <- "data-raw/chicago-monthly"
log_file <- file.path(raw_dir, "pull-log.txt")
last_month <- as.Date("2026-09-01")
page_size <- 5000

dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
if (refresh) unlink(list.files(raw_dir, full.names = TRUE))

# One GET request. The response is saved under data-raw/ and reused on later
# runs unless --refresh is given.
fetch <- function(name, query) {
  file <- file.path(raw_dir, paste0(name, ".json"))
  if (!file.exists(file)) {
    url <- paste0(
      base, "?",
      paste0(names(query), "=", vapply(query, URLencode, "", reserved = TRUE), collapse = "&")
    )
    download.file(url, file, quiet = TRUE)
    cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"), "\t", url, "\n", sep = "", file = log_file, append = TRUE)
  }
  as_tibble(jsonlite::fromJSON(file))
}

# The same request, paged until a page comes back short.
fetch_all <- function(name, query) {
  pages <- list()
  repeat {
    i <- length(pages) + 1
    page <- fetch(
      sprintf("%s-page-%02d", name, i),
      c(query, `$limit` = page_size, `$offset` = (i - 1) * page_size)
    )
    pages[[i]] <- page
    if (nrow(page) < page_size) break
  }
  bind_rows(pages)
}

# ---- The portal's description of the dataset ---------------------------------

meta_url <- "https://data.cityofchicago.org/api/views/ijzp-q8t2.json"
meta_file <- file.path(raw_dir, "dataset-description.json")
if (!file.exists(meta_file)) {
  download.file(meta_url, meta_file, quiet = TRUE)
  cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"), "\t", meta_url, "\n", sep = "", file = log_file, append = TRUE)
}
meta <- jsonlite::fromJSON(meta_file)
message("Dataset: ", meta$name, " (", meta$attribution, ")")
message("  date: ", trimws(meta$columns$description[meta$columns$fieldName == "date"]))

# ---- Pull 0: what the portal held on the day of the pull ---------------------

latest <- fetch("latest-date", c(`$select` = "max(date) as latest_date, count(*) as records"))
pulled <- min(as.Date(substr(readLines(log_file), 1, 10)))
latest_date <- as.Date(substr(latest$latest_date, 1, 10))
message(
  "Pulled ", format(pulled, "%B %e, %Y"), ". Latest incident date on the portal: ",
  format(latest_date, "%B %e, %Y"), ". Records: ", format(as.numeric(latest$records), big.mark = ","), "."
)

# ---- Pull 1: monthly counts by offense type ---------------------------------

raw <- fetch_all("monthly-by-type", c(
  `$select` = "date_trunc_ym(date) as month, primary_type, count(*) as n",
  `$group` = "month, primary_type",
  `$order` = "month, primary_type"
))

counts <- raw |>
  transmute(month = as.Date(substr(month, 1, 10)), primary_type, n = as.integer(n))

message("Rows returned: ", nrow(counts), ". Months: ", format(min(counts$month)), " to ", format(max(counts$month)), ".")
message("Yearly totals in the pull:")
counts |>
  mutate(year = year(month)) |>
  summarize(n = sum(n), .by = year) |>
  mutate(line = paste0("  ", year, ": ", format(n, big.mark = ","))) |>
  pull(line) |>
  walk(message)

violent <- c("HOMICIDE", "CRIMINAL SEXUAL ASSAULT", "ROBBERY", "BATTERY", "ASSAULT")
property <- c("BURGLARY", "THEFT", "MOTOR VEHICLE THEFT", "ARSON")

monthly <- counts |>
  filter(month <= last_month) |>
  mutate(primary_type = if_else(primary_type == "CRIM SEXUAL ASSAULT", "CRIMINAL SEXUAL ASSAULT", primary_type)) |>
  summarize(n = sum(n), .by = c(month, primary_type)) |>
  mutate(crime_category = case_when(
    primary_type %in% violent ~ "Violent",
    primary_type %in% property ~ "Property",
    .default = "Other"
  )) |>
  select(month, primary_type, crime_category, n) |>
  arrange(month, primary_type)

stopifnot(
  all(c(violent, property) %in% monthly$primary_type),
  !anyNA(monthly),
  sum(monthly$n) == sum(counts$n[counts$month <= last_month]),
  n_distinct(monthly$month) == length(seq(min(monthly$month), last_month, by = "month"))
)

message("Offense types and the months each one appears in:")
monthly |>
  summarize(first = min(month), last = max(month), months = n(), total = sum(n), .by = c(crime_category, primary_type)) |>
  arrange(crime_category, desc(total)) |>
  mutate(line = sprintf(
    "  %-9s %-34s %s to %s  %3d months  %s", crime_category, primary_type,
    format(first, "%Y-%m"), format(last, "%Y-%m"), months, format(total, big.mark = ",")
  )) |>
  pull(line) |>
  walk(message)

# ---- Pulls 2 and 3: how many records arrive after a month ends ---------------

ids <- fetch("ids-by-day", c(
  `$select` = "date_trunc_ymd(date) as day, min(id) as min_id, max(id) as max_id, count(*) as n",
  `$where` = "date >= '2024-06-01T00:00:00' AND id > 1000000",
  `$group` = "day",
  `$order` = "day",
  `$limit` = 2000
)) |>
  transmute(day = as.Date(substr(day, 1, 10)), min_id = as.numeric(min_id)) |>
  # the id counter at the start of each day: the smallest id among that day's
  # records, never below an earlier day's (4 days have one misdated record)
  mutate(id_at_start = cummax(min_id))

message(
  "Days where the smallest id is below the previous day's: ",
  sum(diff(ids$min_id) < 0), " of ", nrow(ids)
)

late_after <- function(month_start, days) {
  next_month <- seq(month_start, by = "month", length.out = 2)[2]
  cut_id <- ids$id_at_start[ids$day == next_month + days - 1]
  if (!length(cut_id)) return(NULL)
  got <- fetch(sprintf("late-%s-%02d-days", format(month_start, "%Y-%m"), days), c(
    `$select` = "primary_type, count(*) as n",
    `$where` = sprintf(
      "date >= '%sT00:00:00' AND date < '%sT00:00:00' AND id >= %.0f",
      month_start, next_month, cut_id
    ),
    `$group` = "primary_type",
    `$limit` = 1000
  ))
  if (!nrow(got)) return(NULL)
  got |> transmute(month = month_start, days, primary_type, late = as.integer(n))
}

check_months <- seq(as.Date("2025-07-01"), as.Date("2026-09-01"), by = "month")
late <- bind_rows(
  map(check_months, late_after, days = 13),
  map(check_months[check_months <= as.Date("2026-08-01")], late_after, days = 44)
) |>
  mutate(
    primary_type = if_else(primary_type == "CRIM SEXUAL ASSAULT", "CRIMINAL SEXUAL ASSAULT", primary_type),
    crime_category = case_when(
      primary_type %in% violent ~ "Violent",
      primary_type %in% property ~ "Property",
      .default = "Other"
    )
  )

# Months that have had at least nine months to fill in
settled <- check_months[check_months <= as.Date("2026-01-01")]
late_settled <- late |> filter(month %in% settled)
total_settled <- monthly |> filter(month %in% settled)
late_share <- bind_rows(
  late_settled |> mutate(crime_category = "All") |> summarize(late = sum(late), .by = c(crime_category, days)) |>
    mutate(total = sum(total_settled$n)),
  late_settled |>
    summarize(late = sum(late), .by = c(crime_category, days)) |>
    left_join(total_settled |> summarize(total = sum(n), .by = crime_category), by = "crime_category")
) |>
  mutate(percent = round(100 * late / total, 1))

message("Share of a month's records with an id assigned 13 or more, and 44 or more, days after the month ended")
message("(months ", format(min(settled), "%Y-%m"), " to ", format(max(settled), "%Y-%m"), "):")
late_share |>
  arrange(days, crime_category) |>
  mutate(line = sprintf("  %2d days  %-9s %5.1f percent  (%s of %s)", days, crime_category, percent, late, format(total, big.mark = ","))) |>
  pull(line) |>
  walk(message)

# ---- Write -------------------------------------------------------------------

late_share |>
  arrange(days, match(crime_category, c("All", "Violent", "Property", "Other"))) |>
  transmute(
    crime_category,
    days_after_month_end = days,
    late_records = late,
    records = total,
    percent,
    months_checked = paste(format(min(settled), "%Y-%m"), "to", format(max(settled), "%Y-%m")),
    pulled,
    latest_incident_date = latest_date
  ) |>
  write_csv("data/chicago-monthly-late-records.csv")
message("Wrote data/chicago-monthly-late-records.csv.")

write_csv(monthly, "data/chicago-monthly.csv")
message(
  "Wrote data/chicago-monthly.csv: ", nrow(monthly), " rows, ",
  n_distinct(monthly$primary_type), " offense types, ",
  format(min(monthly$month), "%B %Y"), " to ", format(max(monthly$month), "%B %Y"), ", ",
  format(sum(monthly$n), big.mark = ","), " incidents, ",
  round(file.size("data/chicago-monthly.csv") / 1024), " KB."
)
