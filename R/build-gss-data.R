#!/usr/bin/env Rscript
# Builds data/gss-2024.csv for the missing-data session.
#
# Source: General Social Survey 2024 cross-section, public-use Stata file
# (NORC at the University of Chicago, gss.norc.org), Release 2. Put the file at
# data-raw/GSS2024.dta before running this script. data-raw/ is gitignored.
# On Scott's Mac a copy sits with the CRCJ 8950 materials:
#   2026/Fall/CRCJ 8950 Spring 2026/Datasets/GSS2024.dta
# The codebook (GSS 2024 Codebook R2.pdf) is in the same folder.
#
# Run from the site folder:  Rscript R/build-gss-data.R
#
# What this extract keeps that the CRJU 705 extract (gss-2024-cj.csv) dropped:
#   ballot          which of the three ballots the respondent received. Most
#                   items are on two of the three, so a respondent on the third
#                   was never asked. The Stata file marks those values "iap"
#                   (inapplicable). In the CSV they are NA, and ballot is how a
#                   student tells them apart from nonresponse.
#   income_answer   why family income is or is not recorded: reported,
#                   don't know, refused, skipped on web. Taken from the reserve
#                   codes on INCOME16, the question CONINC is computed from.
#
# Every other reserve code (don't know, no answer, skipped on web, inapplicable)
# becomes NA, as it would in most files a student is handed.

suppressPackageStartupMessages({
  library(tidyverse)
  library(haven)
})

root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = getwd())
raw <- file.path(root, "data-raw", "GSS2024.dta")
if (!file.exists(raw)) stop("Put the GSS 2024 Stata file at data-raw/GSS2024.dta. See the header of this script.")

g <- read_dta(raw)

words <- function(x) as.character(as_factor(zap_missing(x)))
number <- function(x) as.numeric(zap_missing(x))

income_codes <- c(d = "don't know", r = "refused", s = "skipped on web")

gss <- tibble(
  id = number(g$id),
  ballot = toupper(sub("ballot ", "", words(g$ballot))),
  sex = words(g$sex),
  age = number(g$age),
  educ = number(g$educ),
  coninc = round(number(g$coninc), 2),
  income_answer = if_else(is.na(g$income16), income_codes[na_tag(g$income16)], "reported"),
  polviews = number(g$polviews),
  fear = words(g$fear),
  gunlaw = words(g$gunlaw),
  cappun = words(g$cappun)
)

# Checks: stop if the file is not what this script expects.
stopifnot(
  nrow(gss) == 3309,
  !anyDuplicated(gss$id),
  all(gss$ballot %in% c("A", "B", "C")),
  !anyNA(gss$income_answer),
  all(is.na(gss$coninc) == (gss$income_answer != "reported")),
  all(is.na(gss$fear[gss$ballot == "B"])),
  all(is.na(gss$gunlaw[gss$ballot == "B"])),
  all(is.na(gss$cappun[gss$ballot == "A"]))
)

write_csv(gss, file.path(root, "data", "gss-2024.csv"))

# Report: what each NA was in the Stata file.
reason <- function(x) {
  tag <- na_tag(x)
  c(
    answered = sum(!is.na(x)),
    not_asked = sum(tag == "i", na.rm = TRUE),
    dont_know = sum(tag == "d", na.rm = TRUE),
    no_answer = sum(tag == "n", na.rm = TRUE),
    refused = sum(tag == "r", na.rm = TRUE),
    skipped_on_web = sum(tag == "s", na.rm = TRUE)
  )
}
vars <- c("sex", "age", "educ", "income16", "coninc", "polviews", "fear", "gunlaw", "cappun")
print(t(sapply(g[vars], reason)))
cat(sprintf("wrote data/gss-2024.csv: %d rows, %d columns\n", nrow(gss), ncol(gss)))
