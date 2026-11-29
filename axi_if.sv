interface axi_if #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) (
  input logic aclk,
  input logic aresetn
);
  localparam int STRB_WIDTH = DATA_WIDTH / 8;
  localparam logic [2:0] AXI_SIZE_8_BYTES = 3'b011;
  localparam logic [1:0] AXI_BURST_INCR   = 2'b01;

  logic [ID_WIDTH-1:0]   awid;
  logic [ADDR_WIDTH-1:0] awaddr;
  logic [7:0]            awlen;
  logic [2:0]            awsize;
  logic [1:0]            awburst;
  logic                  awvalid;
  logic                  awready;

  logic [DATA_WIDTH-1:0] wdata;
  logic [STRB_WIDTH-1:0] wstrb;
  logic                  wlast;
  logic                  wvalid;
  logic                  wready;

  logic [ID_WIDTH-1:0] bid;
  logic [1:0]          bresp;
  logic                bvalid;
  logic                bready;

  logic [ID_WIDTH-1:0]   arid;
  logic [ADDR_WIDTH-1:0] araddr;
  logic [7:0]            arlen;
  logic [2:0]            arsize;
  logic [1:0]            arburst;
  logic                  arvalid;
  logic                  arready;

  logic [ID_WIDTH-1:0] rid;
  logic [DATA_WIDTH-1:0] rdata;
  logic [1:0]          rresp;
  logic                rlast;
  logic                rvalid;
  logic                rready;

  // Slave BFM drives ready and response channels.  The DMA DUT drives the
  // address/data request channels.
  clocking slave_cb @(posedge aclk);
    default input #1step output #0;
    input  awid, awaddr, awlen, awsize, awburst, awvalid;
    output awready;
    input  wdata, wstrb, wlast, wvalid;
    output wready;
    output bid, bresp, bvalid;
    input  bready;
    input  arid, araddr, arlen, arsize, arburst, arvalid;
    output arready;
    output rid, rdata, rresp, rlast, rvalid;
    input  rready;
  endclocking

  clocking monitor_cb @(posedge aclk);
    default input #1step output #0;
    input awid, awaddr, awlen, awsize, awburst, awvalid, awready;
    input wdata, wstrb, wlast, wvalid, wready;
    input bid, bresp, bvalid, bready;
    input arid, araddr, arlen, arsize, arburst, arvalid, arready;
    input rid, rdata, rresp, rlast, rvalid, rready;
  endclocking

  function automatic bit burst_stays_within_4kb(
    input logic [ADDR_WIDTH-1:0] addr,
    input logic [7:0]            len,
    input logic [2:0]            size
  );
    int unsigned byte_count;
    byte_count = ($unsigned(len) + 1) << size;
    return ($unsigned(addr[11:0]) + byte_count) <= 4096;
  endfunction

  p_aw_stable_while_stalled: assert property (
    @(posedge aclk) disable iff (!aresetn)
      awvalid && !awready |=> awvalid && $stable({awid, awaddr, awlen, awsize, awburst})
  ) else $error("AXI protocol error: AW changed while stalled");

  p_w_stable_while_stalled: assert property (
    @(posedge aclk) disable iff (!aresetn)
      wvalid && !wready |=> wvalid && $stable({wdata, wstrb, wlast})
  ) else $error("AXI protocol error: W changed while stalled");

  p_ar_stable_while_stalled: assert property (
    @(posedge aclk) disable iff (!aresetn)
      arvalid && !arready |=> arvalid && $stable({arid, araddr, arlen, arsize, arburst})
  ) else $error("AXI protocol error: AR changed while stalled");

  p_aw_fixed_protocol: assert property (
    @(posedge aclk) disable iff (!aresetn)
      awvalid |-> (awsize == AXI_SIZE_8_BYTES && awburst == AXI_BURST_INCR)
  ) else $error("AXI fixed protocol error: AWSIZE must be 3'b011 and AWBURST must be 2'b01");

  p_ar_fixed_protocol: assert property (
    @(posedge aclk) disable iff (!aresetn)
      arvalid |-> (arsize == AXI_SIZE_8_BYTES && arburst == AXI_BURST_INCR)
  ) else $error("AXI fixed protocol error: ARSIZE must be 3'b011 and ARBURST must be 2'b01");

  p_w_fixed_strobe: assert property (
    @(posedge aclk) disable iff (!aresetn)
      wvalid |-> (wstrb == 8'hFF)
  ) else $error("AXI fixed protocol error: WSTRB must be 8'hFF on every valid write beat");

  p_aw_id_len_legal: assert property (
    @(posedge aclk) disable iff (!aresetn)
      awvalid |-> (awid <= 4'd3 && awlen <= 8'd15)
  ) else $error("AXI protocol error: AWID/AWLEN outside DMA normal-mode range");

  p_ar_id_len_legal: assert property (
    @(posedge aclk) disable iff (!aresetn)
      arvalid |-> (arid <= 4'd3 && arlen <= 8'd15)
  ) else $error("AXI protocol error: ARID/ARLEN outside DMA normal-mode range");

  // AXI INCR bursts must not cross a 4KB address boundary.  The monitor also
  // records directed near-boundary traffic so this is both an invariant and a
  // covered test scenario.
  p_aw_no_4kb_cross: assert property (
    @(posedge aclk) disable iff (!aresetn)
      awvalid |-> burst_stays_within_4kb(awaddr, awlen, awsize)
  ) else $error("AXI protocol error: AW burst crosses a 4KB boundary");

  p_ar_no_4kb_cross: assert property (
    @(posedge aclk) disable iff (!aresetn)
      arvalid |-> burst_stays_within_4kb(araddr, arlen, arsize)
  ) else $error("AXI protocol error: AR burst crosses a 4KB boundary");

  p_rresp_legal: assert property (
    @(posedge aclk) disable iff (!aresetn)
      rvalid && rready |-> (rresp inside {2'b00, 2'b10, 2'b11})
  ) else $error("AXI protocol error: illegal RRESP encoding");

  p_bresp_legal: assert property (
    @(posedge aclk) disable iff (!aresetn)
      bvalid && bready |-> (bresp inside {2'b00, 2'b10, 2'b11})
  ) else $error("AXI protocol error: illegal BRESP encoding");

  p_b_stable_while_stalled: assert property (
    @(posedge aclk) disable iff (!aresetn)
      bvalid && !bready |=> bvalid && $stable({bid, bresp})
  ) else $error("AXI protocol error: B changed while stalled");

  p_r_stable_while_stalled: assert property (
    @(posedge aclk) disable iff (!aresetn)
      rvalid && !rready |=> rvalid && $stable({rid, rdata, rresp, rlast})
  ) else $error("AXI protocol error: R changed while stalled");
endinterface
