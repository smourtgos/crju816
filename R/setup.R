# Shared setup for CRJU 816 course materials ---------------------------------
# Sourced from the setup chunk of slide decks. Labs and homework do not source
# this file: a student has to be able to run their code without it.

# Course color palette (USC garnet and supporting colors)
crju_colors <- c(
  garnet = "#73000A",
  navy   = "#1B2A4A",
  gold   = "#F2BA66",
  blue   = "#6A8DBE",
  rust   = "#944C38",
  green  = "#18453B",
  gray   = "#6C757D"
)

ggplot2::theme_set(ggplot2::theme_minimal(base_size = 14))

options(
  pillar.print_min = 6,   # compact tibble previews
  digits = 4,
  # modelsummary writes negative numbers in HTML with a Unicode minus sign by
  # default. The voice check bans that character, so use the plain hyphen.
  modelsummary_format_numeric_html = "plain"
)
