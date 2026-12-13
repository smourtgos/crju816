#!/usr/bin/env Rscript
# Builds the data files for the mapping session:
#
#   data/chicago-community-areas.geojson  boundaries of the 77 community areas, simplified
#   data/chicago-points-2025.csv          every robbery, burglary, and motor vehicle theft
#                                         reported for 2025, one row per incident
#   data/chicago-blocks-2025.csv          every block with at least one reported incident
#                                         in 2025, one row per block, with counts
#   data/chicago-portal-pulls.csv         the query URL, time, and row count of each pull
#
# The script also saves the portal's own description of each dataset under
# data-raw/mapping/. What the lab and homework pages say about the columns
# (the date is sometimes an estimate, the published location is shifted within
# the block) comes from those descriptions.
#
# Source: the City of Chicago data portal (data.cityofchicago.org), two datasets:
#   igwz-8jzy  Boundaries - Community Areas
#   ijzp-q8t2  Crimes - 2001 to Present (Chicago Police Department, CLEAR system)
#
# First pulled November 14, 2026. On that day the portal held 238,229 incidents
# for 2025. The portal's records are revised over time, so a later pull will not
# give the same counts. data/chicago-areas.csv and data/chicago-crimes-2025.csv
# were built from an earlier snapshot (July 2026, 237,472 incidents for 2025).
#
# Every request is a plain GET with no app token and no personal information.
# The block counts are aggregated on the server, so that pull is one row per
# block and not one row per incident.
#
# Raw responses are saved under data-raw/mapping/ (gitignored) and reused on the
# next run. To pull again from the portal:
#
#   Rscript R/build-mapping-data.R --refresh
#
# Run from the site folder:  Rscript R/build-mapping-data.R

suppressPackageStartupMessages({
  library(tidyverse)
  library(sf)
})

root <- Sys.getenv("QUARTO_PROJECT_DIR", unset = getwd())
raw_dir <- file.path(root, "data-raw", "mapping")
out_dir <- file.path(root, "data")
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
refresh <- "--refresh" %in% commandArgs(trailingOnly = TRUE)

portal <- "https://data.cityofchicago.org/resource/"
page_size <- 50000

# ---- Queries ---------------------------------------------------------------

# The portal returns 1,000 rows by default. Every query sets $limit.
queries <- list(
  boundaries = list(
    resource = "igwz-8jzy.geojson",
    params = c("$limit" = "1000")
  ),
  points = list(
    resource = "ijzp-q8t2.csv",
    params = c(
      "$select" = "id, date, primary_type, location_description, block, community_area, latitude, longitude",
      "$where" = "year = 2025 AND primary_type in ('ROBBERY', 'BURGLARY', 'MOTOR VEHICLE THEFT')",
      "$order" = "id"
    )
  ),
  blocks = list(
    resource = "ijzp-q8t2.csv",
    params = c(
      "$select" = paste(
        "block,",
        "count(*) as incidents,",
        "sum(case(primary_type = 'ROBBERY', 1, true, 0)) as robbery,",
        "sum(case(primary_type = 'BURGLARY', 1, true, 0)) as burglary,",
        "sum(case(primary_type = 'MOTOR VEHICLE THEFT', 1, true, 0)) as motor_vehicle_theft,",
        "count(latitude) as with_coordinates,",
        "count(distinct latitude) as distinct_latitudes,",
        "avg(latitude) as lat,",
        "avg(longitude) as lon,",
        "min(community_area) as area_min,",
        "max(community_area) as area_max"
      ),
      "$where" = "year = 2025",
      "$group" = "block",
      "$order" = "block"
    )
  )
)

# ---- Download --------------------------------------------------------------

query_url <- function(resource, params) {
  encoded <- vapply(params, URLencode, character(1), reserved = TRUE)
  paste0(portal, resource, "?", paste0(names(params), "=", encoded, collapse = "&"))
}

log_path <- file.path(raw_dir, "pull-log.csv")
log_pull <- function(name, url, file, rows) {
  entry <- tibble(
    pull = name, file = basename(file), rows = rows,
    pulled_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"), query_url = url
  )
  old <- if (file.exists(log_path)) read_csv(log_path, col_types = "ccicc") else NULL
  old <- old[!old$file %in% entry$file, ]
  write_csv(bind_rows(old, entry), log_path)
}

# One GET, saved as it arrives. Returns the path.
pull_once <- function(name, resource, params, file) {
  path <- file.path(raw_dir, file)
  if (file.exists(path) && !refresh) return(path)
  url <- query_url(resource, params)
  message("GET ", url)
  download.file(url, path, mode = "wb", quiet = TRUE)
  rows <- if (grepl("geojson$", file)) nrow(st_read(path, quiet = TRUE)) else nrow(read_csv(path, col_types = cols(.default = "c")))
  log_pull(name, url, path, rows)
  path
}

# Pages through a CSV query with $limit and $offset until a page comes back short.
pull_paged <- function(name, resource, params) {
  existing <- list.files(raw_dir, pattern = paste0("^", name, "-page-[0-9]+\\.csv$"), full.names = TRUE)
  if (length(existing) > 0 && !refresh) return(sort(existing))
  unlink(existing)
  paths <- character()
  offset <- 0
  repeat {
    file <- sprintf("%s-page-%02d.csv", name, length(paths) + 1)
    path <- pull_once(name, resource, c(params, "$limit" = page_size, "$offset" = format(offset, scientific = FALSE)), file)
    paths <- c(paths, path)
    got <- nrow(read_csv(path, col_types = cols(.default = "c")))
    if (got < page_size) break
    offset <- offset + page_size
  }
  paths
}

boundary_raw <- pull_once("boundaries", queries$boundaries$resource, queries$boundaries$params, "community-areas.geojson")
points_raw <- pull_paged("points", queries$points$resource, queries$points$params)
blocks_raw <- pull_paged("blocks", queries$blocks$resource, queries$blocks$params)

# The portal's description of each dataset, kept for the record.
for (id in c("ijzp-q8t2", "igwz-8jzy")) {
  path <- file.path(raw_dir, paste0("metadata-", id, ".json"))
  if (!file.exists(path) || refresh) {
    download.file(paste0("https://data.cityofchicago.org/api/views/", id, ".json"), path, mode = "wb", quiet = TRUE)
  }
}

# ---- Community area boundaries ---------------------------------------------

# The file from the portal has about 52,000 vertices and is 2 MB. Nothing in
# the course needs that detail, so the boundaries are simplified to a tolerance
# of 5 meters. Simplifying each polygon separately would open gaps and overlaps
# between neighbors, so the shared lines are simplified once and the polygons
# rebuilt from them:
#   1. project to EPSG:26971 (NAD83 / Illinois East, meters)
#   2. turn the polygon outlines into lines and split them where they meet
#   3. simplify each line (its two ends do not move)
#   4. rebuild polygons from the lines and give each the number of the
#      original area that contains it
#   5. return to longitude and latitude (EPSG:4326) for the GeoJSON file
tolerance_m <- 5

area_names <- read_csv(file.path(out_dir, "chicago-areas.csv"), show_col_types = FALSE) |>
  transmute(community_area = as.integer(community_area), community)

original <- st_read(boundary_raw, quiet = TRUE) |>
  transmute(community_area = as.integer(area_numbe), portal_name = community) |>
  st_transform(26971)
stopifnot(nrow(original) == 77, setequal(original$community_area, 1:77), all(st_is_valid(original)))

arcs <- st_geometry(original) |>
  st_cast("MULTILINESTRING") |>
  st_union() |>
  st_line_merge() |>
  st_cast("LINESTRING") |>
  st_simplify(dTolerance = tolerance_m)

faces <- st_union(arcs) |>
  st_polygonize() |>
  st_collection_extract("POLYGON") |>
  st_sf(geometry = _)
faces$community_area <- st_join(
  st_point_on_surface(faces), original["community_area"],
  join = st_within
)$community_area

boundaries <- faces |>
  filter(!is.na(community_area)) |>   # faces with no area are holes in the city, such as enclosed suburbs
  group_by(community_area) |>
  summarize(.groups = "drop") |>
  st_cast("MULTIPOLYGON") |>
  left_join(area_names, by = "community_area") |>
  select(community_area, community) |>
  arrange(community_area)

# Checks: 77 valid areas, names agree with the portal, no overlaps, total area
# within 0.01 percent of the original.
name_check <- st_drop_geometry(original) |> left_join(area_names, by = "community_area")
stopifnot(
  nrow(boundaries) == 77,
  all(st_is_valid(boundaries)),
  all(toupper(name_check$community) == name_check$portal_name),
  sum(lengths(st_overlaps(boundaries))) == 0,
  abs(as.numeric(sum(st_area(boundaries))) / as.numeric(sum(st_area(original))) - 1) < 1e-4
)

boundary_out <- file.path(out_dir, "chicago-community-areas.geojson")
unlink(boundary_out)
st_write(st_transform(boundaries, 4326), boundary_out,
  quiet = TRUE, layer_options = c("COORDINATE_PRECISION=5", "RFC7946=YES")
)

# ---- Incident points -------------------------------------------------------

# Kept as the portal gives them, with two changes: the date and time are
# written without a time zone (the portal gives none), and rows are sorted.
# community_area is 0 on a few rows. There is no area 0. Those rows are kept so
# that students find them.
points <- map(points_raw, \(f) read_csv(f, col_types = "dTcccidd")) |>
  list_rbind() |>
  arrange(date, id) |>
  mutate(date = format(date, "%Y-%m-%d %H:%M:%S"))
stopifnot(!anyDuplicated(points$id), all(str_starts(points$date, "2025")))
write_csv(points, file.path(out_dir, "chicago-points-2025.csv"))

# ---- Blocks ----------------------------------------------------------------

# One row per block value in the 2025 incidents. latitude and longitude are the
# mean of the published coordinates of the block's incidents that have any.
blocks_all <- map(blocks_raw, \(f) read_csv(f, col_types = "ciiiiiiddii")) |> list_rbind()
blocks <- blocks_all |>
  transmute(
    block, incidents, robbery, burglary, motor_vehicle_theft,
    latitude = round(lat, 6), longitude = round(lon, 6)
  ) |>
  arrange(block)
stopifnot(!anyDuplicated(blocks$block))
write_csv(blocks, file.path(out_dir, "chicago-blocks-2025.csv"))

# ---- Pull log ----------------------------------------------------------------

# data-raw/ is not committed, so the record of each pull is copied to data/.
built_from <- c(
  boundaries = "chicago-community-areas.geojson",
  points = "chicago-points-2025.csv",
  blocks = "chicago-blocks-2025.csv"
)
pulls <- read_csv(log_path, col_types = "ccicc") |>
  mutate(builds = unname(built_from[pull])) |>
  select(builds, rows, pulled_at, query_url)
write_csv(pulls, file.path(out_dir, "chicago-portal-pulls.csv"))

# ---- Report ----------------------------------------------------------------

size_kb <- function(f) round(file.size(file.path(out_dir, f)) / 1024)
cat("\nPulled:", paste(unique(pulls$pulled_at), collapse = "; "), "\n")
cat("chicago-community-areas.geojson:", nrow(boundaries), "areas,", nrow(st_coordinates(boundaries)), "vertices,", size_kb("chicago-community-areas.geojson"), "KB\n")
cat("chicago-points-2025.csv:", nrow(points), "incidents,", size_kb("chicago-points-2025.csv"), "KB\n")
print(points |> summarize(incidents = n(), no_coordinates = sum(is.na(latitude)), area_zero = sum(community_area == 0), .by = primary_type))
cat("chicago-blocks-2025.csv:", nrow(blocks), "blocks,", sum(blocks$incidents), "incidents,", size_kb("chicago-blocks-2025.csv"), "KB\n")
cat("  blocks with no coordinates:", sum(is.na(blocks$latitude)), "\n")
cat("  blocks whose incidents carry two community area numbers:", sum(blocks_all$area_min != blocks_all$area_max, na.rm = TRUE), "\n")
cat("  block totals equal the point file for the three offenses:",
  all(c(sum(blocks$robbery), sum(blocks$burglary), sum(blocks$motor_vehicle_theft)) ==
    c(sum(points$primary_type == "ROBBERY"), sum(points$primary_type == "BURGLARY"), sum(points$primary_type == "MOTOR VEHICLE THEFT"))), "\n")
