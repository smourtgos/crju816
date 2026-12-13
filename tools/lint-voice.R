#!/usr/bin/env Rscript
# Voice check. Enforces tools/voice-rules.yml on everything a student reads.
#
#   Rscript tools/lint-voice.R                check every page source (runs before each render)
#   Rscript tools/lint-voice.R --site         check the rendered site in _site/ (runs after each render)
#   Rscript tools/lint-voice.R file1 file2    check specific files, e.g. Canvas feedback or an answer key
#   Rscript tools/lint-voice.R --selftest     plant one violation per rule and confirm each is caught
#
# Exits with status 1 when it finds anything, which stops the render.
# To quote text that breaks a rule on purpose, wrap it in a div:
#   ::: {.voice-exempt}
#   ...
#   :::
#
# Every check below runs on all the lines of a file at once. Checking line by
# line took minutes once the site had a few sessions.

suppressPackageStartupMessages({
  library(yaml)
  library(stringi)
})

args <- commandArgs(trailingOnly = TRUE)
root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = "")
if (!nzchar(root)) {
  self <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  root <- if (length(self)) normalizePath(file.path(dirname(self), "..")) else getwd()
}

rules <- read_yaml(file.path(root, "tools", "voice-rules.yml"))
ci <- stri_opts_regex(case_insensitive = TRUE)
phrases <- lapply(rules$phrases, function(r) {
  list(regex = paste0("(?<![\\w])(?:", r$pattern, ")(?![\\w])"), say = r$say %||% "")
})
allow <- unlist(rules$allow)
UNICODE_DASH <- "[\\u2012-\\u2015\\u2212]"
NUMBERING <- "\\b(Sessions?|Labs?|Homeworks?|HW)\\s+\\d"
PROSE_MASKS <- c(
  "`[^`]*`", "https?://\\S+", "\\{\\{<.*?>\\}\\}", "\\]\\([^)]*\\)", "\\{[^}]*\\}",
  "<!--.*?-->", "<[^>]+>", "\\$[^$]*\\$"
)

hit <- function(i, problem) data.frame(line = i, problem = problem)

# Checks that apply to any text. `x` is a character vector of lines; `on` and
# `numbering_on` are logical vectors saying which lines each check applies to.
check_lines <- function(x, on = rep(TRUE, length(x)), numbering_on = on) {
  out <- list()
  if (isTRUE(rules$dashes$unicode)) {
    i <- which(on & stri_detect_regex(x, UNICODE_DASH))
    if (length(i)) out[[length(out) + 1]] <- hit(i, "Unicode dash or minus sign. Rewrite the sentence, or use a plain hyphen in code.")
  }
  clean <- x
  for (a in allow) clean <- stri_replace_all_regex(clean, a, " ", opts_regex = ci)
  for (ph in phrases) {
    m <- stri_extract_first_regex(clean, ph$regex, opts_regex = ci)
    i <- which(on & !is.na(m))
    if (length(i)) out[[length(out) + 1]] <- hit(i, sprintf("\"%s\" is on the banned list. %s", m[i], ph$say))
  }
  if (isTRUE(rules$numbering)) {
    i <- which(numbering_on & stri_detect_regex(x, NUMBERING))
    if (length(i)) out[[length(out) + 1]] <- hit(i, "Typed session or assignment number. Use {{< var s.<slug>.label >}} or name the topic.")
  }
  do.call(rbind, out)
}

# Checks that apply to prose only: ASCII hyphens used as dashes.
check_prose_dashes <- function(x, on) {
  if (!isTRUE(rules$dashes$ascii)) return(NULL)
  on <- on & !stri_detect_regex(x, "^\\s*\\|?[\\s:|+-]+\\|?\\s*$") # table rules, slide breaks
  masked <- x
  for (mask in PROSE_MASKS) masked <- stri_replace_all_regex(masked, mask, " ")
  out <- list()
  i <- which(on & stri_detect_regex(masked, "--"))
  if (length(i)) out[[1]] <- hit(i, "Double hyphen. Quarto turns it into a dash. Rewrite the sentence.")
  i <- which(on & stri_detect_regex(masked, "\\S - \\S"))
  if (length(i)) out[[length(out) + 1]] <- hit(i, "Spaced hyphen used as a dash. Rewrite the sentence.")
  do.call(rbind, out)
}

# Label every line of a source file: prose, yaml, code, div, or exempt.
regions <- function(x, file) {
  n <- length(x)
  if (!stri_detect_regex(file, "\\.(qmd|md)$")) {
    return(rep(if (stri_detect_regex(file, "\\.ya?ml$")) "yaml" else "code", n))
  }
  yaml_delim <- stri_detect_regex(x, "^(---|\\.\\.\\.)\\s*$")
  fence_open <- stri_match_first_regex(x, "^\\s*(`{3,}|~{3,})")[, 2]
  fence_only <- stri_detect_regex(x, "^\\s*(`{3,}|~{3,})\\s*$")
  div <- stri_detect_regex(x, "^\\s*:{3,}")
  div_close <- stri_detect_regex(x, "^\\s*:{3,}\\s*$")
  exempt_open <- stri_detect_fixed(x, "voice-exempt")

  region <- rep("prose", n)
  in_yaml <- FALSE
  fence_char <- NA
  fence_len <- 0
  depth <- 0
  exempt_at <- NA
  for (i in seq_len(n)) {
    if (i == 1 && stri_detect_regex(x[1], "^---\\s*$")) {
      in_yaml <- TRUE
      region[i] <- "yaml"
      next
    }
    if (in_yaml) {
      region[i] <- "yaml"
      if (yaml_delim[i]) in_yaml <- FALSE
      next
    }
    if (!is.na(fence_char)) {
      region[i] <- "code"
      if (fence_only[i] && substr(fence_open[i], 1, 1) == fence_char && nchar(fence_open[i]) >= fence_len) fence_char <- NA
      next
    }
    if (!is.na(fence_open[i])) {
      fence_char <- substr(fence_open[i], 1, 1)
      fence_len <- nchar(fence_open[i])
      region[i] <- "code"
      next
    }
    if (div[i]) {
      region[i] <- "div"
      if (div_close[i]) {
        if (!is.na(exempt_at) && depth == exempt_at) exempt_at <- NA
        depth <- max(depth - 1, 0)
      } else {
        depth <- depth + 1
        if (is.na(exempt_at) && exempt_open[i]) exempt_at <- depth
      }
      next
    }
    if (!is.na(exempt_at)) region[i] <- "exempt"
  }
  region
}

scan_source <- function(file) {
  x <- stri_read_lines(file, encoding = "UTF-8")
  region <- regions(x, file)
  is_r <- stri_detect_regex(file, "\\.[Rr]$")
  on <- region != "exempt"
  found <- rbind(
    check_lines(x, on = on, numbering_on = on & !is_r & region != "code"),
    check_prose_dashes(x, on = region == "prose")
  )
  if (!is.null(found) && nrow(found)) {
    found <- found[order(found$line), , drop = FALSE]
    found <- data.frame(file = file, line = found$line, problem = found$problem)
  } else {
    found <- NULL
  }
  list(found = found, exempt = sum(region == "exempt"))
}

scan_site <- function(site) {
  suppressPackageStartupMessages(library(xml2))
  files <- list.files(site, pattern = "\\.html$", recursive = TRUE, full.names = TRUE)
  files <- files[!stri_detect_fixed(files, "/site_libs/")]
  out <- list()
  for (f in files) {
    doc <- read_html(f, encoding = "UTF-8")
    main <- xml_find_all(doc, "//main | //div[contains(concat(' ', normalize-space(@class), ' '), ' slides ')]")
    if (!length(main)) next
    drop <- xml_find_all(main, paste(
      ".//pre", ".//code", ".//script", ".//style", ".//*[contains(@class, 'voice-exempt')]",
      ".//*[contains(@class, 'csl-entry')]", ".//*[contains(@class, 'math')]",
      sep = " | "
    ))
    xml_remove(drop)
    text <- unlist(stri_split_regex(paste(xml_text(main), collapse = "\n"), "\n"))
    text <- stri_trim_both(text)
    text <- text[nzchar(text)]
    if (!length(text)) next
    none <- rep(FALSE, length(text))
    found <- check_lines(text, numbering_on = none)
    i <- which(stri_detect_fixed(text, "?var:"))
    if (length(i)) found <- rbind(found, hit(i, "Unresolved {{< var >}}: the name is not in _variables.yml."))
    if (!is.null(found) && nrow(found)) {
      out[[length(out) + 1]] <- data.frame(
        file = f, line = NA,
        problem = paste0(found$problem, "  [", stri_sub(text[found$line], 1, 90), "]")
      )
    }
  }
  do.call(rbind, out)
}

report <- function(found, what) {
  if (is.null(found) || !nrow(found)) {
    message("voice check (", what, "): clean")
    return(invisible(0))
  }
  rel <- sub(paste0(normalizePath(root), "/"), "", normalizePath(found$file), fixed = TRUE)
  where <- ifelse(is.na(found$line), rel, paste0(rel, ":", found$line))
  cat(paste0(where, ": ", found$problem), sep = "\n")
  message("\nvoice check (", what, "): ", nrow(found), " problem(s). Fix them, or add an exception to tools/voice-rules.yml.")
  invisible(nrow(found))
}

default_sources <- function() {
  dirs <- file.path(root, c("sessions", "slides", "labs", "homework"))
  qmd <- c(
    list.files(root, pattern = "\\.qmd$", full.names = TRUE),
    unlist(lapply(dirs, list.files, pattern = "\\.qmd$", full.names = TRUE, recursive = TRUE))
  )
  yml <- c(file.path(root, "_quarto.yml"), list.files(file.path(root, "_course"), pattern = "\\.ya?ml$", full.names = TRUE))
  yml <- c(yml, unlist(lapply(dirs, list.files, pattern = "^_metadata\\.yml$", full.names = TRUE)))
  c(qmd, yml[file.exists(yml)])
}

selftest <- function() {
  tmp <- tempfile(fileext = ".qmd")
  dash <- stri_unescape_unicode("\\u2014")
  writeLines(enc2utf8(c(
    "---", "title: \"Self test\"", "---", # 1 to 3
    "An honest sentence.", # 4  phrase
    "The payoff arrives later.", # 5  phrase
    paste0("Wait ", dash, " what."), # 6  unicode dash
    "A range of 1--2.", # 7  double hyphen
    "Before - after.", # 8  spaced hyphen
    "Session 3 covers it.", # 9  typed number
    "```{r}", "y <- a--b  # code may use hyphens", "x <- 1 - 2", "```", # 10 to 13 clean
    "Academic honesty matters, and so does the HonestDiD package.", # 14 allowed
    "::: {.voice-exempt}", paste0("An honest quotation ", dash, " kept as written."), ":::", # 15 to 17 exempt
    "| a | b |", "|:--|--:|", "| 1 | 2 |", # 18 to 20 clean table
    "A slope of -2.4 and the range 3 to 5.", # 21 clean
    "````", "```{r}", "# an honest comment inside a nested fence is still checked", "```", "````" # 22 to 26, phrase on 24
  )), tmp, useBytes = TRUE)
  res <- scan_source(tmp)
  got <- sort(unique(res$found$line))
  want <- c(4:9, 24L)
  ok <- identical(as.integer(got), want) && res$exempt == 1
  if (ok) {
    message("voice check selftest: passed (caught lines 4 to 9 and 24, skipped the exempt block, left clean lines alone)")
  } else {
    message("voice check selftest: FAILED. Flagged lines: ", paste(got, collapse = ", "), "; expected 4 to 9 and 24. Exempt lines: ", res$exempt)
  }
  quit(status = if (ok) 0 else 1)
}

if ("--selftest" %in% args) selftest()

if ("--site" %in% args) {
  site <- Sys.getenv("QUARTO_PROJECT_OUTPUT_DIR", unset = "")
  if (!nzchar(site)) site <- file.path(root, "_site")
  if (!dir.exists(site)) {
    message("voice check (site): no rendered site at ", site)
    quit(status = 0)
  }
  quit(status = if (report(scan_site(site), "rendered site") > 0) 1 else 0)
}

files <- if (length(args)) args else default_sources()
res <- lapply(files, scan_source)
found <- do.call(rbind, lapply(res, `[[`, "found"))
exempt <- sum(vapply(res, `[[`, 0L, "exempt"))
if (exempt) message("voice check: ", exempt, " line(s) inside .voice-exempt blocks were skipped")
quit(status = if (report(found, paste(length(files), "source files")) > 0) 1 else 0)
