typedef enum bit [1:0] {
  AXI_RESP_OKAY   = 2'b00,
  AXI_RESP_SLVERR = 2'b10,
  AXI_RESP_DECERR = 2'b11
} axi_resp_e;

typedef enum bit [1:0] {
  AXI_BURST_FIXED = 2'b00,
  AXI_BURST_INCR  = 2'b01,
  AXI_BURST_WRAP  = 2'b10
} axi_burst_e;

class axi_transaction #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) extends uvm_sequence_item;
  localparam int STRB_WIDTH = DATA_WIDTH / 8;

  // 名称：axi_read_beat_t；功能：把同一 R handshake 的 RDATA、RRESP、RLAST 绑定为不可拆分的一个 beat；用于：r_beat_q 收集和 scoreboard 比较；类型：普通 SystemVerilog 数据结构体。
  typedef struct {
    bit [DATA_WIDTH-1:0] rdata;
    axi_resp_e           rresp;
    bit                  rlast;
  } axi_read_beat_t;

  rand bit [ID_WIDTH-1:0]   id;
  rand bit                  is_write;
  rand bit [ADDR_WIDTH-1:0] addr;
  rand bit [7:0]            len;
  rand bit [2:0]            size;
  rand axi_burst_e burst;
  // W 通道逐 beat payload；读数据只保存在 r_beat_q，避免同一 RDATA 有两套来源。
  bit [DATA_WIDTH-1:0]      data[];
  bit [STRB_WIDTH-1:0]      strb[];
  // 一笔写事务只在 B 通道完成时有一个 B response；读事务的 response 在 r_beat_q[].rresp 中逐 beat 保存。
  axi_resp_e                bresp;
  // 当前事务已传输/正在传输的 beat 下标。R 和 W 均使用该字段，但每笔
  // transaction 各自保存独立状态，因而读写通道并行时不会互相影响。
  int unsigned              beat_index;
  // Slave BFM scheduling metadata.  These fields are deliberately kept on
  // the transaction so response timing is independent for every AXI ID.
  int unsigned              delay_cycles;
  longint unsigned          sequence_no;
  axi_read_beat_t           r_beat_q[$];

  constraint c_fixed_protocol {
    size  == 3'b011;
    burst == AXI_BURST_INCR;
  }

  `uvm_object_param_utils_begin(axi_transaction #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))
    `uvm_field_int(id, UVM_ALL_ON)
    `uvm_field_int(is_write, UVM_ALL_ON)
    `uvm_field_int(addr, UVM_ALL_ON)
    `uvm_field_int(len, UVM_ALL_ON)
    `uvm_field_int(size, UVM_ALL_ON)
    `uvm_field_enum(axi_burst_e, burst, UVM_ALL_ON)
    `uvm_field_array_int(data, UVM_ALL_ON)
    `uvm_field_array_int(strb, UVM_ALL_ON)
    `uvm_field_enum(axi_resp_e, bresp, UVM_ALL_ON)
    `uvm_field_int(beat_index, UVM_ALL_ON)
    `uvm_field_int(delay_cycles, UVM_ALL_ON)
    `uvm_field_int(sequence_no, UVM_ALL_ON)
  `uvm_object_utils_end

  // 名称：构造函数；功能：初始化一笔 AXI sequence item；用于：driver、monitor 和 factory 创建读写事务；类型：普通 UVM object 构造函数。
  function new(string name = "axi_transaction");
    super.new(name);
  endfunction

  // 名称：allocate_beats；功能：写事务按 LEN 分配 WDATA/WSTRB，读事务不创建重复数据数组；同时清空 R beat 队列与调度状态；用于：driver/monitor 在捕获 AR 或 AW 后调用；类型：普通 transaction 成员函数。
  function void allocate_beats();
    if (is_write) begin
      data = new[len + 1];
      strb = new[len + 1];
      foreach (strb[i]) strb[i] = '1;
    end else begin
      data = new[0];
      strb = new[0];
    end
    beat_index = 0;
    bresp = AXI_RESP_OKAY;
    delay_cycles = 0;
    sequence_no = 0;
    r_beat_q.delete();
  endfunction

  // 名称：record_read_beat；功能：把一个 R handshake 封装为 axi_read_beat_t 后追加到队列；用于：driver/monitor 收集一笔读响应；类型：普通 transaction 成员函数。
  function void record_read_beat(
    bit [DATA_WIDTH-1:0] rdata,
    axi_resp_e           rresp,
    bit                  rlast
  );
    axi_read_beat_t beat;
    beat.rdata = rdata;
    beat.rresp = rresp;
    beat.rlast = rlast;
    r_beat_q.push_back(beat);
  endfunction

  // 名称：record_write_beat；功能：在当前 beat_index 记录一个 W handshake
  // 的 payload。协议和边界检查由 monitor 负责，调用方须先确认索引有效；
  // 用于：driver/monitor 收集一笔写数据；类型：transaction 成员函数。
  function void record_write_beat(
    bit [DATA_WIDTH-1:0] wdata,
    bit [STRB_WIDTH-1:0] wstrb
  );
    data[beat_index] = wdata;
    strb[beat_index] = wstrb;
  endfunction

  // 名称：convert2string；功能：把地址、控制字段、写数据及采集到的 R beat 转为日志字符串；用于：UVM report/debug；类型：UVM 常用覆写辅助函数。
  function string convert2string();
    string s;
    s = $sformatf("%s id=0x%0h addr=0x%0h len=%0d size=%0d burst=%0d",
                  is_write ? "WRITE" : "READ ", id, addr, len, size, burst);
    if (is_write) s = {s, $sformatf(" bresp=%0d", bresp)};
    if (is_write) foreach (data[i])
      s = {s, $sformatf(" wbeat[%0d]=0x%0h strb=0x%0h", i, data[i], strb[i])};
    foreach (r_beat_q[i]) begin
      s = {s, $sformatf(" rbeat[%0d]=0x%0h rresp=%0d rlast=%0b",
        i, r_beat_q[i].rdata, r_beat_q[i].rresp, r_beat_q[i].rlast)};
    end
    return s;
  endfunction
endclass
