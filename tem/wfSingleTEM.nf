params.input_mrc = params.input_mrc ?: null
params.image_name = params.image_name ?: null
params.req_mem = params.req_mem ?: 32
params.workflow_stage = params.workflow_stage ?: "all"
params.script_dir = params.script_dir ?: baseDir.toString()
params.outdir = params.outdir ?: "${baseDir}/processed"
params.pngdir = params.pngdir ?: "${baseDir}/pngs"
params.logdir = params.logdir ?: "${baseDir}/logs"
params.imod_dir = params.imod_dir ?: "/g/easybuild/x86_64/Rocky/8/haswell/software/IMOD/5.1.0-foss-2023a-CUDA-12.1.1"
params.s3_bucket = params.s3_bucket ?: "s3embl/temscreen"
params.sheet_mode = params.sheet_mode ?: "google"
params.sheet_url = params.sheet_url ?: null
params.sheet_name = params.sheet_name ?: "collection_table"
params.google_key = params.google_key ?: "${params.script_dir}/service-account.json"
params.local_collection_table = params.local_collection_table ?: "${params.logdir}/collection_table.tsv"
params.zarr_format = params.zarr_format ?: 2
params.pixel_scale_x = params.pixel_scale_x ?: 1.766
params.pixel_scale_y = params.pixel_scale_y ?: 1.766
params.gradient_mode = params.gradient_mode ?: "auto"
params.gradient_threshold = params.gradient_threshold ?: 0.18
params.gradient_downsample = params.gradient_downsample ?: 16
params.gradient_background_sigma = params.gradient_background_sigma ?: 20
params.gradient_chunk_rows = params.gradient_chunk_rows ?: 2048
params.png_segmentation = params.png_segmentation ?: "FALSE"
params.png_qc_factor = params.png_qc_factor ?: 16

process STAGEMRC {
    cpus 1
    memory "1 GB"
    time "10m"

    publishDir { "${params.outdir}/${filename}" }, mode: "copy"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(raw_mrc, stageAs: "input/source.mrc"), val(req_mem)

    output:
    tuple val(filename), path("${filename}.mrc"), val(req_mem), emit: staged_mrc

    script:
    """
    cp "${raw_mrc}" "${filename}.mrc"
    """
}

process JUSTBLEND {
    cpus 1
    memory "2GB"
    time "1h"

    errorStrategy "retry"
    maxRetries 1

    publishDir { "${params.outdir}/${filename}" }, mode: "copy"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(raw_mrc), val(req_mem)

    output:
    tuple val(filename), path("*_blend.mrc"), path("*.pl"), path(raw_mrc), val(req_mem), emit: justblend_tup

    script:
    """
    export IMOD_DIR="${params.imod_dir}"
    export AUTODOC_DIR=\$IMOD_DIR/autodoc
    export PATH=\$IMOD_DIR/bin:\$PATH
    justblend "${raw_mrc}"
    """
}

process CORRECTIONBLEND {
    cpus 1
    memory "5GB"
    time "1h"

    publishDir { "${params.outdir}/${filename}" }, mode: "copy"
    containerOptions "--bind /home --bind /scratch"

    input:
    tuple val(filename), path(blend_mrc), path(blend_pl), path(raw_mrc), val(req_mem)

    output:
    tuple val(filename), path("*correctionblend.mrc"), val(req_mem), emit: correctionblend_tup

    script:
    """
    export IMOD_DIR="${params.imod_dir}"
    export AUTODOC_DIR=\$IMOD_DIR/autodoc
    export PATH=\$IMOD_DIR/bin:\$PATH

    blendmont -imi "${raw_mrc}" -pli "${blend_pl}" -imo "${raw_mrc.baseName}_correctionblend.mrc" -int 2 -roo test1 -sloppy -sum
    """
}

process CORRECTGRADIENT {
    cpus 1
    memory { "${Math.min(Math.max((req_mem as Integer), 16), 96)}GB" }
    time "1h"

    publishDir { "${params.outdir}/${filename}" }, mode: "copy"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(correctionblend_mrc), val(req_mem)

    output:
    tuple val(filename), path("*_gradientcorrected.mrc"), val(req_mem), emit: corrected_mrc_tup
    path "*_gradient_qc.png", emit: gradient_qc
    path "*_gradient_metrics.tsv", emit: gradient_metrics

    script:
    """
    python3 "${params.script_dir}/correct_gradient.py" \
      --input "${correctionblend_mrc}" \
      --output "${correctionblend_mrc.baseName}_gradientcorrected.mrc" \
      --qc-png "${correctionblend_mrc.baseName}_gradient_qc.png" \
      --metrics "${correctionblend_mrc.baseName}_gradient_metrics.tsv" \
      --mode "${params.gradient_mode}" \
      --threshold "${params.gradient_threshold}" \
      --downsample "${params.gradient_downsample}" \
      --background-sigma "${params.gradient_background_sigma}" \
      --chunk-rows "${params.gradient_chunk_rows}"
    """
}

process EXTRACTIMAGESTATS {
    cpus 1
    memory "32GB"
    time "10m"

    publishDir "${params.logdir}/image_stats", mode: "copy"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(correctionblend_mrc), val(req_mem)

    output:
    tuple val(filename), path("*_image_stats.tsv"), emit: image_stats

    script:
    """
    python3 "${params.script_dir}/extract_image_stats.py" \
      --input "${correctionblend_mrc}" \
      --name "${filename}" \
      --output "${filename}_image_stats.tsv"
    """
}

process EXPORTOVPNG {
    cpus 1
    memory { "${Math.min(Math.max((req_mem as Integer), 16), 96)}GB" }
    time "1h"

    publishDir "${params.pngdir}", mode: "copy", pattern: "*.png"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(correctionblend_mrc), val(req_mem)

    output:
    path "*.png", emit: png_ov

    script:
    """
    python3 "${params.script_dir}/process_images.py" \
      -i "${correctionblend_mrc}" \
      -o "${correctionblend_mrc.baseName}.png" \
      --qc-output "${correctionblend_mrc.baseName}_coarse_mask_qc.png" \
      --image-label "${filename}" \
      --foreground "darker" \
      --threshold "otsu" \
      --sigma 5 \
      --padding 1000 \
      --mask-dilation-fraction 0.2 \
      --min-object-size 50000 \
      --threshold-scale 1 \
      --segmentation "${params.png_segmentation}" \
      --qc-factor "${params.png_qc_factor}"
    """
}

process EUBICONVERSION {
    cpus 1
    memory { "${Math.min(Math.max((req_mem as Integer) * 2, 32), 128)}GB" }
    time "1h"

    publishDir { "${params.outdir}/${filename}" }, mode: "copy"
    containerOptions "--bind /g --bind /home --bind /scratch"

    input:
    tuple val(filename), path(correctionblend_mrc), val(req_mem)

    output:
    tuple val(filename), path("${filename}_omezarr"), emit: omezarr_tup
    path "conversion_done.txt"

    script:
    """
    eubi to_zarr \
      "${correctionblend_mrc}" \
      "${filename}_omezarr" \
      --x_unit nm \
      --y_unit nm \
      --x_scale "${params.pixel_scale_x}" \
      --y_scale "${params.pixel_scale_y}" \
      --dimension_order xyzct \
      --squeeze True \
      --save_omexml True \
      --zar_format "${params.zarr_format}" \
      --auto_chunk True \
      --jvm_memory 8GB \
      --max_workers 1

    touch conversion_done.txt
    """
}

process S3UPLOAD {
    cpus 1
    memory "1 GB"
    time "10m"

    containerOptions "--bind /g --bind /scratch --bind /home"

    input:
    tuple val(filename), path(omezarr)

    output:
    tuple val(filename), val(omezarr.baseName), path("${filename}_s3_upload_done.txt"), emit: uploaded

    script:
    """
    mc cp "${omezarr}/" "${params.s3_bucket}/" -r
    touch "${filename}_s3_upload_done.txt"
    """
}

process MAKECOLLECTIONTABLE {
    cpus 1
    memory "1 GB"
    time "10m"

    publishDir "${params.logdir}", mode: "copy"
    containerOptions "--bind /g --bind /scratch --bind /home"

    input:
    tuple val(batch_id), val(filenames), val(zarr_names), path(upload_dones), path(image_stats)

    output:
    path "collection_table.tsv"
    path "done.tsv"

    script:
    def manifest_rows = (0..<filenames.size()).collect { i ->
        "${filenames[i]}\t${zarr_names[i]}\t${image_stats[i].name}"
    }
    def manifest_lines = ["image_name\tzarr_name\timage_stats"] + manifest_rows
    def manifest_args = manifest_lines.collect { line ->
        "'" + line.replace("'", "'\"'\"'") + "'"
    }.join(' ')
    """
    printf '%s\n' ${manifest_args} > batch_manifest.tsv

    Rscript "${params.script_dir}/make_single_collection_table.R" \
      --s3_bucket "${params.s3_bucket}" \
      --batch_manifest "batch_manifest.tsv" \
      --sheet_mode "${params.sheet_mode}" \
      --google_key "${params.google_key}" \
      --sheet_url "${params.sheet_url}" \
      --sheet_name "${params.sheet_name}" \
      --local_collection_table "collection_table.tsv"
    """
}

workflow {
    if (params.input_mrc == null) {
        error "Missing required parameter: --input_mrc /path/to/image.mrc-or-directory"
    }

    if (!(params.workflow_stage in ["process", "all"])) {
        error "params.workflow_stage must be 'process' or 'all'"
    }

    input_path = file(params.input_mrc, checkIfExists: true)
    input_is_directory = input_path.toFile().isDirectory()

    if (input_is_directory && params.image_name != null) {
        error "--image_name can only be used when --input_mrc points to one file"
    }

    input_files = input_is_directory \
        ? input_path.toFile().listFiles()
            .findAll { it.isFile() && it.name.toLowerCase().endsWith('.mrc') }
            .sort { a, b -> a.name <=> b.name }
            .collect { it.toPath() }
        : [input_path]

    if (input_files.isEmpty()) {
        error "No .mrc files found directly in input directory: ${input_path}"
    }

    input_records = input_files.collect { input_file ->
        def selected_name = params.image_name ?: input_file.baseName
        def safe_name = selected_name.replaceAll(/[^A-Za-z0-9_.-]/, "_")
        tuple(safe_name, input_file, params.req_mem)
    }

    output_names = input_records.collect { it[0] }
    duplicate_names = output_names.countBy { it }.findAll { name, count -> count > 1 }.keySet()
    if (!duplicate_names.isEmpty()) {
        error "Input files produce duplicate output names after sanitizing: ${duplicate_names.join(', ')}"
    }

    Channel
        .fromList(input_records)
        .set { mrc_ch }

    STAGEMRC(mrc_ch)
    JUSTBLEND(STAGEMRC.out.staged_mrc)
    CORRECTIONBLEND(JUSTBLEND.out.justblend_tup)
    CORRECTGRADIENT(CORRECTIONBLEND.out.correctionblend_tup)
    EXTRACTIMAGESTATS(CORRECTGRADIENT.out.corrected_mrc_tup)
    EXPORTOVPNG(CORRECTGRADIENT.out.corrected_mrc_tup)
    EUBICONVERSION(CORRECTGRADIENT.out.corrected_mrc_tup)

    if (params.workflow_stage == "all") {
        S3UPLOAD(EUBICONVERSION.out.omezarr_tup)

        S3UPLOAD.out.uploaded
            .join(EXTRACTIMAGESTATS.out.image_stats, by: 0)
            .map { filename, zarr_name, upload_done, image_stats ->
                tuple('batch', filename, zarr_name, upload_done, image_stats)
            }
            .groupTuple()
            .set { collection_batch_ch }

        MAKECOLLECTIONTABLE(collection_batch_ch)
    }
}
