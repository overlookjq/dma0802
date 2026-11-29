class apb_scoreboard #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_scoreboard;
  `uvm_component_param_utils(apb_scoreboard #(ADDR_WIDTH, DATA_WIDTH))
  uvm_analysis_imp #(apb_transaction #(ADDR_WIDTH, DATA_WIDTH), apb_scoreboard #(ADDR_WIDTH, DATA_WIDTH)) ap;
  bit [DATA_WIDTH-1:0] ref_mem [bit [ADDR_WIDTH-1:0]];
  int unsigned write_count;
  int unsigned read_count;
  int unsigned slave_error_count;
  int unsigned mismatch_count;

  // 名称：构造函数；功能：创建 APB analysis implementation；用于：apb_env 创建 scoreboard；类型：UVM 固定构造入口。
  function new(string name = "apb_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  // 名称：write；功能：记录 APB 写入并比较已有预期的 APB 读；用于：APB monitor analysis port；类型：UVM analysis callback。
  virtual function void write(apb_transaction #(ADDR_WIDTH, DATA_WIDTH) tr);
    bit [DATA_WIDTH-1:0] exp_data;
    bit has_expect;
    if (tr.slverr) begin
      slave_error_count++;
      `uvm_warning("APB_SCOREBOARD", $sformatf("Slave error response: %s", tr.convert2string()))
      return;
    end
    if (tr.write) begin
      write_count++;
      ref_mem[tr.addr] = tr.data;
    end else begin
      read_count++;
      has_expect = 1'b0;
      exp_data = '0;
      if (ref_mem.exists(tr.addr)) begin
        exp_data = ref_mem[tr.addr];
        has_expect = 1'b1;
      end else if (tr.addr == 12'h000) begin
        exp_data = 32'h0002_0000;
        has_expect = 1'b1;
      end
      if (has_expect && tr.rdata !== exp_data) begin
        mismatch_count++;
        `uvm_error("APB_SCOREBOARD", $sformatf("Read mismatch addr=0x%0h expected=0x%0h actual=0x%0h", tr.addr, exp_data, tr.rdata))
      end
    end
  endfunction

  // 名称：report_phase；功能：输出 APB 访问和 mismatch 统计；用于：UVM report phase；类型：UVM phase callback。
  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("APB_SCOREBOARD", $sformatf("summary writes=%0d reads=%0d slave_errors=%0d mismatches=%0d", write_count, read_count, slave_error_count, mismatch_count), UVM_LOW)
  endfunction
endclass
