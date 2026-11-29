import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;
`uvm_analysis_imp_decl(_irq_sample)
`uvm_analysis_imp_decl(_irq_apb)

class dma_irq_checker extends uvm_component;
  `uvm_component_utils(dma_irq_checker)
  uvm_analysis_imp_irq_sample #(dma_irq_observation,dma_irq_checker) irq_imp;
  uvm_analysis_imp_irq_apb #(apb_transaction #(APB_AW,APB_DW),dma_irq_checker) apb_imp;
  bit [3:0] int_msk;
  bit done_irq_en[NUM_CH], err_irq_en[NUM_CH];
  int unsigned mask_settle_remaining;
  localparam int unsigned MASK_SETTLE_CYCLES = 2;
  function new(string name="dma_irq_checker",uvm_component parent=null); super.new(name,parent); irq_imp=new("irq_imp",this); apb_imp=new("apb_imp",this); endfunction
  function void write_irq_apb(apb_transaction #(APB_AW,APB_DW) tr);
    int ch;
    if (!tr.write || tr.slverr) return;
    if (tr.addr == 12'h00c) begin int_msk = tr.data[3:0]; mask_settle_remaining = MASK_SETTLE_CYCLES; end
    for (ch=0; ch<NUM_CH; ch++) if (tr.addr == (12'h100 + ch*12'h100)) begin
      done_irq_en[ch] = tr.data[4]; err_irq_en[ch] = tr.data[5];
    end
  endfunction
  function void write_irq_sample(dma_irq_observation obs);
    bit expected_irq;
    if (!obs.presetn) begin int_msk='0; mask_settle_remaining=0; foreach(done_irq_en[i]) begin done_irq_en[i]=0; err_irq_en[i]=0; end return; end
    foreach (obs.ch_irq[i]) if (obs.ch_irq[i] && !(done_irq_en[i] || err_irq_en[i]))
      `uvm_error("DMA_IRQ_CHECKER",$sformatf("CH%0d ch_irq asserted while both IRQ enables are clear at cycle %0d",i,obs.cycle))
    if (mask_settle_remaining != 0) begin mask_settle_remaining--; return; end
    expected_irq = |(obs.ch_irq & ~int_msk);
    if (obs.irq !== expected_irq)
      `uvm_error("DMA_IRQ_CHECKER",$sformatf("irq mismatch cycle=%0d irq=%0b expected=%0b ch_irq=0x%0h mask=0x%0h",obs.cycle,obs.irq,expected_irq,obs.ch_irq,int_msk))
  endfunction
endclass
