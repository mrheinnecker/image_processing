#!/usr/bin/env python3
import argparse
import json
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument("inputs", nargs="+", type=Path)
p.add_argument("--output", required=True, type=Path)
args = p.parse_args()
merged = []
for path in args.inputs:
    merged.extend(json.loads(path.read_text(encoding="utf-8")))
args.output.write_text(json.dumps(merged, indent=2), encoding="utf-8")
