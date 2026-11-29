#!/bin/bash
set -e
cd /home/jjt/axi/sim
covdir=./cov/fcov_regression_unique_20260825
make build DUMP_WAVE=0 DEBUG=1 COV=1 COV_DIR="$covdir" > log/cfg_combo_offsets_cov_build.console 2>&1
for path in CFG_ALIGN_SRC_DST CFG_ALIGN_SRC_XSIZE CFG_ALIGN_DST_XSIZE CFG_ALIGN_ALL; do
  tag=cfg_combo_offsets_${path}_pass
  make sim DUMP_WAVE=0 DEBUG=1 COV=1 COV_DIR="$covdir" tc=tc_dma_error seed=1 pl=UVM_LOW COV_TAG="$tag" \
    EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=$path +FCOV_ERROR_CH=0" > "log/${tag}.console" 2>&1
  ! grep -Eq 'UVM_(ERROR|FATAL)[[:space:]]*:[[:space:]]*[1-9]' "log/${tag}.console"
done
grep -h 'CG_SETUP_ERROR|priority_check' log/cfg_combo_offsets_*_pass.console
