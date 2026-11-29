class apb_driver #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_driver #(apb_transaction #(ADDR_WIDTH, DATA_WIDTH));
  `uvm_component_param_utils(apb_driver #(ADDR_WIDTH, DATA_WIDTH))
  virtual apb_if #(ADDR_WIDTH, DATA_WIDTH) vif;

  // 名称：构造函数；功能：建立 APB active driver；用于：apb_agent 创建；类型：UVM 固定构造入口。
  function new(string name = "apb_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 名称：build_phase；功能：从 config_db 获取 APB virtual interface；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::get(this, "", "vif", vif)) begin
      `uvm_fatal("APB_DRIVER", "Cannot get virtual interface")
    end
  endfunction

  // 名称：run_phase；功能：持续从 sequencer 取 APB item 并完成驱动；用于：UVM run phase；类型：UVM phase task。
  task run_phase(uvm_phase phase);
    bit immediate_setup;
    reset_signals();
    immediate_setup = 1'b0;
    forever begin
      wait(vif.presetn == 1'b1);
      seq_item_port.get_next_item(req);
      drive_transfer(req, immediate_setup);
      immediate_setup = req.back_to_back;
      seq_item_port.item_done();
    end
  endtask

  // 名称：reset_signals；功能：将 APB master 输出恢复到 idle；用于：复位和异常退出；类型：普通 task。
  task reset_signals();
    vif.driver_cb.paddr <= '0;
    vif.driver_cb.pwdata <= '0;
    vif.driver_cb.pwrite <= 1'b0;
    vif.driver_cb.psel <= 1'b0;
    vif.driver_cb.penable <= 1'b0;
  endtask

  // 名称：drive_transfer；功能：按 setup/access 两阶段发起一笔 APB 读写并等待 PREADY；用于：run_phase；类型：普通 task。
  task drive_transfer(apb_transaction #(ADDR_WIDTH, DATA_WIDTH) tr, input bit immediate_setup);
    // An immediate setup follows the preceding access at the same clock edge;
    // this is legal APB back-to-back timing.  It is opt-in per transaction.
    if (!immediate_setup) @(vif.driver_cb);
    if (vif.presetn !== 1'b1) begin
      reset_signals();
      return;
    end
    vif.driver_cb.paddr <= tr.addr;
    vif.driver_cb.pwrite <= tr.write;
    vif.driver_cb.psel <= 1'b1;
    vif.driver_cb.penable <= 1'b0;
    vif.driver_cb.pwdata <= tr.write ? tr.data : '0;
    @(vif.driver_cb);
    if (vif.presetn !== 1'b1) begin
      reset_signals();
      return;
    end
    vif.driver_cb.penable <= 1'b1;
    @(vif.driver_cb);
    while (vif.driver_cb.pready !== 1'b1) begin
      @(vif.driver_cb);
      if (vif.presetn !== 1'b1) begin
        reset_signals();
        return;
      end
    end
    tr.slverr = vif.driver_cb.pslverr;
    if (!tr.write) begin
      tr.rdata = vif.driver_cb.prdata;
    end
    vif.driver_cb.psel <= 1'b0;
    vif.driver_cb.penable <= 1'b0;
    vif.driver_cb.pwrite <= 1'b0;
    vif.driver_cb.paddr <= '0;
    vif.driver_cb.pwdata <= '0;
  endtask
endclass
