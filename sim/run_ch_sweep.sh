#!/bin/bash
set -euo pipefail
cd /home/jjt/axi/sim
for ch in 1 2 3; do
  make sim COV=1 COV_DIR=./cov/fcov_regression_unique_20260825 DUMP_WAVE=0 DEBUG=0 pl=UVM_LOW tc=tc_dma_error COV_TAG=tc_dma_error_R_SLVERR_DELAY64_CH${ch} seed=1 EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=R_SLVERR_DELAY64 +FCOV_ERROR_CH=${ch}" > log/error_R_SLVERR_DELAY64_CH${ch}.console 2>&1
  make sim COV=1 COV_DIR=./cov/fcov_regression_unique_20260825 DUMP_WAVE=0 DEBUG=0 pl=UVM_LOW tc=tc_dma_error COV_TAG=tc_dma_error_B_DECERR_DELAY64_CH${ch} seed=1 EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=B_DECERR_DELAY64 +FCOV_ERROR_CH=${ch}" > log/error_B_DECERR_DELAY64_CH${ch}.console 2>&1
done
grep -H -E 'UVM_(ERROR|FATAL)' log/error_R_SLVERR_DELAY64_CH*.console log/error_B_DECERR_DELAY64_CH*.console
