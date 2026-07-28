#!/usr/bin/env python3
"""Write one small JSON work item for every image/scene in a Leica LIF."""
import argparse
import json
import re
from pathlib import Path

from readlif.reader import LifFile


def safe(value):
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", str(value)).strip("_") or "image"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--input", required=True, type=Path)
    p.add_argument("--outdir", required=True, type=Path)
    args = p.parse_args()
    args.outdir.mkdir(parents=True, exist_ok=True)
    lif = LifFile(str(args.input))
    images = list(lif.get_iter_image())
    for index, image in enumerate(images):
        suffix = f"__s{index:02d}_{safe(image.name)}" if len(images) > 1 else ""
        name = f"{safe(args.input.stem)}{suffix}"
        item = {
            "scene_index": index, "scene_name": image.name, "output_name": name,
            "shape_tczyx": [
                int(image.dims.t), int(image.channels), int(image.dims.z),
                int(image.dims.y), int(image.dims.x),
            ],
        }
        (args.outdir / f"scene_{index:04d}.json").write_text(
            json.dumps(item, indent=2), encoding="utf-8"
        )


if __name__ == "__main__":
    main()
