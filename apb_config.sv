class apb_config #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_object;
  virtual apb_if #(ADDR_WIDTH, DATA_WIDTH) vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;

  `uvm_object_param_utils_begin(apb_config #(ADDR_WIDTH, DATA_WIDTH))
    `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
  `uvm_object_utils_end

  // 名称：构造函数；功能：初始化 APB 配置对象；用于：test 创建并下发 agent 的虚接口与主动/被动模式；类型：普通 UVM object 构造函数。
  function new(string name = "apb_config");
    super.new(name);
  endfunction
endclass
