import uvm_pkg::*;
`include "uvm_macros.svh"

class apb_base_sequence #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_sequence #(apb_transaction #(ADDR_WIDTH, DATA_WIDTH));
  `uvm_object_param_utils(apb_base_sequence #(ADDR_WIDTH, DATA_WIDTH))

  // 名称：构造函数；功能：建立可复用 APB sequence 基类；用于：派生 DMA sequence 创建；类型：UVM object 构造函数。
  function new(string name = "apb_base_sequence");
    super.new(name);
  endfunction

  // 名称：apb_write；功能：创建并完成一笔 APB 写 sequence item；用于：DMA sequence 配置 CSR；类型：普通 sequence task。
  task apb_write(bit [ADDR_WIDTH-1:0] apb_addr, bit [DATA_WIDTH-1:0] apb_data);
    apb_transaction #(ADDR_WIDTH, DATA_WIDTH) tr;
    tr = apb_transaction #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("tr");
    start_item(tr);
    tr.addr = apb_addr;
    tr.data = apb_data;
    tr.write = 1'b1;
    finish_item(tr);
  endtask

  // 名称：configure_and_start_dma_channel；功能：以两笔 APB 写完成 CH_CTRL
  // 配置与启动。第一笔保留所有配置字段并置 CH_EN、清 START；第二笔保持相同
  // 配置和 CH_EN，仅置 START。用于：所有正常 DMA 通道启动路径。
  task configure_and_start_dma_channel(
    input bit [ADDR_WIDTH-1:0] apb_addr,
    input bit [DATA_WIDTH-1:0] ctrl_config
  );
    bit [DATA_WIDTH-1:0] ctrl_enable;
    bit [DATA_WIDTH-1:0] ctrl_start;

    ctrl_enable = ctrl_config;
    ctrl_enable[0] = 1'b1; // CH_EN
    ctrl_enable[1] = 1'b0; // START must remain low during the configuration write.
    ctrl_start = ctrl_enable;
    ctrl_start[1] = 1'b1;  // Keep every configured field and CH_EN while starting.
    apb_write(apb_addr, ctrl_enable);
    apb_write(apb_addr, ctrl_start);
  endtask

  // 名称：apb_read；功能：创建并完成一笔 APB 读并返回 PRDATA；用于：DMA sequence 轮询状态；类型：普通 sequence task。
  task apb_read(bit [ADDR_WIDTH-1:0] apb_addr, output bit [DATA_WIDTH-1:0] apb_data);
    apb_transaction #(ADDR_WIDTH, DATA_WIDTH) tr;
    tr = apb_transaction #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("tr");
    start_item(tr);
    tr.addr = apb_addr;
    tr.data = '0;
    tr.write = 1'b0;
    finish_item(tr);
    apb_data = tr.rdata;
  endtask

  task check_dma_channel_idle(
    input bit [ADDR_WIDTH-1:0] status_addr,
    input int unsigned          ch,
    input string                reporter_id
  );
    bit [DATA_WIDTH-1:0] status;
    apb_read(status_addr, status);
    if (status[0])
      `uvm_fatal(reporter_id, $sformatf(
        "CH%0d must be idle before START, CH_STATUS=0x%0h", ch, status))
  endtask

  task clear_dma_channel_interrupts(input bit [ADDR_WIDTH-1:0] int_status_addr);
    apb_write(int_status_addr, {{(DATA_WIDTH-2){1'b0}}, 2'b11});
  endtask

  // Wait for a DMA CH_STATUS terminal state.  FS defines ERR_CODE as valid
  // while ERR is asserted, but does not require both fields to become visible
  // in the same APB observation; error-code qualification is done by the
  // directed error sequence after ERR has been observed.
  task wait_for_dma_channel_terminal(
    input bit [ADDR_WIDTH-1:0] status_addr,
    input int unsigned          ch,
    input string                reporter_id,
    output bit                  completed,
    output bit                  errored,
    output bit                  err_code_stabilization_timed_out,
    input int unsigned          max_polls = 8192
  );
    bit [DATA_WIDTH-1:0] status;
    int unsigned poll;

    completed = 1'b0;
    errored = 1'b0;
    err_code_stabilization_timed_out = 1'b0;
    for (poll = 0; poll < max_polls; poll++) begin
      // Each APB access supplies the fixed retry spacing; no zero-time spin.
      apb_read(status_addr, status);
      if (status[0]) begin
        continue; // BUSY: channel is not terminal.
      end
      // ERR is terminal.  Do not require ERR_CODE in this first observation:
      // its update order relative to sticky ERR is not specified by FS.
      if (status[2]) begin
        errored = 1'b1;
        `uvm_info(reporter_id, $sformatf("CH%0d reached ERR after %0d/%0d terminal polls", ch, poll + 1, max_polls), UVM_LOW)
        return;
      end

      // DONE is sticky.  In a multi-channel transfer a serial poll can first
      // see DONE=1 after this channel already dropped BUSY, so it must not be
      // mistaken for the pre-START idle value.
      if (status[1]) begin
        completed = 1'b1;
        `uvm_info(reporter_id, $sformatf("CH%0d reached DONE after %0d/%0d terminal polls", ch, poll + 1, max_polls), UVM_LOW)
        return;
      end

      // BUSY=0 with neither sticky DONE nor ERR is not a terminal state.
    end
    // This is a sequence liveness guard only.  The caller forwards the
    // completed/error result to its scoreboard for the pass/fail decision.
    err_code_stabilization_timed_out = 1'b1;
  endtask
endclass
