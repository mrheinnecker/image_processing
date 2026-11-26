#!/usr/bin/env bash

#cd /g/schwab/marco/repos/image_processing_tem


module load Nextflow/24.10.4

bash /g/schwab/marco/repos/image_processing/tem/main.sh \
  --profile cluster \
  --workflow_stage process \
  --input_mrc /g/schwab/marco/predoccourse_2026/raw/15769_T2_Cut2_Motherbarcode112584413_Predoc_30032026_20to250_HPF_B7_01_epo_02 \
  --pngdir /g/schwab/marco/predoccourse_2026/pngs
