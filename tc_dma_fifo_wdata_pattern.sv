import uvm_pkg::*;
`include "uvm_macros.svh"

// Uses the existing memory object; normal tests retain its default image.
class tc_dma_fifo_wdata_pattern extends dma_base_test;
  `uvm_component_utils(tc_dma_fifo_wdata_pattern)
  function new(string name="tc_dma_fifo_wdata_pattern", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count=1; seq.x_bytes=512; seq.y_rows=16; seq.stride_value=512; seq.burst_len_value=15;
  endfunction
  virtual function void configure_axi();
    foreach (axi_cfg.memory.src_mem[i]) begin
      case (i % 4)
        0: axi_cfg.memory.src_mem[i]=64'h0123_4567_89ab_cdef;
        1: axi_cfg.memory.src_mem[i]=64'hfedc_ba98_7654_3210;
        2: axi_cfg.memory.src_mem[i]={32'h1357_9bdf ^ (i*32'h9e37_79b9),32'h2468_ace0 ^ (i*32'h7f4a_7c15)};
        default: axi_cfg.memory.src_mem[i]={32'hffff_ffff ^ (i*32'h0101_0101),32'h0000_0000 ^ (i*32'h8040_2011)};
      endcase
    end
  endfunction
endclass