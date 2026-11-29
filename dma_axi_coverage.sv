import uvm_pkg::*;
`include "uvm_macros.svh"
`uvm_analysis_imp_decl(_bp_cov)
`uvm_analysis_imp_decl(_apb_cov)
`uvm_analysis_imp_decl(_wresp_cov)
`uvm_analysis_imp_decl(_rresp_cov)

// Passive collector: all samples originate from completed AXI transactions,
// APB monitor transactions, or monitor-published backpressure observations.
class dma_axi_coverage_collector extends uvm_subscriber #(
  axi_pkg::axi_transaction #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)
);
  `uvm_component_utils(dma_axi_coverage_collector)
  localparam int NUM_CH = dma_pkg::NUM_CH;
  localparam bit [dma_pkg::APB_AW-1:0] DMA_INT_MSK_ADDR = 12'h00c;

  typedef axi_pkg::axi_transaction #(
    dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW
  ) axi_tr_t;
  typedef apb_pkg::apb_transaction #(
    dma_pkg::APB_AW, dma_pkg::APB_DW
  ) apb_tr_t;

  typedef enum int unsigned { STRIDE_NEG, STRIDE_ZERO, STRIDE_POS } stride_sign_e; // stride（行步长）的符号分类：负、零、正
  typedef enum int unsigned {
    STRIDE_SINGLE_ROW, STRIDE_CONTIGUOUS, STRIDE_PADDING, // 单行、连续行、带填充的行间关系
    STRIDE_NEGATIVE_LEGAL, STRIDE_TOO_SHORT               // 合法负步长、步长小于一行所需长度
  } stride_relation_e;                                    // 源/目的 stride 与每行传输长度之间的关系分类
  typedef enum int unsigned { BUSY_CONFIG_WRITE, BUSY_START_WRITE } busy_action_e; // DMA busy 时尝试的操作：配置写或启动写
  typedef enum int unsigned {
    NO_ERROR, AXI_RD_ERR, AXI_WR_ERR, ALIGN_ERR, CFG_ERR
  } setup_error_e;

  bit [31:0] cfg_src_addr[NUM_CH], cfg_dst_addr[NUM_CH]; // 各通道当前配置的 AXI 源地址与目的地址
  int unsigned cfg_x_size[NUM_CH], cfg_y_size[NUM_CH];  // 各通道当前配置的 X（每行）与 Y（行数）传输尺寸
  int signed cfg_src_stride[NUM_CH], cfg_dst_stride[NUM_CH]; // 各通道源/目的地址的有符号行步长
  bit [3:0] cfg_blen[NUM_CH];                            // 各通道当前配置的 AXI burst 长度字段
  bit cfg_done_irq_en[NUM_CH], cfg_err_irq_en[NUM_CH], cfg_busy[NUM_CH]; // 各通道完成中断使能、错误中断使能和 busy 状态
  bit cfg_glbl_en, cfg_ch_en[NUM_CH];                   // 当前全局/通道使能影子值，用于过滤合法 START coverage
  bit cfg_status_err_seen[NUM_CH];                       // 上次读到的 CH_STATUS.ERR，用于检测 ERR 的 0→1 边沿
  bit cfg_no_error_pending[NUM_CH];
  bit cfg_align_src_bad[NUM_CH], cfg_align_dst_bad[NUM_CH], cfg_align_xsize_bad[NUM_CH];
  bit cfg_alignment_ok[NUM_CH], cfg_xsize_zero[NUM_CH], cfg_ysize_zero[NUM_CH];
  stride_relation_e cfg_stride_relation[NUM_CH];
  bit cfg_mask_nonzero;                                  // 全局中断掩码寄存器是否存在任一置位 bit
  longint unsigned busy_expected_bytes[NUM_CH];          // 每次 START 快照的单方向总搬运字节数
  longint unsigned busy_read_bytes[NUM_CH], busy_write_bytes[NUM_CH]; // 当前 START 后已完成的读/写 AXI 字节数

  bit [dma_pkg::AXI_IW-1:0] cov_channel;                 // 当前覆盖样本对应的 DMA 通道号
  bit cov_is_write, cov_full_burst, cov_near_4kb, cov_crosses_4kb; // 写事务标志、满 burst 标志、接近/跨越 4KB 边界标志
  bit [7:0] cov_len;                                     // 当前 AXI 事务的 burst 长度（AXI LEN）
  axi_pkg::axi_resp_e cov_response;                      // 当前 AXI 事务返回的响应码
  bit cov_err_irq_enable, cov_mask_nonzero;              // 错误中断是否使能、采样时全局中断掩码是否非零
  int unsigned cov_x_beats, cov_y_size;                  // X 方向 beat 数和 Y 方向行数，用于二维 DMA 覆盖
  bit [3:0] cov_blen;                                    // 当前样本关联的配置 burst 长度字段
  bit cov_alignment_ok;                                  // 当前传输地址/大小是否满足对齐要求
  bit cov_align_src_bad, cov_align_dst_bad, cov_align_xsize_bad; // 源地址、目的地址、X_SIZE 是否分别违反 8-byte 对齐
  bit cov_cfg_xsize_zero, cov_cfg_ysize_zero;             // START 快照时 X_SIZE/Y_SIZE 是否为零
  setup_error_e cov_err_code;                             // CH_STATUS.ERR_CODE 解码后的错误类型
  bit [1:0] cov_irq_mode;                                // 当前中断模式的编码
  stride_sign_e cov_src_sign, cov_dst_sign;              // 源/目的 stride 的符号分类
  stride_relation_e cov_stride_relation;                 // stride 与每行传输需求的关系分类
  axi_pkg::axi_bp_channel_e cov_bp_channel;              // 发生 backpressure 的 AXI 通道
  int unsigned cov_bp_cycles, cov_bp_outstanding;        // backpressure 持续周期数及当时未完成事务数
  busy_action_e cov_busy_action;                         // busy 状态下尝试执行的寄存器操作类别
  bit cov_undefined_sample_is_4kb, cov_undefined_sample_is_busy;
  bit cov_undefined_sample_is_start_without_ch_en; // 未定义/非法样本的分类标志
  bit cov_start_without_ch_en; // CH_CTRL.START=1 且同一笔写的 CH_EN=0
  bit cov_apb_is_write, cov_apb_slverr;                  // 当前 APB 访问是读/写，以及 APB 从机是否返回 SLVERR
  int unsigned cov_wresp_latency_cycles, cov_wresp_outstanding; // W 完成到 BVALID 的周期延迟及 BVALID 时写 outstanding 数
  int unsigned cov_rresp_first_latency_cycles, cov_rresp_interbeat_gap_cycles, cov_rresp_outstanding;
  bit cov_rresp_is_multi_beat, cov_rresp_sample_first_latency, cov_rresp_sample_interbeat_gap;
  bit cov_start_full_sample, cov_start_attempt_sample;

  // VCS does not persist class-based covergroup bins in the code-coverage
  // VDB used by this project.  Keep a passive manifest of named hit bins so
  // a multi-process regression can be merged by set union, not by averaging.
  bit coverage_bin_hit[string];

  uvm_analysis_imp_bp_cov #(
    axi_pkg::axi_bp_observation, dma_axi_coverage_collector
  ) bp_imp;
  uvm_analysis_imp_apb_cov #(
    apb_tr_t, dma_axi_coverage_collector
  ) apb_imp;
  uvm_analysis_imp_wresp_cov #(
    axi_pkg::axi_wresp_latency_observation, dma_axi_coverage_collector
  ) wresp_imp;
  uvm_analysis_imp_rresp_cov #(
    axi_pkg::axi_rresp_latency_observation, dma_axi_coverage_collector
  ) rresp_imp;

  // FS 5.2 / 6.2: sample configuration when START captures it.
  covergroup cg_config;
    option.per_instance = 1;
    cp_channel: coverpoint cov_channel iff (cov_start_full_sample) {
      bins ch0 = {0}; bins ch1 = {1}; bins ch2 = {2}; bins ch3 = {3};
    }
    cp_blen: coverpoint cov_blen iff (cov_start_full_sample) {
      bins one = {0}; bins short = {[1:3]}; bins mid_len = {[4:7]};
      bins long = {[8:14]}; bins max16 = {15};
    }
    cp_x_beats: coverpoint cov_x_beats iff (cov_start_full_sample) {
      bins one = {1}; bins short = {[2:4]}; bins mid_len = {[5:8]};
      bins long = {[9:15]}; bins max_or_more = {[16:$]};
    }
    cp_y_size: coverpoint cov_y_size iff (cov_start_full_sample) {
      bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]};
    }
    cp_alignment: coverpoint cov_alignment_ok {
      bins aligned = {1}; bins misaligned = {0};
    }
    cp_irq_mode: coverpoint cov_irq_mode iff (cov_start_full_sample) {
      bins disabled = {0}; bins done_only = {1};
      bins error_only = {2}; bins both = {3};
    }
    channel_x_blen: cross cp_channel, cp_blen iff (cov_start_full_sample);
  endgroup

  // FS 6.2 signed-stride classification.
  covergroup cg_stride;
    option.per_instance = 1;
    cp_src_sign: coverpoint cov_src_sign iff (cov_start_full_sample);
    cp_dst_sign: coverpoint cov_dst_sign iff (cov_start_full_sample);
    cp_relation: coverpoint cov_stride_relation iff (cov_start_attempt_sample);
    cp_y_size: coverpoint cov_y_size iff (cov_start_attempt_sample) { bins one = {1}; bins multi = {[2:$]}; }
    src_x_dst_sign: cross cp_src_sign, cp_dst_sign iff (cov_start_full_sample);
    relation_x_y: cross cp_relation, cp_y_size iff (cov_start_attempt_sample) {
      // classify_relation() returns SINGLE_ROW before evaluating stride when
      // Y=1.  The other four pairs below are therefore structurally
      // unreachable, rather than missing legal stimulus.
      ignore_bins single_row_multi =
        binsof(cp_relation) intersect {STRIDE_SINGLE_ROW} &&
        binsof(cp_y_size) intersect {[2:$]};
      ignore_bins contiguous_one =
        binsof(cp_relation) intersect {STRIDE_CONTIGUOUS} &&
        binsof(cp_y_size) intersect {1};
      ignore_bins padding_one =
        binsof(cp_relation) intersect {STRIDE_PADDING} &&
        binsof(cp_y_size) intersect {1};
      ignore_bins negative_legal_one =
        binsof(cp_relation) intersect {STRIDE_NEGATIVE_LEGAL} &&
        binsof(cp_y_size) intersect {1};
      ignore_bins too_short_one =
        binsof(cp_relation) intersect {STRIDE_TOO_SHORT} &&
        binsof(cp_y_size) intersect {1};
    }
  endgroup

  // FS 6.3: sampled only from completed AXI bursts.
  covergroup cg_burst;
    option.per_instance = 1;
    cp_length: coverpoint cov_len {
      bins one = {0}; bins short = {[1:3]}; bins mid_len = {[4:7]};
      bins long = {[8:14]}; bins max16 = {15};
    }
    cp_direction: coverpoint cov_is_write { bins read = {0}; bins write = {1}; }
    cp_full_partial: coverpoint cov_full_burst {
      bins full = {1}; bins partial = {0};
    }
    cp_near_4kb: coverpoint cov_near_4kb {
      bins normal = {0}; bins boundary_window = {1};
    }
    direction_x_length: cross cp_direction, cp_length;
    full_partial_x_length: cross cp_full_partial, cp_length {
      // A maximum-length burst has 16 beats and is necessarily full; a tail
      // burst is shorter than the programmed maximum.
      ignore_bins partial_max16 =
        binsof(cp_full_partial) intersect {0} &&
        binsof(cp_length) intersect {15};
    }
  endgroup

  // FS 4.2 / 6.7 response coverage.  The mask classification records the
  // programmed DMA_INT_MSK state; exact per-source mask mapping is TODO.
  covergroup cg_error;
    option.per_instance = 1;
    cp_direction: coverpoint cov_is_write { bins read = {0}; bins write = {1}; }
    cp_response: coverpoint cov_response {
      bins okay = {axi_pkg::AXI_RESP_OKAY};
      bins slverr = {axi_pkg::AXI_RESP_SLVERR};
      bins decerr = {axi_pkg::AXI_RESP_DECERR};
    }
    cp_err_irq_enable: coverpoint cov_err_irq_enable {
      bins disabled = {0}; bins enabled = {1};
    }
    cp_mask: coverpoint cov_mask_nonzero {
      bins unmasked = {0}; bins some_masked = {1};
    }
    direction_x_response: cross cp_direction, cp_response;
  endgroup

  // Monitor-derived, completed valid/ready stall episodes only.
  covergroup cg_axi_bp;
    option.per_instance = 1;
    cp_axi_channel: coverpoint cov_bp_channel {
      bins ar = {axi_pkg::AXI_BP_AR}; bins aw = {axi_pkg::AXI_BP_AW};
      bins w = {axi_pkg::AXI_BP_W};
      // R/B timing is covered by cg_rresp_latency/cg_wresp_latency.  Exclude
      // their valid-ready stalls from the request-channel BP denominator.
      ignore_bins response_channels = {axi_pkg::AXI_BP_R, axi_pkg::AXI_BP_B};
    }
    cp_cycles: coverpoint cov_bp_cycles {
      bins one_to_three = {[1:3]}; bins four_to_fifteen = {[4:15]};
      bins sixteen_plus = {[16:$]};
    }
    cp_outstanding: coverpoint cov_bp_outstanding {
      bins zero = {0}; bins one = {1}; bins two_to_four = {[2:4]};
      bins five_to_eight = {[5:8]};
      // This observation is global RD+WR burst count.  AXI monitor enforces
      // four legal IDs and at most one read plus one write per ID, so >8 is
      // structurally unreachable in an error-free DUT run.
      ignore_bins over_eight = {[9:$]};
    }
    channel_x_bp: cross cp_axi_channel, cp_cycles;
    bp_x_outstanding: cross cp_cycles, cp_outstanding {
      ignore_bins over_eight = binsof(cp_outstanding) intersect {[9:$]};
    }
  endgroup

  // FS table 9: 4KB is observed but the monitor/assertion remains the
  // correctness checker.  A crossing burst is an illegal observation.
  covergroup cg_undefined;
    option.per_instance = 1;
    cp_4kb: coverpoint cov_crosses_4kb iff (cov_undefined_sample_is_4kb) {
      bins page_safe = {0};
      illegal_bins crosses_page = {1};
    }
    cp_busy_action: coverpoint cov_busy_action iff (cov_undefined_sample_is_busy) {
      bins config_write = {BUSY_CONFIG_WRITE};
      bins start_write = {BUSY_START_WRITE};
    }
    cp_start_without_ch_en: coverpoint cov_start_without_ch_en
      iff (cov_undefined_sample_is_start_without_ch_en) {
      bins observed = {1};
    }
  endgroup

  // APB CSR access coverage: sample every monitor transaction before any
  // early return so reads and failed writes are visible in coverage.
  covergroup cg_apb_access;
    option.per_instance = 1;
    cp_direction: coverpoint cov_apb_is_write {
      bins read = {0};
      bins write = {1};
    }
    cp_response: coverpoint cov_apb_slverr {
      bins okay = {0};
      bins slverr = {1};
    }
    direction_x_response: cross cp_direction, cp_response;
  endgroup

  // Monitor-derived W-complete-to-BVALID latency.  This is intentionally
  // distinct from valid/ready backpressure coverage.
  covergroup cg_wresp_latency;
    option.per_instance = 1;
    cp_latency: coverpoint cov_wresp_latency_cycles {
      bins zero_to_three = {[0:3]};
      bins four_to_fifteen = {[4:15]};
      bins sixteen_to_63 = {[16:63]};
      bins sixty4_plus = {[64:$]};
    }
    cp_outstanding: coverpoint cov_wresp_outstanding {
      bins one = {1};
      bins two_to_four = {[2:4]};
      // The monitor samples before retiring the B response, so the response
      // itself is included and zero cannot occur.  DMA has four legal IDs
      // and at most one write outstanding per ID, so [5:$] is unreachable.
      ignore_bins zero_unreachable = {0};
      ignore_bins over_four_unreachable = {[5:$]};
    }
    cp_response: coverpoint cov_response {
      bins okay = {axi_pkg::AXI_RESP_OKAY};
      bins slverr = {axi_pkg::AXI_RESP_SLVERR};
      bins decerr = {axi_pkg::AXI_RESP_DECERR};
    }
    latency_x_outstanding: cross cp_latency, cp_outstanding;
    latency_x_response: cross cp_latency, cp_response;
  endgroup

  covergroup cg_rresp_latency;
    option.per_instance = 1;
    cp_first_latency: coverpoint cov_rresp_first_latency_cycles iff (cov_rresp_sample_first_latency) {
      bins zero_to_three = {[0:3]};
      bins four_to_fifteen = {[4:15]};
      bins sixteen_to_63 = {[16:63]};
      bins sixty4_plus = {[64:$]};
    }
    cp_interbeat_gap: coverpoint cov_rresp_interbeat_gap_cycles iff (cov_rresp_sample_interbeat_gap && cov_rresp_is_multi_beat) {
      bins none = {0};
      bins one_to_three = {[1:3]};
      bins four_to_fifteen = {[4:15]};
      bins sixteen_plus = {[16:$]};
    }
    cp_outstanding: coverpoint cov_rresp_outstanding iff (cov_rresp_sample_first_latency || cov_rresp_sample_interbeat_gap) {
      bins one = {1};
      bins two_to_four = {[2:4]};
      // The monitor samples before retiring the R response, so the response
      // itself is included and zero cannot occur.  DMA has four legal IDs
      // and at most one read outstanding per ID, so [5:$] is unreachable.
      ignore_bins zero_unreachable = {0};
      ignore_bins over_four_unreachable = {[5:$]};
    }
    first_latency_x_outstanding: cross cp_first_latency, cp_outstanding;
  endgroup

  // CH_SETUP errors are observed from CH_STATUS because ALIGN_ERR/CFG_ERR
  // intentionally generate no AXI traffic.
  covergroup cg_setup_error;
    option.per_instance = 1;
    cp_err_code: coverpoint cov_err_code {
      bins no_error = {NO_ERROR};
      bins axi_rd_err = {AXI_RD_ERR};
      bins axi_wr_err = {AXI_WR_ERR};
      bins align_err = {ALIGN_ERR};
      bins cfg_err = {CFG_ERR};
    }
    cp_align_src: coverpoint cov_align_src_bad {
      bins ok = {0};
      bins bad = {1};
    }
    cp_align_dst: coverpoint cov_align_dst_bad {
      bins ok = {0};
      bins bad = {1};
    }
    cp_align_xsize: coverpoint cov_align_xsize_bad {
      bins ok = {0};
      bins bad = {1};
    }
    align_combo: cross cp_align_src, cp_align_dst, cp_align_xsize;
    // SystemVerilog cross items must be coverpoints, not a previously named
    // cross.  This four-way cross is equivalent to cp_err_code x align_combo.
    priority_check: cross cp_err_code, cp_align_src, cp_align_dst, cp_align_xsize
      iff (cov_cfg_xsize_zero || cov_cfg_ysize_zero ||
           cov_stride_relation == STRIDE_TOO_SHORT) {
      // FS 5.2/6.7: ALIGN_ERR has priority over CFG_ERR whenever any
      // alignment condition is bad, including cases that also have CFG_ERR.
      ignore_bins cfg_err_src_bad =
        binsof(cp_err_code) intersect {CFG_ERR} &&
        binsof(cp_align_src) intersect {1};
      ignore_bins cfg_err_dst_bad =
        binsof(cp_err_code) intersect {CFG_ERR} &&
        binsof(cp_align_dst) intersect {1};
      ignore_bins cfg_err_xsize_bad =
        binsof(cp_err_code) intersect {CFG_ERR} &&
        binsof(cp_align_xsize) intersect {1};
      // From the priority_check iff semantics: a CFG condition is present,
      // so no-error and AXI response errors cannot be observed on this path.
      ignore_bins no_axi_error_under_priority_cond =
        binsof(cp_err_code) intersect {NO_ERROR, AXI_RD_ERR, AXI_WR_ERR};
      // ALIGN_ERR requires at least one bad alignment condition.
      ignore_bins align_ok_cannot_be_align_err =
        binsof(cp_err_code) intersect {ALIGN_ERR} &&
        binsof(cp_align_src) intersect {0} &&
        binsof(cp_align_dst) intersect {0} &&
        binsof(cp_align_xsize) intersect {0};
    }
  endgroup

  // 名称：new；功能：构造纯被动 DMA 覆盖 collector，并实例化全部 covergroup 与两个额外 analysis implementation port。
  // 行为：调用基类构造后创建九个 per-instance covergroup、背压/APB/写响应延迟 imp；不产生激励、不连接端口。
  // 类型：UVM component 构造函数。
  function new(string name = "dma_axi_coverage_collector", uvm_component parent = null);
    super.new(name, parent);
    cg_config = new(); cg_stride = new(); cg_burst = new(); cg_error = new();
    cg_axi_bp = new(); cg_undefined = new(); cg_apb_access = new(); cg_wresp_latency = new(); cg_rresp_latency = new();
    cg_setup_error = new();
    bp_imp = new("bp_imp", this);
    apb_imp = new("apb_imp", this);
    wresp_imp = new("wresp_imp", this);
    rresp_imp = new("rresp_imp", this);
  endfunction

  // 名称：channel_from_addr；功能：将 APB 地址映射为所属 DMA 通道编号。
  // 输入/返回：输入 APB 地址；若落在任一 CH_BASE 起始的 0x40-byte CSR 窗口则返回 ch，否则返回 -1。类型：无状态 automatic helper function。
  function automatic int channel_from_addr(bit [dma_pkg::APB_AW-1:0] addr);
    for (int unsigned ch = 0; ch < NUM_CH; ch++)
      if (addr >= dma_pkg::CH_BASE[ch] && addr < dma_pkg::CH_BASE[ch] + 12'h40)
        return ch;
    return -1;
  endfunction

  // 名称：classify_sign；功能：把有符号 stride 值归为负、零或正三类，供 cg_stride 采样及 manifest 命名。
  // 输入/返回：value<0 返回 STRIDE_NEG，等于 0 返回 STRIDE_ZERO，其余返回 STRIDE_POS。类型：无状态 automatic helper function。
  function automatic stride_sign_e classify_sign(int signed value);
    if (value < 0) return STRIDE_NEG;
    if (value == 0) return STRIDE_ZERO;
    return STRIDE_POS;
  endfunction

  // 名称：abs_stride；功能：以足够宽的无符号类型计算 stride 的绝对值，避免最小负数在原位取负时溢出。
  // 输入/返回：输入有符号 stride，返回其非负幅度；用于判断每行步长是否短于 X_SIZE。类型：automatic helper function。
  function automatic longint unsigned abs_stride(int signed value);
    return (value < 0) ? -longint'(value) : longint'(value);
  endfunction

  // 名称：classify_relation；功能：根据 START 时保存的二维参数归类 stride 关系。
  // 行为/返回：Y<=1 优先为 SINGLE_ROW；任一绝对 stride 小于 X_SIZE 为 TOO_SHORT；两个 stride 都等于 X_SIZE 为 CONTIGUOUS；
  // 其余含负 stride 为 NEGATIVE_LEGAL，否则为 PADDING。类型：automatic helper function；调用者：snapshot_config。
  function automatic stride_relation_e classify_relation(int ch);
    if (cfg_y_size[ch] <= 1) return STRIDE_SINGLE_ROW;
    if (abs_stride(cfg_src_stride[ch]) < cfg_x_size[ch] ||
        abs_stride(cfg_dst_stride[ch]) < cfg_x_size[ch])
      return STRIDE_TOO_SHORT;
    if (cfg_src_stride[ch] == $signed(cfg_x_size[ch]) &&
        cfg_dst_stride[ch] == $signed(cfg_x_size[ch]))
      return STRIDE_CONTIGUOUS;
    if (cfg_src_stride[ch] < 0 || cfg_dst_stride[ch] < 0)
      return STRIDE_NEGATIVE_LEGAL;
    return STRIDE_PADDING;
  endfunction

  // CH_STATUS.ERR_CODE is encoded in bits [7:4]; values follow FS table 5.2.
  function automatic setup_error_e decode_err_code(bit [3:0] value);
    case (value)
      4'd1: return AXI_RD_ERR;
      4'd2: return AXI_WR_ERR;
      4'd3: return ALIGN_ERR;
      4'd4: return CFG_ERR;
      default: return NO_ERROR;
    endcase
  endfunction

  // 名称：mark_bin；功能：在关联数组中登记一个实际命中的命名 bin，形成可跨 testcase 做集合并集的被动 manifest。
  // 输入：covergroup 名、指标/coverpoint 名和 bin 名；以 "group|metric|bin" 作为唯一 key。重复命中只保持为 1，不累加。
  // 类型：状态更新 helper function；调用者：各 mark_*_bins 函数。
  function void mark_bin(string group_name, string metric_name, string bin_name);
    coverage_bin_hit[$sformatf("%s|%s|%s", group_name, metric_name, bin_name)] = 1'b1;
  endfunction

  // 名称：blen_bin；功能：把配置寄存器 BLEN 编码映射成 cg_config.cp_blen 的 bin 名。
  // 返回：0/1..3/4..7/8..14/15+ 分别为 one/short/mid_len/long/max16。类型：automatic manifest helper function。
  function automatic string blen_bin(int unsigned value);
    if (value == 0) return "one";
    if (value <= 3) return "short";
    if (value <= 7) return "mid_len";
    if (value <= 14) return "long";
    return "max16";
  endfunction

  // 名称：x_beats_bin；功能：把计算出的每行 beat 数映射成 cg_config.cp_x_beats 的 bin 名。
  // 返回：1、2..4、5..8、9..15、16+ 分别映射 one/short/mid_len/long/max_or_more。类型：automatic helper function。
  function automatic string x_beats_bin(int unsigned value);
    if (value == 1) return "one";
    if (value <= 4) return "short";
    if (value <= 8) return "mid_len";
    if (value <= 15) return "long";
    return "max_or_more";
  endfunction

  // 名称：y_size_bin；功能：把二维行数映射成 cg_config.cp_y_size 的 bin 名。
  // 返回：1 为 one，2..4 为 few，5 及以上为 many。类型：automatic helper function。
  function automatic string y_size_bin(int unsigned value);
    if (value == 1) return "one";
    if (value <= 4) return "few";
    return "many";
  endfunction

  // 名称：length_bin；功能：把 AXI LEN（实际 burst beat 数减一）映射成 cg_burst.cp_length 的 bin 名。
  // 返回范围与 blen_bin 一致：0 为 one，15 为 max16。类型：automatic helper function。
  function automatic string length_bin(int unsigned value);
    if (value == 0) return "one";
    if (value <= 3) return "short";
    if (value <= 7) return "mid_len";
    if (value <= 14) return "long";
    return "max16";
  endfunction

  // 名称：sign_bin；功能：把 stride 符号枚举转换为 manifest 使用的稳定短名称。
  // 返回：STRIDE_NEG/STRIDE_ZERO/STRIDE_POS 分别映射 neg/zero/pos。类型：automatic helper function。
  function automatic string sign_bin(stride_sign_e value);
    case (value)
      STRIDE_NEG: return "neg";
      STRIDE_ZERO: return "zero";
      default: return "pos";
    endcase
  endfunction

  // 名称：relation_bin；功能：把 stride 关系枚举转换为 cg_stride manifest bin 名。
  // 返回：依次对应 single_row、contiguous、padding、negative_legal、too_short。类型：automatic helper function。
  function automatic string relation_bin(stride_relation_e value);
    case (value)
      STRIDE_SINGLE_ROW: return "single_row";
      STRIDE_CONTIGUOUS: return "contiguous";
      STRIDE_PADDING: return "padding";
      STRIDE_NEGATIVE_LEGAL: return "negative_legal";
      default: return "too_short";
    endcase
  endfunction

  // 名称：response_bin；功能：把受 cg_error 计分的 AXI 响应转换为 manifest bin 名。
  // 返回：OKAY/SLVERR/DECERR 对应 okay/slverr/decerr；其他未定义响应返回空串，以避免登记不存在的 bin。类型：automatic helper function。
  function automatic string response_bin(axi_pkg::axi_resp_e value);
    case (value)
      axi_pkg::AXI_RESP_OKAY: return "okay";
      axi_pkg::AXI_RESP_SLVERR: return "slverr";
      axi_pkg::AXI_RESP_DECERR: return "decerr";
      default: return "";
    endcase
  endfunction

  // 名称：bp_channel_bin；功能：把背压观察的 AXI 通道枚举转换为 cg_axi_bp 的 bin 名。
  // 返回：AR/AW/W/R/B 对应 ar/aw/w/r/b。类型：automatic helper function。
  function automatic string bp_channel_bin(axi_pkg::axi_bp_channel_e value);
    case (value)
      axi_pkg::AXI_BP_AR: return "ar";
      axi_pkg::AXI_BP_AW: return "aw";
      axi_pkg::AXI_BP_W: return "w";
      axi_pkg::AXI_BP_R: return "r";
      default: return "b";
    endcase
  endfunction

  // 名称：bp_cycles_bin；功能：把一次连续 valid/ready stall 的周期数映射为背压 coverpoint bin 名。
  // 返回：1..3、4..15、16+ 分别为 one_to_three/four_to_fifteen/sixteen_plus。类型：automatic helper function。
  function automatic string bp_cycles_bin(int unsigned value);
    if (value <= 3) return "one_to_three";
    if (value <= 15) return "four_to_fifteen";
    return "sixteen_plus";
  endfunction

  // 名称：outstanding_bin；功能：把全局未完成 RD+WR burst 数映射为 cg_axi_bp.cp_outstanding 的 bin 名。
  // 返回：0、1、2..4、5..8、9+ 分别映射 zero/one/two_to_four/five_to_eight/over_eight；最后一类在 covergroup 中为 ignore bin。
  // 类型：automatic helper function。
  function automatic string outstanding_bin(int unsigned value);
    if (value == 0) return "zero";
    if (value == 1) return "one";
    if (value <= 4) return "two_to_four";
    if (value <= 8) return "five_to_eight";
    return "over_eight";
  endfunction

  // 名称：wresp_latency_bin；功能：把 W 完成到 BVALID 的等待周期映射为 cg_wresp_latency 的命名 bin。
  // 返回：0..3、4..15、16..63、64+ 分别映射 zero_to_three/four_to_fifteen/sixteen_to_63/sixty4_plus。
  function automatic string wresp_latency_bin(int unsigned value);
    if (value <= 3) return "zero_to_three";
    if (value <= 15) return "four_to_fifteen";
    if (value <= 63) return "sixteen_to_63";
    return "sixty4_plus";
  endfunction

  // 名称：rresp_interbeat_gap_bin；功能：把相邻 RVALID beat 之间的间隔映射为 cg_rresp_latency 的命名 bin。
  // 返回：0、1..3、4..15、16+ 分别映射 none/one_to_three/four_to_fifteen/sixteen_plus。
  function automatic string rresp_interbeat_gap_bin(int unsigned value);
    if (value == 0) return "none";
    if (value <= 3) return "one_to_three";
    if (value <= 15) return "four_to_fifteen";
    return "sixteen_plus";
  endfunction

  // 名称：setup_error_bin；功能：把 CH_STATUS.ERR_CODE 解码结果映射为 cg_setup_error 的命名 bin。
  function automatic string setup_error_bin(setup_error_e value);
    case (value)
      NO_ERROR:   return "no_error";
      AXI_RD_ERR: return "axi_rd_err";
      AXI_WR_ERR: return "axi_wr_err";
      ALIGN_ERR:  return "align_err";
      default:    return "cfg_err";
    endcase
  endfunction

  // 名称：mark_config_bins；功能：按当前 START 快照的配置字段登记 cg_config 中全部单点 bin 与 channel×BLEN cross bin。
  // 行为：使用 cov_* 已采样值转换为 covergroup 同名 bin；只更新 coverage_bin_hit，不调用 covergroup.sample。
  // 类型：manifest helper function；调用者：write_apb_cov 在有效 START 写入时。
  function void mark_config_bins();
    string b;
    if (!cov_start_full_sample) begin
      mark_bin("CG_CONFIG", "alignment", cov_alignment_ok ? "aligned" : "misaligned");
      return;
    end
    b = blen_bin(cov_blen);
    mark_bin("CG_CONFIG", "channel", $sformatf("ch%0d", cov_channel));
    mark_bin("CG_CONFIG", "blen", b);
    mark_bin("CG_CONFIG", "x_beats", x_beats_bin(cov_x_beats));
    mark_bin("CG_CONFIG", "y_size", y_size_bin(cov_y_size));
    mark_bin("CG_CONFIG", "alignment", cov_alignment_ok ? "aligned" : "misaligned");
    mark_bin("CG_CONFIG", "irq_mode", $sformatf("mode%0d", cov_irq_mode));
    mark_bin("CG_CONFIG", "channel_x_blen", $sformatf("ch%0d:%s", cov_channel, b));
  endfunction

  // 名称：mark_stride_bins；功能：按配置快照登记 cg_stride 的源/目的符号、关系、行数和两个 cross bin。
  // 行为：将枚举和值归类为与 covergroup 定义一致的字符串；只记录 manifest，不执行 sample。类型：manifest helper function。
  function void mark_stride_bins();
    string src, dst, relation, y;
    src = sign_bin(cov_src_sign); dst = sign_bin(cov_dst_sign);
    relation = relation_bin(cov_stride_relation);
    y = (cov_y_size == 1) ? "one" : "multi";
    mark_bin("CG_STRIDE", "relation", relation);
    mark_bin("CG_STRIDE", "y_size", y);
    mark_bin("CG_STRIDE", "relation_x_y", {relation, ":", y});
    if (cov_start_full_sample) begin
      mark_bin("CG_STRIDE", "src_sign", src);
      mark_bin("CG_STRIDE", "dst_sign", dst);
      mark_bin("CG_STRIDE", "src_x_dst_sign", {src, ":", dst});
    end
  endfunction

  // 名称：mark_burst_bins；功能：按已完成 AXI 事务登记 cg_burst 的长度、方向、满/尾 burst、4KB 临界窗口及 cross bin。
  // 行为：读取 cov_is_write/cov_len/cov_full_burst/cov_near_4kb；仅更新 manifest，实际 covergroup 采样由 write 完成。
  // 类型：manifest helper function。
  function void mark_burst_bins();
    string direction, length, full_partial;
    direction = cov_is_write ? "write" : "read";
    length = length_bin(cov_len);
    full_partial = cov_full_burst ? "full" : "partial";
    mark_bin("CG_BURST", "length", length);
    mark_bin("CG_BURST", "direction", direction);
    mark_bin("CG_BURST", "full_partial", full_partial);
    mark_bin("CG_BURST", "near_4kb", cov_near_4kb ? "boundary_window" : "normal");
    mark_bin("CG_BURST", "direction_x_length", {direction, ":", length});
    mark_bin("CG_BURST", "full_partial_x_length", {full_partial, ":", length});
  endfunction

  // 名称：mark_error_bins；功能：按已完成 AXI 事务登记 cg_error 的方向、响应、ERR_IRQ_EN、mask 及方向×响应 cross。
  // 行为：对不属于 cg_error 定义的响应不登记 response/cross bin；其余字段始终登记。类型：manifest helper function。
  function void mark_error_bins();
    string direction, response;
    direction = cov_is_write ? "write" : "read";
    response = response_bin(cov_response);
    mark_bin("CG_ERROR", "direction", direction);
    mark_bin("CG_ERROR", "err_irq_enable", cov_err_irq_enable ? "enabled" : "disabled");
    mark_bin("CG_ERROR", "mask", cov_mask_nonzero ? "some_masked" : "unmasked");
    if (response != "") begin
      mark_bin("CG_ERROR", "response", response);
      mark_bin("CG_ERROR", "direction_x_response", {direction, ":", response});
    end
  endfunction

  // 名称：mark_bp_bins；功能：按 monitor 发布的一次背压 episode 登记 cg_axi_bp 的通道、时长、outstanding 与 cross bin。
  // 行为：将当前 cov_bp_* 值转为与 coverpoint 一致的字符串，只更新 manifest。类型：manifest helper function。
  function void mark_bp_bins();
    string channel, cycles, outstanding;
    channel = bp_channel_bin(cov_bp_channel);
    cycles = bp_cycles_bin(cov_bp_cycles);
    outstanding = outstanding_bin(cov_bp_outstanding);
    mark_bin("CG_AXI_BP", "axi_channel", channel);
    mark_bin("CG_AXI_BP", "cycles", cycles);
    mark_bin("CG_AXI_BP", "outstanding", outstanding);
    mark_bin("CG_AXI_BP", "channel_x_bp", {channel, ":", cycles});
    mark_bin("CG_AXI_BP", "bp_x_outstanding", {cycles, ":", outstanding});
  endfunction

  // 名称：mark_wresp_latency_bins；功能：登记一次 monitor 已完成的 B 响应延迟样本所命中的单点 bin 和 cross bin。
  // 行为：仅由 write_wresp_cov 调用；不重新计算时序、不改变 observation，也不调用 covergroup.sample。
  function void mark_wresp_latency_bins();
    string latency, outstanding, response;
    latency = wresp_latency_bin(cov_wresp_latency_cycles);
    outstanding = outstanding_bin(cov_wresp_outstanding);
    response = response_bin(cov_response);
    mark_bin("CG_WRESP_LATENCY", "latency", latency);
    mark_bin("CG_WRESP_LATENCY", "outstanding", outstanding);
    mark_bin("CG_WRESP_LATENCY", "latency_x_outstanding", {latency, ":", outstanding});
    if (response != "") begin
      mark_bin("CG_WRESP_LATENCY", "response", response);
      mark_bin("CG_WRESP_LATENCY", "latency_x_response", {latency, ":", response});
    end
  endfunction

  // 名称：mark_rresp_latency_bins；功能：登记一次 monitor 已完成的 R 响应首拍/beat 间隔延迟样本。
  // 行为：严格复用 cg_rresp_latency 的 iff 条件；单拍事务不会登记 interbeat-gap bin。
  function void mark_rresp_latency_bins();
    string first_latency, interbeat_gap, outstanding;
    outstanding = outstanding_bin(cov_rresp_outstanding);
    if (cov_rresp_sample_first_latency) begin
      first_latency = wresp_latency_bin(cov_rresp_first_latency_cycles);
      mark_bin("CG_RRESP_LATENCY", "first_latency", first_latency);
      mark_bin("CG_RRESP_LATENCY", "outstanding", outstanding);
      mark_bin("CG_RRESP_LATENCY", "first_latency_x_outstanding", {first_latency, ":", outstanding});
    end
    if (cov_rresp_sample_interbeat_gap && cov_rresp_is_multi_beat) begin
      interbeat_gap = rresp_interbeat_gap_bin(cov_rresp_interbeat_gap_cycles);
      mark_bin("CG_RRESP_LATENCY", "interbeat_gap", interbeat_gap);
      mark_bin("CG_RRESP_LATENCY", "outstanding", outstanding);
    end
  endfunction

  // 名称：mark_setup_error_bins；功能：登记 CH_STATUS.ERR 上升沿对应的 setup-error 单点及有效 cross bin。
  // 行为：严格镜像 cg_setup_error.priority_check 的 iff/ignore 规则，只记录实际计分的 priority cross。
  function void mark_setup_error_bins();
    string err_code, src, dst, xsize;
    bit priority_sample, priority_ignored;
    err_code = setup_error_bin(cov_err_code);
    src = cov_align_src_bad ? "bad" : "ok";
    dst = cov_align_dst_bad ? "bad" : "ok";
    xsize = cov_align_xsize_bad ? "bad" : "ok";
    mark_bin("CG_SETUP_ERROR", "err_code", err_code);
    mark_bin("CG_SETUP_ERROR", "align_src", src);
    mark_bin("CG_SETUP_ERROR", "align_dst", dst);
    mark_bin("CG_SETUP_ERROR", "align_xsize", xsize);
    mark_bin("CG_SETUP_ERROR", "align_combo", {src, ":", dst, ":", xsize});
    priority_sample = cov_cfg_xsize_zero || cov_cfg_ysize_zero ||
                      (cov_stride_relation == STRIDE_TOO_SHORT);
    priority_ignored = (cov_err_code == CFG_ERR) &&
                       (cov_align_src_bad || cov_align_dst_bad || cov_align_xsize_bad);
    if (priority_sample && !priority_ignored)
      mark_bin("CG_SETUP_ERROR", "priority_check", {err_code, ":", src, ":", dst, ":", xsize});
  endfunction

  // 名称：mark_undefined_bins；功能：登记 cg_undefined 的 4KB、busy 写或 START 未使能观察。
  // 行为：由 sample 标志选择对应类别；4KB crossing 的 "illegal" 仅作为观测记录，对应 illegal_bins，
  // 因而合并得分时不进入可计分分母。类型：manifest helper function。
  function void mark_undefined_bins();
    if (cov_undefined_sample_is_4kb)
      mark_bin("CG_UNDEFINED", "4kb", cov_crosses_4kb ? "illegal" : "page_safe");
    if (cov_undefined_sample_is_busy)
      mark_bin("CG_UNDEFINED", "busy_action",
        (cov_busy_action == BUSY_START_WRITE) ? "start_write" : "config_write");
    if (cov_undefined_sample_is_start_without_ch_en)
      mark_bin("CG_UNDEFINED", "start_without_ch_en", "observed");
  endfunction

  // 名称：mark_apb_access_bins；功能：登记每笔 APB 访问的读/写、OKAY/SLVERR 及其交叉 bin。
  // 行为：只更新自定义 manifest；正式 covergroup 计数由 write_apb_cov 中 cg_apb_access.sample() 完成。
  function void mark_apb_access_bins();
    string direction, response;
    direction = cov_apb_is_write ? "write" : "read";
    response = cov_apb_slverr ? "slverr" : "okay";
    mark_bin("CG_APB_ACCESS", "direction", direction);
    mark_bin("CG_APB_ACCESS", "response", response);
    mark_bin("CG_APB_ACCESS", "direction_x_response", {direction, ":", response});
  endfunction

  // 名称：classify_read_response；功能：将多 beat 读 burst 的各 RRESP 归约为一个用于 cg_error 的最严重响应。
  // 行为/返回：初始 OKAY；任意 DECERR 优先返回 DECERR，否则任意 SLVERR 返回 SLVERR，所有 beat OKAY 时返回 OKAY。
  // 类型：无状态 automatic helper function；调用者：write。
  function automatic axi_pkg::axi_resp_e classify_read_response(axi_tr_t tr);
    axi_pkg::axi_resp_e response;
    response = axi_pkg::AXI_RESP_OKAY;
    foreach (tr.r_beat_q[i]) begin
      if (tr.r_beat_q[i].rresp == axi_pkg::AXI_RESP_DECERR)
        response = axi_pkg::AXI_RESP_DECERR;
      else if (tr.r_beat_q[i].rresp == axi_pkg::AXI_RESP_SLVERR &&
               response == axi_pkg::AXI_RESP_OKAY)
        response = axi_pkg::AXI_RESP_SLVERR;
    end
    return response;
  endfunction

  // 名称：snapshot_config；功能：在 CH_CTRL.START 时把该通道影子 CSR 配置转换为 cg_config/cg_stride 的采样字段。
  // 行为：保存通道、BLEN、由 X_SIZE 换算的 beat 数、Y_SIZE、中断模式及两侧 stride 符号；
  // 不访问 DUT，也不采样 covergroup。类型：状态准备 helper function；调用者：write_apb_cov。
  function void snapshot_config(int ch);
    cov_channel = ch; // 采样的配置属于 ch 通道。
    cov_blen = cfg_blen[ch]; // 保存该通道配置的 burst 长度字段，供 cg_config/cg_burst 分 bin。
    cov_x_beats = cfg_x_size[ch] / 8; // 正常配置要求 X_SIZE 按 8-byte 对齐，直接换算为每行 AXI beat 数。
    cov_y_size = cfg_y_size[ch]; // 保存二维传输的行数。
    cov_irq_mode = {cfg_err_irq_en[ch], cfg_done_irq_en[ch]}; // 组合错误/完成中断使能，覆盖四种中断配置。
    cov_src_sign = classify_sign(cfg_src_stride[ch]); // 判断源 stride 是负、零还是正。
    cov_dst_sign = classify_sign(cfg_dst_stride[ch]); // 判断目的 stride 是负、零还是正。
  endfunction

  function void load_start_classification(int ch);
    cov_align_src_bad = cfg_align_src_bad[ch];
    cov_align_dst_bad = cfg_align_dst_bad[ch];
    cov_align_xsize_bad = cfg_align_xsize_bad[ch];
    cov_alignment_ok = cfg_alignment_ok[ch];
    cov_cfg_xsize_zero = cfg_xsize_zero[ch];
    cov_cfg_ysize_zero = cfg_ysize_zero[ch];
    cov_stride_relation = cfg_stride_relation[ch];
  endfunction

  // 名称：update_collector_busy；功能：仅根据 START 和已完成 AXI burst 维护 collector 的通道忙闲状态。
  // 行为：任一 AXI 错误响应结束该通道；正常 burst 分别累计读/写字节，两侧均完成 START 时快照的
  // X_SIZE*Y_SIZE 后结束该通道。该状态不依赖软件轮询读取 CH_STATUS。
  function void update_collector_busy(axi_tr_t t);
    int unsigned ch;
    longint unsigned burst_bytes;
    ch = t.id;
    if (ch >= NUM_CH || !cfg_busy[ch]) return;

    if (cov_response != axi_pkg::AXI_RESP_OKAY) begin
      cfg_busy[ch] = 1'b0;
      return;
    end

    burst_bytes = (longint'(t.len) + 1) << t.size;
    if (t.is_write)
      busy_write_bytes[ch] += burst_bytes;
    else
      busy_read_bytes[ch] += burst_bytes;

    if (busy_read_bytes[ch] >= busy_expected_bytes[ch] &&
        busy_write_bytes[ch] >= busy_expected_bytes[ch])
      cfg_busy[ch] = 1'b0;
  endfunction

  // 名称：write；功能：uvm_subscriber 的 AXI 已完成事务回调，采样 burst、响应与 4KB 合法性覆盖。
  // 输入：monitor/agent 广播的完整读或写事务。行为：从事务及影子配置填充 cov_*，登记并 sample cg_burst、cg_error；
  // 随后仅以该 AXI 事务采样 cg_undefined 的 4KB 点。该函数是被动回调，不改变事务、DUT 或 AXI 时序。
  // 类型：virtual analysis write function；调用者：连接到 analysis_export 的 AXI agent。
  virtual function void write(axi_tr_t t);
    cov_channel = t.id; // 本次 AXI 事务的 ID；设计中也用作 DMA 通道号。
    cov_is_write = t.is_write; // 1 表示写 burst，0 表示读 burst。
    cov_len = t.len; // AXI LEN 字段，即本 burst 的传输 beat 数减 1。
    cov_full_burst = (t.id < NUM_CH) && (t.len == cfg_blen[t.id]); // ID 是有效通道且实际 LEN 等于该通道配置 BLEN 时为 1。
    cov_near_4kb = (t.addr[11:0] >= 12'hfe0); // 起始地址位于当前 4KB 页最后 32B（0xFE0~0xFFF）时为 1。
    cov_crosses_4kb = ($unsigned(t.addr[11:0]) +
                       (($unsigned(t.len) + 1) << t.size)) > 4096; // 页内起始偏移 + burst 总字节数超过 4096，表示 burst 跨越 4KB 边界。
    cov_response = t.is_write ? t.bresp : classify_read_response(t); // 写事务取 BRESP；读事务汇总所有 R beat，DECERR 优先于 SLVERR。
    cov_err_irq_enable = (t.id < NUM_CH) ? cfg_err_irq_en[t.id] : 1'b0; // 有效通道时记录其错误中断使能；无效 ID 按未使能处理。
    cov_mask_nonzero = cfg_mask_nonzero; // 记录采样时全局中断掩码是否至少有一位为 1。
    update_collector_busy(t); // 用已完成 AXI burst 的字节累计或错误响应实时更新该通道忙闲状态。
    mark_burst_bins();
    cg_burst.sample();
    mark_error_bins();
    cg_error.sample();
    // Only sample the 4KB legality point on AXI traffic.  BUSY observations
    // are independently sampled from APB writes below.
    cov_busy_action = BUSY_CONFIG_WRITE; // 4KB 样本不关心 busy 操作，填默认枚举值以满足 covergroup 输入。
    cov_undefined_sample_is_4kb = 1'b1; // 标记本次 cg_undefined 样本检查的是 4KB 边界规则。
    cov_undefined_sample_is_busy = 1'b0; // 标记本次不是 busy 状态写寄存器的样本。
    cov_undefined_sample_is_start_without_ch_en = 1'b0;
    mark_undefined_bins();
    cg_undefined.sample();
  endfunction

  // 名称：write_apb_cov；功能：APB monitor 回调，维护每通道 CSR 影子配置，并在 START/忙时写入时采样配置、stride 与未定义行为覆盖。
  // 行为：读事务不改变 collector 自维护的 busy 状态；合法写更新全局 mask 或通道字段。若 busy 期间写入，记录 config_write 或 start_write；
  // 在 CH_CTRL.START 写入时先 snapshot_config，再登记并 sample cg_config/cg_stride。SLVERR 写、非通道地址和普通读会提前返回。
  // 类型：analysis implementation function；调用者：apb_imp。
  function void write_apb_cov(apb_tr_t t);
    int ch;
    bit [11:0] offset;
    bit legal_start;
    ch = channel_from_addr(t.addr);
    cov_apb_is_write = t.write; // 所有 APB 事务都先记录方向，读事务即使随后 return 也会被覆盖统计。
    cov_apb_slverr = t.slverr; // 所有 APB 事务都先记录从机错误响应，失败写也会被覆盖统计。
    mark_apb_access_bins();
    cg_apb_access.sample();
    if (!t.write) begin
      if (ch >= 0 && t.addr - dma_pkg::CH_BASE[ch] == dma_pkg::CH_STATUS_OFF) begin
        // ERR_CODE is meaningful while ERR is asserted, but FS does not
        // specify that it must settle in this first architectural read.
        // Defer the setup-error sample until a nonzero code is observable so
        // an implementation's transient reset value cannot pollute NO_ERROR.
        if (!t.rdata[2]) begin
          cfg_status_err_seen[ch] = 1'b0;
          if (cfg_no_error_pending[ch]) begin
            load_start_classification(ch);
            cov_err_code = NO_ERROR;
            mark_setup_error_bins();
            cg_setup_error.sample();
            cfg_no_error_pending[ch] = 1'b0;
          end
        end else begin
          load_start_classification(ch);
          cov_err_code = decode_err_code(t.rdata[7:4]);
          if (!cfg_status_err_seen[ch] && t.rdata[7:4] != '0) begin
            mark_setup_error_bins();
            cg_setup_error.sample();
            cfg_status_err_seen[ch] = 1'b1;
            cfg_no_error_pending[ch] = 1'b0;
          end
        end
      end
      return;
    end
    if (t.slverr) return;
    if (t.addr == dma_pkg::DMA_CTRL_ADDR) begin
      cfg_glbl_en = t.data[0];
      return;
    end
    if (t.addr == DMA_INT_MSK_ADDR) begin
      cfg_mask_nonzero = (t.data != 0);
      return;
    end
    if (ch < 0) return;
    offset = t.addr - dma_pkg::CH_BASE[ch];
    if (cfg_busy[ch]) begin
      cov_busy_action = (offset == dma_pkg::CH_CTRL_OFF && t.data[1]) ? // busy 时写 CH_CTRL 且 START(bit[1])=1，归类为重复启动；其他写归类为配置写。
                        BUSY_START_WRITE : BUSY_CONFIG_WRITE;
      cov_undefined_sample_is_4kb = 1'b0; // 标记本次 cg_undefined 样本不检查 4KB。
      cov_undefined_sample_is_busy = 1'b1; // 标记本次 cg_undefined 样本检查 busy 时写 CSR 的行为。
      cov_undefined_sample_is_start_without_ch_en = 1'b0;
      mark_undefined_bins();
      cg_undefined.sample();
    end
    case (offset)
      dma_pkg::CH_SRC_ADDR_OFF:   cfg_src_addr[ch] = t.data;
      dma_pkg::CH_DST_ADDR_OFF:   cfg_dst_addr[ch] = t.data;
      dma_pkg::CH_X_SIZE_OFF:     cfg_x_size[ch] = t.data;
      dma_pkg::CH_Y_SIZE_OFF:     cfg_y_size[ch] = t.data;
      dma_pkg::CH_SRC_STRIDE_OFF: cfg_src_stride[ch] = $signed(t.data);
      dma_pkg::CH_DST_STRIDE_OFF: cfg_dst_stride[ch] = $signed(t.data);
      dma_pkg::CH_CTRL_OFF: begin
        // START 未使能是独立的非法控制时序：以本次 APB 写的数据判断，
        // 不依赖上一笔 CH_CTRL 的影子值。
        if (t.data[1] && !t.data[0]) begin
          cov_start_without_ch_en = 1'b1;
          cov_undefined_sample_is_4kb = 1'b0;
          cov_undefined_sample_is_busy = 1'b0;
          cov_undefined_sample_is_start_without_ch_en = 1'b1;
          mark_undefined_bins();
          cg_undefined.sample();
        end
        cfg_ch_en[ch] = t.data[0];
        cfg_blen[ch] = t.data[11:8];
        cfg_done_irq_en[ch] = t.data[4];
        cfg_err_irq_en[ch] = t.data[5];
        if (t.data[1]) begin
          cfg_status_err_seen[ch] = 1'b0;
          cov_start_attempt_sample = 1'b1;
          cov_align_src_bad = (cfg_src_addr[ch][2:0] != 0);
          cov_align_dst_bad = (cfg_dst_addr[ch][2:0] != 0);
          cov_align_xsize_bad = (cfg_x_size[ch][2:0] != 0);
          cov_alignment_ok = !(cov_align_src_bad || cov_align_dst_bad || cov_align_xsize_bad);
          cov_cfg_xsize_zero = (cfg_x_size[ch] == 0);
          cov_cfg_ysize_zero = (cfg_y_size[ch] == 0);
          cov_stride_relation = classify_relation(ch);
          cfg_align_src_bad[ch] = cov_align_src_bad;
          cfg_align_dst_bad[ch] = cov_align_dst_bad;
          cfg_align_xsize_bad[ch] = cov_align_xsize_bad;
          cfg_alignment_ok[ch] = cov_alignment_ok;
          cfg_xsize_zero[ch] = cov_cfg_xsize_zero;
          cfg_ysize_zero[ch] = cov_cfg_ysize_zero;
          cfg_stride_relation[ch] = cov_stride_relation;
          snapshot_config(ch);
          legal_start = !cfg_busy[ch] && cfg_glbl_en && cfg_ch_en[ch] &&
            cfg_src_addr[ch][2:0] == 0 && cfg_dst_addr[ch][2:0] == 0 &&
            cfg_x_size[ch] != 0 && cfg_y_size[ch] != 0 && (cfg_x_size[ch] % 8) == 0 &&
            (cfg_y_size[ch] <= 1 ||
             (abs_stride(cfg_src_stride[ch]) >= cfg_x_size[ch] &&
              abs_stride(cfg_dst_stride[ch]) >= cfg_x_size[ch]));
          if (legal_start) begin
            cov_start_full_sample = 1'b1;
            cfg_busy[ch] = 1'b1;
            cfg_no_error_pending[ch] = 1'b1;
            busy_expected_bytes[ch] = longint'(cfg_x_size[ch]) * cfg_y_size[ch];
            busy_read_bytes[ch] = 0;
            busy_write_bytes[ch] = 0;
            mark_config_bins();
           cg_config.sample();
            mark_stride_bins();
            cg_stride.sample();
          end else begin
            cov_start_full_sample = 1'b0;
            mark_config_bins();
            cg_config.sample();
            mark_stride_bins();
            cg_stride.sample();
          end
        end
      end
      default: ;
    endcase
  endfunction

  // 名称：write_bp_cov；功能：背压 monitor 回调，采样一段已完成的 AXI valid/ready stall episode。
  // 输入：通道、连续 stall 周期数和观察时 outstanding 数；行为：填充 cov_bp_*，登记 manifest 并 sample cg_axi_bp。
  // 类型：analysis implementation function；调用者：bp_imp。
  function void write_bp_cov(axi_pkg::axi_bp_observation observation);
    // Keep CG_AXI_BP restricted to request-channel valid/ready stalls.  R/B
    // response timing is intentionally sampled by their dedicated groups.
    if (observation.channel == axi_pkg::AXI_BP_R ||
        observation.channel == axi_pkg::AXI_BP_B)
      return;
    cov_bp_channel = observation.channel; // 记录发生 valid=1、ready=0 停顿的 AXI 通道。
    cov_bp_cycles = observation.stall_cycles; // 记录该次连续 backpressure 的停顿周期数。
    cov_bp_outstanding = observation.outstanding; // 记录停顿观测时仍未完成的 burst 数。
    mark_bp_bins();
    cg_axi_bp.sample();
  endfunction

  // 名称：write_wresp_cov；功能：采样 monitor 已计算完成的 W 完成到 BVALID 延迟观察。
  // 行为：仅搬运 observation 字段并 sample，不在 collector 内重新计算任何时序或分类。
  function void write_wresp_cov(axi_pkg::axi_wresp_latency_observation observation);
    cov_wresp_latency_cycles = observation.latency_cycles;
    cov_wresp_outstanding = observation.outstanding;
    cov_response = observation.response;
    mark_wresp_latency_bins();
    cg_wresp_latency.sample();
  endfunction

  function void write_rresp_cov(axi_pkg::axi_rresp_latency_observation observation);
    cov_rresp_first_latency_cycles = observation.first_latency_cycles;
    cov_rresp_interbeat_gap_cycles = observation.interbeat_gap_cycles;
    cov_rresp_outstanding = observation.outstanding;
    cov_rresp_is_multi_beat = observation.is_multi_beat;
    cov_rresp_sample_first_latency = observation.sample_first_latency;
    cov_rresp_sample_interbeat_gap = observation.sample_interbeat_gap;
    mark_rresp_latency_bins();
    cg_rresp_latency.sample();
  endfunction

  // TODO(CG_AXI_BP/FIFO): FIFO level is internal protected-RTL state.
  // TODO(CG_CDC): event-toggle/2FF phase is not published externally.
  // TODO(CG_ARB): AXI exposes a winner, not the simultaneous internal request set.

  // 名称：report_phase；功能：在 UVM report 阶段输出各 covergroup 实例覆盖率，以及本次实际命中的 DMA_FCOV_BIN manifest。
  // 行为：先调用基类，再以 DMA_FCOV 打印各已报告 covergroup 百分比，随后遍历 coverage_bin_hit 逐 key 输出 DMA_FCOV_BIN；
  // 后处理脚本可对多份日志中的 key 做集合并集，并按可计分 bin 重算覆盖率。类型：UVM report phase function。
  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DMA_FCOV",
      $sformatf("CG_CONFIG=%0.2f%% CG_STRIDE=%0.2f%% CG_BURST=%0.2f%% CG_AXI_BP=%0.2f%% CG_ERROR=%0.2f%% CG_UNDEFINED=%0.2f%% CG_WRESP_LATENCY=%0.2f%% CG_RRESP_LATENCY=%0.2f%% CG_SETUP_ERROR=%0.2f%%",
                cg_config.get_inst_coverage(), cg_stride.get_inst_coverage(),
                cg_burst.get_inst_coverage(), cg_axi_bp.get_inst_coverage(),
                 cg_error.get_inst_coverage(), cg_undefined.get_inst_coverage(),
                  cg_wresp_latency.get_inst_coverage(), cg_rresp_latency.get_inst_coverage(),
                  cg_setup_error.get_inst_coverage()),
      UVM_NONE)
    foreach (coverage_bin_hit[key])
      `uvm_info("DMA_FCOV_BIN", key, UVM_NONE)
  endfunction
endclass
