#!/usr/bin/env python3
"""Convert every scene in Leica LIF files to metadata-rich OME-Zarr v2."""

import argparse
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
import zarr
from numcodecs import Blosc
from readlif.reader import LifFile


COLORS = {
    "blue": "0000FF", "red": "FF00FF", "magenta": "FF00FF",
    "yellow": "FFFF00", "green": "00FFFF", "gray": "FFFFFF",
    "grey": "FFFFFF", "white": "FFFFFF",
}


def safe_name(value):
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", str(value)).strip("_") or "image"


def channel_label(dye, lut, index):
    text = str(dye or "").replace("Leica/", "").strip()
    compact = re.sub(r"[^a-z0-9]+", "", text.lower())
    if "hoechst" in compact or "dapi" in compact:
        return "DAPI"
    if "gfp" in compact:
        return "GFP"
    if text:
        return text
    if str(lut).lower() in {"gray", "grey", "white"}:
        return "TL"
    return str(lut or f"channel_{index}")


def scene_channels(xml_header, scene_name, count):
    root = ET.fromstring(xml_header)
    candidates = [e for e in root.iter("Element") if e.get("Name") == scene_name]
    element = candidates[-1] if candidates else root
    descriptions = list(element.iter("ChannelDescription"))[:count]
    active = {}
    ordered_dyes = []
    for detector in element.iter():
        if detector.get("IsActive") != "1" or not detector.get("Channel"):
            continue
        idx = int(detector.get("Channel")) - 1
        dye = detector.get("DyeName", "").strip()
        if dye and dye not in ordered_dyes:
            ordered_dyes.append(dye)
        if dye or idx not in active:
            active[idx] = dye
    # Sequential scans may use detector channel numbers that do not correspond
    # to the packed output C axis. Fill packed-axis gaps in acquisition order.
    used = {value for idx, value in active.items() if idx < count and value}
    remaining = [value for value in ordered_dyes if value not in used]
    for idx in range(count):
        if not active.get(idx) and remaining:
            active[idx] = remaining.pop(0)
    result = []
    for idx in range(count):
        lut = descriptions[idx].get("LUTName", "") if idx < len(descriptions) else ""
        label = channel_label(active.get(idx, ""), lut, idx)
        result.append({
            "index": idx,
            "label": label,
            "dye": active.get(idx, ""),
            "lut": lut,
            "color": COLORS.get(lut.lower(), "FFFFFF"),
        })
    return result


def nm_per_pixel(px_per_um, singleton=False):
    if px_per_um is None:
        return 1.0 if singleton else None
    value = float(px_per_um)
    return 1000.0 / value if value > 0 else None


def write_scene(image, xml_header, output, source):
    nt, nc, nz, ny, nx = (
        int(image.dims.t), int(image.channels), int(image.dims.z),
        int(image.dims.y), int(image.dims.x),
    )
    sx = nm_per_pixel(image.scale[0])
    sy = nm_per_pixel(image.scale[1])
    sz = nm_per_pixel(image.scale[2], singleton=(nz == 1))
    if sx is None or sy is None or sz is None:
        raise ValueError(f"Incomplete voxel size for scene {image.name!r}: {image.scale}")

    channels = scene_channels(xml_header, image.name, nc)
    root = zarr.open_group(str(output), mode="w")
    compressor = Blosc(cname="zstd", clevel=5, shuffle=Blosc.BITSHUFFLE)
    chunks = (1, 1, min(8, nz), min(512, ny), min(512, nx))
    data = root.create_dataset(
        "0", shape=(nt, nc, nz, ny, nx), chunks=chunks,
        dtype=np.uint16, compressor=compressor,
    )
    minima = [None] * nc
    maxima = [None] * nc
    for t in range(nt):
        for c in range(nc):
            for z in range(nz):
                plane = np.asarray(image.get_frame(z=z, t=t, c=c), dtype=np.uint16)
                if plane.shape != (ny, nx):
                    raise ValueError(f"Unexpected plane shape {plane.shape}; expected {(ny, nx)}")
                data[t, c, z] = plane
                lo, hi = int(plane.min()), int(plane.max())
                minima[c] = lo if minima[c] is None else min(minima[c], lo)
                maxima[c] = hi if maxima[c] is None else max(maxima[c], hi)

    axes = [
        {"name": "t", "type": "time", "unit": "second"},
        {"name": "c", "type": "channel"},
        {"name": "z", "type": "space", "unit": "nanometer"},
        {"name": "y", "type": "space", "unit": "nanometer"},
        {"name": "x", "type": "space", "unit": "nanometer"},
    ]
    scale = [1.0, 1.0, sz, sy, sx]
    root.attrs["multiscales"] = [{
        "version": "0.4", "name": output.stem, "axes": axes,
        "datasets": [{"path": "0", "coordinateTransformations": [{"type": "scale", "scale": scale}]}],
    }]
    root.attrs["omero"] = {
        "name": output.stem,
        "version": "0.4",
        "rdefs": {"model": "color"},
        "channels": [{
            "active": True, "coefficient": 1, "color": ch["color"],
            "family": "linear", "inverted": False, "label": ch["label"],
            "window": {"min": minima[i], "max": maxima[i],
                       "start": minima[i], "end": maxima[i]},
        } for i, ch in enumerate(channels)],
    }
    metadata = {
        "source_lif": str(source), "scene": image.name,
        "shape_tczyx": [nt, nc, nz, ny, nx],
        "voxel_size_nm": {"x": sx, "y": sy, "z": sz},
        "channels": [
            {**channel, "min": minima[index], "max": maxima[index]}
            for index, channel in enumerate(channels)
        ],
    }
    root.attrs["leica_lif"] = metadata
    (output / "conversion_metadata.json").write_text(
        json.dumps(metadata, indent=2), encoding="utf-8"
    )
    return metadata


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("inputs", nargs="+", type=Path)
    parser.add_argument("--outdir", required=True, type=Path)
    parser.add_argument("--scene-index", type=int)
    parser.add_argument("--output-name", default="")
    parser.add_argument("--metadata-json", type=Path)
    args = parser.parse_args()
    args.outdir.mkdir(parents=True, exist_ok=True)
    manifest = []
    for source in args.inputs:
        lif = LifFile(str(source))
        images = list(lif.get_iter_image())
        selected = (
            [(args.scene_index, images[args.scene_index])]
            if args.scene_index is not None else list(enumerate(images))
        )
        for index, image in selected:
            suffix = f"__s{index:02d}_{safe_name(image.name)}" if len(images) > 1 else ""
            name = args.output_name or f"{safe_name(source.stem)}{suffix}"
            output = args.outdir / f"{name}.ome.zarr"
            metadata = write_scene(image, lif.xml_header, output, source)
            manifest.append({"name": name, "path": str(output), **metadata})
            print(f"Wrote {output}")
    manifest_path = args.metadata_json or (args.outdir / "manifest.json")
    manifest_path.write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )


if __name__ == "__main__":
    main()
