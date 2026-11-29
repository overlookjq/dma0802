typedef enum int unsigned {
  AXI_SCHED_IN_ORDER,
  AXI_SCHED_ROUND_ROBIN,
  AXI_SCHED_REVERSE_READY,
  AXI_SCHED_RANDOM_LEGAL
} axi_schedule_e;

class axi_config #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) extends uvm_object;
  virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;

  // Default slave behaviour. A test can override response values, queue limits,
  // or replace/disable the reusable memory model through this configuration.
  bit [DATA_WIDTH-1:0] default_rdata = '0;
  axi_resp_e default_rresp = AXI_RESP_OKAY;
  axi_resp_e default_bresp = AXI_RESP_OKAY;
  axi_memory_model #(ADDR_WIDTH, DATA_WIDTH) memory;
  // These limits model BFM queue capacity only.  They intentionally do not
  // encode a DUT requirement: the monitor checks the FS rule that each AXI
  // ID may have only one outstanding read and one outstanding write.
  int unsigned max_read_outstanding = 4;
  int unsigned max_write_outstanding = 4;
  axi_schedule_e r_schedule_mode = AXI_SCHED_IN_ORDER;
  axi_schedule_e b_schedule_mode = AXI_SCHED_IN_ORDER;
  bit random_arready_stall = 1'b0;
  bit random_awready_stall = 1'b0;
  bit random_wready_stall = 1'b0;
  // Optional deterministic request-channel READY stalls.  Defaults preserve
  // legacy random/no-stall behavior; coverage tests may request a bounded
  // number of exact-length episodes.
  int unsigned forced_arready_stall_cycles = 0;
  int unsigned forced_awready_stall_cycles = 0;
  int unsigned forced_wready_stall_cycles = 0;
  int unsigned forced_arready_stall_events = 0;
  int unsigned forced_awready_stall_events = 0;
  int unsigned forced_wready_stall_events = 0;
  int unsigned r_start_delay = 0;
  int unsigned r_gap_min = 0;
  int unsigned r_gap_max = 0;
  int unsigned b_delay_min = 0;
  int unsigned b_delay_max = 0;
  // Optional exact response delay for directed latency coverage.  Zero keeps
  // the existing independent R-start and B-delay behavior unchanged.
  int unsigned resp_delay_cycles = 0;
  int unsigned b_min_pending_for_schedule = 0;
  int signed channel_stall_id = -1;
  int unsigned channel_r_stall_cycles = 0;
  int unsigned channel_b_stall_cycles = 0;
  bit require_r_interleave = 1'b0;
  bit require_b_reorder = 1'b0;
  // A global outstanding peak is intentionally telemetry only: FS defines
  // the limit per ID, not a required aggregate depth across channels.
  bit [ID_WIDTH-1:0] require_id_activity_mask = '0;
  bit require_4kb_boundary_window = 1'b0;
  bit enable_memory_model = 1'b1;
  // Response-only directed fault injection.  Data always remains owned by
  // the memory model; these controls never alter RDATA or memory writes.
  bit inject_rresp_enable = 1'b0;
  axi_resp_e inject_rresp = AXI_RESP_SLVERR;
  int signed inject_rresp_id = -1;
  int unsigned inject_rresp_beat = 1;
  bit inject_rresp_once = 1'b1;
  bit inject_bresp_enable = 1'b0;
  axi_resp_e inject_bresp = AXI_RESP_SLVERR;
  int signed inject_bresp_id = -1;
  int unsigned inject_bresp_index = 0;
  bit inject_bresp_once = 1'b1;

  `uvm_object_param_utils_begin(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))
    `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
    `uvm_field_int(default_rdata, UVM_ALL_ON)
    `uvm_field_enum(axi_resp_e, default_rresp, UVM_ALL_ON)
    `uvm_field_enum(axi_resp_e, default_bresp, UVM_ALL_ON)
    `uvm_field_int(max_read_outstanding, UVM_ALL_ON)
    `uvm_field_int(max_write_outstanding, UVM_ALL_ON)
    `uvm_field_enum(axi_schedule_e, r_schedule_mode, UVM_ALL_ON)
    `uvm_field_enum(axi_schedule_e, b_schedule_mode, UVM_ALL_ON)
    `uvm_field_int(random_arready_stall, UVM_ALL_ON)
    `uvm_field_int(random_awready_stall, UVM_ALL_ON)
    `uvm_field_int(random_wready_stall, UVM_ALL_ON)
    `uvm_field_int(forced_arready_stall_cycles, UVM_ALL_ON)
    `uvm_field_int(forced_awready_stall_cycles, UVM_ALL_ON)
    `uvm_field_int(forced_wready_stall_cycles, UVM_ALL_ON)
    `uvm_field_int(forced_arready_stall_events, UVM_ALL_ON)
    `uvm_field_int(forced_awready_stall_events, UVM_ALL_ON)
    `uvm_field_int(forced_wready_stall_events, UVM_ALL_ON)
    `uvm_field_int(r_start_delay, UVM_ALL_ON)
    `uvm_field_int(r_gap_min, UVM_ALL_ON)
    `uvm_field_int(r_gap_max, UVM_ALL_ON)
    `uvm_field_int(b_delay_min, UVM_ALL_ON)
    `uvm_field_int(b_delay_max, UVM_ALL_ON)
    `uvm_field_int(resp_delay_cycles, UVM_ALL_ON)
    `uvm_field_int(b_min_pending_for_schedule, UVM_ALL_ON)
    `uvm_field_int(channel_stall_id, UVM_ALL_ON)
    `uvm_field_int(channel_r_stall_cycles, UVM_ALL_ON)
    `uvm_field_int(channel_b_stall_cycles, UVM_ALL_ON)
    `uvm_field_int(require_r_interleave, UVM_ALL_ON)
    `uvm_field_int(require_b_reorder, UVM_ALL_ON)
    `uvm_field_int(require_id_activity_mask, UVM_ALL_ON)
    `uvm_field_int(require_4kb_boundary_window, UVM_ALL_ON)
    `uvm_field_int(enable_memory_model, UVM_ALL_ON)
    `uvm_field_int(inject_rresp_enable, UVM_ALL_ON)
    `uvm_field_enum(axi_resp_e, inject_rresp, UVM_ALL_ON)
    `uvm_field_int(inject_rresp_id, UVM_ALL_ON)
    `uvm_field_int(inject_rresp_beat, UVM_ALL_ON)
    `uvm_field_int(inject_rresp_once, UVM_ALL_ON)
    `uvm_field_int(inject_bresp_enable, UVM_ALL_ON)
    `uvm_field_enum(axi_resp_e, inject_bresp, UVM_ALL_ON)
    `uvm_field_int(inject_bresp_id, UVM_ALL_ON)
    `uvm_field_int(inject_bresp_index, UVM_ALL_ON)
    `uvm_field_int(inject_bresp_once, UVM_ALL_ON)
  `uvm_object_utils_end

  // 名称：构造函数；功能：初始化 AXI BFM 配置并创建可复用 memory model；用于：DMA test 配置响应、乱序策略和 backpressure；类型：普通 UVM object 构造函数。
  function new(string name = "axi_config");
    super.new(name);
    memory = axi_memory_model #(ADDR_WIDTH, DATA_WIDTH)::type_id::create("memory");
  endfunction
endclass
