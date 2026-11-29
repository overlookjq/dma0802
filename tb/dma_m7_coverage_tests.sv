import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;

`uvm_analysis_imp_decl(_m7_apb)
`uvm_analysis_imp_decl(_m7_rd)

// Passive Gate3 evidence only.  It subscribes to existing monitor streams and
// never changes APB/AXI stimulus, BFM responses, RM, or scoreboard behavior.
class m7_r_slverr_scene_evidence extends uvm_component;
  `uvm_component_utils(m7_r_slverr_scene_evidence)
  uvm_analysis_imp_m7_apb #(apb_transaction #(APB_AW, APB_DW), m7_r_slverr_scene_evidence) apb_imp;
  uvm_analysis_imp_m7_rd #(axi_transaction #(AXI_IW, AXI_AW, AXI_DW), m7_r_slverr_scene_evidence) rd_imp;
  int unsigned start_count;
  int unsigned observed_r_slverr_count;
  bit first_terminal_status_valid;
  bit [APB_DW-1:0] first_terminal_status_raw;
  dma_env env_h;

  function new(string name = "m7_r_slverr_scene_evidence", uvm_component parent = null);
    super.new(name, parent);
    apb_imp = new("apb_imp", this);
    rd_imp = new("rd_imp", this);
  endfunction

  function void write_m7_apb(apb_transaction #(APB_AW, APB_DW) tr);
    if (tr.write && tr.addr == CH_BASE[0] + CH_CTRL_OFF && tr.data[0])
      start_count++;
    if (!tr.write && tr.addr == CH_BASE[0] + CH_STATUS_OFF &&
        tr.rdata[2] && !first_terminal_status_valid) begin
      first_terminal_status_valid = 1'b1;
      first_terminal_status_raw = tr.rdata;
    end
  endfunction

  function void write_m7_rd(axi_transaction #(AXI_IW, AXI_AW, AXI_DW) tr);
    foreach (tr.r_beat_q[i])
      if (tr.r_beat_q[i].rresp == axi_pkg::AXI_RESP_SLVERR)
        observed_r_slverr_count++;
  endfunction

  function void emit();
    bit injection_used;
    int unsigned ar_count;
    int unsigned r_count;
    bit scene_valid;
    injection_used = (env_h.axi_ag.driver != null) ? env_h.axi_ag.driver.inject_rresp_used : 1'b0;
    ar_count = env_h.axi_ag.monitor.ar_handshake_count;
    r_count = env_h.axi_ag.monitor.r_handshake_count;
    `uvm_info("M7_SCENE",
      $sformatf("SCENE=R_SLVERR START_COUNT=%0d AR_HANDSHAKE_COUNT=%0d R_HANDSHAKE_COUNT=%0d R_SLVERR_INJECTION_COUNT=%0d R_SLVERR_OBSERVED_COUNT=%0d FIRST_TERMINAL_STATUS_RAW=0x%08h FS_EXPECTED_STATUS=0x00000014",
      start_count, ar_count, r_count, injection_used ? 1 : 0,
      observed_r_slverr_count, first_terminal_status_raw), UVM_LOW)
    scene_valid = (start_count >= 1 && ar_count >= 1 && r_count >= 1 &&
                   injection_used && observed_r_slverr_count == 1 &&
                   first_terminal_status_valid &&
                   first_terminal_status_raw == 32'h00000004);
    `uvm_info("M7_SCENE",
      $sformatf("R_SLVERR_SCENE_EVIDENCE: START_COUNT=%0d AR_HANDSHAKE_COUNT=%0d R_HANDSHAKE_COUNT=%0d R_SLVERR_COUNT=%0d FIRST_TERMINAL_STATUS=0x%08h FS_EXPECTED_STATUS=0x00000014 SCENE_VALID=%0b",
      start_count, ar_count, r_count, observed_r_slverr_count,
      first_terminal_status_raw, scene_valid), UVM_LOW)
    if (start_count < 1 || ar_count < 1 || r_count < 1 ||
        !injection_used || observed_r_slverr_count != 1 ||
        !first_terminal_status_valid || first_terminal_status_raw != 32'h00000004)
      `uvm_error("M7_SCENE", "COVERAGE_SCENE_INVALID: R_SLVERR evidence requirements were not met")
  endfunction
endclass

// Reuses the production runtime testcase exactly; the only addition is the
// passive evidence subscriber above.
class tc_m7_runtime_r_slverr_coverage extends tc_dma_runtime_error;
  `uvm_component_utils(tc_m7_runtime_r_slverr_coverage)
  m7_r_slverr_scene_evidence m7_evidence;

  function new(string name = "tc_m7_runtime_r_slverr_coverage", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    m7_evidence = m7_r_slverr_scene_evidence::type_id::create("m7_evidence", this);
    m7_evidence.env_h = dma_env_h;
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    dma_env_h.agent.monitor.ap.connect(m7_evidence.apb_imp);
    dma_env_h.axi_ag.act_rd.connect(m7_evidence.rd_imp);
  endfunction

  task run_phase(uvm_phase phase);
    super.run_phase(phase);
    m7_evidence.emit();
  endtask
endclass
