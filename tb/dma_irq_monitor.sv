import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;

class dma_irq_observation extends uvm_sequence_item;
  `uvm_object_utils(dma_irq_observation)
  bit [NUM_CH-1:0] ch_irq;
  bit irq;
  bit presetn;
  longint unsigned cycle;
  time sample_time;
  function new(string name="dma_irq_observation"); super.new(name); endfunction
endclass

class dma_irq_monitor extends uvm_monitor;
  `uvm_component_utils(dma_irq_monitor)
  virtual dma_irq_if #(NUM_CH) vif;
  uvm_analysis_port #(dma_irq_observation) ap;
  bit irq_ever_asserted;
  bit [NUM_CH-1:0] ch_irq_ever_asserted;
  bit irq_last;
  bit [NUM_CH-1:0] ch_irq_last;
  longint unsigned cycle_count;
  function new(string name="dma_irq_monitor", uvm_component parent=null); super.new(name,parent); ap=new("ap",this); endfunction
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual dma_irq_if #(NUM_CH))::get(this,"","vif",vif))
      `uvm_fatal("DMA_IRQ_MONITOR","Cannot get dma_irq_if")
  endfunction
  task run_phase(uvm_phase phase);
    dma_irq_observation obs;
    forever begin
      @(vif.monitor_cb);
      if (!vif.monitor_cb.presetn) begin
        cycle_count = 0; irq_ever_asserted = 0; ch_irq_ever_asserted = '0;
      end else begin
        cycle_count++;
        irq_ever_asserted |= vif.monitor_cb.irq;
        ch_irq_ever_asserted |= vif.monitor_cb.ch_irq;
      end
      irq_last = vif.monitor_cb.irq;
      ch_irq_last = vif.monitor_cb.ch_irq;
      obs = dma_irq_observation::type_id::create("obs");
      obs.presetn = vif.monitor_cb.presetn; obs.ch_irq = ch_irq_last; obs.irq = irq_last;
      obs.cycle = cycle_count; obs.sample_time = $time;
      ap.write(obs);
    end
  endtask
endclass
