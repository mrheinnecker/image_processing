#!/usr/bin/env bash

bash "$(dirname "$0")/main.sh" \
  --profile interactive \
  --workflow_stage process \
  --input_mrc /path/to/mrc_directory
