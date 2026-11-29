`timescale 1ns/1ps

module tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dma_pkg::*;
  import apb_pkg::*;

  localparam int ADDR_WIDTH = APB_AW;
  localparam int DATA_WIDTH = APB_DW;

  logic pclk;
  logic presetn;
  logic [NUM_CH-1:0] ch_irq;
  logic irq;
  ch_cfg_t ch_cfg [NUM_CH];
  logic start_pulse [NUM_CH];
  logic done_pulse [NUM_CH];
  logic err_pulse [NUM_CH];
  logic [3:0] err_code [NUM_CH];
  logic busy_sync [NUM_CH];
  logic [15:0] xfer_cnt [NUM_CH];
  logic srst_ack;
  logic glbl_en;
  logic srst_pulse;

  initial begin
    pclk = 1'b0;
    forever #5 pclk = ~pclk;
  end

  initial begin
    presetn = 1'b0;
    repeat (5) @(posedge pclk);
    presetn = 1'b1;
  end

  initial begin
    srst_ack = 1'b0;
    for (int i = 0; i < NUM_CH; i++) begin
      done_pulse[i] = 1'b0;
      err_pulse[i] = 1'b0;
      err_code[i] = '0;
      busy_sync[i] = 1'b0;
      xfer_cnt[i] = '0;
    end
  end

  apb_if #(ADDR_WIDTH, DATA_WIDTH) apb_vif (
    .pclk(pclk),
    .presetn(presetn)
  );

  dma_apb_csr u_dut (
    .pclk(pclk),
    .presetn(presetn),
    .psel_i(apb_vif.psel),
    .penable_i(apb_vif.penable),
    .pwrite_i(apb_vif.pwrite),
    .paddr_i(apb_vif.paddr),
    .pwdata_i(apb_vif.pwdata),
    .prdata_o(apb_vif.prdata),
    .pready_o(apb_vif.pready),
    .pslverr_o(apb_vif.pslverr),
    .ch_cfg_o(ch_cfg),
    .start_pulse_o(start_pulse),
    .done_pulse_i(done_pulse),
    .err_pulse_i(err_pulse),
    .err_code_i(err_code),
    .busy_sync_i(busy_sync),
    .xfer_cnt_i(xfer_cnt),
    .srst_ack_i(srst_ack),
    .glbl_en_o(glbl_en),
    .srst_pulse_o(srst_pulse),
    .ch_irq_o(ch_irq),
    .irq_o(irq)
  );

  initial begin
    uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::set(null, "uvm_test_top", "vif", apb_vif);
    run_test();
  end

`ifdef DUMP_WAVE
  initial begin
    string wave_file;
    if (!$value$plusargs("WAVE_FILE=%s", wave_file)) begin
      wave_file = "wave/apb_smoke_test_1.fsdb";
    end
    $fsdbDumpfile(wave_file);
    $fsdbDumpvars(0, tb_top);
  end
`endif

  initial begin
    #fafafa;
    `uvm_fatal("TB_TOP", "Simulation timeout")
  end
endmodule
