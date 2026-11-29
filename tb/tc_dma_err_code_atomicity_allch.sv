`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

// This diagnostic deliberately does not use wait_for_dma_channel_terminal():
// that helper is allowed to observe ERR_CODE after the first ERR observation.
class dma_err_code_atomicity_allch_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_err_code_atomicity_allch_sequence)

  axi_pkg::axi_config #(AXI_IW, AXI_AW, AXI_DW) axi_cfg;
  axi_monitor #(AXI_IW, AXI_AW, AXI_DW) axi_mon;
  dma_ref_model setup_ref_model;

  function new(string name = "dma_err_code_atomicity_allch_sequence");
    super.new(name);
  endfunction

  task automatic configure_injection(input int unsigned ch, input bit is_read);
    axi_cfg.inject_rresp_enable = is_read;
    axi_cfg.inject_bresp_enable = !is_read;
    axi_cfg.inject_rresp = axi_pkg::AXI_RESP_SLVERR;
    axi_cfg.inject_bresp = axi_pkg::AXI_RESP_SLVERR;
    axi_cfg.inject_rresp_id = ch;
    axi_cfg.inject_rresp_beat = 1;
    // R beat number is per burst.  The B driver index is global, so bind it
    // to the next observed B response for each serial write scenario.
    axi_cfg.inject_bresp_id = ch;
    axi_cfg.inject_bresp_index = axi_mon.b_handshake_count;
    axi_cfg.inject_rresp_once = 1'b0;
    axi_cfg.inject_bresp_once = 1'b0;
  endtask

  task automatic run_scenario(
    input int unsigned ch,
    input bit is_read,
    input bit [31:0] src,
    input bit [31:0] dst
  );
    bit [31:0] ctrl, status, int_status;
    bit [31:0] first_status, later_status[3];
    bit seen_first_terminal, seen_axi_error;
    int unsigned poll, r_beat, start_count_before;
    time first_terminal_time, axi_error_time;

    ctrl = (4'd7 << 8) | 32'h21; // X=64, BLEN=7, CH_EN and ERR_IRQ_EN.
    completed[ch] = 1'b0;
    errored[ch] = 1'b0;
    active[ch] = 1'b1;
    configure_injection(ch, is_read);
    start_count_before = setup_ref_model.start_count[ch];

    apb_write(CH_BASE[ch] + CH_SRC_ADDR_OFF, src);
    apb_write(CH_BASE[ch] + CH_DST_ADDR_OFF, dst);
    apb_write(CH_BASE[ch] + CH_X_SIZE_OFF, 32'd64);
    apb_write(CH_BASE[ch] + CH_Y_SIZE_OFF, 32'd1);
    apb_write(CH_BASE[ch] + CH_SRC_STRIDE_OFF, 32'd64);
    apb_write(CH_BASE[ch] + CH_DST_STRIDE_OFF, 32'd64);
    check_dma_channel_idle(CH_BASE[ch] + CH_STATUS_OFF, ch,
      "ERR_CODE_ATOMICITY");

    // The reference model resets this expectation at each START, hence set it
    // only after the specific START is decoded.  This does not relax the
    // diagnostic's immediate first-status assertion.
    fork
      begin
        wait (setup_ref_model.start_count[ch] > start_count_before);
        setup_ref_model.expected_err_code[ch] =
          is_read ? AXI_RD_ERR : AXI_WR_ERR;
        setup_ref_model.err_code_valid[ch] = 1'b1;
      end
    join_none

    configure_and_start_dma_channel(CH_BASE[ch] + CH_CTRL_OFF, ctrl);

    // These threads intentionally start together after START.  The status
    // poller never waits for AXI evidence, so it can observe a short
    // software-visible ERR=1 / ERR_CODE=0 window.
    seen_axi_error = 1'b0;
    seen_first_terminal = 1'b0;
    r_beat = 0;
    fork : ERR_CODE_ATOMICITY_THREADS
      begin : AXI_ERROR_WATCH
        for (int unsigned watch_poll = 0; watch_poll < 8192; watch_poll++) begin
          @(axi_mon.vif.monitor_cb);
          if (is_read && axi_mon.vif.monitor_cb.rvalid &&
              axi_mon.vif.monitor_cb.rready && axi_mon.vif.monitor_cb.rid == ch) begin
            if (axi_mon.vif.monitor_cb.rresp != axi_pkg::AXI_RESP_OKAY) begin
              seen_axi_error = 1'b1;
              axi_error_time = $time;
              `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
                "CH%0d R_ERROR time=%0t RID=%0d RRESP=%0d beat=%0d RLAST=%0b",
                ch, $time, axi_mon.vif.monitor_cb.rid,
                axi_mon.vif.monitor_cb.rresp, r_beat,
                axi_mon.vif.monitor_cb.rlast), UVM_LOW)
              break;
            end
            r_beat++;
          end
          if (!is_read && axi_mon.vif.monitor_cb.bvalid &&
              axi_mon.vif.monitor_cb.bready && axi_mon.vif.monitor_cb.bid == ch &&
              axi_mon.vif.monitor_cb.bresp != axi_pkg::AXI_RESP_OKAY) begin
            seen_axi_error = 1'b1;
            axi_error_time = $time;
            `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
              "CH%0d B_ERROR time=%0t BID=%0d BRESP=%0d",
              ch, $time, axi_mon.vif.monitor_cb.bid,
              axi_mon.vif.monitor_cb.bresp), UVM_LOW)
            break;
          end
        end
      end
      begin : STATUS_POLL
        for (poll = 0; poll < 8192; poll++) begin
          apb_read(CH_BASE[ch] + CH_STATUS_OFF, status);
          `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
            "CH%0d STATUS_POLL time=%0t poll=%0d raw=0x%08h busy=%0b err=%0b err_code=%0d",
            ch, $time, poll + 1, status, status[0], status[2], status[7:4]), UVM_LOW)
          if (!status[0] && status[2]) begin
            first_status = status;
            first_terminal_time = $time;
            seen_first_terminal = 1'b1;
            errored[ch] = 1'b1;
            `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
              "CH%0d FIRST_TERMINAL time=%0t poll=%0d status=0x%08h err_code=%0d",
              ch, $time, poll + 1, status, status[7:4]), UVM_LOW)
            if (status[1])
              `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
                "CH%0d FIRST_TERMINAL has DONE and ERR: status=0x%08h", ch, status))
            if (status[7:4] != (is_read ? 4'd1 : 4'd2))
              `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
                "RTL_OBSERVED: CH%0d first BUSY=0/ERR=1 status=0x%08h has ERR_CODE=%0d, expected=%0d; FS_CONFIRMATION_REQUIRED",
                ch, status, status[7:4], (is_read ? 4'd1 : 4'd2)))
            break;
          end
          if (!status[0] && status[1])
            `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
              "CH%0d reached DONE before expected injected error: status=0x%08h", ch, status))
        end
        if (!seen_first_terminal)
          `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
            "CH%0d did not reach BUSY=0 && ERR=1 within 8192 immediate polls", ch))
        for (int unsigned sample = 0; sample < 3; sample++) begin
          apb_read(CH_BASE[ch] + CH_STATUS_OFF, later_status[sample]);
          `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
            "CH%0d LATER_STATUS[%0d] time=%0t status=0x%08h err_code=%0d",
            ch, sample, $time, later_status[sample], later_status[sample][7:4]), UVM_LOW)
        end
      end
    join
    if (!seen_axi_error)
      `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
        "CH%0d expected %s AXI SLVERR handshake was not observed before cleanup",
        ch, is_read ? "R" : "B"))
    else if (seen_first_terminal)
      `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
        "CH%0d AXI_ERROR_TO_FIRST_TERMINAL delta=%0t", ch,
        first_terminal_time - axi_error_time), UVM_LOW)

    // No W1C, START, or reconfiguration occurs before the strict first read.
    apb_write(CH_BASE[ch] + CH_INT_STA_OFF, 32'h3);
    apb_read(CH_BASE[ch] + CH_INT_STA_OFF, int_status);
    apb_read(CH_BASE[ch] + CH_STATUS_OFF, status);
    if (int_status[1:0] != 2'b00 || status[2])
      `uvm_error("ERR_CODE_ATOMICITY", $sformatf(
        "CH%0d W1C cleanup failed: INT_STA=0x%08h STATUS=0x%08h",
        ch, int_status, status))
    `uvm_info("ERR_CODE_ATOMICITY", $sformatf(
      "CH%0d CLEANUP first=0x%08h later=%08h/%08h/%08h post=0x%08h",
      ch, first_status, later_status[0], later_status[1], later_status[2], status), UVM_LOW)
  endtask

  task body();
    apb_write(DMA_CTRL_ADDR, 32'h1);
    run_scenario(0, 1'b1, 32'h0000_0000, 32'h0000_2000);
    run_scenario(0, 1'b0, 32'h0000_0000, 32'h0000_2000);
    run_scenario(1, 1'b1, 32'h0000_0400, 32'h0000_2400);
    run_scenario(1, 1'b0, 32'h0000_0400, 32'h0000_2400);
    run_scenario(2, 1'b1, 32'h0000_0800, 32'h0000_2800);
    run_scenario(2, 1'b0, 32'h0000_0800, 32'h0000_2800);
    run_scenario(3, 1'b1, 32'h0000_0c00, 32'h0000_2c00);
    run_scenario(3, 1'b0, 32'h0000_0c00, 32'h0000_2c00);
  endtask
endclass

class tc_dma_err_code_atomicity_allch extends tc_dma_error;
  `uvm_component_utils(tc_dma_err_code_atomicity_allch)

  function new(string name = "tc_dma_err_code_atomicity_allch",
               uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // This test owns injection per serial scenario; do not inherit +FCOV path.
    axi_cfg.enable_memory_model = 1'b1;
    axi_cfg.inject_rresp_enable = 1'b0;
    axi_cfg.inject_bresp_enable = 1'b0;
    axi_cfg.inject_rresp_once = 1'b0;
    axi_cfg.inject_bresp_once = 1'b0;
    err_irq_enable = 1'b1;
    mask_nonzero = 1'b0;
    setup_status_check_enabled = 1'b0;
    error_env.setup_status_check_enabled = 1'b0;
  endfunction

  task run_phase(uvm_phase phase);
    dma_err_code_atomicity_allch_sequence seq;
    phase.raise_objection(this);
    seq = dma_err_code_atomicity_allch_sequence::type_id::create("atomicity_seq");
    seq.axi_cfg = axi_cfg;
    seq.axi_mon = axi_ag.monitor;
    seq.setup_ref_model = error_env.setup_ref_model;
    seq.start(error_env.agent.sequencer);
    error_env.setup_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    phase.drop_objection(this);
  endtask
endclass
