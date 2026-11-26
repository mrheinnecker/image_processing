#!/usr/bin/env python3
"""Add a physically calibrated, labelled scale bar to TIFF images and export PNG files."""

from __future__ import annotations

import argparse
import math
import re
import sys
from pathlib import Path
from typing import Iterable, Optional, Tuple

from PIL import Image, ImageDraw, ImageFont, ImageOps


UNIT_TO_UM = {
    "m": 1_000_000.0,
    "mm": 1_000.0,
    "um": 1.0,
    "micron": 1.0,
    "microns": 1.0,
    "nm": 0.001,
}


def normalize_unit(unit: str) -> str:
    return unit.strip().lower().replace("µ", "u").replace("μ", "u")


def to_um(value: str, unit: str) -> Optional[float]:
    factor = UNIT_TO_UM.get(normalize_unit(unit))
    if factor is None:
        return None
    result = float(value) * factor
    return result if result > 0 else None


def metadata_texts(image: Image.Image) -> Iterable[str]:
    """Yield textual TIFF tag values without assuming a specific vendor."""
    try:
        for value in image.tag_v2.values():
            if isinstance(value, str):
                yield value.replace("\x00", "")
            elif isinstance(value, bytes):
                for encoding in ("utf-8", "utf-16-le", "latin-1"):
                    try:
                        yield value.decode(encoding).replace("\x00", "")
                        break
                    except UnicodeDecodeError:
                        continue
    except AttributeError:
        return


def pixel_size_from_metadata(image: Image.Image) -> Tuple[Optional[float], Optional[str]]:
    """Read X pixel size from common ZEISS, OME, and ImageJ TIFF metadata."""
    texts = list(metadata_texts(image))
    number = r"([0-9]+(?:\.[0-9]*)?(?:[eE][+-]?[0-9]+)?)"
    unit = r"(nm|[uµμ]m|mm|m|microns?)"

    # ZEISS SEM private metadata. Use the named pixel-size field rather than
    # magnification or a generic field width, which can be ambiguous.
    pattern = re.compile(r"Image\s+Pixel\s+Size\s*=\s*" + number + r"\s*" + unit, re.I)
    for text in texts:
        match = pattern.search(text)
        if match:
            value = to_um(match.group(1), match.group(2))
            if value:
                return value, "ZEISS Image Pixel Size metadata"

    # OME-XML TIFF metadata.
    value_pattern = re.compile(r'PhysicalSizeX=["\']' + number + r'["\']', re.I)
    unit_pattern = re.compile(r'PhysicalSizeXUnit=["\']([^"\']+)["\']', re.I)
    for text in texts:
        value_match = value_pattern.search(text)
        if value_match:
            unit_match = unit_pattern.search(text)
            ome_unit = unit_match.group(1) if unit_match else "um"
            value = to_um(value_match.group(1), ome_unit)
            if value:
                return value, "OME PhysicalSizeX metadata"

    # ImageJ descriptions sometimes state an explicit pixel width.
    pattern = re.compile(r"pixel[_ ]width\s*=\s*" + number + r"\s*" + unit, re.I)
    for text in texts:
        match = pattern.search(text)
        if match:
            value = to_um(match.group(1), match.group(2))
            if value:
                return value, "ImageJ pixel width metadata"

    return None, None


def windows_to_wsl_path(raw_path: str) -> Path:
    """Accept either a Linux/WSL path or a Windows drive path such as C:\\data."""
    match = re.match(r"^([A-Za-z]):[\\/](.*)$", raw_path)
    if match:
        drive, rest = match.groups()
        return Path("/mnt") / drive.lower() / Path(rest.replace("\\", "/"))
    return Path(raw_path).expanduser()


def minmax_scale(image: Image.Image) -> Image.Image:
    """Linearly stretch the image's own minimum and maximum to 0-255."""
    if not image.mode.startswith("I"):
        return ImageOps.autocontrast(image.convert("L"))
    wide = image.convert("I")
    low, high = wide.getextrema()
    if high == low:
        return Image.new("L", wide.size)
    scale = 255 / (high - low)
    offset = -low * scale
    return wide.point(lambda value: value * scale + offset).convert("L")


def nice_bar_um(field_width_um: float, fraction: float) -> float:
    """Round length (1, 2 or 5 x 10^n µm) closest to `fraction` of the field width."""
    target = field_width_um * fraction
    exponent = math.floor(math.log10(target))
    candidates = [
        step * 10.0 ** power
        for power in (exponent - 1, exponent, exponent + 1)
        for step in (1, 2, 5)
    ]
    return min(candidates, key=lambda length: abs(math.log(length / target)))


def load_font(size: int) -> Tuple[ImageFont.ImageFont, bool]:
    """A scalable font and whether it can draw "µ"; Pillow's built-in font cannot."""
    try:
        return ImageFont.truetype("DejaVuSans.ttf", size), True
    except OSError:
        return ImageFont.load_default(size=size), False


def format_length(length_um: float, micro_sign: bool) -> str:
    if length_um >= 1000:
        return f"{length_um / 1000:g} mm"
    if length_um < 1:
        return f"{length_um * 1000:g} nm"
    return f"{length_um:g} {'µm' if micro_sign else 'um'}"


def add_bar(
    image: Image.Image,
    bar_pixels: int,
    position: str,
    length_um: float,
) -> Image.Image:
    canvas = image.convert("RGB")
    width, height = canvas.size
    margin = max(12, round(min(width, height) * 0.035))
    thickness = max(4, round(height * 0.008))
    draw = ImageDraw.Draw(canvas)

    right_aligned = position.endswith("right")
    bottom_aligned = position.startswith("bottom")
    bar_left = width - margin - bar_pixels if right_aligned else margin
    bar_top = height - margin - thickness if bottom_aligned else margin

    # The white rectangle has the exact calibrated length.
    draw.rectangle(
        (bar_left, bar_top, bar_left + bar_pixels - 1, bar_top + thickness - 1),
        fill="white",
    )

    # Label centred on the bar: above it at the bottom, below it at the top.
    font, micro_sign = load_font(max(10, round(height * 0.035)))
    label = format_length(length_um, micro_sign)
    left, top, right, bottom = draw.textbbox((0, 0), label, font=font)
    text_width, text_height = right - left, bottom - top
    gap = thickness
    text_x = bar_left + (bar_pixels - text_width) / 2
    text_x = min(max(text_x, margin), width - margin - text_width)
    text_y = bar_top - gap - text_height if bottom_aligned else bar_top + thickness + gap
    draw.text((text_x - left, text_y - top), label, font=font, fill="white")
    return canvas


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Add a calibrated scale bar to every 2D TIFF in a folder and export PNGs."
    )
    parser.add_argument("input_folder", help="Folder containing .tif/.tiff images")
    parser.add_argument(
        "--output-dir", help="Output folder (default: <input>/png_with_scalebar)"
    )
    parser.add_argument(
        "--bar-um", type=float,
        help="Fixed scale-bar length in µm for every image (default: chosen per image, see --bar-fraction)",
    )
    parser.add_argument(
        "--bar-fraction", type=float, default=0.1,
        help="Without --bar-um, use the round length (1, 2, 5 x 10^n) closest to this "
             "fraction of the image width (default: 0.1)",
    )
    parser.add_argument(
        "--pixel-size-um", type=float,
        help="Override metadata with a pixel width in µm/pixel (applied to every image)",
    )
    parser.add_argument(
        "--position", choices=("bottom-right", "bottom-left", "top-right", "top-left"),
        default="bottom-right", help="Scale-bar position (default: bottom-right)",
    )
    parser.add_argument(
        "--minmax", action="store_true",
        help="Stretch each image's minimum and maximum gray value to 0-255 before adding the bar",
    )
    parser.add_argument("--recursive", action="store_true", help="Search subfolders recursively")
    parser.add_argument("--overwrite", action="store_true", help="Replace existing output PNGs")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    input_dir = windows_to_wsl_path(args.input_folder).resolve()
    output_dir = (
        windows_to_wsl_path(args.output_dir).resolve()
        if args.output_dir else input_dir / "png_with_scalebar"
    )

    if not input_dir.is_dir():
        print(f"ERROR: input folder does not exist: {input_dir}", file=sys.stderr)
        return 2
    if any(value is not None and value <= 0
           for value in (args.bar_um, args.pixel_size_um, args.bar_fraction)):
        print("ERROR: --bar-um, --bar-fraction and --pixel-size-um must be positive", file=sys.stderr)
        return 2

    globber = input_dir.rglob if args.recursive else input_dir.glob
    files = sorted(set(globber("*.tif")) | set(globber("*.tiff")) |
                   set(globber("*.TIF")) | set(globber("*.TIFF")))
    if not files:
        print(f"ERROR: no TIFF images found in {input_dir}", file=sys.stderr)
        return 2

    completed = skipped = failed = 0
    for source in files:
        relative = source.relative_to(input_dir)
        destination = output_dir / relative.parent / f"{source.stem}_scalebar.png"
        if destination.exists() and not args.overwrite:
            print(f"SKIP  {destination} (already exists)")
            skipped += 1
            continue
        try:
            with Image.open(source) as image:
                image.seek(0)
                pixel_size, calibration_source = pixel_size_from_metadata(image)
                if args.pixel_size_um is not None:
                    pixel_size = args.pixel_size_um
                    calibration_source = "--pixel-size-um override"
                if not pixel_size:
                    raise ValueError(
                        "no supported pixel calibration found; supply --pixel-size-um"
                    )

                bar_um = args.bar_um or nice_bar_um(image.width * pixel_size, args.bar_fraction)
                bar_pixels = round(bar_um / pixel_size)
                if bar_pixels < 1:
                    raise ValueError("scale bar is less than one pixel at this calibration")
                if bar_pixels > image.width * 0.8:
                    raise ValueError(
                        f"{bar_um:g} µm bar would be {bar_pixels} px, over 80% of image width"
                    )

                pixels = minmax_scale(image) if args.minmax else image
                result = add_bar(pixels, bar_pixels, args.position, bar_um)
                destination.parent.mkdir(parents=True, exist_ok=True)
                result.save(destination, format="PNG", optimize=True)
                print(
                    f"OK    {source.name} -> {destination} | "
                    f"{pixel_size:.6g} µm/px, bar={bar_um:g} µm = {bar_pixels} px ({calibration_source})"
                )
                completed += 1
        except Exception as exc:
            print(f"ERROR {source}: {exc}", file=sys.stderr)
            failed += 1

    print(f"Finished: {completed} written, {skipped} skipped, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
