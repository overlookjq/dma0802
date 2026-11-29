// =============================================================================
// File        : dma_top.sv
// Description : 2D-DMA Controller — Top-Level Integration
//               Two clock domains: pclk (APB) and aclk (AXI/DMA)
// =============================================================================
module dma_top
  import dma_pkg::*;
(
  // APB (pclk domain)
  input  logic              pclk,
  input  logic              presetn,
  input  logic              psel_i,
  input  logic              penable_i,
  input  logic              pwrite_i,
  input  logic [APB_AW-1:0] paddr_i,
  input  logic [APB_DW-1:0] pwdata_i,
  output logic [APB_DW-1:0] prdata_o,
  output logic              pready_o,
  output logic              pslverr_o,

  // AXI4 Master (aclk domain)
  input  logic              aclk,
  input  logic              aresetn,

  output logic [AXI_IW-1:0] arid_o,
  output logic [AXI_AW-1:0] araddr_o,
  output logic [7:0]        arlen_o,
  output logic [2:0]        arsize_o,
  output logic [1:0]        arburst_o,
  output logic              arvalid_o,
  input  logic              arready_i,

  input  logic [AXI_IW-1:0] rid_i,
  input  logic [AXI_DW-1:0] rdata_i,
  input  logic [1:0]        rresp_i,
  input  logic              rlast_i,
  input  logic              rvalid_i,
  output logic              rready_o,

  output logic [AXI_IW-1:0] awid_o,
  output logic [AXI_AW-1:0] awaddr_o,
  output logic [7:0]        awlen_o,
  output logic [2:0]        awsize_o,
  output logic [1:0]        awburst_o,
  output logic              awvalid_o,
  input  logic              awready_i,

  output logic [AXI_DW-1:0]   wdata_o,
  output logic [AXI_DW/8-1:0] wstrb_o,
  output logic                 wlast_o,
  output logic                 wvalid_o,
  input  logic                 wready_i,

  input  logic [AXI_IW-1:0]  bid_i,
  input  logic [1:0]         bresp_i,
  input  logic               bvalid_i,
  output logic               bready_o,

  // Interrupts
  output logic [NUM_CH-1:0] ch_irq_o,
  output logic              irq_o
);

  // ===========================================================================
  // Internal wires
  // ===========================================================================

  // CSR ↔ CDC  (pclk domain)
  ch_cfg_t    csr_ch_cfg      [NUM_CH];
  logic       csr_start_pulse [NUM_CH];
  logic       done_pulse_pclk [NUM_CH];
  logic       err_pulse_pclk  [NUM_CH];
  logic [3:0] err_code_pclk   [NUM_CH];
  logic       busy_pclk       [NUM_CH];
  logic       glbl_en;

  // CDC ↔ Channel  (aclk domain)
  logic       start_aclk [NUM_CH];
  ch_cfg_t    cfg_aclk   [NUM_CH];

  // Channel ↔ Arbiter  (aclk domain)
  logic        ch_rd_req  [NUM_CH];
  logic [31:0] ch_rd_addr [NUM_CH];
  logic [7:0]  ch_rd_len  [NUM_CH];
  logic        ch_wr_req  [NUM_CH];
  logic [31:0] ch_wr_addr [NUM_CH];
  logic [7:0]  ch_wr_len  [NUM_CH];

  // Channel status  (aclk domain)
  logic       busy_aclk       [NUM_CH];
  logic       done_pulse_aclk [NUM_CH];
  logic       err_pulse_aclk  [NUM_CH];
  logic [3:0] err_code_aclk   [NUM_CH];
  logic       ch_error        [NUM_CH];
  logic [15:0] ch_xfer_cnt   [NUM_CH];

  // Soft reset (aclk domain)
  logic        srst_pulse;
  logic        srst_pulse_aclk;
  logic [3:0]  srst_cnt_r;
  logic        srst_aclk_n;
  logic        srst_ack_aclk;
  logic        srst_ack_pclk;
  logic        aresetn_int;

  // Arbiter → AXI masters
  logic [AXI_IW-1:0] arb_rd_id,   arb_wr_id;
  logic [31:0]        arb_rd_addr, arb_wr_addr;
  logic [7:0]         arb_rd_len,  arb_wr_len;
  logic               rd_busy,     wr_busy;
  logic [NUM_CH-1:0]  rd_grant,    wr_grant;

  // FIFO interconnect
  logic [NUM_CH-1:0]  fifo_wr_en;
  logic [AXI_DW-1:0]  fifo_wdata;
  logic [NUM_CH-1:0]  fifo_full;
  logic [NUM_CH-1:0]  fifo_rd_en;
  logic [AXI_DW-1:0]  fifo_rdata [NUM_CH];
  logic [NUM_CH-1:0]  fifo_empty;

  // AXI master → channel FSM status
  logic [NUM_CH-1:0] rd_done, rd_err;
  logic [NUM_CH-1:0] wr_done, wr_err;

  // Arbiter request buses (packed, for port connection)
  logic [NUM_CH-1:0] rd_req_packed, wr_req_packed;
  genvar gv;
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : REQ_PACK
      assign rd_req_packed[gv] = ch_rd_req[gv];
      assign wr_req_packed[gv] = ch_wr_req[gv];
    end
  endgenerate

  // ===========================================================================
  // APB CSR
  // ===========================================================================
  dma_apb_csr u_csr (
    .pclk          (pclk),
    .presetn       (presetn),
    .psel_i        (psel_i),
    .penable_i     (penable_i),
    .pwrite_i      (pwrite_i),
    .paddr_i       (paddr_i),
    .pwdata_i      (pwdata_i),
    .prdata_o      (prdata_o),
    .pready_o      (pready_o),
    .pslverr_o     (pslverr_o),
    .ch_cfg_o      (csr_ch_cfg),
    .start_pulse_o (csr_start_pulse),
    .done_pulse_i  (done_pulse_pclk),
    .err_pulse_i   (err_pulse_pclk),
    .err_code_i    (err_code_pclk),
    .busy_sync_i   (busy_pclk),
    .xfer_cnt_i    (ch_xfer_cnt),
    .srst_ack_i    (srst_ack_pclk),
    .glbl_en_o     (glbl_en),
    .srst_pulse_o  (srst_pulse),
    .ch_irq_o      (ch_irq_o),
    .irq_o         (irq_o)
  );

  // ===========================================================================
  // Soft Reset CDC + 8-cycle counter + ACK (Fix 5)
  // ===========================================================================
  dma_pulse_sync u_srst_sync (
    .src_clk   (pclk),    .src_rst_n (presetn),
    .dst_clk   (aclk),    .dst_rst_n (aresetn),
    .pulse_in  (srst_pulse),  .pulse_out (srst_pulse_aclk)
  );

  always_ff @(posedge aclk or negedge aresetn) begin
    if (!aresetn)             srst_cnt_r <= '0;
    else if (srst_pulse_aclk) srst_cnt_r <= 4'd8;
    else if (|srst_cnt_r)     srst_cnt_r <= srst_cnt_r - 1'b1;
  end
  assign srst_aclk_n   = (srst_cnt_r == '0);
  assign srst_ack_aclk = (srst_cnt_r == 4'd1);
  assign aresetn_int   = aresetn & srst_aclk_n;

  dma_pulse_sync u_srst_ack_sync (
    .src_clk   (aclk),    .src_rst_n (aresetn),
    .dst_clk   (pclk),    .dst_rst_n (presetn),
    .pulse_in  (srst_ack_aclk),  .pulse_out (srst_ack_pclk)
  );

  // ===========================================================================
  // CDC Bridges (×NUM_CH)
  // ===========================================================================
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : CDC_INST
      dma_cdc_ctrl u_cdc (
        .pclk               (pclk),
        .presetn            (presetn),
        .start_pulse_i      (csr_start_pulse[gv] & glbl_en),
        .ch_cfg_i           (csr_ch_cfg[gv]),
        .busy_pclk_o        (busy_pclk[gv]),
        .aclk               (aclk),
        .aresetn            (aresetn),
        .start_aclk_o       (start_aclk[gv]),
        .ch_cfg_aclk_o      (cfg_aclk[gv]),
        .done_pulse_aclk_i  (done_pulse_aclk[gv]),
        .err_pulse_aclk_i   (err_pulse_aclk[gv]),
        .err_code_aclk_i    (err_code_aclk[gv]),
        .busy_aclk_i        (busy_aclk[gv]),
        .done_pulse_pclk_o  (done_pulse_pclk[gv]),
        .err_pulse_pclk_o   (err_pulse_pclk[gv]),
        .err_code_pclk_o    (err_code_pclk[gv])
      );
    end
  endgenerate

  // ===========================================================================
  // Channel FSMs (×NUM_CH)
  // ===========================================================================
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : CH_INST
      dma_channel #(.CH_ID(gv)) u_ch (
        .aclk         (aclk),
        .aresetn      (aresetn_int),
        .start_i      (start_aclk[gv]),
        .cfg_i        (cfg_aclk[gv]),
        .rd_req_o     (ch_rd_req[gv]),
        .rd_addr_o    (ch_rd_addr[gv]),
        .rd_len_o     (ch_rd_len[gv]),
        .rd_grant_i   (rd_grant[gv]),
        .wr_req_o     (ch_wr_req[gv]),
        .wr_addr_o    (ch_wr_addr[gv]),
        .wr_len_o     (ch_wr_len[gv]),
        .wr_grant_i   (wr_grant[gv]),
        .rd_done_i    (rd_done[gv]),
        .wr_done_i    (wr_done[gv]),
        .rd_err_i     (rd_err[gv]),
        .wr_err_i     (wr_err[gv]),
        .fifo_empty_i (fifo_empty[gv]),
        .busy_o       (busy_aclk[gv]),
        .done_pulse_o (done_pulse_aclk[gv]),
        .err_pulse_o  (err_pulse_aclk[gv]),
        .err_code_o   (err_code_aclk[gv]),
        .ch_error_o   (ch_error[gv]),
        .row_cnt_o    (ch_xfer_cnt[gv])
      );
    end
  endgenerate

  // ===========================================================================
  // Arbiter
  // ===========================================================================
  dma_arb u_arb (
    .rd_req_i      (rd_req_packed),
    .rd_grant_o    (rd_grant),
    .rd_addr_i     (ch_rd_addr),
    .rd_len_i      (ch_rd_len),
    .arb_rd_id_o   (arb_rd_id),
    .arb_rd_addr_o (arb_rd_addr),
    .arb_rd_len_o  (arb_rd_len),
    .rd_busy_i     (rd_busy),
    .wr_req_i      (wr_req_packed),
    .wr_grant_o    (wr_grant),
    .wr_addr_i     (ch_wr_addr),
    .wr_len_i      (ch_wr_len),
    .arb_wr_id_o   (arb_wr_id),
    .arb_wr_addr_o (arb_wr_addr),
    .arb_wr_len_o  (arb_wr_len),
    .wr_busy_i     (wr_busy)
  );

  // ===========================================================================
  // AXI Read Master
  // ===========================================================================
  logic rd_req_valid;
  assign rd_req_valid = |rd_req_packed & ~rd_busy;

  dma_axi_rd u_axi_rd (
    .aclk         (aclk),
    .aresetn      (aresetn_int),
    .req_valid_i  (rd_req_valid),
    .req_id_i     (arb_rd_id),
    .req_addr_i   (arb_rd_addr),
    .req_len_i    (arb_rd_len),
    .req_ready_o  (),
    .arid_o       (arid_o),
    .araddr_o     (araddr_o),
    .arlen_o      (arlen_o),
    .arsize_o     (arsize_o),
    .arburst_o    (arburst_o),
    .arvalid_o    (arvalid_o),
    .arready_i    (arready_i),
    .rid_i        (rid_i),
    .rdata_i      (rdata_i),
    .rresp_i      (rresp_i),
    .rlast_i      (rlast_i),
    .rvalid_i     (rvalid_i),
    .rready_o     (rready_o),
    .fifo_wr_en_o (fifo_wr_en),
    .fifo_wdata_o (fifo_wdata),
    .fifo_full_i  (fifo_full),
    .rd_done_o    (rd_done),
    .rd_err_o     (rd_err),
    .rd_busy_o    (rd_busy)
  );

  // ===========================================================================
  // AXI Write Master
  // ===========================================================================
  logic wr_req_valid;
  assign wr_req_valid = |wr_req_packed & ~wr_busy;

  dma_axi_wr u_axi_wr (
    .aclk         (aclk),
    .aresetn      (aresetn_int),
    .req_valid_i  (wr_req_valid),
    .req_id_i     (arb_wr_id),
    .req_addr_i   (arb_wr_addr),
    .req_len_i    (arb_wr_len),
    .req_ready_o  (),
    .awid_o       (awid_o),
    .awaddr_o     (awaddr_o),
    .awlen_o      (awlen_o),
    .awsize_o     (awsize_o),
    .awburst_o    (awburst_o),
    .awvalid_o    (awvalid_o),
    .awready_i    (awready_i),
    .wdata_o      (wdata_o),
    .wstrb_o      (wstrb_o),
    .wlast_o      (wlast_o),
    .wvalid_o     (wvalid_o),
    .wready_i     (wready_i),
    .bid_i        (bid_i),
    .bresp_i      (bresp_i),
    .bvalid_i     (bvalid_i),
    .bready_o     (bready_o),
    .fifo_rd_en_o (fifo_rd_en),
    .fifo_rdata_i (fifo_rdata),
    .fifo_empty_i (fifo_empty),
    .wr_done_o    (wr_done),
    .wr_err_o     (wr_err),
    .wr_busy_o    (wr_busy)
  );

  // ===========================================================================
  // Data FIFOs (×NUM_CH)
  // ===========================================================================
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : FIFO_INST
      dma_fifo #(.DEPTH(FIFO_DEPTH), .WIDTH(AXI_DW)) u_fifo (
        .clk   (aclk),
        .rst_n (aresetn_int & ~ch_error[gv]),
        .wr_en (fifo_wr_en[gv]),
        .wdata (fifo_wdata),
        .full  (fifo_full[gv]),
        .rd_en (fifo_rd_en[gv]),
        .rdata (fifo_rdata[gv]),
        .empty (fifo_empty[gv]),
        .count ()
      );
    end
  endgenerate

endmodule : dma_top
