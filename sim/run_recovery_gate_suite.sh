#!/bin/bash
set -u
cd /home/jjt/axi/sim
covdir=./cov/fcov_regression_unique_20260825
make build DUMP_WAVE=0 DEBUG=1 COV=1 COV_DIR="$covdir" > log/recovery_gate_cov_build.console 2>&1 || exit 1
cfg_paths=(
  CFG_ALIGN CFG_ALIGN_SRC_B0 CFG_ALIGN_SRC_B1
  CFG_ALIGN_DST CFG_ALIGN_DST_B0 CFG_ALIGN_DST_B1
  CFG_ALIGN_XSIZE CFG_ALIGN_XSIZE_B0 CFG_ALIGN_XSIZE_B1
  CFG_ALIGN_SRC_DST CFG_ALIGN_SRC_XSIZE CFG_ALIGN_DST_XSIZE
  CFG_ALIGN_ALL CFG_ALIGN_OVER_CFG CFG_STRIDE_SHORT
)
runtime_paths=(R_SLVERR_DELAY64 B_SLVERR_DELAY64 B_DECERR_DELAY64)
: > log/recovery_gate_suite.summary
run_one() {
  local path="$1" ch="$2" tag="$3"
  make sim DUMP_WAVE=0 DEBUG=1 COV=1 COV_DIR="$covdir" tc=tc_dma_error seed=1 pl=UVM_LOW \
    COV_TAG="$tag" EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=$path +FCOV_ERROR_CH=$ch" \
    > "log/${tag}.console" 2>&1
  local rc=$?
  if [ $rc -eq 0 ] && ! grep -Eq 'UVM_(ERROR|FATAL)[[:space:]]*:[[:space:]]*[1-9]' "log/${tag}.console"; then
    echo "PASS $tag" | tee -a log/recovery_gate_suite.summary
  else
    echo "FAIL $tag rc=$rc" | tee -a log/recovery_gate_suite.summary
  fi
}
for path in "${cfg_paths[@]}"; do
  run_one "$path" 0 "recovery_gate_${path}_ch0"
done
for path in "${runtime_paths[@]}"; do
  for ch in 0 1 2 3; do
    run_one "$path" "$ch" "recovery_gate_${path}_ch${ch}"
  done
done
grep -E '^(PASS|FAIL)' log/recovery_gate_suite.summary
if grep -q '^FAIL' log/recovery_gate_suite.summary; then exit 2; fi
