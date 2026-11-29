import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import axi_pkg::*;
import dma_arb_bind_pkg::*;

class dma_arb_priority_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_arb_priority_sequence)
  virtual axi_if #(AXI_IW, AXI_AW, AXI_DW) axi_vif;
  bit active[NUM_CH], completed[NUM_CH], errored[NUM_CH];

  function new(string name="dma_arb_priority_sequence"); super.new(name); endfunction

  task configure_channel(int ch, bit [31:0] src, bit [31:0] dst);
    check_idle(ch); clear_channel_status(ch);
    ral_write(ral.src_addr[ch],src,"TC05");
    ral_write(ral.dst_addr[ch],dst,"TC05");
    ral_write(ral.x_size[ch],32'd64,"TC05");
    ral_write(ral.y_size[ch],32'd1,"TC05");
    ral_write(ral.src_stride[ch],32'd64,"TC05");
    ral_write(ral.dst_stride[ch],32'd64,"TC05");
    ral_write(ral.ch_ctrl[ch],(32'd7 << 8) | 32'h1,"TC05");
  endtask

  task finish_channel(int ch);
    bit done, err;
    wait_terminal(ch,done,err);
    active[ch]=1; completed[ch]=done; errored[ch]=err;
    if (!done || err) `uvm_error("TC05",$sformatf("CH%0d terminal done=%0b err=%0b",ch,done,err));
    clear_channel_status(ch);
  endtask

  task start_channel(int ch, bit follow_with_immediate_setup);
    apb_transaction #(APB_AW, APB_DW) tr;
    tr = apb_transaction #(APB_AW, APB_DW)::type_id::create($sformatf("tc05_start_ch%0d",ch));
    start_item(tr);
    tr.addr = CH_BASE[ch] + CH_CTRL_OFF;
    tr.data = (32'd7 << 8) | 32'h3;
    tr.write = 1'b1;
    tr.back_to_back = follow_with_immediate_setup;
    finish_item(tr);
  endtask

  task body();
    ral_write(ral.dma_ctrl,32'h1,"TC05");
    // Distinct one-row windows: no multi-row scheduling ambiguity.
    configure_channel(3,32'h0000_0c00,32'h0000_2c00);
    configure_channel(0,32'h0000_0000,32'h0000_2000);
    // Align the two APB START commands to one aclk sampling interval.  This
    // changes only request arrival phase; ARREADY remains at its normal BFM
    // setting and is never used to manufacture pending requests.
    @(negedge axi_vif.aclk);
    start_channel(3,1'b1);
    start_channel(0,1'b0);
    finish_channel(0);
    finish_channel(3);
  endtask
endclass

class tc05_channel_priority extends dma_base_test;
  `uvm_component_utils(tc05_channel_priority)
  function new(string name="tc05_channel_priority",uvm_component parent=null); super.new(name,parent); endfunction

  task run_phase(uvm_phase phase);
    dma_arb_priority_sequence seq;
    phase.raise_objection(this);
    seq=dma_arb_priority_sequence::type_id::create("arb_priority_seq");
    seq.ral=dma_env_h.ral; seq.axi_vif=axi_vif;
    seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active,seq.completed,seq.errored);
    if (simultaneous_req_03_seen == 0)
      `uvm_error("TC05","simultaneous_req_0_3_seen=0: TC05 did not establish a simultaneous pending-request arbitration window")
    if (!first_ar_after_03_valid || first_ar_after_03_id != 0)
      `uvm_error("TC05",$sformatf("missing/incorrect auxiliary first AR after simultaneous request valid=%0b id=%0d",first_ar_after_03_valid,first_ar_after_03_id))
    if (priority_error_count != 0)
      `uvm_error("TC05",$sformatf("arbiter priority checker observed %0d failures",priority_error_count))
    `uvm_info("TC05",$sformatf("simultaneous_req_0_3_seen=%0d all_simultaneous_seen=%0d first_AR_ID=%0d",simultaneous_req_03_seen,simultaneous_req_seen,first_ar_after_03_id),UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
