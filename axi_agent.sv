`uvm_analysis_imp_decl(_act_rd_agent)
`uvm_analysis_imp_decl(_act_wr_agent)
`uvm_analysis_imp_decl(_bp_agent)
`uvm_analysis_imp_decl(_wresp_agent)
`uvm_analysis_imp_decl(_rresp_agent)

class axi_agent #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) extends uvm_agent;
  `uvm_component_param_utils(axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))

  axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) cfg;
  axi_driver #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) driver;
  axi_monitor #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) monitor;
  typedef axi_transaction #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) axi_tr_t;
  // agent 对外发布已完成实际读/写 burst；test 将其分别连接 RM 和 scoreboard。
  uvm_analysis_port #(axi_tr_t) act_rd;
  uvm_analysis_port #(axi_tr_t) act_wr;
  uvm_analysis_port #(axi_bp_observation) bp;
  uvm_analysis_port #(axi_wresp_latency_observation) wresp;
  uvm_analysis_port #(axi_rresp_latency_observation) rresp;
  uvm_analysis_imp_act_rd_agent #(axi_tr_t, axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)) act_rd_imp;
  uvm_analysis_imp_act_wr_agent #(axi_tr_t, axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)) act_wr_imp;
  uvm_analysis_imp_bp_agent #(axi_bp_observation, axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)) bp_imp;
  uvm_analysis_imp_wresp_agent #(axi_wresp_latency_observation, axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)) wresp_imp;
  uvm_analysis_imp_rresp_agent #(axi_rresp_latency_observation, axi_agent #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)) rresp_imp;

  // 名称：构造函数；功能：初始化 AXI slave BFM agent；用于：DMA test 经 factory 创建 agent；类型：UVM 固定构造入口。
  function new(string name = "axi_agent", uvm_component parent = null);
    super.new(name, parent);
    act_rd = new("act_rd", this);
    act_wr = new("act_wr", this);
    bp = new("bp", this);
    wresp = new("wresp", this);
    rresp = new("rresp", this);
    act_rd_imp = new("act_rd_imp", this);
    act_wr_imp = new("act_wr_imp", this);
    bp_imp = new("bp_imp", this);
    wresp_imp = new("wresp_imp", this);
    rresp_imp = new("rresp_imp", this);
  endfunction

  // 名称：build_phase；功能：取得 AXI 配置、创建 monitor，并在主动模式创建 driver；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::get(this, "", "cfg", cfg))
      `uvm_fatal("AXI_AGENT", "Cannot get config")
    is_active = cfg.is_active;
    monitor = axi_monitor #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)::type_id::create("monitor", this);
    uvm_config_db #(virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::set(this, "monitor", "vif", cfg.vif);
    uvm_config_db #(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::set(this, "monitor", "cfg", cfg);
    if (is_active == UVM_ACTIVE) begin
      driver = axi_driver #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH)::type_id::create("driver", this);
      uvm_config_db #(virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::set(this, "driver", "vif", cfg.vif);
      uvm_config_db #(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::set(this, "driver", "cfg", cfg);
    end
  endfunction

  // 名称：write_act_rd_agent；功能：将 monitor 上送的实际读 burst 广播到 agent.act_rd；用于：monitor.act_rd_ap callback；类型：UVM analysis callback（名称由 imp 后缀固定）。
  function void write_act_rd_agent(axi_tr_t actual);
    act_rd.write(actual);
  endfunction

  // 名称：write_act_wr_agent；功能：将 monitor 上送的实际写 burst 广播到 agent.act_wr；用于：monitor.act_wr_ap callback；类型：UVM analysis callback（名称由 imp 后缀固定）。
  function void write_act_wr_agent(axi_tr_t actual);
    act_wr.write(actual);
  endfunction

  function void write_bp_agent(axi_bp_observation observation);
    bp.write(observation);
  endfunction

  function void write_wresp_agent(axi_wresp_latency_observation observation);
    wresp.write(observation);
  endfunction

  function void write_rresp_agent(axi_rresp_latency_observation observation);
    rresp.write(observation);
  endfunction

  // 名称：connect_phase；功能：将 monitor 实际读/写输出接入本 agent 的转发 imp，再由 act_rd/act_wr 广播；用于：test 以 agent 为边界连接 RM 和 scoreboard；类型：UVM phase callback。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    monitor.act_rd_ap.connect(act_rd_imp);
    monitor.act_wr_ap.connect(act_wr_imp);
    monitor.bp_ap.connect(bp_imp);
    monitor.wresp_ap.connect(wresp_imp);
    monitor.rresp_ap.connect(rresp_imp);
  endfunction
endclass
