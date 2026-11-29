#!/bin/bash
set -u
cd /home/jjt/axi/sim
: > log/cfg_combo_offsets.summary
for path in CFG_ALIGN_SRC_DST CFG_ALIGN_SRC_XSIZE CFG_ALIGN_DST_XSIZE CFG_ALIGN_ALL CFG_ALIGN_OVER_CFG; do
  make sim DUMP_WAVE=0 DEBUG=1 COV=0 tc=tc_dma_error seed=1 pl=UVM_LOW \
    EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=$path +FCOV_ERROR_CH=0" \
    > "log/cfg_combo_offsets_${path}.console" 2>&1
  rc=$?
  if [ $rc -eq 0 ] && ! grep -Eq 'UVM_(ERROR|FATAL)[[:space:]]*:[[:space:]]*[1-9]' "log/cfg_combo_offsets_${path}.console"; then
    echo "PASS $path" | tee -a log/cfg_combo_offsets.summary
  else
    echo "FAIL $path rc=$rc" | tee -a log/cfg_combo_offsets.summary
  fi
done
cat log/cfg_combo_offsets.summary
