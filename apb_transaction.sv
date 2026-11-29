class apb_transaction #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_sequence_item;
  rand bit [ADDR_WIDTH-1:0] addr;
  rand bit [DATA_WIDTH-1:0] data;
  rand bit write;
  bit [DATA_WIDTH-1:0] rdata;
  bit slverr;
  // Default 0 preserves the historical idle cycle between accesses.  TC05
  // sets this only on the first of two START writes to exercise legal APB
  // back-to-back setup/access timing.
  bit back_to_back;

  constraint aligned_addr_c {
    addr[1:0] == 2'b00;
  }

  `uvm_object_param_utils_begin(apb_transaction #(ADDR_WIDTH, DATA_WIDTH))
    `uvm_field_int(addr, UVM_ALL_ON)
    `uvm_field_int(data, UVM_ALL_ON)
    `uvm_field_int(write, UVM_ALL_ON)
    `uvm_field_int(rdata, UVM_ALL_ON)
    `uvm_field_int(slverr, UVM_ALL_ON)
    `uvm_field_int(back_to_back, UVM_ALL_ON)
  `uvm_object_utils_end

  // 名称：构造函数；功能：建立 APB sequence item；用于：driver/monitor/sequence 创建事务；类型：UVM object 构造函数。
  function new(string name = "apb_transaction");
    super.new(name);
  endfunction

  // 名称：convert2string；功能：把 APB 事务格式化为日志字符串；用于：scoreboard 和 UVM 报错；类型：普通成员函数。
  function string convert2string();
    return $sformatf("%s addr=0x%0h data=0x%0h rdata=0x%0h slverr=%0b", write ? "WRITE" : "READ ", addr, data, rdata, slverr);
  endfunction
endclass
