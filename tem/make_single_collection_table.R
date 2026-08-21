library(tidyverse)
library(getopt)

spec <- matrix(c(
  "image_name", "n", 1, "character",
  "zarr_name", "z", 1, "character",
  "s3_bucket", "b", 1, "character",
  "image_stats", "i", 1, "character",
  "batch_manifest", "f", 1, "character",
  "sheet_mode", "m", 1, "character",
  "google_key", "k", 1, "character",
  "sheet_url", "u", 1, "character",
  "sheet_name", "s", 1, "character",
  "local_collection_table", "l", 1, "character"
), ncol = 4, byrow = TRUE)

opt <- getopt(spec)

required <- c("s3_bucket")
missing <- required[map_lgl(required, ~is.null(opt[[.x]]) || is.na(opt[[.x]]))]
if (length(missing) > 0) {
  stop("Missing required option(s): ", paste(missing, collapse = ", "))
}

has_batch_manifest <- !is.null(opt$batch_manifest) && !is.na(opt$batch_manifest)
if (!has_batch_manifest) {
  single_required <- c("image_name", "zarr_name", "image_stats")
  missing <- single_required[map_lgl(single_required, ~is.null(opt[[.x]]) || is.na(opt[[.x]]))]
  if (length(missing) > 0) {
    stop("Missing required option(s): ", paste(missing, collapse = ", "))
  }
}

default_if_missing <- function(value, default) {
  if (is.null(value) || is.na(value) || value == "") {
    default
  } else {
    value
  }
}

sheet_mode <- default_if_missing(opt$sheet_mode, "local")
sheet_name <- default_if_missing(opt$sheet_name, "collection_table")
local_collection_table <- default_if_missing(opt$local_collection_table, "collection_table.tsv")

public_s3_base_url <- function(bucket) {
  bucket <- bucket %>% str_remove("/+$")
  if (str_detect(bucket, "^https?://")) {
    return(bucket)
  }

  bucket_path <- bucket %>% str_remove("^[^/]+/?")
  if (bucket_path == "") {
    "https://s3.embl.de"
  } else {
    file.path("https://s3.embl.de", bucket_path)
  }
}

if (has_batch_manifest) {
  inputs <- read_tsv(opt$batch_manifest, col_types = cols(.default = col_character()))
  expected_columns <- c("image_name", "zarr_name", "image_stats")
  if (!all(expected_columns %in% names(inputs))) {
    stop("Batch manifest must contain columns: ", paste(expected_columns, collapse = ", "))
  }
} else {
  inputs <- tibble(
    image_name = opt$image_name,
    zarr_name = opt$zarr_name,
    image_stats = opt$image_stats
  )
}

collection_table <- pmap_dfr(inputs, function(image_name, zarr_name, image_stats, ...) {
  stats <- read_tsv(image_stats, col_types = cols(.default = col_character()))
  if (nrow(stats) == 0) {
    stop("Image stats file has no rows: ", image_stats)
  }

  zarr_name <- zarr_name %>% str_remove("/+$")
  tibble(
    uri = file.path(public_s3_base_url(opt$s3_bucket), zarr_name),
    name = image_name,
    view = image_name,
    grid = image_name,
    source_name = zarr_name,
    exclusive = TRUE
  ) %>%
    left_join(
      stats %>% select(any_of(c("name", "min_gray", "max_gray", "contrast_limits"))),
      by = c("name" = "name")
    )
})

write_tsv(collection_table, file = local_collection_table)

if (sheet_mode == "google") {
  if (is.null(opt$sheet_url) || is.na(opt$sheet_url)) {
    stop("--sheet_url is required when --sheet_mode google")
  }
  if (is.null(opt$google_key) || is.na(opt$google_key)) {
    stop("--google_key is required when --sheet_mode google")
  }

  library(googlesheets4)
  library(googledrive)

  gs4_auth(path = opt$google_key)
  drive_auth(path = opt$google_key)
  write_sheet(collection_table, ss = opt$sheet_url, sheet = sheet_name)
}

write_tsv(tibble(done = "done"), file = "done.tsv")
