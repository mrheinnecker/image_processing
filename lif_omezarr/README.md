# Leica LIF to OME-Zarr and MoBIE

This workflow converts every scene in every `.lif` file below an input directory.
It preserves the complete `TCZYX` pixel array, converts Leica pixel densities
(`pixels/µm`) to voxel sizes in nanometers, transfers dye/LUT channel metadata,
and creates one MoBIE collection-table row per channel. MoBIE color names are
derived from the Leica LUT. Exact per-channel minima and maxima, already
computed while writing each image, are used as `contrast_limits`; cached
datasets can obtain the same values from their small OME-Zarr `.zattrs`
metadata without reading image chunks.

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt

# Local conversion and local collection table
.venv/bin/python lif_to_omezarr.py /data/*.lif --outdir /data/omezarr
.venv/bin/python make_collection_table.py \
  --manifest /data/omezarr/manifest.json \
  --output /data/omezarr/mobie_collection.tsv
.venv/bin/python validate_omezarr.py /data/omezarr/*.ome.zarr

# End-to-end conversion, collection table, and upload
PATH="$PWD/.venv/bin:$PATH" bash run.sh /data /data/omezarr \
  s3embl/bucket/prefix
```

Each Leica scene becomes a separate `<lif>__sNN_<scene>.ome.zarr` dataset when
a LIF contains multiple scenes. A single-scene file keeps the LIF basename.
The OME-Zarr uses format v2 and NGFF 0.4 metadata with `t,c,z,y,x` axes.

## Parallel Nextflow workflow

Nextflow first discovers the images/scenes inside every LIF. It then submits one
`CONVERT_LIF_SCENE` task per scene, so scenes from the same LIF and from different
LIFs can run concurrently.

Set the two container paths in `nextflow.config`, or pass them on the command line:

```bash
nextflow run main.nf -profile local \
  --input_dir /mnt/c/projects/image_processing/test_datase_SF07 \
  --outdir /mnt/c/projects/image_processing/test_datase_SF07/omezarr \
  --container_lif /path/to/lif-omezarr.sif \
  -resume
```

For conversion plus parallel S3 upload:

```bash
nextflow run main.nf -profile local \
  --input_dir /data/lif_project \
  --outdir /data/lif_project/omezarr \
  --workflow_stage all \
  --s3_prefix s3embl/bucket/prefix \
  --container_lif /path/to/lif-omezarr.sif \
  --container_mc /path/to/minio-mc.sif \
  --mc_config_dir "$HOME/.mc" \
  -resume
```

For conversion, S3 upload, and writing the generated collection table to a
Google Sheets worksheet:

```bash
nextflow run main.nf -profile local \
  --input_dir /data/lif_project \
  --outdir /data/lif_project/omezarr \
  --workflow_stage all \
  --s3_prefix s3embl/bucket/prefix \
  --container_lif /path/to/lif-omezarr.sif \
  --container_mc /path/to/minio-mc.sif \
  --mc_config_dir "$HOME/.mc" \
  --sheet_mode google \
  --sheet_url "https://docs.google.com/spreadsheets/d/SPREADSHEET_ID/edit" \
  --sheet_name collection_table \
  --google_key /path/to/service-account.json \
  -resume
```

Share the spreadsheet with the service account's `client_email` before running
the workflow. The target worksheet is created if missing; if it already exists,
its contents are replaced. `mobie_collection.tsv` is always also written to the
output directory. Use `--sheet_mode local` (the default) to skip Google upload.

The upload process mounts `--mc_config_dir` at `/tmp/mc-config` inside the MC
container. It defaults to `$HOME/.mc`, where `mc alias set` normally stores its
configuration. This avoids requiring the container to have a writable home
directory.

Use `-profile slurm` instead of `local` on a SLURM cluster.

## Container dependencies

The conversion container needs Python 3.10 or newer and:

- `readlif==0.6.6` (tested Leica reader)
- `numpy`
- `zarr>=2.17,<3` (OME-Zarr v2 storage)
- `numcodecs>=0.12,<0.14` (Zstd/Blosc compression)
- `gspread>=6,<7` (optional Google Sheets upload)

It does not require Java, Bio-Formats, EuBI-Bridge, TIFF intermediates, `liffile`,
or `ome-zarr`. The included `lif_omezarr.def` is a minimal Apptainer definition.

`liffile` and `readlif` are different Python APIs. A container containing only
`liffile` is not sufficient for this implementation; either add `readlif`,
`zarr`, and `numcodecs` to it, or implement a separate `liffile` reader backend.
The upload container only needs a configured MinIO client executable named `mc`.
