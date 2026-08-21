#!/usr/bin/env bash

bash "$(dirname "$0")/main.sh" \
  --profile cluster \
  --workflow_stage process \
  --input_mrc /path/to/mrc_directory
