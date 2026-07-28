#!/usr/bin/env python3
import argparse
from pathlib import Path

import zarr


def main():
    p = argparse.ArgumentParser()
    p.add_argument("paths", nargs="+", type=Path)
    args = p.parse_args()
    for path in args.paths:
        root = zarr.open_group(str(path), mode="r")
        data = root["0"]
        metadata = root.attrs["leica_lif"]
        multiscale = root.attrs["multiscales"][0]
        channels = root.attrs["omero"]["channels"]
        assert tuple(metadata["shape_tczyx"]) == data.shape
        assert len(channels) == data.shape[1]
        assert [axis["name"] for axis in multiscale["axes"]] == list("tczyx")
        scale = multiscale["datasets"][0]["coordinateTransformations"][0]["scale"]
        expected = [metadata["voxel_size_nm"][key] for key in ("z", "y", "x")]
        assert scale[2:] == expected
        print(
            f"OK {path}: shape={data.shape}, chunks={data.chunks}, "
            f"voxel_nm_zyx={tuple(expected)}, "
            f"channels={[channel['label'] for channel in channels]}"
        )


if __name__ == "__main__":
    main()
