class axi_monitor #(
  parameter int ID_WIDTH   = 4,
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) extends uvm_monitor;
  `uvm_component_param_utils(axi_monitor #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))

  typedef axi_transaction #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) axi_tr_t;

  // 监视器使用 clocking block 以采样后的稳定信号为准，不驱动总线。
  virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) vif;
  // 测试可选的覆盖/准入要求，例如 outstanding 峰值、读数据交织和写响应重排。
  axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH) cfg;

  // 已完成的读/写 burst 分流输出。事务只在整个 burst 收齐后发出，
  // 供 reference model 生成期望值，也供 scoreboard 保存并比对实际结果。
  uvm_analysis_port #(axi_tr_t) act_rd_ap;
  uvm_analysis_port #(axi_tr_t) act_wr_ap;
  // Passive observation stream for functional coverage.  It publishes only
  // completed valid/ready stall episodes and never feeds back into the BFM.
  uvm_analysis_port #(axi_bp_observation) bp_ap;
  // Passive W-complete-to-BVALID latency observations for functional coverage.
  uvm_analysis_port #(axi_wresp_latency_observation) wresp_ap;
  // Passive AR-to-first-RVALID and multi-beat R inter-gap observations.
  uvm_analysis_port #(axi_rresp_latency_observation) rresp_ap;
  int unsigned bp_stall_cycles[5];

  // 写地址按 AW 接收顺序排队。AXI4 的 W 通道没有 ID，故 W beat 必须
  // 依次归属到这里的 burst；active_wr 表示当前正在接收 W 数据的 burst。
  axi_tr_t aw_q[$];

  // 已收齐全部 W beat、等待 B 响应的写事务，按 BID 分组保存。每个 ID
  // 内仍按先入先出匹配，允许不同 ID 的 B 响应重排。
  axi_tr_t b_q_by_id[bit [ID_WIDTH-1:0]][$];
  longint unsigned w_complete_cycle_by_id[bit [ID_WIDTH-1:0]][$];
  bit wresp_bvalid_seen_by_id[bit [ID_WIDTH-1:0]][$];

  // 已接收 AR、尚未收齐 R beat 的读事务，按 RID 分组保存。AXI 保证
  // 同一 ID 内的返回顺序，因此 R beat 始终写入该 ID 队列的队首事务。
  axi_tr_t ar_q_by_id[bit [ID_WIDTH-1:0]][$];
  longint unsigned ar_accept_cycle_by_id[bit [ID_WIDTH-1:0]][$];
  bit rresp_first_rvalid_seen_by_id[bit [ID_WIDTH-1:0]][$];
  longint unsigned rresp_first_latency_by_id[bit [ID_WIDTH-1:0]][$];
  bit rresp_waiting_next_valid_by_id[bit [ID_WIDTH-1:0]][$];
  longint unsigned rresp_last_beat_complete_cycle_by_id[bit [ID_WIDTH-1:0]][$];
  axi_tr_t active_wr;

  // 以 ID 为维度统计尚未完成的读/写请求；关联地址握手与最终 RLAST/B
  // 响应，用于捕获丢失响应、超出设计约束的并发请求及仿真结束未排空情况。
  int unsigned rd_outstanding[bit [ID_WIDTH-1:0]];
  int unsigned wr_outstanding[bit [ID_WIDTH-1:0]];
  // Aggregate active-ID counts are diagnostic telemetry only.  The FS
  // requirement is checked by rd/wr_outstanding[id] above, per AXI ID.
  int unsigned rd_active_id_peak;
  int unsigned wr_active_id_peak;
  bit rd_id_seen[bit [ID_WIDTH-1:0]];
  bit wr_id_seen[bit [ID_WIDTH-1:0]];
  bit ar_boundary_window_seen;
  bit aw_boundary_window_seen;

  // 覆盖性/准入标志：记录是否真的看到跨 RID 的 R beat 交织，以及
  // 跨 BID 的 B 响应重排；last_rid 用于识别相邻读数据 beat 的 ID 切换。
  bit r_interleave_seen;
  bit b_reorder_seen;
  bit have_last_rid;
  bit [ID_WIDTH-1:0] last_rid;

  // 给每个已接受的 AW 分配全局序号。B 返回时比较不同 ID 的最新 AW
  // 序号，以判断是否出现“后发地址先返回”的合法跨 ID 重排。
  longint unsigned aw_sequence[bit [ID_WIDTH-1:0]];
  longint unsigned aw_sequence_next;
  longint unsigned monitor_cycle;
  // Read-only request-level observability for directed post-terminal checks.
  int unsigned ar_handshake_count, aw_handshake_count;
  int unsigned r_handshake_count, w_handshake_count, b_handshake_count;
  bit [ID_WIDTH-1:0] last_arid, last_awid;
  bit [ADDR_WIDTH-1:0] last_araddr, last_awaddr;
  bit [7:0] last_arlen, last_awlen;
  // Per-address-handshake history: passive directed-test evidence.
  bit [ID_WIDTH-1:0] ar_id_q[$], aw_id_q[$];
  bit [ADDR_WIDTH-1:0] ar_addr_q[$], aw_addr_q[$];
  bit [7:0] ar_len_q[$], aw_len_q[$];
  bit [2:0] ar_size_q[$], aw_size_q[$];
  bit [1:0] ar_burst_q[$], aw_burst_q[$];
  int unsigned r_last_handshake_count, w_last_handshake_count, w_nonfull_strb_count;
  // The DMA engines reset on SRST while the external slave remains live.
  // Counters below identify only responses to pre-SRST accepted requests.
  int unsigned soft_reset_discard_r_beats[bit [ID_WIDTH-1:0]];

  function void note_soft_reset_epoch();
    foreach (ar_q_by_id[id]) foreach (ar_q_by_id[id][q])
      soft_reset_discard_r_beats[id] += ar_q_by_id[id][q].len - ar_q_by_id[id][q].beat_index + 1;
    ar_q_by_id.delete();
    ar_accept_cycle_by_id.delete(); rresp_first_rvalid_seen_by_id.delete();
    rresp_first_latency_by_id.delete(); rresp_waiting_next_valid_by_id.delete();
    rresp_last_beat_complete_cycle_by_id.delete();
    rd_outstanding.delete();
    `uvm_info("AXI_MONITOR_SRST", "Recorded soft-reset epoch; only pre-SRST responses are discarded", UVM_LOW)
  endfunction

  // 名称：构造函数；功能：创建读/写实际事务 analysis port；用于：axi_agent 创建 monitor；类型：UVM 固定构造入口。
  function new(string name = "axi_monitor", uvm_component parent = null);
    super.new(name, parent);
    act_rd_ap = new("act_rd_ap", this);
    act_wr_ap = new("act_wr_ap", this);
    bp_ap = new("bp_ap", this);
    wresp_ap = new("wresp_ap", this);
    rresp_ap = new("rresp_ap", this);
  endfunction

  // 名称：build_phase；功能：取得 AXI interface 和 config；用于：UVM build phase；类型：UVM phase callback。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::get(this, "", "vif", vif))
      `uvm_fatal("AXI_MONITOR", "Cannot get virtual interface")
    if (!uvm_config_db #(axi_config #(ID_WIDTH, ADDR_WIDTH, DATA_WIDTH))::get(this, "", "cfg", cfg))
      `uvm_fatal("AXI_MONITOR", "Cannot get config")
  endfunction

  // An INCR burst is AXI-page-safe only when all of its bytes stay within the
  // 4KB page containing the address handshake.  The functional FS asks the
  // project to define detailed splitting behavior; this checker enforces the
  // AXI transport invariant without assuming a particular scheduler.
  function automatic bit burst_crosses_4kb(
    bit [ADDR_WIDTH-1:0] addr, bit [7:0] len, bit [2:0] size
  );
    return ($unsigned(addr[11:0]) + (($unsigned(len) + 1) << size)) > 4096;
  endfunction

  function automatic bit in_4kb_boundary_window(bit [ADDR_WIDTH-1:0] addr);
    return $unsigned(addr[11:0]) >= 12'hfe0;
  endfunction

  function automatic int unsigned outstanding_total();
    int unsigned total;
    foreach (rd_outstanding[id]) total += rd_outstanding[id];
    foreach (wr_outstanding[id]) total += wr_outstanding[id];
    return total;
  endfunction

  function automatic int unsigned write_outstanding_total();
    int unsigned total;
    foreach (wr_outstanding[id]) total += wr_outstanding[id];
    return total;
  endfunction

  function automatic int unsigned read_outstanding_total();
    int unsigned total;
    foreach (rd_outstanding[id]) total += rd_outstanding[id];
    return total;
  endfunction

  function void observe_backpressure(axi_bp_channel_e channel, bit stalled);
    axi_bp_observation observation;
    if (stalled) begin
      bp_stall_cycles[channel]++;
    end else if (bp_stall_cycles[channel] != 0) begin
      observation = axi_bp_observation::type_id::create("bp_observation");
      observation.channel = channel;
      observation.stall_cycles = bp_stall_cycles[channel];
      observation.outstanding = outstanding_total();
      bp_ap.write(observation);
      bp_stall_cycles[channel] = 0;
    end
  endfunction

  // 名称：run_phase；功能：在每个 monitor_cb 周期独立观察 AXI 五个通道的
  // handshake，将分离传输的地址、数据与响应重组成完整 burst，同时维护
  // outstanding、读数据交织和写响应重排状态；用于：UVM run phase。
  task run_phase(uvm_phase phase);
    axi_tr_t tr;
    bit [ID_WIDTH-1:0] id;
    forever begin
      @(vif.monitor_cb);
      if (vif.aresetn !== 1'b1) begin
        // 复位会取消总线中尚未完成的事务。清除所有暂存队列与状态，避免
        // 复位前的 AW/AR 与复位后的 W/R/B 被错误拼接；峰值统计保留，
        // 以便 check_phase 反映整段测试期间实际达到的并发度。
        aw_q.delete();
        b_q_by_id.delete();
        w_complete_cycle_by_id.delete();
        wresp_bvalid_seen_by_id.delete();
        ar_q_by_id.delete();
        ar_accept_cycle_by_id.delete();
        rresp_first_rvalid_seen_by_id.delete();
        rresp_first_latency_by_id.delete();
        rresp_waiting_next_valid_by_id.delete();
        rresp_last_beat_complete_cycle_by_id.delete();
        active_wr = null;
        rd_outstanding.delete();
        wr_outstanding.delete();
        rd_id_seen.delete();
        wr_id_seen.delete();
        have_last_rid = 1'b0;
        r_interleave_seen = 1'b0;
        b_reorder_seen = 1'b0;
        foreach (bp_stall_cycles[channel]) bp_stall_cycles[channel] = 0;
        monitor_cycle = 0;
        continue;
      end
      monitor_cycle++;

      // Publish completed stall episodes before consuming this cycle's
      // handshakes.  This is a passive semantic observation, not sampling.
      observe_backpressure(AXI_BP_AR, vif.monitor_cb.arvalid && !vif.monitor_cb.arready);
      observe_backpressure(AXI_BP_AW, vif.monitor_cb.awvalid && !vif.monitor_cb.awready);
      observe_backpressure(AXI_BP_W,  vif.monitor_cb.wvalid  && !vif.monitor_cb.wready);
      observe_backpressure(AXI_BP_R,  vif.monitor_cb.rvalid  && !vif.monitor_cb.rready);
      observe_backpressure(AXI_BP_B,  vif.monitor_cb.bvalid  && !vif.monitor_cb.bready);

      if (vif.monitor_cb.awvalid && vif.monitor_cb.awready) begin
        aw_handshake_count++;
        last_awid=vif.monitor_cb.awid; last_awaddr=vif.monitor_cb.awaddr; last_awlen=vif.monitor_cb.awlen;
        aw_id_q.push_back(vif.monitor_cb.awid); aw_addr_q.push_back(vif.monitor_cb.awaddr); aw_len_q.push_back(vif.monitor_cb.awlen);
        aw_size_q.push_back(vif.monitor_cb.awsize); aw_burst_q.push_back(vif.monitor_cb.awburst);
        // AW 握手：创建一个写 burst 骨架并按地址接受顺序入队。此时尚未
        // 收到数据，实际数据和字节使能将由后续 W handshake 填充。
        tr = axi_tr_t::type_id::create("mon_aw");
        tr.is_write = 1'b1;
        tr.id = vif.monitor_cb.awid;
        tr.addr = vif.monitor_cb.awaddr;
        tr.len = vif.monitor_cb.awlen;
        tr.size = vif.monitor_cb.awsize;
        tr.burst = axi_burst_e'(vif.monitor_cb.awburst);
        tr.allocate_beats();
        aw_q.push_back(tr);
        wr_outstanding[tr.id]++;
        wr_id_seen[tr.id] = 1'b1;
        aw_sequence[tr.id] = aw_sequence_next++;
        if (tr.id > 3)
          `uvm_error("DMA_OUTSTANDING", $sformatf("AWID outside channel range: 0x%0h", tr.id))
        if (wr_outstanding[tr.id] > 1)
          `uvm_error("DMA_OUTSTANDING", $sformatf("Write outstanding >1 for ID=0x%0h", tr.id))
        if (burst_crosses_4kb(tr.addr, tr.len, tr.size))
          `uvm_error("DMA_AXI_4KB", $sformatf("AW burst crosses 4KB: ID=0x%0h addr=0x%0h len=%0d", tr.id, tr.addr, tr.len))
        if (in_4kb_boundary_window(tr.addr)) aw_boundary_window_seen = 1'b1;
        if (wr_outstanding.num() > wr_active_id_peak)
          wr_active_id_peak = wr_outstanding.num();
      end

      if (vif.monitor_cb.wvalid && vif.monitor_cb.wready) begin
        w_handshake_count++;
        if (vif.monitor_cb.wlast) w_last_handshake_count++;
        if (vif.monitor_cb.wstrb != {DATA_WIDTH/8{1'b1}}) w_nonfull_strb_count++;
        // W 握手：当没有正在填充的 burst 时，取最早的 AW。随后每个 W
        // beat 按下标写入 data/strb；最终 beat 必须同时符合 AWLEN 与 WLAST。
        if (active_wr == null && aw_q.size() != 0) begin
          active_wr = aw_q.pop_front();
        end
        if (active_wr == null) begin
          `uvm_error("AXI_MONITOR", "W handshake observed without a preceding AW")
        end else if (active_wr.beat_index > active_wr.len) begin
          `uvm_error("AXI_MONITOR", "More W beats than AWLEN permits")
        end else begin
          active_wr.record_write_beat(vif.monitor_cb.wdata, vif.monitor_cb.wstrb);
          if (vif.monitor_cb.wlast || active_wr.beat_index == active_wr.len) begin
            if (vif.monitor_cb.wlast != (active_wr.beat_index == active_wr.len))
              `uvm_error("AXI_MONITOR", "WLAST does not match AWLEN")
            b_q_by_id[active_wr.id].push_back(active_wr);
            w_complete_cycle_by_id[active_wr.id].push_back(monitor_cycle);
            wresp_bvalid_seen_by_id[active_wr.id].push_back(1'b0);
            active_wr = null;
          end else begin
            active_wr.beat_index++;
          end
        end
      end

      if (vif.monitor_cb.bvalid) begin
        axi_wresp_latency_observation wresp_observation;
        id = vif.monitor_cb.bid;
        if (b_q_by_id.exists(id) && b_q_by_id[id].size() != 0 &&
            !wresp_bvalid_seen_by_id[id][0]) begin
          wresp_observation = axi_wresp_latency_observation::type_id::create("wresp_observation");
          wresp_observation.latency_cycles = monitor_cycle - w_complete_cycle_by_id[id][0];
          wresp_observation.outstanding = write_outstanding_total();
          wresp_observation.response = axi_resp_e'(vif.monitor_cb.bresp);
          wresp_ap.write(wresp_observation);
          wresp_bvalid_seen_by_id[id][0] = 1'b1;
        end
      end

      if (vif.monitor_cb.bvalid && vif.monitor_cb.bready) begin
        // B 握手：写数据已完整收齐的事务才能接收响应。依据 BID 从对应
        // 队列取出最早完成的事务，填入 BRESP 后作为完整实际写事务发布。
        id = vif.monitor_cb.bid;
        b_handshake_count++;
        `uvm_info("AXI_B_EVIDENCE", $sformatf("time=%0t BID=%0d BRESP=%0b", $time, vif.monitor_cb.bid, vif.monitor_cb.bresp), UVM_LOW)
        if (!b_q_by_id.exists(id) || b_q_by_id[id].size() == 0) begin
          `uvm_error("AXI_MONITOR", $sformatf("B handshake has no completed write for BID=0x%0h", id))
        end else begin
          // A response to a later accepted AW while an earlier ID remains
          // outstanding is the observable, legal cross-ID B reordering.
          foreach (aw_sequence[older_id]) begin
            if (older_id != id && wr_outstanding.exists(older_id) &&
                aw_sequence[older_id] < aw_sequence[id]) b_reorder_seen = 1'b1;
          end
          tr = b_q_by_id[id].pop_front();
          void'(w_complete_cycle_by_id[id].pop_front());
          void'(wresp_bvalid_seen_by_id[id].pop_front());
          tr.bresp = axi_resp_e'(vif.monitor_cb.bresp);
          if (b_q_by_id[id].size() == 0) b_q_by_id.delete(id);
          if (w_complete_cycle_by_id[id].size() == 0) w_complete_cycle_by_id.delete(id);
          if (wresp_bvalid_seen_by_id[id].size() == 0) wresp_bvalid_seen_by_id.delete(id);
          if (wr_outstanding[id] == 0)
            `uvm_error("DMA_OUTSTANDING", $sformatf("B without outstanding AW, BID=0x%0h", id))
          else begin
            wr_outstanding[id]--;
            if (wr_outstanding[id] == 0) wr_outstanding.delete(id);
          end
          // analysis_port::write 是同步调用；B handshake 后本事务不再修改，直接广播即可。
          act_wr_ap.write(tr);
        end
      end

      if (vif.monitor_cb.arvalid && vif.monitor_cb.arready) begin
        ar_handshake_count++;
        last_arid=vif.monitor_cb.arid; last_araddr=vif.monitor_cb.araddr; last_arlen=vif.monitor_cb.arlen;
        ar_id_q.push_back(vif.monitor_cb.arid); ar_addr_q.push_back(vif.monitor_cb.araddr); ar_len_q.push_back(vif.monitor_cb.arlen);
        ar_size_q.push_back(vif.monitor_cb.arsize); ar_burst_q.push_back(vif.monitor_cb.arburst);
        // AR 握手：创建读 burst 骨架并按 ARID 入队。读数据尚未返回，
        // 后续 R 通道可在不同 ID 之间交织，但同一 ID 必须保持队列顺序。
        tr = axi_tr_t::type_id::create("mon_ar");
        tr.is_write = 1'b0;
        tr.id = vif.monitor_cb.arid;
        tr.addr = vif.monitor_cb.araddr;
        tr.len = vif.monitor_cb.arlen;
        tr.size = vif.monitor_cb.arsize;
        tr.burst = axi_burst_e'(vif.monitor_cb.arburst);
        tr.allocate_beats();
        ar_q_by_id[tr.id].push_back(tr);
        ar_accept_cycle_by_id[tr.id].push_back(monitor_cycle);
        rresp_first_rvalid_seen_by_id[tr.id].push_back(1'b0);
        rresp_first_latency_by_id[tr.id].push_back(0);
        rresp_waiting_next_valid_by_id[tr.id].push_back(1'b0);
        rresp_last_beat_complete_cycle_by_id[tr.id].push_back(0);
        rd_outstanding[tr.id]++;
        rd_id_seen[tr.id] = 1'b1;
        if (tr.id > 3)
          `uvm_error("DMA_OUTSTANDING", $sformatf("ARID outside channel range: 0x%0h", tr.id))
        if (rd_outstanding[tr.id] > 1)
          `uvm_error("DMA_OUTSTANDING", $sformatf("Read outstanding >1 for ID=0x%0h", tr.id))
        if (burst_crosses_4kb(tr.addr, tr.len, tr.size))
          `uvm_error("DMA_AXI_4KB", $sformatf("AR burst crosses 4KB: ID=0x%0h addr=0x%0h len=%0d", tr.id, tr.addr, tr.len))
        if (in_4kb_boundary_window(tr.addr)) ar_boundary_window_seen = 1'b1;
        if (rd_outstanding.num() > rd_active_id_peak)
          rd_active_id_peak = rd_outstanding.num();
      end

      if (vif.monitor_cb.rvalid) begin
        axi_rresp_latency_observation rresp_observation;
        id = vif.monitor_cb.rid;
        if (ar_q_by_id.exists(id) && ar_q_by_id[id].size() != 0) begin
          tr = ar_q_by_id[id][0];
          if (!rresp_first_rvalid_seen_by_id[id][0]) begin
            rresp_observation = axi_rresp_latency_observation::type_id::create("rresp_first_observation");
            rresp_observation.first_latency_cycles = monitor_cycle - ar_accept_cycle_by_id[id][0];
            rresp_observation.interbeat_gap_cycles = 0;
            rresp_observation.outstanding = read_outstanding_total();
            rresp_observation.is_multi_beat = (tr.len != 0);
            rresp_observation.sample_first_latency = 1'b1;
            rresp_observation.sample_interbeat_gap = 1'b0;
            rresp_ap.write(rresp_observation);
            rresp_first_rvalid_seen_by_id[id][0] = 1'b1;
            rresp_first_latency_by_id[id][0] = rresp_observation.first_latency_cycles;
          end
          if ((tr.len != 0) && rresp_waiting_next_valid_by_id[id][0]) begin
            rresp_observation = axi_rresp_latency_observation::type_id::create("rresp_interbeat_observation");
            rresp_observation.first_latency_cycles = rresp_first_latency_by_id[id][0];
            rresp_observation.interbeat_gap_cycles =
              monitor_cycle - rresp_last_beat_complete_cycle_by_id[id][0] - 1;
            rresp_observation.outstanding = read_outstanding_total();
            rresp_observation.is_multi_beat = 1'b1;
            rresp_observation.sample_first_latency = 1'b0;
            rresp_observation.sample_interbeat_gap = 1'b1;
            rresp_ap.write(rresp_observation);
            rresp_waiting_next_valid_by_id[id][0] = 1'b0;
          end
        end
      end

      if (vif.monitor_cb.rvalid && vif.monitor_cb.rready) begin
        // R 握手：用 RID 定位未完成读请求的队首，记录本拍的数据、响应
        // 和 RLAST。收齐最后一个 beat 后，该事务才会从队列移除并发布。
        id = vif.monitor_cb.rid;
        r_handshake_count++;
        if (vif.monitor_cb.rlast) r_last_handshake_count++;
        if (soft_reset_discard_r_beats.exists(id) && soft_reset_discard_r_beats[id] != 0) begin
          soft_reset_discard_r_beats[id]--;
          if (soft_reset_discard_r_beats[id] == 0) soft_reset_discard_r_beats.delete(id);
          continue;
        end
        if (!ar_q_by_id.exists(id) || ar_q_by_id[id].size() == 0) begin
          `uvm_error("AXI_MONITOR", $sformatf("R handshake has no matching AR, RID=0x%0h", id))
        end else begin
          // The head of each ID queue is the only legal target: AXI4 permits
          // cross-ID reordering, but preserves ordering for a given ID.
          tr = ar_q_by_id[id][0];
          if (have_last_rid && last_rid != id && rd_outstanding.exists(last_rid))
            r_interleave_seen = 1'b1;
          if (tr.beat_index > tr.len) begin
            `uvm_error("AXI_MONITOR", $sformatf("Too many R beats for RID=0x%0h", id))
          end else begin
            tr.record_read_beat(vif.monitor_cb.rdata,
              axi_resp_e'(vif.monitor_cb.rresp), vif.monitor_cb.rlast);
            if (vif.monitor_cb.rlast != (tr.beat_index == tr.len))
              `uvm_error("AXI_MONITOR", $sformatf(
                "RLAST mismatch RID=0x%0h beat=%0d expected_last=%0b",
                id, tr.beat_index, (tr.beat_index == tr.len)))
            if (vif.monitor_cb.rlast || tr.beat_index == tr.len) begin
              if (tr.r_beat_q.size() != tr.len + 1)
                `uvm_error("AXI_MONITOR", "R beat queue size does not match ARLEN")
              ar_q_by_id[id].pop_front();
              void'(ar_accept_cycle_by_id[id].pop_front());
              void'(rresp_first_rvalid_seen_by_id[id].pop_front());
              void'(rresp_first_latency_by_id[id].pop_front());
              void'(rresp_waiting_next_valid_by_id[id].pop_front());
              void'(rresp_last_beat_complete_cycle_by_id[id].pop_front());
              if (ar_q_by_id[id].size() == 0) ar_q_by_id.delete(id);
              if (ar_accept_cycle_by_id[id].size() == 0) ar_accept_cycle_by_id.delete(id);
              if (rresp_first_rvalid_seen_by_id[id].size() == 0) rresp_first_rvalid_seen_by_id.delete(id);
              if (rresp_first_latency_by_id[id].size() == 0) rresp_first_latency_by_id.delete(id);
              if (rresp_waiting_next_valid_by_id[id].size() == 0) rresp_waiting_next_valid_by_id.delete(id);
              if (rresp_last_beat_complete_cycle_by_id[id].size() == 0) rresp_last_beat_complete_cycle_by_id.delete(id);
              if (rd_outstanding[id] == 0)
                `uvm_error("DMA_OUTSTANDING", $sformatf("RLAST without outstanding AR, RID=0x%0h", id))
              else begin
                rd_outstanding[id]--;
                if (rd_outstanding[id] == 0) rd_outstanding.delete(id);
              end
              // analysis_port::write 是同步调用；RLAST 后本事务不再修改，直接广播即可。
              act_rd_ap.write(tr);
            end else begin
              rresp_waiting_next_valid_by_id[id][0] = 1'b1;
              rresp_last_beat_complete_cycle_by_id[id][0] = monitor_cycle;
              tr.beat_index++;
            end
            last_rid = id;
            have_last_rid = 1'b1;
          end
        end
      end
    end
  endtask

  // 名称：check_phase；功能：在 stimulus 停止后确认全部地址请求都得到最终
  // 响应，并根据 cfg 检查测试要求的读交织、写响应重排和 outstanding 峰值；
  // 用于：UVM check phase；类型：UVM phase callback。
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (rd_outstanding.num() != 0 || wr_outstanding.num() != 0)
      `uvm_error("DMA_OUTSTANDING", $sformatf("Outstanding did not drain: rd=%0d wr=%0d",
        rd_outstanding.num(), wr_outstanding.num()))
    if (cfg.require_r_interleave && !r_interleave_seen)
      `uvm_error("DMA_OUTSTANDING", "Required beat-level cross-RID interleave was not observed")
    if (cfg.require_b_reorder && !b_reorder_seen)
      `uvm_error("DMA_OUTSTANDING", "Required cross-BID response reorder was not observed")
    foreach (cfg.require_id_activity_mask[ch]) begin
      if (cfg.require_id_activity_mask[ch] && (!rd_id_seen.exists(ch) || !wr_id_seen.exists(ch)))
        `uvm_error("DMA_OUTSTANDING", $sformatf("Required ID %0d did not complete both read and write activity", ch))
    end
    if (cfg.require_4kb_boundary_window && (!ar_boundary_window_seen || !aw_boundary_window_seen))
      `uvm_error("DMA_AXI_4KB", $sformatf("4KB boundary window was not observed: AR=%0b AW=%0b",
        ar_boundary_window_seen, aw_boundary_window_seen))
    `uvm_info("DMA_OUTSTANDING", $sformatf(
      "SUMMARY active_rd_ids_peak=%0d active_wr_ids_peak=%0d r_interleave=%0b b_reorder=%0b",
      rd_active_id_peak, wr_active_id_peak, r_interleave_seen, b_reorder_seen), UVM_LOW)
  endfunction
endclass
