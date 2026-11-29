import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;
import axi_pkg::*;

// DMA verification environment owns all reusable verification components and
// their TLM connections.  Tests only select scenario policy and start a
// sequence; they do not assemble agents, models, or scoreboards.
class dma_env extends apb_env #(APB_AW, APB_DW);
  `uvm_component_utils(dma_env)

  axi_config #(AXI_IW, AXI_AW, AXI_DW) axi_cfg;
  axi_agent #(AXI_IW, AXI_AW, AXI_DW) axi_ag;
  dma_ref_model ref_model;
  dma_smoke_scoreboard dma_sb;
  dma_axi_coverage_collector coverage;
  dma_reg_block ral;
  dma_apb_reg_adapter ral_adapter;
  uvm_reg_predictor #(apb_transaction #(APB_AW, APB_DW)) ral_predictor;
  dma_irq_monitor irq_monitor;
  dma_irq_checker irq_checker;
  dma_id_map_checker id_map_checker;
  dma_axi_seq_checker axi_seq_checker;

  function new(string name = "dma_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function apb_scoreboard #(APB_AW, APB_DW) create_scoreboard();
    return dma_smoke_scoreboard::type_id::create("scoreboard", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(axi_config #(AXI_IW, AXI_AW, AXI_DW))::get(this, "", "axi_cfg", axi_cfg))
      `uvm_fatal("DMA_ENV", "Cannot get AXI environment configuration")
    if (!$cast(dma_sb, scoreboard))
      `uvm_fatal("DMA_ENV", "DMA scoreboard was not created")
    ref_model = dma_ref_model::type_id::create("ref_model", this);
    axi_ag = axi_agent #(AXI_IW, AXI_AW, AXI_DW)::type_id::create("axi_agent", this);
    coverage = dma_axi_coverage_collector::type_id::create("coverage", this);
    ral = dma_reg_block::type_id::create("ral");
    ral.build(); ral.lock_model(); ral.reset();
    ral_adapter = dma_apb_reg_adapter::type_id::create("ral_adapter");
    ral_predictor = uvm_reg_predictor#(apb_transaction #(APB_AW, APB_DW))::type_id::create("ral_predictor", this);
    irq_monitor = dma_irq_monitor::type_id::create("irq_monitor", this);
    irq_checker = dma_irq_checker::type_id::create("irq_checker", this);
    id_map_checker = dma_id_map_checker::type_id::create("id_map_checker", this);
    axi_seq_checker = dma_axi_seq_checker::type_id::create("axi_seq_checker", this);
    uvm_config_db #(axi_config #(AXI_IW, AXI_AW, AXI_DW))::set(this, "axi_agent", "cfg", axi_cfg);
    uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::set(this, "id_map_checker", "axi_vif", axi_cfg.vif);
    uvm_config_db #(virtual axi_if #(AXI_IW, AXI_AW, AXI_DW))::set(this, "axi_seq_checker", "axi_vif", axi_cfg.vif);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ref_model.memory = axi_cfg.memory;
    dma_sb.ref_model = ref_model;
    agent.monitor.ap.connect(ref_model.apb_imp);
    agent.monitor.ap.connect(coverage.apb_imp);
    ral.default_map.set_sequencer(agent.sequencer, ral_adapter);
    ral_predictor.map = ral.default_map;
    ral_predictor.adapter = ral_adapter;
    agent.monitor.ap.connect(ral_predictor.bus_in);
    agent.monitor.ap.connect(irq_checker.apb_imp);
    agent.monitor.ap.connect(id_map_checker.apb_imp);
    agent.monitor.ap.connect(axi_seq_checker.apb_imp);
    irq_monitor.ap.connect(irq_checker.irq_imp);
    axi_ag.act_rd.connect(ref_model.act_rd_imp);
    axi_ag.act_wr.connect(ref_model.act_wr_imp);
    axi_ag.act_rd.connect(dma_sb.act_rd_imp);
    axi_ag.act_wr.connect(dma_sb.act_wr_imp);
    axi_ag.act_rd.connect(coverage.analysis_export);
    axi_ag.act_wr.connect(coverage.analysis_export);
    axi_ag.bp.connect(coverage.bp_imp);
    axi_ag.wresp.connect(coverage.wresp_imp);
    axi_ag.rresp.connect(coverage.rresp_imp);
    ref_model.exp_rd.connect(dma_sb.exp_rd_imp);
    ref_model.exp_wr.connect(dma_sb.exp_wr_imp);
    ref_model.status_err_ap.connect(dma_sb.status_err_imp);
  endfunction
endclass
