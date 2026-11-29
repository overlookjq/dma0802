class apb_base_test extends uvm_test;
  `uvm_component_utils(apb_base_test)
  localparam int ADDR_WIDTH = 12;
  localparam int DATA_WIDTH = 32;
  apb_env #(ADDR_WIDTH, DATA_WIDTH) env;
  apb_config #(ADDR_WIDTH, DATA_WIDTH) cfg;
  virtual apb_if #(ADDR_WIDTH, DATA_WIDTH) vif;

  // 名称：构造函数；功能：初始化基础 APB test；用于：factory 创建 test；类型：UVM 固定构造入口。
  function new(string name = "apb_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 名称：create_env；功能：创建默认 APB environment，允许 DMA test 重载为专用环境；用于：build_phase；类型：UVM factory hook 虚函数。
  virtual function apb_env #(ADDR_WIDTH, DATA_WIDTH) create_env();
    return apb_env #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("env", this);
  endfunction

  // 名称：build_phase；功能：取得 APB 虚接口、建立配置并把配置下发到 environment；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::get(this, "", "vif", vif)) begin
      `uvm_fatal("APB_TEST", "Cannot get virtual interface")
    end
    cfg = apb_config #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("cfg");
    cfg.vif = vif;
    cfg.is_active = UVM_ACTIVE;
    env = create_env();
    uvm_config_db #(apb_config #(ADDR_WIDTH, DATA_WIDTH))::set(this, "env", "cfg", cfg);
  endfunction
endclass
