# SEM TIFF to PNG with a calibrated scale bar

This command processes all 2D `.tif`/`.tiff` files in a folder, overlays a plain
white 5 µm scale bar without a border or text, and writes PNG files to a new
`png_with_scalebar` folder. It reads the
`Image Pixel Size` calibration embedded by ZEISS SEM software. OME and ImageJ
pixel-width metadata are also supported.

The program stops for an uncalibrated image instead of silently drawing an
incorrect bar. For such images, provide the known pixel width with
`--pixel-size-um`.

## Run using the container

From WSL, change to this directory and build once:

```bash
cd /mnt/c/repos/image_processing/sem_to_png
apptainer build sem-scalebar.sif sem-scalebar.def
```

Run it on the example folder (quote paths if they contain spaces):

```bash
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif \
  '/mnt/c/projects/image_processing/SEM_to_png/Forst_2026-07-25'
```

The script also accepts a Windows-style input path when invoked from WSL:

```bash
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif \
  'C:\projects\image_processing\SEM_to_png\Forst_2026-07-25'
```

By default, results are named like `forst01_scalebar.png` and are placed under:

```text
Forst_2026-07-25/png_with_scalebar/
```

Existing files are not replaced unless `--overwrite` is supplied.

## Useful options

```bash
# Explicit calibration for TIFFs without supported metadata
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER \
  --pixel-size-um 0.01607

# Choose another output folder and bar position
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER \
  --output-dir OUTPUT_FOLDER --position bottom-left

# Include TIFF files in subfolders
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER --recursive
```

See every option with:

```bash
apptainer run sem-scalebar.sif --help
```
