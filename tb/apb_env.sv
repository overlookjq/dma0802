class apb_env #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_env;
  `uvm_component_param_utils(apb_env #(ADDR_WIDTH, DATA_WIDTH))
  apb_config #(ADDR_WIDTH, DATA_WIDTH) cfg;
  apb_agent #(ADDR_WIDTH, DATA_WIDTH) agent;
  apb_scoreboard #(ADDR_WIDTH, DATA_WIDTH) scoreboard;

  // 名称：构造函数；功能：建立 APB agent/scoreboard 容器；用于：test factory 创建 environment；类型：UVM 固定构造入口。
  function new(string name = "apb_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 名称：create_scoreboard；功能：创建默认 APB scoreboard，允许派生环境覆盖；用于：build_phase；类型：UVM factory hook。
  virtual function apb_scoreboard #(ADDR_WIDTH, DATA_WIDTH) create_scoreboard();
    return apb_scoreboard #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("scoreboard", this);
  endfunction

  // 名称：build_phase；功能：取得 config 并创建 APB agent/scoreboard；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(apb_config #(ADDR_WIDTH, DATA_WIDTH))::get(this, "", "cfg", cfg)) begin
      `uvm_fatal("APB_ENV", "Cannot get config")
    end
    agent = apb_agent #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("agent", this);
    scoreboard = create_scoreboard();
    uvm_config_db #(apb_config #(ADDR_WIDTH, DATA_WIDTH))::set(this, "agent", "cfg", cfg);
  endfunction

  // 名称：connect_phase；功能：连接 APB monitor 到 scoreboard；用于：UVM connect phase；类型：UVM phase callback。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.monitor.ap.connect(scoreboard.ap);
  endfunction
endclass
