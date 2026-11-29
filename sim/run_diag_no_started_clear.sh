#!/bin/bash
set -u
cd /home/jjt/axi
cp tb/dma_ref_model.sv tb/dma_ref_model.sv.diag_saved
restore() {
  cp tb/dma_ref_model.sv.diag_saved tb/dma_ref_model.sv
  rm -f tb/dma_ref_model.sv.diag_saved
  cd /home/jjt/axi/sim
  make build DUMP_WAVE=0 DEBUG=1 > log/diag_restore_current_build.console 2>&1
}
trap restore EXIT
sed -i '/if (tr.data\[1:0\] == 2.b11 && status_err_seen\[ch\]) started\[ch\] = 1.b0;/d' tb/dma_ref_model.sv
cd /home/jjt/axi/sim
make build DUMP_WAVE=0 DEBUG=1 > log/diag_no_started_clear_build.console 2>&1
make sim DUMP_WAVE=0 DEBUG=1 COV=0 tc=tc_dma_error seed=1 pl=UVM_LOW \
  EXTRA_SIM_ARGS="+FCOV_ERROR_PATH=R_SLVERR_DELAY64 +FCOV_ERROR_CH=0" \
  > log/diag_no_started_clear_r_slverr_ch0.console 2>&1
status=$?
echo "TEST_STATUS=$status"
exit 0
