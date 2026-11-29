import uvm_pkg::*;
`include "uvm_macros.svh"

// Directed FIFO-full coverage test.  It uses only the existing B-response
// delay controls and observes the FS-visible RVALID/RREADY backpressure at
// the AXI interface boundary.
class tc_dma_fifo_full extends dma_base_test;
  `uvm_component_utils(tc_dma_fifo_full)

  function new(string name = "tc_dma_fifo_full", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count = 1;
    // 512 B x 16 rows exactly spans the legal 8 KiB BFM windows.  Together
    // with the fixed long B response delay it provides sustained FIFO fill.
    seq.x_bytes = 512;
    seq.y_rows = 16;
    seq.stride_value = 512;
    seq.burst_len_value = 15;
    seq.terminal_poll_budget = 131072;
  endfunction

  virtual function void configure_axi();
    // Reuse the existing delay-injection interface; do not alter BFM logic.
    axi_cfg.b_delay_min = 1024;
    axi_cfg.b_delay_max = 1024;
  endfunction

  task run_phase(uvm_phase phase);
    dma_smoke_sequence seq;
    bit sequence_done;
    bit rready_low_seen;
    int unsigned rready_low_cycles;

    phase.raise_objection(this);
    sequence_done = 1'b0;
    rready_low_seen = 1'b0;
    rready_low_cycles = 0;
    seq = dma_smoke_sequence::type_id::create("seq");
    seq.ral = dma_env_h.ral;
    seq.axi_mon = dma_env_h.axi_ag.monitor;
    seq.irq_mon = dma_env_h.irq_monitor;
    configure_sequence(seq);

    fork
      begin
        seq.start(dma_env_h.agent.sequencer);
        sequence_done = 1'b1;
      end
      begin
        while (!sequence_done) begin
          @(posedge axi_vif.aclk);
          if (axi_vif.rvalid && !axi_vif.rready) begin
            rready_low_seen = 1'b1;
            rready_low_cycles++;
          end
        end
      end
    join

    dma_env_h.dma_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    if (!rready_low_seen)
      `uvm_fatal("TC_DMA_FIFO_FULL",
        "No RVALID&&!RREADY interval observed; FIFO-full backpressure was not reached")
    `uvm_info("TC_DMA_FIFO_FULL", $sformatf(
      "Observed RVALID&&!RREADY for %0d sampled aclk cycles", rready_low_cycles), UVM_LOW)
    phase.drop_objection(this);
  endtask
endclass
