import uvm_pkg::*;
`include "uvm_macros.svh"

class dma_cdc_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_cdc_sequence)
  int unsigned iterations = 1000;
  bit active[dma_pkg::NUM_CH], completed[dma_pkg::NUM_CH], errored[dma_pkg::NUM_CH];
  function new(string name="dma_cdc_sequence"); super.new(name); endfunction

  task body();
    uvm_reg_data_t status;
    bit done, err;
    int unsigned plusarg_iter;
    if ($value$plusargs("CDC_ITER=%d", plusarg_iter)) iterations = plusarg_iter;
    if (iterations == 0) `uvm_fatal("DMA_CDC", "CDC_ITER must be nonzero")
    ral_write(ral.dma_ctrl, 32'h1, "TC11_TC12");
    for (int unsigned i = 0; i < iterations; i++) begin
      bit [31:0] src, dst;
      src = 32'h0000_0100 + ((i % 32) * 32'h80);
      dst = 32'h0000_2100 + ((i % 32) * 32'h80);
      check_idle(0);
      ral_write(ral.int_sta[0], 32'h3, "TC11_TC12");
      ral_read(ral.status[0], status, "TC11_TC12");
      if (status[2:0] != 3'b000)
        `uvm_error("DMA_CDC", $sformatf("iteration %0d not clean before config: STATUS=0x%08h", i, status))
      ral_write(ral.src_addr[0], src, "TC11_TC12");
      ral_write(ral.dst_addr[0], dst, "TC11_TC12");
      ral_write(ral.x_size[0], 32'd64, "TC11_TC12");
      ral_write(ral.y_size[0], 32'd1, "TC11_TC12");
      ral_write(ral.src_stride[0], 32'd64, "TC11_TC12");
      ral_write(ral.dst_stride[0], 32'd64, "TC11_TC12");
      configure_and_start(0, (32'd7 << 8) | 32'h1);
      wait_terminal(0, done, err);
      if (!done || err) `uvm_error("DMA_CDC", $sformatf("iteration %0d terminal done=%0b err=%0b", i, done, err))
      ral_write(ral.int_sta[0], 32'h3, "TC11_TC12");
      ral_read(ral.status[0], status, "TC11_TC12");
      if (status[2:0] != 3'b000)
        `uvm_error("DMA_CDC", $sformatf("iteration %0d W1C did not clean STATUS=0x%08h", i, status))
    end
    active[0] = 1'b1; completed[0] = 1'b1; errored[0] = 1'b0;
  endtask
endclass

class dma_cdc_test extends dma_base_test;
  `uvm_component_utils(dma_cdc_test)
  function new(string name="dma_cdc_test", uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    dma_cdc_sequence seq;
    phase.raise_objection(this);
    seq = dma_cdc_sequence::type_id::create("cdc_seq"); seq.ral = dma_env_h.ral;
    seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    phase.drop_objection(this);
  endtask
endclass
class tc11_cdc_slow_apb extends dma_cdc_test;
  `uvm_component_utils(tc11_cdc_slow_apb)
  function new(string n="tc11_cdc_slow_apb", uvm_component p=null); super.new(n,p); endfunction
endclass
class tc12_cdc_fast_apb extends dma_cdc_test;
  `uvm_component_utils(tc12_cdc_fast_apb)
  function new(string n="tc12_cdc_fast_apb", uvm_component p=null); super.new(n,p); endfunction
endclass

class dma_soft_reset_m4_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_soft_reset_m4_sequence)
  virtual axi_if #(dma_pkg::AXI_IW,dma_pkg::AXI_AW,dma_pkg::AXI_DW) axi_vif;
  axi_pkg::axi_monitor #(dma_pkg::AXI_IW,dma_pkg::AXI_AW,dma_pkg::AXI_DW) mon;
  dma_ref_model rm;
  bit active[dma_pkg::NUM_CH], completed[dma_pkg::NUM_CH], errored[dma_pkg::NUM_CH];
  function new(string name="dma_soft_reset_m4_sequence"); super.new(name); endfunction
  task read_check(uvm_reg r, uvm_reg_data_t expected, string label);
    uvm_reg_data_t got; ral_read(r, got, "TC13");
    if (got !== expected) `uvm_error("TC13", $sformatf("%s expected=0x%08h got=0x%08h", label, expected, got))
  endtask
  task wait_busy(bit expected, int unsigned limit, string stage);
    uvm_reg_data_t status;
    for (int unsigned i=0; i<limit; i++) begin
      ral_read(ral.status[0], status, "TC13");
      if (status[0] == expected) return;
    end
    `uvm_error("TC13", $sformatf("%s BUSY did not become %0b", stage, expected))
  endtask
  task body();
    int unsigned ar_before, aw_before;
    bit saw_ar_without_r;
    uvm_reg_data_t ctrl_before;
    bit done, err;
    ral_write(ral.dma_ctrl, 32'h1, "TC13");
    check_idle(0); ral_write(ral.int_sta[0], 32'h3, "TC13");
    ral_write(ral.src_addr[0], 32'h0000_0000, "TC13");
    ral_write(ral.dst_addr[0], 32'h0000_2000, "TC13");
    ral_write(ral.x_size[0], 32'd512, "TC13"); ral_write(ral.y_size[0], 32'd1, "TC13");
    ral_write(ral.src_stride[0], 32'd512, "TC13"); ral_write(ral.dst_stride[0], 32'd512, "TC13");
    ral_write(ral.ch_ctrl[0], (32'd15 << 8) | 32'h1, "TC13");
    ral_read(ral.ch_ctrl[0], ctrl_before, "TC13");
    ar_before = mon.ar_handshake_count; aw_before = mon.aw_handshake_count;
    configure_and_start(0, (32'd15 << 8) | 32'h1);
    saw_ar_without_r = 1'b0;
    for (int unsigned i=0; i<1024; i++) begin
      @(posedge axi_vif.aclk);
      if (mon.ar_handshake_count > ar_before) begin saw_ar_without_r = 1'b1; break; end
    end
    if (!saw_ar_without_r) `uvm_error("TC13", "TC13 missed CH_RD_WAIT reset window")
    wait_busy(1'b1, 1, "first-AR");
    `uvm_info("TC13", $sformatf("first_AR_time=%0t pre-SRST BUSY=1 AR=%0d R=%0d AW=%0d W=%0d B=%0d", $time,mon.ar_handshake_count,mon.r_handshake_count,mon.aw_handshake_count,mon.w_handshake_count,mon.b_handshake_count), UVM_LOW)
    if (mon.r_handshake_count != 0 || mon.aw_handshake_count != aw_before || mon.w_handshake_count != 0 || mon.b_handshake_count != 0) begin
      `uvm_error("TC13", "TC13 missed CH_RD_WAIT reset window")
      return;
    end
    // SRST is WO: this write, not a DMA_CTRL[1] readback poll, requests reset.
    `uvm_info("TC13", $sformatf("SRST_write_start_time=%0t", $time), UVM_LOW)
    ar_before = mon.ar_handshake_count; aw_before = mon.aw_handshake_count;
    `uvm_info("TC13_REQUEST_FREEZE", $sformatf("at_srst AR=%0d AW=%0d", ar_before, aw_before), UVM_LOW)
    ral_write(ral.dma_ctrl, 32'h3, "TC13");
    `uvm_info("TC13", $sformatf("SRST_write_complete_time=%0t", $time), UVM_LOW)
    mon.note_soft_reset_epoch();
    wait_busy(1'b0, 1024, "post-SRST");
    repeat (128) @(posedge axi_vif.aclk);
    if (mon.ar_handshake_count != ar_before || mon.aw_handshake_count != aw_before)
      `uvm_error("TC13", $sformatf("new AXI request after SRST: AR %0d->%0d AW %0d->%0d", ar_before, mon.ar_handshake_count, aw_before, mon.aw_handshake_count))
    `uvm_info("TC13_REQUEST_FREEZE", $sformatf("after_reset AR=%0d AW=%0d", mon.ar_handshake_count, mon.aw_handshake_count), UVM_LOW)
    ral_write(ral.int_sta[0], 32'h3, "TC13");
    ral_write(ral.src_addr[0], 32'h0000_0400, "TC13"); ral_write(ral.dst_addr[0], 32'h0000_2400, "TC13");
    ral_write(ral.x_size[0], 32'd64, "TC13"); ral_write(ral.y_size[0], 32'd1, "TC13");
    ral_write(ral.src_stride[0], 32'd64, "TC13"); ral_write(ral.dst_stride[0], 32'd64, "TC13");
    configure_and_start(0, (32'd7 << 8) | 32'h1); wait_terminal(0, done, err);
    if (!done || err) `uvm_error("TC13", $sformatf("recovery transfer done=%0b err=%0b", done, err))
    ral_write(ral.int_sta[0], 32'h3, "TC13");
    active[0]=1'b1; completed[0]=done; errored[0]=err;
  endtask
endclass

class tc13_soft_reset extends dma_base_test;
  `uvm_component_utils(tc13_soft_reset)
  function new(string n="tc13_soft_reset", uvm_component p=null); super.new(n,p); endfunction
  virtual function void configure_axi(); axi_cfg.r_start_delay = 128; endfunction
  task run_phase(uvm_phase phase);
    dma_soft_reset_m4_sequence seq;
    phase.raise_objection(this);
    seq=dma_soft_reset_m4_sequence::type_id::create("tc13_seq"); seq.ral=dma_env_h.ral; seq.axi_vif=axi_vif;
    seq.mon=dma_env_h.axi_ag.monitor; seq.rm=dma_env_h.ref_model; seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active,seq.completed,seq.errored);
    phase.drop_objection(this);
  endtask
endclass
