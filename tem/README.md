# TEM MRC Processing

This workflow processes either one MRC file or every MRC file directly inside an input directory. It runs the same blend, correction, gradient, PNG, OME-Zarr conversion, and optional S3 upload steps for each image. A full run writes all resulting rows to one Google Sheet or local TSV collection table.

## Full cluster run

```bash
bash tem/main.sh \
  --profile cluster \
  --input_mrc /path/to/image.mrc \
  --image_name my_image_001 \
  --sheet_url "https://docs.google.com/spreadsheets/d/..." \
  --sheet_name collection_table \
  --s3_bucket s3embl/temscreen/single_images \
  --google_key /path/to/service-account.json
```

## Process without upload

```bash
bash tem/main.sh \
  --profile interactive \
  --workflow_stage process \
  --input_mrc /path/to/image.mrc \
  --image_name my_image_001
```

## Process a directory of MRC images

```bash
bash tem/main.sh \
  --profile cluster \
  --workflow_stage process \
  --input_mrc /path/to/mrc_directory
```

Directory discovery is non-recursive and accepts `.mrc` case-insensitively. Each image uses its filename without the `.mrc` extension as its output name. `--image_name` is only valid for single-file input.

Use `--profile cluster` when launching from a login node so jobs are submitted to Slurm. Use `--profile interactive` only from within an allocated interactive compute session.

`workflow_stage=process` produces the corrected MRC, PNG preview, image stats, and OME-Zarr locally. `workflow_stage=all` also uploads the OME-Zarr to `--s3_bucket` and writes the collection table.

## Important parameters

- `--input_mrc`: required input MRC file or directory of MRC files.
- `--image_name`: dataset/output name for single-file input; defaults to the input basename.
- `--sheet_url`: Google Sheet URL for collection-table output.
- `--sheet_name`: target sheet/tab name.
- `--s3_bucket`: MinIO/S3 target path where the OME-Zarr directory is copied.
- `--sheet_mode`: `google` or `local`.
- `--req_mem`: GB estimate for variable-memory processing steps; default is `32`.
