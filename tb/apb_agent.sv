class apb_agent #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_agent;
  `uvm_component_param_utils(apb_agent #(ADDR_WIDTH, DATA_WIDTH))
  apb_config #(ADDR_WIDTH, DATA_WIDTH) cfg;
  apb_sequencer #(ADDR_WIDTH, DATA_WIDTH) sequencer;
  apb_driver #(ADDR_WIDTH, DATA_WIDTH) driver;
  apb_monitor #(ADDR_WIDTH, DATA_WIDTH) monitor;

  // 名称：构造函数；功能：初始化 APB agent 的 UVM 组件基类；用于：factory 创建 agent；类型：UVM 固定构造入口。
  function new(string name = "apb_agent", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 名称：build_phase；功能：取得配置并创建 monitor，主动模式下再创建 driver/sequencer；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(apb_config #(ADDR_WIDTH, DATA_WIDTH))::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("APB_AGENT", "Cannot get config")
    end
    is_active = cfg.is_active;
    monitor = apb_monitor #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("monitor", this);
    uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::set(this, "monitor", "vif", cfg.vif);
    if (is_active == UVM_ACTIVE) begin
      sequencer = apb_sequencer #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("sequencer", this);
      driver = apb_driver #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("driver", this);
      uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::set(this, "driver", "vif", cfg.vif);
    end
  endfunction

  // 名称：connect_phase；功能：在主动模式连接 driver 与 sequencer 的 TLM 端口；用于：UVM connect phase；类型：UVM phase callback。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (is_active == UVM_ACTIVE) begin
      driver.seq_item_port.connect(sequencer.seq_item_export);
    end
  endfunction
endclass
