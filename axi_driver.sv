class axi_driver #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) extends uvm_component;
  `uvm_component_param_utils(axi_driver #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))

  typedef axi_transaction #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) axi_tr_t;

  // Reactive slave BFM：只根据 master 已发出的请求产生 READY、B 和 R，
  // 不经 sequencer 获取 item，因此由配置和 memory model 决定返回行为。
  virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) vif;
  // 时序、并发上限、响应调度策略及 memory model 的统一配置入口。
  axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) cfg;

  // AW 已接收但尚未开始/完成 W 数据收集的写请求，严格按地址接受顺序保存。
  axi_tr_t aw_q[$];
  // W burst 已收齐、等待 B 通道调度的写事务，可按策略跨 ID 选择返回次序。
  axi_tr_t b_q[$];
  // AR 已接收、等待 R 数据的读请求。每个 RID 使用独立 FIFO，确保同 ID
  // 的 beat 与 burst 不乱序，同时允许 scheduler 在不同 ID 间交织。
  axi_tr_t read_q_by_id[bit [ID_WIDTH-1:0]][$];

  // 三个通道状态机的当前事务：active_wr 正在收 W，active_b 正在保持
  // BVALID，active_rd 正在保持 RVALID；每笔 transaction 的 beat_index
  // 定位 burst 内的数据位置。
  axi_tr_t active_wr;
  axi_tr_t active_b;
  axi_tr_t active_rd;

  // 轮询调度的上次服务 ID，避免 ROUND_ROBIN 模式长期偏向低 ID；
  // r_gap_count 在相邻 R beat 之间插入可配置空拍。
  bit [ID_WIDTH-1:0] rr_last_rid;
  bit [ID_WIDTH-1:0] rr_last_bid;
  int unsigned r_gap_count;
  bit b_schedule_gate;
  bit inject_rresp_used, inject_bresp_used;
  int unsigned b_response_index;
  // Bounded deterministic READY-stall state.  Disabled by default through
  // the corresponding zero-valued axi_config knobs.
  int unsigned forced_arready_stall_remaining, forced_awready_stall_remaining;
  int unsigned forced_wready_stall_remaining;
  int unsigned forced_arready_stall_events_left, forced_awready_stall_events_left;
  int unsigned forced_wready_stall_events_left;
  bit forced_arready_stall_active, forced_awready_stall_active;
  bit forced_wready_stall_active;
  // 所有接受到的地址请求共用递增序号，供 IN_ORDER/REVERSE_READY 调度比较。
  longint unsigned next_sequence;

  // 名称：构造函数；功能：建立 reactive AXI slave driver；用于：axi_agent 的 build_phase；类型：UVM 固定构造入口。
  function new(string name = "axi_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // 名称：build_phase；功能：取得 virtual interface 和 AXI 配置并检查延迟范围；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::get(this, "", "vif", vif))
      `uvm_fatal("AXI_DRIVER", "Cannot get virtual interface")
    if (!uvm_config_db #(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::get(this, "", "cfg", cfg))
      `uvm_fatal("AXI_DRIVER", "Cannot get config")
    if (cfg.max_read_outstanding == 0 || cfg.max_write_outstanding == 0)
      `uvm_fatal("AXI_DRIVER", "Outstanding limits must be greater than zero")
    if (cfg.r_gap_max < cfg.r_gap_min || cfg.b_delay_max < cfg.b_delay_min)
      `uvm_fatal("AXI_DRIVER", "Invalid AXI delay range")
  endfunction

  // 名称：pending_read_count；功能：统计所有 RID 队列中的未完成 AR；用于：产生 ARREADY 前的容量判断；类型：普通成员函数。
  function int unsigned pending_read_count();
    int unsigned count;
    count = 0;
    foreach (read_q_by_id[id]) count += read_q_by_id[id].size();
    return count;
  endfunction

  // 名称：pending_write_count；功能：统计 AW、W、B 各阶段的未完成写事务；用于：产生 AWREADY 前的容量判断；类型：普通成员函数。
  function int unsigned pending_write_count();
    return aw_q.size() + b_q.size() + ((active_wr == null) ? 0 : 1) +
           ((active_b == null) ? 0 : 1);
  endfunction

  // 名称：bounded_random；功能：在闭区间内产生可复现随机延迟；用于：R gap、B delay 等调度；类型：普通自动函数。
  function automatic int unsigned bounded_random(int unsigned min_value, int unsigned max_value);
    return (max_value == min_value) ? min_value : $urandom_range(max_value, min_value);
  endfunction

  // 名称：circular_rank；功能：计算候选 ID 在上次服务 ID 之后的环形优先级。
  // 上次服务 ID 的下一个 ID 返回 0，上次服务 ID 自身返回最大值；用于：
  // R/B ROUND_ROBIN 统一选择逻辑；类型：普通自动函数。
  function automatic bit [ID_WIDTH-1:0] circular_rank(
    bit [ID_WIDTH-1:0] id,
    bit [ID_WIDTH-1:0] last_id
  );
    return id - last_id - 1'b1;
  endfunction

  // 每个 ID 队首请求在最后一个 R beat 完成前不会离队。因此 scheduler
  // 只可跨 ID 选择下一个请求，绝不能重排同一 ID 内的 beat 或 burst。
  // 名称：select_read_request；功能：按配置的 R scheduler 从各 RID 队列头选择下一 beat；用于：drive_r_channel；类型：普通成员函数。
  function axi_tr_t select_read_request();
    axi_tr_t choice;
    axi_tr_t candidate;
    bit [ID_WIDTH-1:0] id;
    bit found;
    longint unsigned best_sequence;
    bit [ID_WIDTH-1:0] best_rr_rank;

    choice = null;
    found = 0;
    best_sequence = 0;
    best_rr_rank = '0;
    for (int unsigned offset = 1; offset <= (1 << ID_WIDTH); offset++) begin
      // 从上次服务 ID 的下一个 ID 开始环形扫描；只有起始延迟倒计时为零的
      // 队首请求具备发送资格。
      id = rr_last_rid + offset;
      if (read_q_by_id.exists(id) && read_q_by_id[id].size() != 0 &&
          read_q_by_id[id][0].delay_cycles == 0) begin
        candidate = read_q_by_id[id][0];
        case (cfg.r_schedule_mode)
          // 全局序号最小/最大分别实现全局先到先服务和反序服务；随机模式仅
          // 在合法候选中随机挑选；默认模式选择上次服务 ID 后环形距离最小者。
          AXI_SCHED_IN_ORDER: begin
            if (!found || candidate.sequence_no < best_sequence) begin
              choice = candidate; best_sequence = candidate.sequence_no; found = 1;
            end
          end
          AXI_SCHED_REVERSE_READY: begin
            if (!found || candidate.sequence_no > best_sequence) begin
              choice = candidate; best_sequence = candidate.sequence_no; found = 1;
            end
          end
          AXI_SCHED_RANDOM_LEGAL: begin
            if (!found || $urandom_range(1)) begin
              choice = candidate; found = 1;
            end
          end
          default: begin // ROUND_ROBIN
            if (!found || circular_rank(candidate.id, rr_last_rid) < best_rr_rank) begin
              choice = candidate;
              best_rr_rank = circular_rank(candidate.id, rr_last_rid);
              found = 1;
            end
          end
        endcase
      end
    end
    return choice;
  endfunction

  // 名称：select_b_request；功能：从完成 W 数据且延迟到期的 burst 中选择一个
  // 发送 B 响应。选择成功后立即从 b_q 移除并交由 active_b 保持至 handshake；
  // 用于：send_write_responses；类型：普通成员函数。
  function axi_tr_t select_b_request();
    axi_tr_t choice;
    bit found;
    int selected_index;
    longint unsigned best_sequence;

    choice = null;
    found = 0;
    selected_index = -1;
    best_sequence = 0;
    foreach (b_q[i]) begin
      // delay_cycles 非零代表 B 延迟尚未结束，当前事务不可参与调度。
      if (b_q[i].delay_cycles != 0) continue;
      case (cfg.b_schedule_mode)
        AXI_SCHED_IN_ORDER: begin
          if (!found || b_q[i].sequence_no < best_sequence) begin
            selected_index = i; best_sequence = b_q[i].sequence_no; found = 1;
          end
        end
        AXI_SCHED_REVERSE_READY: begin
          if (!found || b_q[i].sequence_no > best_sequence) begin
            selected_index = i; best_sequence = b_q[i].sequence_no; found = 1;
          end
        end
        AXI_SCHED_RANDOM_LEGAL: begin
          if (!found || $urandom_range(1)) begin selected_index = i; found = 1; end
        end
        default: begin // ROUND_ROBIN
          if (!found || circular_rank(b_q[i].id, rr_last_bid) <
                        circular_rank(b_q[selected_index].id, rr_last_bid)) begin
            selected_index = i; found = 1;
          end
        end
      endcase
    end
    if (selected_index >= 0) begin
      choice = b_q[selected_index];
      b_q.delete(selected_index);
    end
    return choice;
  endfunction

  // 名称：reset_signals；功能：将 slave 驱动的 READY、B、R 信号初始化为无
  // 有效传输的安全值；用于：run_phase 启动时；类型：普通 task。
  task reset_signals();
    // 复位后将“上次服务 ID”置为最大值，首次 ROUND_ROBIN 自 ID 0 开始。
    rr_last_rid = '1;
    rr_last_bid = '1;
    inject_rresp_used = 1'b0; inject_bresp_used = 1'b0; b_response_index = 0;
    vif.slave_cb.awready <= 1'b0; vif.slave_cb.wready  <= 1'b0;
    vif.slave_cb.bid <= '0; vif.slave_cb.bresp <= AXI_RESP_OKAY; vif.slave_cb.bvalid <= 1'b0;
    vif.slave_cb.arready <= 1'b0;
    vif.slave_cb.rid <= '0; vif.slave_cb.rdata <= '0; vif.slave_cb.rresp <= AXI_RESP_OKAY;
    vif.slave_cb.rlast <= 1'b0; vif.slave_cb.rvalid <= 1'b0;
  endtask

  // 名称：run_phase；功能：并行启动四条独立 AXI 流程。AW/W 与 AR 接收可
  // 同时进行，B/R 发送也彼此独立，从而模拟 AXI 五通道的解耦特性；
  // 用于：UVM run phase；类型：UVM phase task。
  task run_phase(uvm_phase phase);
    reset_signals();
    fork
      accept_write_requests();
      send_write_responses();
      collect_ar_requests();
      drive_r_channel();
    join
  endtask

  // 名称：accept_write_requests；功能：根据 outstanding 上限和随机 stall 驱动
  // AWREADY/WREADY；将 AW 与 W 按协议组合为完整 burst，逐 beat 写入 memory
  // model，最后将事务转入 B 等待队列；用于：run_phase fork；类型：普通 task。
  task accept_write_requests();
    axi_tr_t tr; axi_resp_e bresp; bit write_last;
    forever begin
      @(vif.slave_cb);
      if (vif.aresetn !== 1'b1) begin
        // 复位取消尚未完成的写传输和待发 B 响应，并撤销两个 READY。
        aw_q.delete(); b_q.delete(); active_wr = null;
        forced_awready_stall_remaining = 0;
        forced_wready_stall_remaining = 0;
        forced_awready_stall_active = 1'b0;
        forced_wready_stall_active = 1'b0;
        forced_awready_stall_events_left = cfg.forced_awready_stall_events;
        forced_wready_stall_events_left = cfg.forced_wready_stall_events;
        vif.slave_cb.awready <= 1'b0; vif.slave_cb.wready <= 1'b0;
        continue;
      end
      // Once an episode starts, keep READY low for its full programmed
      // duration even if the triggering VALID was accepted in that cycle.
      // This lets the following request observe a real ready-stall episode.
      if (forced_awready_stall_active ||
          (vif.slave_cb.awvalid && pending_write_count() < cfg.max_write_outstanding &&
           cfg.forced_awready_stall_cycles != 0 &&
           forced_awready_stall_events_left != 0)) begin
        vif.slave_cb.awready <= 1'b0;
        if (!forced_awready_stall_active) begin
          forced_awready_stall_active = 1'b1;
          forced_awready_stall_remaining = cfg.forced_awready_stall_cycles;
        end
        if (forced_awready_stall_remaining <= 1) begin
          forced_awready_stall_remaining = 0;
          forced_awready_stall_active = 1'b0;
          forced_awready_stall_events_left--;
        end else
          forced_awready_stall_remaining--;
      end else
        vif.slave_cb.awready <= (pending_write_count() < cfg.max_write_outstanding) &&
                                (!cfg.random_awready_stall || $urandom_range(1));
      if (forced_wready_stall_active ||
          (vif.slave_cb.wvalid && ((active_wr != null) || (aw_q.size() != 0)) &&
           cfg.forced_wready_stall_cycles != 0 &&
           forced_wready_stall_events_left != 0)) begin
        vif.slave_cb.wready <= 1'b0;
        if (!forced_wready_stall_active) begin
          forced_wready_stall_active = 1'b1;
          forced_wready_stall_remaining = cfg.forced_wready_stall_cycles;
        end
        if (forced_wready_stall_remaining <= 1) begin
          forced_wready_stall_remaining = 0;
          forced_wready_stall_active = 1'b0;
          forced_wready_stall_events_left--;
        end else
          forced_wready_stall_remaining--;
      end else
        vif.slave_cb.wready <= ((active_wr != null) || (aw_q.size() != 0)) &&
                              (!cfg.random_wready_stall || $urandom_range(1));
      if (vif.slave_cb.awvalid && vif.awready) begin
        // 仅在 AW 握手后创建写事务骨架；W 通道随后按 aw_q 的 FIFO 顺序归属。
        tr = axi_tr_t::type_id::create("aw_request");
        tr.is_write = 1'b1; tr.id = vif.slave_cb.awid; tr.addr = vif.slave_cb.awaddr;
        tr.len = vif.slave_cb.awlen; tr.size = vif.slave_cb.awsize;
        tr.burst = axi_burst_e'(vif.slave_cb.awburst); tr.allocate_beats();
        tr.sequence_no = next_sequence++; aw_q.push_back(tr);
      end
      if (vif.slave_cb.wvalid && vif.wready) begin
        // W handshake 逐 beat 处理。启用 memory model 时同步执行字节使能
        // 写入，并将非法访问/注入错误产生的响应保存到本次写事务。
        if (active_wr == null && aw_q.size() != 0) active_wr = aw_q.pop_front();
        if (active_wr != null && active_wr.beat_index <= active_wr.len) begin
          // Driver 仅保护自身 beat 进度；协议违规由 monitor 报告。
          if (cfg.enable_memory_model) begin
            cfg.memory.write_beat(active_wr.addr, active_wr.size, active_wr.burst, active_wr.beat_index,
              vif.slave_cb.wdata, vif.slave_cb.wstrb, bresp);
            if (bresp != AXI_RESP_OKAY) active_wr.bresp = bresp;
          end
          write_last = vif.slave_cb.wlast || (active_wr.beat_index == active_wr.len);
          if (write_last) begin
            // 最后一拍后随机/定向设置 B 延迟；目标 channel 可额外阻塞，
            // 以制造多个可调度的 BID 并观察合法跨 ID 重排。
            active_wr.delay_cycles = (cfg.resp_delay_cycles != 0) ? cfg.resp_delay_cycles :
                                     bounded_random(cfg.b_delay_min, cfg.b_delay_max);
            if (active_wr.id == cfg.channel_stall_id) active_wr.delay_cycles += cfg.channel_b_stall_cycles;
            b_q.push_back(active_wr); active_wr = null;
          end else active_wr.beat_index++;
        end
      end
    end
  endtask

  // 名称：send_write_responses；功能：递减 B 延迟、从可用事务中按策略选择 BID，
  // 并在 BREADY 到来前稳定保持 BVALID 与 payload；用于：run_phase fork；
  // 类型：普通 task。
  task send_write_responses();
    axi_tr_t tr;
    forever begin
      @(vif.slave_cb);
      if (vif.aresetn !== 1'b1) begin
        active_b = null; b_schedule_gate = 1'b0; rr_last_bid = '1;
        inject_bresp_used = 1'b0; b_response_index = 0;
        vif.slave_cb.bvalid <= 1'b0; continue;
      end
      foreach (b_q[i]) if (b_q[i].delay_cycles != 0) b_q[i].delay_cycles--;
      if (vif.bvalid && !vif.slave_cb.bready) continue;
      if (vif.bvalid && vif.slave_cb.bready) begin
        rr_last_bid = active_b.id; active_b = null; vif.slave_cb.bvalid <= 1'b0;
      end
      if (active_b == null) begin
        // 压力模式可等待多个已完成写事务同时具备资格，使跨 BID 的调度选择
        // 可观测；默认阈值为零，保持立即、近似按完成顺序的响应行为。
        if (b_schedule_gate || b_q.size() >= cfg.b_min_pending_for_schedule)
          tr = select_b_request();
        else
          tr = null;
        if (tr != null) begin
          b_schedule_gate = 1'b1;
          active_b = tr; vif.slave_cb.bid <= tr.id;
          if (tr.bresp == AXI_RESP_OKAY && cfg.inject_bresp_enable &&
              (cfg.inject_bresp_id == -1 || tr.id == cfg.inject_bresp_id) &&
              b_response_index == cfg.inject_bresp_index &&
              (!cfg.inject_bresp_once || !inject_bresp_used)) begin
            vif.slave_cb.bresp <= cfg.inject_bresp; inject_bresp_used = 1'b1;
          end else vif.slave_cb.bresp <= (tr.bresp == AXI_RESP_OKAY) ? cfg.default_bresp : tr.bresp;
          b_response_index++;
          vif.slave_cb.bvalid <= 1'b1;
        end
      end
    end
  endtask

  // 名称：collect_ar_requests；功能：根据读 outstanding 上限和随机 stall 驱动
  // ARREADY，将每个已握手 AR 放入所属 RID 的 FIFO，并设置首次 R 的延迟；
  // 用于：run_phase fork；类型：普通 task。
  task collect_ar_requests();
    axi_tr_t tr;
    forever begin
      @(vif.slave_cb);
      if (vif.aresetn !== 1'b1) begin
        read_q_by_id.delete();
        forced_arready_stall_remaining = 0;
        forced_arready_stall_active = 1'b0;
        forced_arready_stall_events_left = cfg.forced_arready_stall_events;
        vif.slave_cb.arready <= 1'b0;
        continue;
      end
      if (forced_arready_stall_active ||
          (vif.slave_cb.arvalid && pending_read_count() < cfg.max_read_outstanding &&
           cfg.forced_arready_stall_cycles != 0 &&
           forced_arready_stall_events_left != 0)) begin
        vif.slave_cb.arready <= 1'b0;
        if (!forced_arready_stall_active) begin
          forced_arready_stall_active = 1'b1;
          forced_arready_stall_remaining = cfg.forced_arready_stall_cycles;
        end
        if (forced_arready_stall_remaining <= 1) begin
          forced_arready_stall_remaining = 0;
          forced_arready_stall_active = 1'b0;
          forced_arready_stall_events_left--;
        end else
          forced_arready_stall_remaining--;
      end else
        vif.slave_cb.arready <= (pending_read_count() < cfg.max_read_outstanding) &&
                                (!cfg.random_arready_stall || $urandom_range(1));
      if (vif.slave_cb.arvalid && vif.arready) begin
        // 每个 AR 获得独立序号和启动延迟。指定 ID 可追加延迟，让其它 ID
        // 的数据优先返回，从而覆盖跨 RID 交织/重排情形。
        tr = axi_tr_t::type_id::create("ar_request");
        tr.is_write = 1'b0; tr.id = vif.slave_cb.arid; tr.addr = vif.slave_cb.araddr;
        tr.len = vif.slave_cb.arlen; tr.size = vif.slave_cb.arsize;
        tr.burst = axi_burst_e'(vif.slave_cb.arburst); tr.allocate_beats();
        tr.sequence_no = next_sequence++;
        tr.delay_cycles = (cfg.resp_delay_cycles != 0) ? cfg.resp_delay_cycles : cfg.r_start_delay;
        if ($test$plusargs("TC13_R_DELAY_DEBUG"))
          `uvm_info("AXI_R_DELAY", $sformatf("AR_ACCEPT time=%0t RID=%0d configured_r_start_delay=%0d", $time, tr.id, tr.delay_cycles), UVM_LOW)
        if (tr.id == cfg.channel_stall_id) tr.delay_cycles += cfg.channel_r_stall_cycles;
        read_q_by_id[tr.id].push_back(tr);
      end
    end
  endtask

  // 名称：drive_r_channel；功能：按 R scheduler 选择合法 RID 队首，读取 memory
  // model 或默认值后驱动 R 通道；处理 RREADY backpressure、beat 间 gap，并
  // 保证同一 RID 的 beat 顺序；用于：run_phase fork；类型：普通 task。
  task drive_r_channel();
    axi_tr_t tr; bit [DATA_WIDTH-1:0] rdata; axi_resp_e rresp;
    forever begin
      @(vif.slave_cb);
      if (vif.aresetn !== 1'b1) begin
        active_rd = null; r_gap_count = 0; rr_last_rid = '1; inject_rresp_used = 1'b0;
        vif.slave_cb.rvalid <= 1'b0; vif.slave_cb.rlast <= 1'b0; continue;
      end
      // RVALID 被 backpressure 时不得修改 RID/RDATA/RRESP/RLAST，等待本拍
      // 完成握手后再推进事务或发出下一拍数据。
      if (vif.rvalid && !vif.slave_cb.rready) continue;
      if (vif.rvalid && vif.slave_cb.rready) begin
        if (active_rd != null) begin
          active_rd.record_read_beat(vif.rdata, axi_resp_e'(vif.rresp), vif.rlast);
          rr_last_rid = active_rd.id;
          if (active_rd.beat_index == active_rd.len) begin
            read_q_by_id[active_rd.id].pop_front();
            if (read_q_by_id[active_rd.id].size() == 0) read_q_by_id.delete(active_rd.id);
            active_rd = null;
          end else begin
            active_rd.beat_index++;
          end
          r_gap_count = bounded_random(cfg.r_gap_min, cfg.r_gap_max);
        end
      end
      if (r_gap_count != 0) begin r_gap_count--; vif.slave_cb.rvalid <= 1'b0; vif.slave_cb.rlast <= 1'b0; continue; end
      // 每拍递减所有待发请求的起始延迟；只对队首的延迟为零事务进行调度。
      foreach (read_q_by_id[id]) foreach (read_q_by_id[id][j])
        if (read_q_by_id[id][j].delay_cycles != 0) read_q_by_id[id][j].delay_cycles--;
      tr = select_read_request();
      if (tr == null) begin vif.slave_cb.rvalid <= 1'b0; vif.slave_cb.rlast <= 1'b0; end
      else begin
        if ($test$plusargs("TC13_R_DELAY_DEBUG") && tr.beat_index == 0)
          `uvm_info("AXI_R_DELAY", $sformatf("first_rvalid_time=%0t RID=%0d", $time, tr.id), UVM_LOW)
        // active_rd 始终指向所选 RID 的队首；beat_index 决定地址偏移和 RLAST。
        active_rd = tr;
        if (cfg.enable_memory_model) cfg.memory.read_beat(tr.addr, tr.size, tr.burst, tr.beat_index, rdata, rresp);
        else begin rdata = cfg.default_rdata; rresp = cfg.default_rresp; end
        if (rresp == AXI_RESP_OKAY && cfg.inject_rresp_enable &&
            (cfg.inject_rresp_id == -1 || tr.id == cfg.inject_rresp_id) &&
            tr.beat_index == cfg.inject_rresp_beat &&
            (!cfg.inject_rresp_once || !inject_rresp_used)) begin
          rresp = cfg.inject_rresp; inject_rresp_used = 1'b1;
        end
        vif.slave_cb.rid <= tr.id; vif.slave_cb.rdata <= rdata; vif.slave_cb.rresp <= rresp;
        vif.slave_cb.rlast <= (tr.beat_index == tr.len); vif.slave_cb.rvalid <= 1'b1;
      end
    end
  endtask
endclass
