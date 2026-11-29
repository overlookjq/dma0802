class apb_sequencer #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_sequencer #(apb_transaction #(ADDR_WIDTH, DATA_WIDTH));
  `uvm_component_param_utils(apb_sequencer #(ADDR_WIDTH, DATA_WIDTH))

  // 名称：构造函数；功能：初始化 APB sequence item 仲裁器；用于：agent 主动模式创建 sequencer；类型：UVM 固定构造入口。
  function new(string name = "apb_sequencer", uvm_component parent = null);
    super.new(name, parent);
  endfunction
endclass
