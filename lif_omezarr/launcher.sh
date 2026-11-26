



module load Nextflow/24.10.4


cd /g/schwab/marco/repos/image_processing/lif_omezarr

nextflow run main.nf -profile local \
  --input_dir /g/schwab/marco/projects/osFISH/block_screens/Vigo_blocks_20250818 \
  --outdir /scratch/rheinnec/ome \
  --workflow_stage all \
  --s3_prefix s3embl/temscreen \
  --container_lif /g/schwab/marco/container_legacy/lif_omezarr.sif \
  --container_mc /g/schwab/marco/container_devel/EMBL_mc_2024-05-03T11-21-07Z.sif \
  --mc_config_dir "$HOME/.mc" \
  --sheet_mode google \
  --sheet_url "https://docs.google.com/spreadsheets/d/1vFMQKq8MDs3nURapyu6odc58IlkWsWXj0sKeb06NLnE/edit?gid=0#gid=0" \
  --sheet_name block_screens \
  --google_key /g/schwab/marco/repos/tem_classification/trec-tem-screen-e98a2e03f58b.json \
  -resume
  
  
  
  
  
  