# Single TEM MRC Processing

This workflow is a single-image copy of the TEM processing chain from `tem_classification/tem`.
It takes one MRC file, runs the same blend, correction, gradient, PNG, OME-Zarr conversion, and optional S3 upload steps, then writes one collection-table row to a Google Sheet or local TSV.

## Full cluster run

```bash
bash main.sh \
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
bash main.sh \
  --profile interactive \
  --workflow_stage process \
  --input_mrc /path/to/image.mrc \
  --image_name my_image_001
```

`workflow_stage=process` produces the corrected MRC, PNG preview, image stats, and OME-Zarr locally. `workflow_stage=all` also uploads the OME-Zarr to `--s3_bucket` and writes the collection table.

## Important parameters

- `--input_mrc`: required input MRC file.
- `--image_name`: dataset/output name; defaults to the input basename.
- `--sheet_url`: Google Sheet URL for collection-table output.
- `--sheet_name`: target sheet/tab name.
- `--s3_bucket`: MinIO/S3 target path where the OME-Zarr directory is copied.
- `--sheet_mode`: `google` or `local`.
- `--req_mem`: GB estimate for variable-memory processing steps; default is `32`.
