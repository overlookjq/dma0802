import uvm_pkg::*;
`include "uvm_macros.svh"

class dma_id_mapping_sequence extends dma_ral_base_sequence;
  `uvm_object_utils(dma_id_mapping_sequence)
  bit concurrent;
  bit active[dma_pkg::NUM_CH], completed[dma_pkg::NUM_CH], errored[dma_pkg::NUM_CH];
  function new(string name="dma_id_mapping_sequence"); super.new(name); endfunction
  task config_channel(int ch);
    bit [31:0] src, dst;
    // Distinct, non-overlapping legal BFM windows: source 0x0000..0x1fff,
    // destination 0x2000..0x3fff.
    src = ch * 32'h400; dst = 32'h2000 + ch * 32'h400;
    check_idle(ch); clear_channel_status(ch);
    ral_write(ral.src_addr[ch],src,"DMA_ID_TEST"); ral_write(ral.dst_addr[ch],dst,"DMA_ID_TEST");
    ral_write(ral.x_size[ch],32'd64,"DMA_ID_TEST"); ral_write(ral.y_size[ch],32'd1,"DMA_ID_TEST");
    ral_write(ral.src_stride[ch],32'd64,"DMA_ID_TEST"); ral_write(ral.dst_stride[ch],32'd64,"DMA_ID_TEST");
    ral_write(ral.ch_ctrl[ch],(32'd7<<8)|32'h1,"DMA_ID_TEST");
  endtask
  task finish_channel(int ch);
    bit done,err; wait_terminal(ch,done,err); active[ch]=1; completed[ch]=done; errored[ch]=err;
    if (!done || err) `uvm_error("DMA_ID_TEST",$sformatf("CH%0d terminal done=%0b err=%0b",ch,done,err));
    clear_channel_status(ch);
  endtask
  task body();
    ral_write(ral.dma_ctrl,32'h1,"DMA_ID_TEST");
    if (concurrent) begin
      for (int ch=0;ch<dma_pkg::NUM_CH;ch++) config_channel(ch);
      for (int ch=0;ch<dma_pkg::NUM_CH;ch++) configure_and_start(ch,(32'd7<<8)|32'h1);
      for (int ch=0;ch<dma_pkg::NUM_CH;ch++) finish_channel(ch);
    end else begin
      for (int ch=0;ch<dma_pkg::NUM_CH;ch++) begin
        config_channel(ch); configure_and_start(ch,(32'd7<<8)|32'h1); finish_channel(ch);
      end
    end
  endtask
endclass

class dma_id_mapping_base_test extends dma_base_test;
  bit concurrent;
  function new(string name="dma_id_mapping_base_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    dma_id_mapping_sequence seq;
    phase.raise_objection(this);
    seq=dma_id_mapping_sequence::type_id::create("id_mapping_seq"); seq.ral=dma_env_h.ral; seq.concurrent=concurrent;
    seq.start(dma_env_h.agent.sequencer);
    dma_env_h.dma_sb.set_dma_results(seq.active,seq.completed,seq.errored);
    for (int ch=0;ch<dma_pkg::NUM_CH;ch++) begin
      if (dma_env_h.id_map_checker.seen_ar[ch]==0 || dma_env_h.id_map_checker.seen_aw[ch]==0)
        `uvm_error("DMA_ID_TEST",$sformatf("CH%0d missing mapping evidence AR=%0d AW=%0d",ch,dma_env_h.id_map_checker.seen_ar[ch],dma_env_h.id_map_checker.seen_aw[ch]));
    end
    if (dma_env_h.id_map_checker.ambiguous_count != 0)
      `uvm_error("DMA_ID_TEST",$sformatf("ID mapping plan ambiguous count=%0d",dma_env_h.id_map_checker.ambiguous_count));
    phase.drop_objection(this);
  endtask
endclass

class dma_id_mapping_single_test extends dma_id_mapping_base_test;
  `uvm_component_utils(dma_id_mapping_single_test)
  function new(string name="dma_id_mapping_single_test",uvm_component parent=null); super.new(name,parent); concurrent=0; endfunction
endclass

class dma_id_mapping_test extends dma_id_mapping_base_test;
  `uvm_component_utils(dma_id_mapping_test)
  function new(string name="dma_id_mapping_test",uvm_component parent=null); super.new(name,parent); concurrent=1; endfunction
endclass
