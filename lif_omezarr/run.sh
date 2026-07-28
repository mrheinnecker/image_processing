#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
input_dir="${1:?Usage: run.sh INPUT_DIR OUTDIR [S3_PREFIX]}"
outdir="${2:?Usage: run.sh INPUT_DIR OUTDIR [S3_PREFIX]}"
s3_prefix="${3:-}"

mapfile -d '' inputs < <(find "$input_dir" -type f -name '*.lif' -print0 | sort -z)
((${#inputs[@]} > 0)) || { echo "No .lif files below $input_dir" >&2; exit 1; }

python3 "$script_dir/lif_to_omezarr.py" "${inputs[@]}" --outdir "$outdir"
python3 "$script_dir/make_collection_table.py" \
  --manifest "$outdir/manifest.json" \
  --output "$outdir/mobie_collection.tsv" \
  ${s3_prefix:+--s3-prefix "$s3_prefix"}

if [[ -n "$s3_prefix" ]]; then
  command -v mc >/dev/null || { echo "mc is required for upload" >&2; exit 1; }
  for zarr in "$outdir"/*.ome.zarr; do
    mc cp "$zarr/" "$s3_prefix/$(basename "$zarr")/" --recursive
  done
fi
