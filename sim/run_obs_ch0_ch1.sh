#!/bin/bash
set -e
cd /home/jjt/axi/sim
make build DUMP_WAVE=1 DEBUG=1
for ch in 0 1; do
  make sim DUMP_WAVE=1 DEBUG=1 COV=0 tc=tc_dma_error seed=1 pl=UVM_LOW \
    WAVE_FILE=wave/obs_r_slverr_delay64_ch${ch}.fsdb \
    EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=R_SLVERR_DELAY64 +FCOV_ERROR_CH=${ch}" \
    > log/obs_r_slverr_delay64_ch${ch}.console 2>&1 || true
done
