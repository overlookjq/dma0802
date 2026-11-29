import uvm_pkg::*;
`include "uvm_macros.svh"

// Test-local coverage-only APB environment.  It deliberately creates only the
// APB agent and coverage collector: generic APB mirroring cannot model SRST's
// specified self-clearing readback.
class dma_soft_reset_coverage_env extends apb_pkg::apb_env #(
  dma_pkg::APB_AW, dma_pkg::APB_DW
);
  `uvm_component_utils(dma_soft_reset_coverage_env)
  dma_axi_coverage_collector coverage;

  function new(string name = "dma_soft_reset_coverage_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(apb_pkg::apb_config #(dma_pkg::APB_AW, dma_pkg::APB_DW))::get(this, "", "cfg", cfg))
      `uvm_fatal("TC_DMA_SOFT_RESET", "Cannot get APB config")
    agent = apb_pkg::apb_agent #(dma_pkg::APB_AW, dma_pkg::APB_DW)::type_id::create("agent", this);
    uvm_config_db #(apb_pkg::apb_config #(dma_pkg::APB_AW, dma_pkg::APB_DW))::set(this, "agent", "cfg", cfg);
    coverage = dma_axi_coverage_collector::type_id::create("coverage", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.monitor.ap.connect(coverage.apb_imp);
  endfunction
endclass

class dma_soft_reset_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_soft_reset_sequence)

  localparam int unsigned RESET_CH = 0;
  localparam bit [31:0] BUSY_SRC = 32'h0000_0000;
  localparam bit [31:0] BUSY_DST = 32'h0000_2000;
  localparam bit [31:0] BUSY_X   = 32'd512;
  localparam bit [31:0] BUSY_Y   = 32'd8;
  localparam bit [31:0] BUSY_STRIDE = 32'd512;

  function new(string name = "dma_soft_reset_sequence");
    super.new(name);
  endfunction

  task program_busy_image();
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_SRC_ADDR_OFF, BUSY_SRC);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_DST_ADDR_OFF, BUSY_DST);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_X_SIZE_OFF,  BUSY_X);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_Y_SIZE_OFF,  BUSY_Y);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_SRC_STRIDE_OFF, BUSY_STRIDE);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_DST_STRIDE_OFF, BUSY_STRIDE);
  endtask

  task snapshot_config(
    output bit [31:0] src,
    output bit [31:0] dst,
    output bit [31:0] x_size,
    output bit [31:0] y_size
  );
    apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_SRC_ADDR_OFF, src);
    apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_DST_ADDR_OFF, dst);
    apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_X_SIZE_OFF, x_size);
    apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_Y_SIZE_OFF, y_size);
  endtask

  task check_config_unchanged(
    input bit [31:0] exp_src,
    input bit [31:0] exp_dst,
    input bit [31:0] exp_x_size,
    input bit [31:0] exp_y_size,
    input string stage
  );
    bit [31:0] got_src, got_dst, got_x_size, got_y_size;
    snapshot_config(got_src, got_dst, got_x_size, got_y_size);
    if (got_src != exp_src || got_dst != exp_dst ||
        got_x_size != exp_x_size || got_y_size != exp_y_size)
      `uvm_fatal("TC_DMA_SOFT_RESET", $sformatf(
        "%s changed CSR config: src 0x%0h/0x%0h dst 0x%0h/0x%0h x %0d/%0d y %0d/%0d",
        stage, exp_src, got_src, exp_dst, got_dst,
        exp_x_size, got_x_size, exp_y_size, got_y_size))
  endtask

  task request_srst_and_wait(input string stage);
    bit [31:0] dma_ctrl;
    bit cleared;
    cleared = 1'b0;

    // Preserve GLBL_EN while asserting the self-clearing SRST request.
    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h0000_0003);

    // This APB read occurs while the request is in flight.  A completed
    // sequence item proves PREADY handshake; apb_if assertions prove PRDATA
    // is not X for the completed transfer.
    apb_read(dma_pkg::DMA_CTRL_ADDR, dma_ctrl);
    `uvm_info("TC_DMA_SOFT_RESET", $sformatf(
      "%s SRST in-flight DMA_CTRL=0x%0h", stage, dma_ctrl), UVM_LOW)

    for (int unsigned poll = 0; poll < 1024; poll++) begin
      apb_read(dma_pkg::DMA_CTRL_ADDR, dma_ctrl);
      if (!dma_ctrl[1]) begin
        cleared = 1'b1;
        `uvm_info("TC_DMA_SOFT_RESET", $sformatf(
          "%s SRST self-cleared after %0d APB polls, DMA_CTRL=0x%0h",
          stage, poll + 1, dma_ctrl), UVM_LOW)
        break;
      end
    end
    if (!cleared)
      `uvm_fatal("TC_DMA_SOFT_RESET",
        $sformatf("%s SRST did not self-clear within 1024 APB polls", stage))
    if (!dma_ctrl[0])
      `uvm_fatal("TC_DMA_SOFT_RESET",
        $sformatf("%s unexpectedly cleared GLBL_EN, DMA_CTRL=0x%0h", stage, dma_ctrl))
  endtask

  task wait_for_busy();
    bit [31:0] status;
    for (int unsigned poll = 0; poll < 512; poll++) begin
      apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_STATUS_OFF, status);
      if (status[0]) begin
        `uvm_info("TC_DMA_SOFT_RESET", $sformatf(
          "CH%0d observed BUSY before SRST after %0d polls", RESET_CH, poll + 1), UVM_LOW)
        return;
      end
    end
    `uvm_fatal("TC_DMA_SOFT_RESET", "CH0 never observed BUSY before busy-SRST")
  endtask

  task wait_for_reset_quiescent();
    bit [31:0] status;
    for (int unsigned poll = 0; poll < 1024; poll++) begin
      apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_STATUS_OFF, status);
      if (!status[0]) begin
        if (status[2:1] != 2'b00)
          `uvm_fatal("TC_DMA_SOFT_RESET", $sformatf(
            "busy-SRST left pseudo terminal status CH_STATUS=0x%0h", status))
        `uvm_info("TC_DMA_SOFT_RESET", $sformatf(
          "CH%0d quiesced after busy-SRST in %0d polls", RESET_CH, poll + 1), UVM_LOW)
        return;
      end
    end
    `uvm_fatal("TC_DMA_SOFT_RESET", "CH0 remained BUSY after SRST self-cleared")
  endtask

  task run_recovery_copy();
    bit done, err, timeout;
    bit [31:0] ctrl;
    ctrl = (4'd3 << 8) | 32'h1;
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_SRC_ADDR_OFF, 32'h0000_0400);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_DST_ADDR_OFF, 32'h0000_2400);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_X_SIZE_OFF, 32'd32);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_Y_SIZE_OFF, 32'd2);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_SRC_STRIDE_OFF, 32'd32);
    apb_write(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_DST_STRIDE_OFF, 32'd32);
    check_dma_channel_idle(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_STATUS_OFF,
      RESET_CH, "TC_DMA_SOFT_RESET");
    configure_and_start_dma_channel(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_CTRL_OFF, ctrl);
    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_STATUS_OFF,
      RESET_CH, "TC_DMA_SOFT_RESET", done, err, timeout);
    if (!done || err || timeout)
      `uvm_fatal("TC_DMA_SOFT_RESET", $sformatf(
        "post-SRST recovery copy failed: done=%0b err=%0b timeout=%0b", done, err, timeout))
    clear_dma_channel_interrupts(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_INT_STA_OFF);
  endtask

  task body();
    bit [31:0] saved_src, saved_dst, saved_x_size, saved_y_size;
    bit [31:0] status;
    bit [31:0] ctrl;

    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h0000_0001);
    program_busy_image();
    snapshot_config(saved_src, saved_dst, saved_x_size, saved_y_size);

    // Idle request exercises the pclk-to-aclk and acknowledge path without
    // a channel transaction in flight.
    request_srst_and_wait("IDLE");
    check_config_unchanged(saved_src, saved_dst, saved_x_size, saved_y_size, "idle-SRST");
    apb_read(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_STATUS_OFF, status);
    if (status[2:0] != 3'b000)
      `uvm_fatal("TC_DMA_SOFT_RESET",
        $sformatf("idle-SRST changed clean channel status to 0x%0h", status))

    // A deliberately large legal 2D transfer provides an externally observable BUSY window.
    ctrl = (4'd15 << 8) | 32'h1;
    configure_and_start_dma_channel(dma_pkg::CH_BASE[RESET_CH] + dma_pkg::CH_CTRL_OFF, ctrl);
    wait_for_busy();
    request_srst_and_wait("BUSY");
    check_config_unchanged(saved_src, saved_dst, saved_x_size, saved_y_size, "busy-SRST");
    wait_for_reset_quiescent();

    run_recovery_copy();
    // Explicit 1->0->1 GLBL_EN transition completes the control toggle pair.
    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h0000_0000);
    apb_read(dma_pkg::DMA_CTRL_ADDR, ctrl);
    if (ctrl[0]) `uvm_fatal("TC_DMA_SOFT_RESET", "GLBL_EN did not clear")
    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h0000_0001);
    apb_read(dma_pkg::DMA_CTRL_ADDR, ctrl);
    if (!ctrl[0]) `uvm_fatal("TC_DMA_SOFT_RESET", "GLBL_EN did not restore")
  endtask
endclass

class tc_dma_soft_reset extends apb_pkg::apb_base_test;
  `uvm_component_utils(tc_dma_soft_reset)

  virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_vif;
  axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_cfg;
  axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_ag;
  dma_soft_reset_coverage_env soft_reset_env;

  function new(string name = "tc_dma_soft_reset", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function apb_pkg::apb_env #(dma_pkg::APB_AW, dma_pkg::APB_DW) create_env();
    return dma_soft_reset_coverage_env::type_id::create("env", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::get(this, "", "axi_vif", axi_vif))
      `uvm_fatal("TC_DMA_SOFT_RESET", "Cannot get AXI virtual interface")
    if (!$cast(soft_reset_env, env))
      `uvm_fatal("TC_DMA_SOFT_RESET", "Coverage-only APB env was not created")
    axi_cfg = axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_cfg");
    axi_cfg.vif = axi_vif;
    axi_cfg.is_active = UVM_ACTIVE;
    axi_cfg.default_rresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.default_bresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.memory.initialize_dma_pattern();
    axi_ag = axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_agent", this);
    uvm_config_db #(axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::set(this, "axi_agent", "cfg", axi_cfg);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    axi_ag.act_rd.connect(soft_reset_env.coverage.analysis_export);
    axi_ag.act_wr.connect(soft_reset_env.coverage.analysis_export);
    axi_ag.bp.connect(soft_reset_env.coverage.bp_imp);
    axi_ag.wresp.connect(soft_reset_env.coverage.wresp_imp);
    axi_ag.rresp.connect(soft_reset_env.coverage.rresp_imp);
  endfunction

  task run_phase(uvm_phase phase);
    dma_soft_reset_sequence seq;
    phase.raise_objection(this);
    seq = dma_soft_reset_sequence::type_id::create("seq");
    seq.start(env.agent.sequencer);
    phase.drop_objection(this);
  endtask
endclass
