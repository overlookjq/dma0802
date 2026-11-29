class apb_monitor #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends uvm_monitor;
  `uvm_component_param_utils(apb_monitor #(ADDR_WIDTH, DATA_WIDTH))
  virtual apb_if #(ADDR_WIDTH, DATA_WIDTH) vif;
  uvm_analysis_port #(apb_transaction #(ADDR_WIDTH, DATA_WIDTH)) ap;

  // 名称：构造函数；功能：创建 APB analysis port；用于：apb_agent 创建；类型：UVM 固定构造入口。
  function new(string name = "apb_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  // 名称：build_phase；功能：获取 APB virtual interface；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual apb_if #(ADDR_WIDTH, DATA_WIDTH))::get(this, "", "vif", vif)) begin
      `uvm_fatal("APB_MONITOR", "Cannot get virtual interface")
    end
  endfunction

  // 名称：run_phase；功能：在 APB access handshake 采样事务并广播；用于：UVM run phase；类型：UVM phase task。
  task run_phase(uvm_phase phase);
    apb_transaction #(ADDR_WIDTH, DATA_WIDTH) tr;
    forever begin
      @(vif.monitor_cb);
      if (vif.presetn !== 1'b1) begin
        continue;
      end
      if (vif.monitor_cb.psel === 1'b1 && vif.monitor_cb.penable === 1'b1 && vif.monitor_cb.pready === 1'b1) begin
        tr = apb_transaction #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("tr");
        tr.addr = vif.monitor_cb.paddr;
        tr.write = vif.monitor_cb.pwrite;
        tr.data = vif.monitor_cb.pwdata;
        tr.slverr = vif.monitor_cb.pslverr;
        if (!tr.write) begin
          tr.rdata = vif.monitor_cb.prdata;
        end
        ap.write(tr);
      end
    end
  endtask
endclass
