import uvm_pkg::*;
`include "uvm_macros.svh"
import dma_pkg::*;
import apb_pkg::*;
import axi_pkg::*;

`uvm_analysis_imp_decl(_act_rd_sb)
`uvm_analysis_imp_decl(_act_wr_sb)
`uvm_analysis_imp_decl(_exp_rd_sb)
`uvm_analysis_imp_decl(_exp_wr_sb)
`uvm_analysis_imp_decl(_status_err_sb)

// 名称：dma_smoke_scoreboard；功能：按 ID 配对 RM 的 exp_rd/exp_wr 与 AXI agent 的 act_rd/act_wr；
// 用于：只执行比较和 test-end 完整性检查，不再自行生成 AXI 期望；类型：UVM scoreboard。
class dma_smoke_scoreboard extends apb_scoreboard #(APB_AW, APB_DW);
  `uvm_component_utils(dma_smoke_scoreboard)
  typedef axi_transaction #(AXI_IW, AXI_AW, AXI_DW) axi_tr_t;

  uvm_analysis_imp_act_rd_sb #(axi_tr_t, dma_smoke_scoreboard) act_rd_imp;
  uvm_analysis_imp_act_wr_sb #(axi_tr_t, dma_smoke_scoreboard) act_wr_imp;
  uvm_analysis_imp_exp_rd_sb #(axi_tr_t, dma_smoke_scoreboard) exp_rd_imp;
  uvm_analysis_imp_exp_wr_sb #(axi_tr_t, dma_smoke_scoreboard) exp_wr_imp;
  uvm_analysis_imp_status_err_sb #(dma_status_err_observation, dma_smoke_scoreboard) status_err_imp;
  dma_ref_model ref_model;
  axi_tr_t act_rd_q[bit [AXI_IW-1:0]][$];
  axi_tr_t act_wr_q[bit [AXI_IW-1:0]][$];
  axi_tr_t exp_rd_q[bit [AXI_IW-1:0]][$];
  axi_tr_t exp_wr_q[bit [AXI_IW-1:0]][$];
  bit result_active[NUM_CH], result_done[NUM_CH], result_error[NUM_CH];
  bit status_err_compared[NUM_CH];
  bit [31:0] written_addr_q[$];
  int unsigned ar_burst_count, aw_burst_count, r_beat_count, w_beat_count, b_resp_count;
  int unsigned act_rd_burst_count_by_ch[NUM_CH], act_wr_burst_count_by_ch[NUM_CH];
  int unsigned full_burst_count, short_burst_count, data_compare_count, error_count;
  bit passed;
  bit expect_dma_traffic = 1'b1;

  // DMA CSR semantics are owned exclusively by RAL.  This override retains
  // APB observability/statistics but deliberately does not use ref_mem.
  virtual function void write(apb_transaction #(APB_AW, APB_DW) tr);
    int ch;
    if (tr.slverr) begin slave_error_count++; `uvm_error("DMA_APB", $sformatf("APB slave error: %s",tr.convert2string())); end
    else if (tr.write) begin
      write_count++;
      for (ch = 0; ch < NUM_CH; ch++)
        if (tr.addr == CH_BASE[ch] + CH_CTRL_OFF && tr.data[1])
          status_err_compared[ch] = 1'b0;
    end else read_count++;
  endfunction

  // 名称：构造函数；功能：建立四个实际/期望 analysis implementation；用于：UVM factory 创建 scoreboard；类型：UVM 固定构造入口。
  function new(string name = "dma_smoke_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    act_rd_imp = new("act_rd_imp", this);
    act_wr_imp = new("act_wr_imp", this);
    exp_rd_imp = new("exp_rd_imp", this);
    exp_wr_imp = new("exp_wr_imp", this);
    status_err_imp = new("status_err_imp", this);
  endfunction

  // 名称：sb_error；功能：统一累加并输出比对错误；用于：所有实际值与期望值不匹配的路径；类型：普通成员函数。
  function void sb_error(string message);
    error_count++;
    `uvm_error("DMA_SCOREBOARD", message)
  endfunction

  // ID correctness belongs to dma_id_map_checker: the legacy RM expected.id
  // is derived from actual.id routing and therefore is not an independent
  // oracle.  Keep all functional header/data/response/last comparisons here.
  // 名称：check_header；功能：比较一笔实际 burst 与 RM 期望 burst 的方向、地址和 AXI 固定控制字段；用于：读写 pair 比较的公共部分；类型：普通成员函数。
  function void check_header(axi_tr_t actual, axi_tr_t expected);
    if (actual.is_write != expected.is_write || actual.addr != expected.addr || actual.len != expected.len ||
        actual.size != expected.size || actual.burst != expected.burst)
      sb_error($sformatf("Burst header mismatch: exp=%s act=%s", expected.convert2string(), actual.convert2string()));
    if (actual.size != 3'b011 || actual.burst != axi_pkg::AXI_BURST_INCR || actual.len > 15)
      sb_error($sformatf("AXI fixed protocol mismatch: %s", actual.convert2string()));
  endfunction

  // 名称：compare_rd；功能：比较一对 act_rd/exp_rd 的 AR 字段和每拍 RDATA/RRESP/RLAST；用于：同 ID 读实际/期望均到达后；类型：普通成员函数。
  function void compare_rd(axi_tr_t actual, axi_tr_t expected);
    check_header(actual, expected);
    ar_burst_count++;
    if (actual.r_beat_q.size() != actual.len + 1 || expected.r_beat_q.size() != expected.len + 1)
      sb_error("Incomplete R response capture");
    foreach (expected.r_beat_q[i]) begin
      if (i >= actual.r_beat_q.size()) begin
        sb_error($sformatf("Missing actual R beat CH%0d beat=%0d", actual.id, i));
      end else begin
        if (actual.r_beat_q[i].rdata != expected.r_beat_q[i].rdata ||
            actual.r_beat_q[i].rresp != expected.r_beat_q[i].rresp ||
            actual.r_beat_q[i].rlast != expected.r_beat_q[i].rlast)
          sb_error($sformatf("R mismatch CH%0d beat=%0d exp(data=%0h resp=%0d last=%0b) act(data=%0h resp=%0d last=%0b)",
            actual.id, i, expected.r_beat_q[i].rdata, expected.r_beat_q[i].rresp, expected.r_beat_q[i].rlast,
            actual.r_beat_q[i].rdata, actual.r_beat_q[i].rresp, actual.r_beat_q[i].rlast));
      end
      r_beat_count++;
    end
  endfunction

  // 名称：compare_wr；功能：比较一对 act_wr/exp_wr 的 AW 字段、WDATA/WSTRB 和 BRESP；用于：同 ID 写实际/期望均到达后；类型：普通成员函数。
  function void compare_wr(axi_tr_t actual, axi_tr_t expected);
    bit [31:0] addr;
    check_header(actual, expected);
    aw_burst_count++;
    b_resp_count++;
    if (actual.bresp != expected.bresp)
      sb_error($sformatf("BRESP mismatch CH%0d exp=%0d act=%0d", actual.id, expected.bresp, actual.bresp));
    if (actual.data.size() != actual.len + 1 || expected.data.size() != expected.len + 1)
      sb_error("W beat count does not match AWLEN");
    foreach (expected.data[i]) begin
      if (i >= actual.data.size()) begin
        sb_error($sformatf("Missing actual W beat CH%0d beat=%0d", actual.id, i));
      end else begin
        if (actual.data[i] != expected.data[i])
          sb_error($sformatf("Write data mismatch CH%0d beat=%0d exp=0x%0h got=0x%0h", actual.id, i, expected.data[i], actual.data[i]));
        if (actual.strb[i] != expected.strb[i])
          sb_error($sformatf("WSTRB mismatch CH%0d beat=%0d exp=0x%0h got=0x%0h", actual.id, i, expected.strb[i], actual.strb[i]));
        addr = actual.addr + i * (AXI_DW / 8);
        written_addr_q.push_back(addr);
      end
      w_beat_count++;
      data_compare_count++;
    end
    if (ref_model != null && expected.id < NUM_CH && expected.len == ref_model.burst_len[expected.id]) full_burst_count++;
    else short_burst_count++;
  endfunction

  // 名称：compare_rd_pairs；功能：持续弹出同一 RID 已齐备的实际和期望读 burst 并比较；用于：act_rd 或 exp_rd 到达后；类型：普通成员函数。
  function void compare_rd_pairs(bit [AXI_IW-1:0] id);
    axi_tr_t actual, expected;
    while (act_rd_q.exists(id) && exp_rd_q.exists(id) && act_rd_q[id].size() != 0 && exp_rd_q[id].size() != 0) begin
      actual = act_rd_q[id].pop_front();
      expected = exp_rd_q[id].pop_front();
      compare_rd(actual, expected);
    end
    if (act_rd_q.exists(id) && act_rd_q[id].size() == 0) act_rd_q.delete(id);
    if (exp_rd_q.exists(id) && exp_rd_q[id].size() == 0) exp_rd_q.delete(id);
  endfunction

  // 名称：compare_wr_pairs；功能：持续弹出同一 BID 已齐备的实际和期望写 burst 并比较；用于：act_wr 或 exp_wr 到达后；类型：普通成员函数。
  function void compare_wr_pairs(bit [AXI_IW-1:0] id);
    axi_tr_t actual, expected;
    while (act_wr_q.exists(id) && exp_wr_q.exists(id) && act_wr_q[id].size() != 0 && exp_wr_q[id].size() != 0) begin
      actual = act_wr_q[id].pop_front();
      expected = exp_wr_q[id].pop_front();
      compare_wr(actual, expected);
    end
    if (act_wr_q.exists(id) && act_wr_q[id].size() == 0) act_wr_q.delete(id);
    if (exp_wr_q.exists(id) && exp_wr_q[id].size() == 0) exp_wr_q.delete(id);
  endfunction

  // 名称：write_act_rd_sb；功能：缓存 AXI agent 实际读 burst 并尝试与 RM 期望配对；用于：axi_agent.act_rd callback；类型：UVM analysis callback。
  function void write_act_rd_sb(axi_tr_t actual);
    if (actual.id < NUM_CH) act_rd_burst_count_by_ch[actual.id]++;
    act_rd_q[actual.id].push_back(actual);
    compare_rd_pairs(actual.id);
  endfunction

  // 名称：write_act_wr_sb；功能：缓存 AXI agent 实际写 burst 并尝试与 RM 期望配对；用于：axi_agent.act_wr callback；类型：UVM analysis callback。
  function void write_act_wr_sb(axi_tr_t actual);
    if (actual.id < NUM_CH) act_wr_burst_count_by_ch[actual.id]++;
    act_wr_q[actual.id].push_back(actual);
    compare_wr_pairs(actual.id);
  endfunction

  // 名称：write_exp_rd_sb；功能：缓存 RM 期望读 burst 并尝试与实际值配对；用于：dma_ref_model.exp_rd callback；类型：UVM analysis callback。
  function void write_exp_rd_sb(axi_tr_t expected);
    exp_rd_q[expected.id].push_back(expected);
    compare_rd_pairs(expected.id);
  endfunction

  // 名称：write_exp_wr_sb；功能：缓存 RM 期望写 burst 并尝试与实际值配对；用于：dma_ref_model.exp_wr callback；类型：UVM analysis callback。
  function void write_exp_wr_sb(axi_tr_t expected);
    exp_wr_q[expected.id].push_back(expected);
    compare_wr_pairs(expected.id);
  endfunction

  function string err_code_name(dma_err_code_e code);
    case (code)
      NO_ERROR:   return "NO_ERROR";
      AXI_RD_ERR: return "AXI_RD_ERR";
      AXI_WR_ERR: return "AXI_WR_ERR";
      ALIGN_ERR:  return "ALIGN_ERR";
      CFG_ERR:    return "CFG_ERR";
      default:    return $sformatf("UNKNOWN_%0d", code);
    endcase
  endfunction

  // RM has already decoded and edge-qualified CH_STATUS.ERR.  The scoreboard
  // makes the architectural pass/fail decision against RM's FS 6.7 golden
  // prediction.
  function void write_status_err_sb(dma_status_err_observation observation);
    int ch;
    ch = observation.channel;
    if (ch >= NUM_CH) begin
      sb_error($sformatf("Invalid CH_STATUS error observation channel %0d", ch));
      return;
    end
    status_err_compared[ch] = 1'b1;
    if (ref_model == null) begin
      sb_error($sformatf("CH%0d ERR reported before reference model connection", ch));
    end else if (!ref_model.err_code_valid[ch]) begin
      sb_error($sformatf("CH%0d unexpected ERR reported by DUT, ERR_CODE=%s",
        ch, err_code_name(observation.actual_err_code)));
    end else if (observation.actual_err_code != ref_model.expected_err_code[ch]) begin
      sb_error($sformatf("CH%0d ERR_CODE mismatch: exp=%s act=%s (FS 6.7 priority/detection rule violated)",
        ch, err_code_name(ref_model.expected_err_code[ch]),
        err_code_name(observation.actual_err_code)));
    end
  endfunction

  // 名称：set_dma_results；功能：保存 sequence 轮询到的每通道完成/错误状态；用于：test run_phase 在 sequence 返回后调用；类型：普通成员函数。
  function void set_dma_results(bit active[NUM_CH], bit completed[NUM_CH], bit errored[NUM_CH]);
    for (int unsigned ch = 0; ch < NUM_CH; ch++) begin
      result_active[ch] = active[ch];
      result_done[ch] = completed[ch];
      result_error[ch] = errored[ch];
    end
  endfunction

  // 名称：check_phase；功能：检查 APB、未配对实际/期望、每通道完成条件及最终 memory；用于：UVM check phase；类型：UVM phase callback。
  function void check_phase(uvm_phase phase);
    bit [AXI_DW-1:0] expected_data;
    bit runtime_error_seen;
    super.check_phase(phase);
    if (act_rd_q.num() != 0 || act_wr_q.num() != 0 || exp_rd_q.num() != 0 || exp_wr_q.num() != 0)
      sb_error($sformatf("Unpaired transactions remain: act_rd=%0d act_wr=%0d exp_rd=%0d exp_wr=%0d",
        act_rd_q.num(), act_wr_q.num(), exp_rd_q.num(), exp_wr_q.num()));
    if (ref_model == null) sb_error("Reference model was not connected");
    else begin
      if (expect_dma_traffic && !ref_model.saw_glbl_en) sb_error("Global DMA enable missing");
      runtime_error_seen = 1'b0;
      for (int unsigned ch = 0; ch < NUM_CH; ch++) begin
        if (ref_model.err_code_valid[ch] && !ref_model.setup_traffic_expected[ch]) begin
          if (!status_err_compared[ch])
            sb_error($sformatf("CH%0d expected SETUP ERR was never observed in CH_STATUS", ch));
          if ((act_rd_q.exists(ch) && act_rd_q[ch].size() != 0) ||
              (act_wr_q.exists(ch) && act_wr_q[ch].size() != 0))
            sb_error($sformatf("CH%0d emitted AXI traffic after a SETUP error", ch));
        end else if (ref_model.err_latched[ch]) begin
          runtime_error_seen = 1'b1;
          if (!status_err_compared[ch])
            sb_error($sformatf("CH%0d expected runtime ERR was never observed in CH_STATUS", ch));
          if (act_rd_burst_count_by_ch[ch] != ref_model.expected_read_burst_count[ch] ||
              act_wr_burst_count_by_ch[ch] != ref_model.expected_write_burst_count[ch])
            sb_error($sformatf(
              "CH%0d runtime-error burst count mismatch: exp(R=%0d W=%0d) act(R=%0d W=%0d)",
              ch, ref_model.expected_read_burst_count[ch], ref_model.expected_write_burst_count[ch],
              act_rd_burst_count_by_ch[ch], act_wr_burst_count_by_ch[ch]));
          // A read-error row has no write plan.  Any AW/W beyond the plans
          // generated before that row is therefore an architectural error.
          if (ref_model.runtime_err_code[ch] == AXI_RD_ERR &&
              act_wr_burst_count_by_ch[ch] > ref_model.expected_write_burst_count[ch])
            sb_error($sformatf("CH%0d issued write traffic for/after AXI_RD_ERR row", ch));
        end else if (result_active[ch]) begin
          if (!ref_model.started[ch]) sb_error($sformatf("CH%0d was requested but never started", ch));
          if (!result_done[ch] || result_error[ch]) sb_error($sformatf("CH%0d did not complete normally", ch));
          if (!ref_model.queues_empty(ch)) sb_error($sformatf("CH%0d expected queues are not empty", ch));
          if (!ref_model.transfer_accounted(ch)) sb_error($sformatf("CH%0d incomplete 2D accounting", ch));
        end
      end
      foreach (written_addr_q[i]) begin
        // Invalid write beats have W handshakes but deliberately do not alter
        // the BFM destination image, so they have no expected_final_mem item
        // and must not be treated as final-memory mismatches.
        if (ref_model.get_expected_final_data(written_addr_q[i], expected_data) &&
            ref_model.memory.read_destination_word(written_addr_q[i]) != expected_data)
          sb_error($sformatf("Final memory mismatch addr=0x%0h", written_addr_q[i]));
      end
    end
    if (slave_error_count != 0 || mismatch_count != 0) sb_error("APB scoreboard reported errors");
    if (expect_dma_traffic && !runtime_error_seen &&
        (r_beat_count != w_beat_count || ar_burst_count == 0 || aw_burst_count == 0))
      sb_error($sformatf("Incomplete AXI traffic AR=%0d AW=%0d R=%0d W=%0d", ar_burst_count, aw_burst_count, r_beat_count, w_beat_count));
    if (!expect_dma_traffic && (ar_burst_count != 0 || aw_burst_count != 0))
      sb_error($sformatf("CSR-only test observed AXI handshake traffic AR=%0d AW=%0d", ar_burst_count, aw_burst_count));
    passed = (error_count == 0);
  endfunction

  // 名称：report_phase；功能：输出实际/期望配对后的 AXI 统计和最终判定；用于：UVM report phase；类型：UVM phase callback。
  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (passed) `uvm_info("DMA_SCOREBOARD", $sformatf(
      "FINAL PASS AR=%0d AW=%0d R=%0d W=%0d B=%0d full=%0d short=%0d compares=%0d",
      ar_burst_count, aw_burst_count, r_beat_count, w_beat_count, b_resp_count,
      full_burst_count, short_burst_count, data_compare_count), UVM_LOW)
    else `uvm_error("DMA_SCOREBOARD", "FINAL FAIL")
  endfunction
endclass
