`timescale 1ns/1ps

module dma_tb_top;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import dma_pkg::*;
  import apb_pkg::*;
  import axi_pkg::*;

  logic pclk;
  logic presetn;
  logic aclk;
  logic aresetn;
  logic [NUM_CH-1:0] ch_irq;
  logic irq;
  real pclk_period_ns, aclk_period_ns, aclk_phase_ns, sim_timeout_ns;
  event cfg_ready;

  initial begin
    pclk_period_ns = 10.0;
    aclk_period_ns = 8.0;
    aclk_phase_ns = 0.0;
    sim_timeout_ns = 1000000.0;
    void'($value$plusargs("PCLK_PERIOD_NS=%f", pclk_period_ns));
    void'($value$plusargs("ACLK_PERIOD_NS=%f", aclk_period_ns));
    void'($value$plusargs("ACLK_PHASE_NS=%f", aclk_phase_ns));
    void'($value$plusargs("SIM_TIMEOUT_NS=%f", sim_timeout_ns));
    if (pclk_period_ns <= 0.0 || aclk_period_ns <= 0.0 ||
        aclk_phase_ns < 0.0 || sim_timeout_ns <= 0.0)
      $fatal(1, "PCLK/ACLK periods and SIM timeout must be >0; ACLK phase must be >=0");
    // Delta-cycle release guarantees every time-zero consumer is waiting.
    #0 -> cfg_ready;
  end

  initial begin
    @cfg_ready;
    pclk = 1'b0;
    forever #(pclk_period_ns / 2.0) pclk = ~pclk;
  end

  initial begin
    @cfg_ready;
    aclk = 1'b0;
    #(aclk_phase_ns);
    forever #(aclk_period_ns / 2.0) aclk = ~aclk;
  end

  initial begin
    presetn = 1'b0;
    aresetn = 1'b0;
    repeat (5) @(posedge pclk);
    presetn = 1'b1;
    repeat (3) @(posedge aclk);
    aresetn = 1'b1;
  end

  apb_if #(APB_AW, APB_DW) apb_vif (
    .pclk(pclk),
    .presetn(presetn)
  );

  axi_if #(AXI_IW, AXI_AW, AXI_DW) axi_vif (
    .aclk(aclk),
    .aresetn(aresetn)
  );

  dma_irq_if #(NUM_CH) irq_vif (.pclk(pclk), .presetn(presetn));

  // Compatibility aliases for legacy tests; DUT drives irq_vif directly.
  assign irq    = irq_vif.irq;
  assign ch_irq = irq_vif.ch_irq;

  dma_top u_dut (
    .pclk      (pclk),
    .presetn   (presetn),
    .psel_i    (apb_vif.psel),
    .penable_i (apb_vif.penable),
    .pwrite_i  (apb_vif.pwrite),
    .paddr_i   (apb_vif.paddr),
    .pwdata_i  (apb_vif.pwdata),
    .prdata_o  (apb_vif.prdata),
    .pready_o  (apb_vif.pready),
    .pslverr_o (apb_vif.pslverr),
    .aclk      (aclk),
    .aresetn   (aresetn),
    .arid_o    (axi_vif.arid),
    .araddr_o  (axi_vif.araddr),
    .arlen_o   (axi_vif.arlen),
    .arsize_o  (axi_vif.arsize),
    .arburst_o (axi_vif.arburst),
    .arvalid_o (axi_vif.arvalid),
    .arready_i (axi_vif.arready),
    .rid_i     (axi_vif.rid),
    .rdata_i   (axi_vif.rdata),
    .rresp_i   (axi_vif.rresp),
    .rlast_i   (axi_vif.rlast),
    .rvalid_i  (axi_vif.rvalid),
    .rready_o  (axi_vif.rready),
    .awid_o    (axi_vif.awid),
    .awaddr_o  (axi_vif.awaddr),
    .awlen_o   (axi_vif.awlen),
    .awsize_o  (axi_vif.awsize),
    .awburst_o (axi_vif.awburst),
    .awvalid_o (axi_vif.awvalid),
    .awready_i (axi_vif.awready),
    .wdata_o   (axi_vif.wdata),
    .wstrb_o   (axi_vif.wstrb),
    .wlast_o   (axi_vif.wlast),
    .wvalid_o  (axi_vif.wvalid),
    .wready_i  (axi_vif.wready),
    .bid_i     (axi_vif.bid),
    .bresp_i   (axi_vif.bresp),
    .bvalid_i  (axi_vif.bvalid),
    .bready_o  (axi_vif.bready),
    .ch_irq_o  (irq_vif.ch_irq),
    .irq_o     (irq_vif.irq)
  );

  // M6 TB-only observation of the direct dma_top.u_arb connections.  The
  // protected dma_arb implementation cannot be elaborated with a VCS bind;
  // this observes the identical req/grant/id nets and drives nothing.
  dma_arb_bind_checker u_dma_arb_bind_checker (
    .aclk(aclk), .aresetn(aresetn),
    .rd_req_packed(u_dut.rd_req_packed), .rd_grant(u_dut.rd_grant),
    .rd_busy(u_dut.rd_busy), .arb_rd_id(u_dut.arb_rd_id),
    .arid_o(axi_vif.arid), .arvalid_o(axi_vif.arvalid), .arready_i(axi_vif.arready)
  );

  initial begin
    uvm_config_db #(virtual apb_if #(APB_AW, APB_DW))::set(null, "uvm_test_top", "vif", apb_vif);
    uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::set(null, "uvm_test_top", "axi_vif", axi_vif);
    uvm_config_db #(virtual dma_irq_if #(NUM_CH))::set(null, "uvm_test_top.env.irq_monitor", "vif", irq_vif);
    run_test();
  end

`ifdef DUMP_WAVE
  initial begin
    string wave_file;
    if (!$value$plusargs("WAVE_FILE=%s", wave_file)) wave_file = "dma_smoke.fsdb";
    $fsdbDumpfile(wave_file);
    $fsdbDumpvars(0, dma_tb_top);
  end
`endif

  initial begin
    @cfg_ready;
    #(sim_timeout_ns);
    `uvm_fatal("DMA_TB_TOP", "Simulation timeout")
  end
endmodule
