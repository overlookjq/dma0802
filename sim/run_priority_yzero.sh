#!/usr/bin/env bash
set -u
cd /home/jjt/axi/sim
mkdir -p log
paths=(CFG_ALIGN_DST_OVER_CFG CFG_ALIGN_XSIZE_OVER_CFG CFG_ALIGN_SRC_DST_OVER_CFG CFG_ALIGN_SRC_XSIZE_OVER_CFG CFG_ALIGN_DST_XSIZE_OVER_CFG CFG_ALIGN_ALL_OVER_CFG)
: > log/priority_yzero_summary.txt
for path in "${paths[@]}"; do
  log="log/priority_yzero_${path}.console"
  make sim DUMP_WAVE=0 DEBUG=1 COV=0 tc=tc_dma_error seed=1 pl=UVM_LOW EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=${path} +FCOV_ERROR_CH=0" > "${log}" 2>&1
  rc=$?
  if grep -q 'got ERR_CODE=4' "${log}" && grep -q 'exp=ALIGN_ERR act=CFG_ERR' "${log}" && grep -Eq 'UVM_ERROR[[:space:]]*:[[:space:]]*2' "${log}" && ! grep -Eq 'UVM_FATAL[[:space:]]*:[[:space:]]*[1-9]' "${log}"; then
    result=EXPECTED_CFG_ERR_DEFECT
  else
    result=UNEXPECTED
  fi
  printf '%s %s make_rc=%s\n' "${path}" "${result}" "${rc}" | tee -a log/priority_yzero_summary.txt
done
cat log/priority_yzero_summary.txt
