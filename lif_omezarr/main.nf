nextflow.enable.dsl=2

params.input_dir = params.input_dir ?: null
params.outdir = params.outdir ?: "lif_omezarr_results"
params.s3_prefix = params.containsKey("s3_prefix") ? params.s3_prefix.replaceAll('/+$', '') : ""
params.workflow_stage = params.workflow_stage ?: "process"
params.script_dir = params.containsKey("script_dir") ? params.script_dir : projectDir.toString()
params.mc_config_dir = params.containsKey("mc_config_dir") ? params.mc_config_dir : "${System.getenv('HOME')}/.mc"
params.sheet_mode = params.sheet_mode ?: "local"
params.sheet_url = params.containsKey("sheet_url") ? params.sheet_url : null
params.sheet_name = params.sheet_name ?: "collection_table"
params.google_key = params.containsKey("google_key") ? params.google_key : null

process DISCOVER_LIF_SCENES {
    tag { lif.simpleName }
    cpus 1
    memory "2 GB"
    time "30 min"

    input:
    path lif

    output:
    tuple path(lif), path("scenes/scene_*.json"), emit: scenes

    script:
    """
    python3 "${params.script_dir}/discover_lif.py" \
      --input "${lif}" \
      --outdir scenes
    """
}

process CONVERT_LIF_SCENE {
    tag { output_name }
    cpus 1
    memory { "${Math.min(Math.max(Math.ceil(nx * ny * nc * 2 * 3 / 1073741824) as int, 4), 64)} GB" }
    time "8 h"
    publishDir "${params.outdir}", mode: "copy", pattern: "*.ome.zarr"

    input:
    tuple path(lif), path(scene_json), val(scene_index), val(output_name),
          val(nt), val(nc), val(nz), val(ny), val(nx)

    output:
    tuple val(output_name), path("${output_name}.ome.zarr"), path("${output_name}.metadata.json"),
          emit: converted

    script:
    """
    python3 "${params.script_dir}/lif_to_omezarr.py" "${lif}" \
      --scene-index "${scene_index}" \
      --output-name "${output_name}" \
      --outdir . \
      --metadata-json "${output_name}.metadata.json"
    python3 "${params.script_dir}/validate_omezarr.py" "${output_name}.ome.zarr"
    """
}

process UPLOAD_OMEZARR {
    tag { output_name }
    cpus 1
    memory "1 GB"
    time "2 h"
    containerOptions { "--bind ${params.mc_config_dir}:/tmp/mc-config" }

    input:
    tuple val(output_name), path(omezarr), path(metadata)

    output:
    path "${output_name}.uploaded"

    script:
    """
    mc --config-dir /tmp/mc-config \
      cp "${omezarr}/" "${params.s3_prefix}/${output_name}.ome.zarr/" --recursive
    touch "${output_name}.uploaded"
    """
}

process MAKE_MOBIE_COLLECTION {
    cpus 1
    memory "1 GB"
    time "20 min"
    publishDir "${params.outdir}", mode: "copy"

    input:
    path metadata_files
    val upload_gate

    output:
    path "manifest.json", emit: manifest
    path "mobie_collection.tsv", emit: table

    script:
    def uriArg = params.s3_prefix ? "--s3-prefix '${params.s3_prefix}'" : ""
    """
    # Collection schema v3: MoBIE colors and OME-Zarr metadata contrast limits.
    python3 "${params.script_dir}/merge_manifests.py" ${metadata_files} --output manifest.json
    python3 "${params.script_dir}/make_collection_table.py" \
      --manifest manifest.json \
      --output mobie_collection.tsv \
      --local-uri-root "${params.outdir}" \
      ${uriArg}
    """
}

process UPLOAD_COLLECTION_TO_GOOGLE {
    cpus 1
    memory "1 GB"
    time "20 min"

    input:
    path collection_table
    path google_key

    output:
    path "google_sheet_uploaded.txt"

    script:
    """
    python3 "${params.script_dir}/upload_google_sheet.py" \
      --input "${collection_table}" \
      --google-key "${google_key}" \
      --sheet-url "${params.sheet_url}" \
      --sheet-name "${params.sheet_name}"
    printf '%s\n' "${params.sheet_url}" > google_sheet_uploaded.txt
    """
}

workflow {
    if (!params.input_dir) {
        error "Provide --input_dir /path/containing/lif/files"
    }
    if (!(params.workflow_stage in ["process", "all"])) {
        error "--workflow_stage must be 'process' or 'all'"
    }
    if (!(params.sheet_mode in ["local", "google"])) {
        error "--sheet_mode must be 'local' or 'google'"
    }
    if (params.sheet_mode == "google" && !params.sheet_url) {
        error "--sheet_url is required with --sheet_mode google"
    }
    if (params.sheet_mode == "google" && !params.google_key) {
        error "--google_key is required with --sheet_mode google"
    }
    lifs = Channel.fromPath("${params.input_dir}/**.lif", checkIfExists: true)
    DISCOVER_LIF_SCENES(lifs)

    scene_jobs = DISCOVER_LIF_SCENES.out.scenes.flatMap { lif, scene_files ->
        def files = scene_files instanceof List ? scene_files : [scene_files]
        files.collect { scene_file ->
            def item = new groovy.json.JsonSlurper().parse(scene_file.toFile())
            tuple(
                lif, scene_file, item.scene_index as int, item.output_name as String,
                item.shape_tczyx[0] as int, item.shape_tczyx[1] as int,
                item.shape_tczyx[2] as int, item.shape_tczyx[3] as int,
                item.shape_tczyx[4] as int
            )
        }
    }
    CONVERT_LIF_SCENE(scene_jobs)

    converted_for_collection = CONVERT_LIF_SCENE.out.converted
        .map { name, zarr, metadata -> metadata }
        .collect()

    if (params.workflow_stage == "all") {
        if (!params.s3_prefix) {
            error "--s3_prefix is required with --workflow_stage all"
        }
        UPLOAD_OMEZARR(CONVERT_LIF_SCENE.out.converted)
        collection_gate = UPLOAD_OMEZARR.out.collect()
    } else {
        collection_gate = Channel.value([])
    }
    MAKE_MOBIE_COLLECTION(converted_for_collection, collection_gate)

    if (params.sheet_mode == "google") {
        google_key_file = file(params.google_key, checkIfExists: true)
        UPLOAD_COLLECTION_TO_GOOGLE(
            MAKE_MOBIE_COLLECTION.out.table,
            Channel.value(google_key_file)
        )
    }

}
