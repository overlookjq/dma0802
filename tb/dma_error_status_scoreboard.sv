`ifndef DMA_ERROR_STATUS_SCOREBOARD_SV
`define DMA_ERROR_STATUS_SCOREBOARD_SV

class dma_error_status_scoreboard extends dma_smoke_scoreboard;
  `uvm_component_utils(dma_error_status_scoreboard)

  function new(string name = "dma_error_status_scoreboard", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void check_phase(uvm_phase phase);
    if (ref_model == null) begin
      sb_error("Reference model was not connected");
    end else begin
      for (int unsigned ch = 0; ch < NUM_CH; ch++) begin
        if (ref_model.err_code_valid[ch] || ref_model.err_latched[ch]) begin
          if (!status_err_compared[ch])
            sb_error($sformatf("CH%0d expected ERR was never observed in CH_STATUS", ch));
        end else if (result_active[ch]) begin
          if (!result_done[ch] || result_error[ch])
            sb_error($sformatf("CH%0d did not complete normally", ch));
        end
      end
    end
    if (slave_error_count != 0 || mismatch_count != 0)
      sb_error("APB scoreboard reported errors");
    passed = (error_count == 0);
  endfunction
endclass

`endif
