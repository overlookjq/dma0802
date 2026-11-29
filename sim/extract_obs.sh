#!/bin/bash
set -e
tool=/home/jjt/install/synopsys/verdi/verdi/T-2022.06/bin/fsdbreport
cd /home/jjt/axi/sim
for ch in 0 1; do
  "$tool" "wave/obs_r_slverr_delay64_ch$ch.fsdb" -bt 350ns -et 1300ns -cn 0 \
    -s /dma_tb_top/u_dut/rd_grant \
    -s /dma_tb_top/u_dut/arb_rd_id \
    -s /dma_tb_top/u_dut/arvalid_o \
    -s /dma_tb_top/u_dut/arready_i \
    -s /dma_tb_top/u_dut/arid_o \
    -s /dma_tb_top/u_dut/ch_irq_o \
    -s /dma_tb_top/u_dut/paddr_i \
    -s /dma_tb_top/u_dut/prdata_o \
    -s /dma_tb_top/u_dut/psel_i \
    -s /dma_tb_top/u_dut/penable_i \
    -o "log/obs_ch$ch_selected.txt" >/dev/null
done
