# SEM TIFF to PNG with a calibrated scale bar

This command processes all 2D `.tif`/`.tiff` files in a folder, overlays a white
scale bar with its length written above it, and writes PNG files to a new
`png_with_scalebar` folder. The bar length is chosen per image: the round value
(1, 2 or 5 × 10ⁿ) closest to 10% of the image width, e.g. 10 µm for a 100 µm
wide image. `--bar-um` sets one fixed length for all images and
`--bar-fraction` changes the 10%. It reads the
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


```bash
apptainer run --bind /g /g/schwab/marco/container_legacy/sem-scalebar.sif \
  '/g/schwab/marco/sem/2026-08-20/F'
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

# Fixed 5 µm bar for every image, or bars of about 20% of the image width
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER --bar-um 5
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER --bar-fraction 0.2

# Choose another output folder and bar position
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER \
  --output-dir OUTPUT_FOLDER --position bottom-left

# Stretch each image's own minimum and maximum gray value to 0-255
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER --minmax

# Include TIFF files in subfolders
apptainer run --bind /mnt/c:/mnt/c sem-scalebar.sif INPUT_FOLDER --recursive
```

See every option with:

```bash
apptainer run sem-scalebar.sif --help
```
