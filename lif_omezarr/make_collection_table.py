#!/usr/bin/env python3
import argparse
import csv
import json
from pathlib import Path


MOBIE_COLOR_NAMES = {
    "blue": "blue",
    "cyan": "cyan",
    "gray": "white",
    "grey": "white",
    "green": "green",
    "magenta": "magenta",
    "red": "red",
    "white": "white",
    "yellow": "yellow",
}


def mobie_color(channel):
    lut = str(channel.get("lut", "")).strip().lower()
    if lut in MOBIE_COLOR_NAMES:
        return MOBIE_COLOR_NAMES[lut]
    value = str(channel.get("color", "FFFFFF")).strip().lstrip("#")
    if len(value) == 6:
        try:
            red, green, blue = (int(value[i:i + 2], 16) for i in (0, 2, 4))
            return f"r({red})-g({green})-b({blue})-a(255)"
        except ValueError:
            pass
    return "white"


def omero_windows(local_path):
    attrs_path = local_path / ".zattrs"
    if not attrs_path.is_file():
        return []
    attrs = json.loads(attrs_path.read_text(encoding="utf-8"))
    return [
        channel.get("window", {})
        for channel in attrs.get("omero", {}).get("channels", [])
    ]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--manifest", required=True, type=Path)
    p.add_argument("--output", required=True, type=Path)
    p.add_argument("--s3-prefix", default="")
    p.add_argument("--local-uri-root", type=Path)
    args = p.parse_args()
    items = json.loads(args.manifest.read_text(encoding="utf-8"))
    rows = []
    columns = max(1, int(len(items) ** 0.5 + 0.999))
    for grid_index, item in enumerate(items):
        dataset = f"{item['name']}.ome.zarr"
        local_path = (
            args.local_uri_root / dataset if args.local_uri_root else Path(item["path"])
        )
        windows = omero_windows(local_path)
        uri = (
            "https://s3.embl.de/" + args.s3_prefix.removeprefix("s3embl/").strip("/")
            + "/" + dataset + "/"
            if args.s3_prefix else local_path.resolve().as_uri()
        )
        for channel in item["channels"]:
            channel_index = channel["index"]
            window = windows[channel_index] if channel_index < len(windows) else {}
            minimum = channel.get("min", window.get("min"))
            maximum = channel.get("max", window.get("max"))
            contrast_limits = (
                f"({minimum},{maximum})"
                if minimum is not None and maximum is not None
                else "auto"
            )
            rows.append({
                "uri": uri, "name": f"{item['name']}_c{channel['index']}_{channel['label']}",
                "view": "lif_images", "grid": "lif_images",
                "grid_position": f"({grid_index % columns},{grid_index // columns})",
                "channel": channel["index"], "display": channel["label"],
                "color": mobie_color(channel), "contrast_limits": contrast_limits,
                "blend": "sum", "format": "OmeZarr",
                "exclusive": "TRUE",
            })
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=rows[0].keys(), delimiter="\t")
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main()
