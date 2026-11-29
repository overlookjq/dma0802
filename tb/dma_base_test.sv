import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;
import axi_pkg::*;

// Thin test base: creates configuration, delegates component assembly to
// dma_env, and executes one scenario sequence.  Derived tests override only
// the two policy hooks below.
class dma_base_test extends apb_base_test;
  `uvm_component_utils(dma_base_test)

  virtual axi_if #(AXI_IW, AXI_AW, AXI_DW) axi_vif;
  axi_config #(AXI_IW, AXI_AW, AXI_DW) axi_cfg;
  dma_env dma_env_h;

  function new(string name = "dma_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function apb_env #(APB_AW, APB_DW) create_env();
    return dma_env::type_id::create("env", this);
  endfunction

  virtual function void configure_sequence(dma_smoke_sequence seq); endfunction
  virtual function void configure_axi(); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::get(this, "", "axi_vif", axi_vif))
      `uvm_fatal("DMA_BASE_TEST", "Cannot get AXI virtual interface")
    axi_cfg = axi_config #(AXI_IW, AXI_AW, AXI_DW)::type_id::create("axi_cfg");
    axi_cfg.vif = axi_vif;
    axi_cfg.is_active = UVM_ACTIVE;
    axi_cfg.default_rresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.default_bresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.memory.initialize_dma_pattern();
    configure_axi();
    uvm_config_db #(axi_config #(AXI_IW, AXI_AW, AXI_DW))::set(this, "env", "axi_cfg", axi_cfg);
    if (!$cast(dma_env_h, env)) `uvm_fatal("DMA_BASE_TEST", "DMA environment was not created")
  endfunction

  task run_phase(uvm_phase phase);
    dma_smoke_sequence seq;
    phase.raise_objection(this);
    seq = dma_smoke_sequence::type_id::create("seq");
    seq.ral = dma_env_h.ral;
    seq.axi_mon = dma_env_h.axi_ag.monitor;
    seq.irq_mon = dma_env_h.irq_monitor;
    configure_sequence(seq);
    seq.start(dma_env_h.agent.sequencer);
    if (seq.tc03_acceptance) begin
      `uvm_info("TC03_IDMAP", $sformatf("ambiguous=%0d map_checks=%0d AR0=%0d AW0=%0d",
        dma_env_h.id_map_checker.ambiguous_count, dma_env_h.id_map_checker.map_checks,
        dma_env_h.id_map_checker.seen_ar[0], dma_env_h.id_map_checker.seen_aw[0]), UVM_LOW)
      if (dma_env_h.id_map_checker.ambiguous_count != 0 || dma_env_h.id_map_checker.map_checks != 8 ||
          dma_env_h.id_map_checker.seen_ar[0] != 4 || dma_env_h.id_map_checker.seen_aw[0] != 4)
        `uvm_error("TC03", "ID mapping acceptance failed")
    end
    dma_env_h.dma_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    phase.drop_objection(this);
  endtask
endclass
