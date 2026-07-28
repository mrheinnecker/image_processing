#!/usr/bin/env bash
set -euo pipefail

PATH="/usr/local/bin:/usr/bin:/bin:${PATH:-}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
timestamp="$(date +%Y-%m-%d_%H-%M)"

usage() {
  cat <<EOF
Usage:
  bash main.sh --input_mrc /path/to/image.mrc --sheet_url URL --sheet_name SHEET --s3_bucket BUCKET/PREFIX [options]

Profiles:
  local        Run locally without containers by default; stops after local OME-Zarr generation.
  interactive Run on an allocated cluster node with Singularity and local executor.
  cluster      Run on Slurm with Singularity; uploads to S3 and writes Google Sheet by default.

Required for a full upload run:
  --input_mrc PATH        Input MRC file.
  --sheet_url URL         Google Sheet URL to write the collection table.
  --sheet_name VALUE      Google Sheet tab name.
  --s3_bucket VALUE       MinIO/S3 target path, for example s3embl/temscreen/single_images.

Options:
  --profile VALUE         local, interactive, or cluster.
  --image_name VALUE      Output dataset name. Defaults to the input MRC basename.
  --workflow_stage VALUE  process or all.
  --sheet_mode VALUE      local or google.
  --google_key PATH       Google service-account JSON key.
  --main_dir PATH         Base run directory.
  --outdir PATH           Processed output directory.
  --pngdir PATH           PNG output directory.
  --logdir PATH           Workflow log directory.
  --work_dir PATH         Nextflow work directory.
  --req_mem GB            Memory estimate used for variable-memory steps.
  --resume TRUE|FALSE     Add Nextflow -resume when TRUE.
  --help                  Show this message.
EOF
}

to_upper_bool() {
  case "$1" in
    TRUE|true|1|yes|YES) echo "TRUE" ;;
    FALSE|false|0|no|NO) echo "FALSE" ;;
    *)
      echo "Boolean value must be TRUE or FALSE, got: $1" >&2
      exit 1
      ;;
  esac
}

mode="${MODE:-local}"

scan_args=("$@")
for ((i = 0; i < ${#scan_args[@]}; i++)); do
  case "${scan_args[$i]}" in
    --profile|--mode)
      mode="${scan_args[$((i + 1))]:?${scan_args[$i]} requires a value}"
      ;;
    --profile=*|--mode=*)
      mode="${scan_args[$i]#*=}"
      ;;
  esac
done

case "$mode" in
  local)
    profile="local"
    main_dir="${IMAGE_PROCESSING_DIR:-${script_dir}/run}"
    default_workflow_stage="process"
    default_sheet_mode="local"
    ;;
  interactive)
    profile="interactive"
    main_dir="${IMAGE_PROCESSING_DIR:-/scratch/rheinnec/image_processing}"
    default_workflow_stage="process"
    default_sheet_mode="local"
    if command -v module >/dev/null 2>&1; then
      module load Nextflow/24.10.4
    fi
    ;;
  cluster)
    profile="cluster"
    main_dir="${IMAGE_PROCESSING_DIR:-/scratch/rheinnec/image_processing}"
    default_workflow_stage="all"
    default_sheet_mode="google"
    if command -v module >/dev/null 2>&1; then
      module load Nextflow/24.10.4
    fi
    ;;
  *)
    echo "Unknown profile: $mode" >&2
    usage
    exit 1
    ;;
esac

resume="$(to_upper_bool "${RESUME:-TRUE}")"
input_mrc="${INPUT_MRC:-}"
image_name="${IMAGE_NAME:-}"
workflow_stage="${WORKFLOW_STAGE:-$default_workflow_stage}"
sheet_mode="${SHEET_MODE:-$default_sheet_mode}"
sheet_url="${SHEET_URL:-}"
sheet_name="${SHEET_NAME:-collection_table}"
google_key="${GOOGLE_KEY:-${script_dir}/service-account.json}"
s3_bucket="${S3_BUCKET:-s3embl/temscreen}"
req_mem="${REQ_MEM:-32}"
outdir="${OUTDIR:-}"
pngdir="${PNGDIR:-}"
logdir="${LOGDIR:-}"
work_dir="${WORK_DIR:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help|-h)
      usage
      exit 0
      ;;
    --profile|--mode)
      shift 2
      ;;
    --profile=*|--mode=*)
      shift
      ;;
    --input_mrc|--input-mrc)
      input_mrc="${2:?--input_mrc requires a path}"
      shift 2
      ;;
    --input_mrc=*|--input-mrc=*)
      input_mrc="${1#*=}"
      shift
      ;;
    --image_name|--image-name)
      image_name="${2:?--image_name requires a value}"
      shift 2
      ;;
    --image_name=*|--image-name=*)
      image_name="${1#*=}"
      shift
      ;;
    --workflow_stage|--workflow-stage)
      workflow_stage="${2:?--workflow_stage requires process or all}"
      shift 2
      ;;
    --workflow_stage=*|--workflow-stage=*)
      workflow_stage="${1#*=}"
      shift
      ;;
    --sheet_mode|--sheet-mode)
      sheet_mode="${2:?--sheet_mode requires local or google}"
      shift 2
      ;;
    --sheet_mode=*|--sheet-mode=*)
      sheet_mode="${1#*=}"
      shift
      ;;
    --sheet_url|--sheet-url)
      sheet_url="${2:?--sheet_url requires a URL}"
      shift 2
      ;;
    --sheet_url=*|--sheet-url=*)
      sheet_url="${1#*=}"
      shift
      ;;
    --sheet_name|--sheet-name)
      sheet_name="${2:?--sheet_name requires a value}"
      shift 2
      ;;
    --sheet_name=*|--sheet-name=*)
      sheet_name="${1#*=}"
      shift
      ;;
    --google_key|--google-key)
      google_key="${2:?--google_key requires a path}"
      shift 2
      ;;
    --google_key=*|--google-key=*)
      google_key="${1#*=}"
      shift
      ;;
    --s3_bucket|--s3-bucket)
      s3_bucket="${2:?--s3_bucket requires a value}"
      shift 2
      ;;
    --s3_bucket=*|--s3-bucket=*)
      s3_bucket="${1#*=}"
      shift
      ;;
    --main_dir|--main-dir)
      main_dir="${2:?--main_dir requires a path}"
      shift 2
      ;;
    --main_dir=*|--main-dir=*)
      main_dir="${1#*=}"
      shift
      ;;
    --outdir)
      outdir="${2:?--outdir requires a path}"
      shift 2
      ;;
    --outdir=*)
      outdir="${1#*=}"
      shift
      ;;
    --pngdir)
      pngdir="${2:?--pngdir requires a path}"
      shift 2
      ;;
    --pngdir=*)
      pngdir="${1#*=}"
      shift
      ;;
    --logdir)
      logdir="${2:?--logdir requires a path}"
      shift 2
      ;;
    --logdir=*)
      logdir="${1#*=}"
      shift
      ;;
    --work_dir|--work-dir)
      work_dir="${2:?--work_dir requires a path}"
      shift 2
      ;;
    --work_dir=*|--work-dir=*)
      work_dir="${1#*=}"
      shift
      ;;
    --req_mem|--req-mem)
      req_mem="${2:?--req_mem requires a GB value}"
      shift 2
      ;;
    --req_mem=*|--req-mem=*)
      req_mem="${1#*=}"
      shift
      ;;
    --resume)
      resume="$(to_upper_bool "${2:?--resume requires TRUE or FALSE}")"
      shift 2
      ;;
    --resume=*)
      resume="$(to_upper_bool "${1#*=}")"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [ -z "$input_mrc" ]; then
  echo "--input_mrc is required" >&2
  usage
  exit 1
fi

if [ "$workflow_stage" = "all" ] && [ "$sheet_mode" = "google" ] && [ -z "$sheet_url" ]; then
  echo "--sheet_url is required for --workflow_stage all with --sheet_mode google" >&2
  exit 1
fi

outdir="${outdir:-${main_dir}/processed}"
pngdir="${pngdir:-${main_dir}/pngs}"
logdir="${logdir:-${main_dir}/logs/wfSingleTEM_${timestamp}}"
work_dir="${work_dir:-${main_dir}/work}"

mkdir -p "$main_dir" "$outdir" "$pngdir" "$logdir" "$work_dir"
cd "$main_dir"

nextflow_args=(
  run "${script_dir}/wfSingleTEM.nf"
  -c "${script_dir}/nextflow.config"
  -work-dir "$work_dir"
  --script_dir "$script_dir"
  --input_mrc "$input_mrc"
  --workflow_stage "$workflow_stage"
  --sheet_mode "$sheet_mode"
  --sheet_name "$sheet_name"
  --google_key "$google_key"
  --s3_bucket "$s3_bucket"
  --req_mem "$req_mem"
  --outdir "$outdir"
  --pngdir "$pngdir"
  --logdir "$logdir"
  --local_collection_table "${logdir}/collection_table.tsv"
  -profile "$profile"
)

if [ -n "$image_name" ]; then
  nextflow_args+=(--image_name "$image_name")
fi

if [ -n "$sheet_url" ]; then
  nextflow_args+=(--sheet_url "$sheet_url")
fi

if [ "$resume" = "TRUE" ]; then
  nextflow_args+=("-resume")
fi

nextflow "${nextflow_args[@]}"
