import uvm_pkg::*;
`include "uvm_macros.svh"

class dma_norm_smoke_1ch extends dma_base_test;
  `uvm_component_utils(dma_norm_smoke_1ch)
  function new(string name="dma_norm_smoke_1ch", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count=1; seq.x_bytes=64; seq.y_rows=1; seq.burst_len_value=7;
    seq.use_independent_strides=1; seq.src_stride_value=64; seq.dst_stride_value=64;
    seq.src_base=32'h1000; seq.dst_base=32'h2000;
    seq.done_irq_enable=1; seq.err_irq_enable=0; seq.defer_w1c=1; seq.tc01_acceptance=1;
  endfunction
endclass

class dma_norm_2d_stride extends dma_base_test;
  `uvm_component_utils(dma_norm_2d_stride)
  function new(string name="dma_norm_2d_stride", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.x_bytes = 64; seq.y_rows = 3; seq.stride_value = 128; seq.negative_source_stride = 1'b1;
  endfunction
endclass

class dma_norm_tail_burst extends dma_base_test;
  `uvm_component_utils(dma_norm_tail_burst)
  function new(string name="dma_norm_tail_burst", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.x_bytes = 120; seq.y_rows = 2; seq.burst_len_value = 15; seq.stride_value = 128;
  endfunction
endclass

class dma_4kb_boundary extends dma_base_test;
  `uvm_component_utils(dma_4kb_boundary)
  function new(string name="dma_4kb_boundary", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.x_bytes = 64; seq.y_rows = 1; seq.burst_len_value = 15; seq.stride_value = 64;
    seq.force_4kb_boundary = 1'b1;
  endfunction
  virtual function void configure_axi();
    axi_cfg.require_id_activity_mask = 4'b0001;
    axi_cfg.require_4kb_boundary_window = 1'b1;
  endfunction
endclass


class tc03_max_transfer extends dma_base_test;
  `uvm_component_utils(tc03_max_transfer)
  function new(string name="tc03_max_transfer", uvm_component parent=null); super.new(name,parent); endfunction
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count=1; seq.x_bytes=512; seq.y_rows=1; seq.stride_value=512; seq.burst_len_value=15;
    seq.tc03_acceptance=1;
  endfunction
endclass
