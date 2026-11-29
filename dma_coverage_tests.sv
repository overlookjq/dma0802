import uvm_pkg::*;
`include "uvm_macros.svh"

// Coverage-closure sequences and tests.  They are additive only: the normal
// sequence, reference model, scoreboard and all existing testcase classes
// remain unchanged.

class dma_config_burst_coverage_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_config_burst_coverage_sequence)

  // 名称：new；功能：构造 config/burst 覆盖专用 sequence，并将实例名交由 UVM object 基类登记。
  // 行为：不分配资源、不配置 DUT；仅调用 super.new(name)。类型：UVM object 构造函数。
  function new(string name = "dma_config_burst_coverage_sequence");
    super.new(name);
  endfunction

  // 名称：body；功能：构造四通道、不同 X/Y 尺寸、burst 长度和中断使能组合的正常 DMA 传输，覆盖配置与 burst 相关 bin。
  // 行为：先全局使能 DMA 并写入非零中断掩码；随后逐通道配置互不重叠的源/目的地址、尺寸和 stride，
  // 再对每通道先写 CH_CTRL 配置+CH_EN、后保持配置写 START，启动四笔传输。任务循环读取各 CH_STATUS，直到每个通道完成或报错；
  // 若轮询上限内未完成或硬件置 ERR，则报 UVM error。它只通过继承的 APB sequence task 配置及观察 DUT，
  // 不直接驱动 AXI；AXI 响应及功能覆盖由测试环境中既有 agent/collector 完成。
  // 类型：UVM sequence body task；调用者：dma_base_test 启动的 smoke sequence（本测试通过 factory override 替换为本类）。
  task body();
    bit [31:0] src, dst, ctrl;
    int unsigned x_bytes[dma_pkg::NUM_CH] = '{8, 56, 104, 136};
    int unsigned y_rows[dma_pkg::NUM_CH] = '{1, 2, 5, 3};
    int unsigned burst_len[dma_pkg::NUM_CH] = '{0, 4, 8, 15};
    bit done_irq[dma_pkg::NUM_CH] = '{0, 1, 0, 1};
    bit err_irq[dma_pkg::NUM_CH] = '{0, 0, 1, 1};
    bit err_code_stabilization_timed_out[dma_pkg::NUM_CH];

    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h1);
    apb_write(12'h00c, 32'h1); // Observe the non-zero interrupt-mask class.
    for (int unsigned ch = 0; ch < dma_pkg::NUM_CH; ch++) begin
      src = ch * 32'h400;
      dst = 32'h2000 + ch * 32'h400;
      active[ch] = 1'b1;
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_ADDR_OFF, src);
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_ADDR_OFF, dst);
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_X_SIZE_OFF, x_bytes[ch]);
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_Y_SIZE_OFF, y_rows[ch]);
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_STRIDE_OFF, 32'd256);
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_STRIDE_OFF, 32'd256);
    end
    for (int unsigned ch = 0; ch < dma_pkg::NUM_CH; ch++) begin
      ctrl = (burst_len[ch] << 8) | (err_irq[ch] << 5) | (done_irq[ch] << 4) | 32'h1;
      check_dma_channel_idle(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
        ch, "TC_DMA_CONFIG_BURST");
      configure_and_start_dma_channel(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl);
    end

    for (int unsigned ch = 0; ch < dma_pkg::NUM_CH; ch++)
      wait_for_dma_channel_terminal(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
        ch, "TC_DMA_CONFIG_BURST", completed[ch], errored[ch], err_code_stabilization_timed_out[ch]);
    for (int unsigned ch = 0; ch < dma_pkg::NUM_CH; ch++)
      if (completed[ch])
        clear_dma_channel_interrupts(dma_pkg::CH_BASE[ch] + dma_pkg::CH_INT_STA_OFF);
  endtask
endclass

class tc_dma_config_burst extends dma_base_test;
  `uvm_component_utils(tc_dma_config_burst)
  // 名称：new；功能：构造 config/burst 覆盖 test 并建立 UVM component 父子层级。
  // 行为：仅转发 name 和 parent 给基类；不创建 agent 或 sequence。类型：UVM component 构造函数。
  function new(string name = "tc_dma_config_burst", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：build_phase；功能：用 factory override 将基类 smoke sequence 替换为 config/burst 覆盖 sequence。
  // 行为：override 在调用基类 build_phase 前生效，因此基类后续创建 smoke sequence 时实际得到本文件的定向 sequence；
  // 其余环境、scoreboard 和 AXI 配置沿用 dma_base_test。类型：UVM build phase function。
  function void build_phase(uvm_phase phase);
    dma_smoke_sequence::type_id::set_type_override(dma_config_burst_coverage_sequence::get_type());
    super.build_phase(phase);
  endfunction
endclass

class dma_stride_coverage_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_stride_coverage_sequence)

  // 名称：new；功能：构造 stride 覆盖专用 sequence。
  // 行为：仅调用 super.new(name)，具体二维传输配置由 body 和 run_stride_transaction 完成。类型：UVM object 构造函数。
  function new(string name = "dma_stride_coverage_sequence");
    super.new(name);
  endfunction

  // 名称：run_stride_transaction；功能：执行并检查一笔指定二维 stride 组合的 DMA 传输，是 stride 覆盖序列的可复用基本单元。
  // 输入：ch 为复用的 DMA 通道；src/dst 为首行地址；y_size 为行数；src_stride/dst_stride 为有符号的行间地址增量。
  // 行为：清除该通道此前的 sequence 本地完成/错误标志，写入固定 X_SIZE=64、burst=8 beat 及传入的二维参数，
  // 最后先写 CH_CTRL 配置+CH_EN、后保持配置写 START 发起传输。随后最多轮询 8192 次 CH_STATUS：ERR 置 errored[ch]，DONE 置 completed[ch]。
  // 输出/检查：没有返回值；若硬件报错或到达上限仍未完成，产生 UVM error。调用者必须保证同一通道的前一笔已结束，
  // 因而该 task 不会让一个通道同时存在两笔 START；Y=1 时零 stride 合法，因为不会计算下一行地址。
  // 类型：普通 sequence task；调用者：dma_stride_coverage_sequence::body。
  task run_stride_transaction(
    input int unsigned ch,
    input bit [31:0] src,
    input bit [31:0] dst,
    input int unsigned y_size,
    input int signed src_stride,
    input int signed dst_stride
  );
    bit [31:0] ctrl;
    bit err_code_stabilization_timed_out;

    // The coverage test deliberately reuses channels only after the preceding
    // transfer has finished. Y=1 cases legally use zero stride because no
    // next-row address is calculated.
    active[ch] = 1'b1;
    completed[ch] = 1'b0;
    errored[ch] = 1'b0;
    ctrl = (4'd7 << 8) | 32'h1;
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_ADDR_OFF, src);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_ADDR_OFF, dst);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_X_SIZE_OFF, 32'd64);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_Y_SIZE_OFF, y_size);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_STRIDE_OFF, src_stride);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_STRIDE_OFF, dst_stride);
    check_dma_channel_idle(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
      ch, "TC_DMA_STRIDE");
    configure_and_start_dma_channel(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl);
    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
      ch, "TC_DMA_STRIDE", completed[ch], errored[ch], err_code_stabilization_timed_out);
    if (completed[ch])
      clear_dma_channel_interrupts(dma_pkg::CH_BASE[ch] + dma_pkg::CH_INT_STA_OFF);
  endtask

  // 名称：body；功能：枚举合法的二维行数与源/目的 stride 符号、相等关系和幅度关系，补齐 stride covergroup 的定向覆盖。
  // 行为：先全局使能 DMA；第一组调用覆盖 Y=1 时 src/dst stride 的五种含零组合，第二组覆盖 Y=2/Y=3 时
  // 相等 stride、不同 padding、正负混合、双负及不同负幅度。每次调用 run_stride_transaction 都会等待该笔完成，
  // 因此可安全复用四个 DMA 通道，且测试中的传输不会重叠。该 task 本身不计算数据结果，完成性和错误状态由 helper 检查。
  // 类型：UVM sequence body task；调用者：tc_dma_stride::run_phase。
  task body();
    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h1);

    // All five legal single-row zero-sign pairs.
    run_stride_transaction(0, 32'h0000_0800, 32'h0000_2000, 1,    0,    0);
    run_stride_transaction(1, 32'h0000_0c00, 32'h0000_2400, 1,    0,   64);
    run_stride_transaction(2, 32'h0000_1000, 32'h0000_2800, 1,    0,  -64);
    run_stride_transaction(3, 32'h0000_1400, 32'h0000_2c00, 1,   64,    0);
    run_stride_transaction(0, 32'h0000_0800, 32'h0000_2000, 1,  -64,    0);

    // Y=2 and Y=3 cover equality, padding, mixed and negative relations.
    run_stride_transaction(1, 32'h0000_0c00, 32'h0000_2400, 2,   64,   64);
    run_stride_transaction(2, 32'h0000_1000, 32'h0000_2800, 3,  128,   64);
    run_stride_transaction(3, 32'h0000_1400, 32'h0000_2c00, 3,   64,  128);
    run_stride_transaction(0, 32'h0000_0800, 32'h0000_3000, 3,   64,  -64);
    run_stride_transaction(1, 32'h0000_0c00, 32'h0000_2400, 3,  -64,   64);
    run_stride_transaction(2, 32'h0000_1000, 32'h0000_2800, 3,  -64,  -64);
    run_stride_transaction(3, 32'h0000_1400, 32'h0000_2c00, 3, -128, -128);
  endtask
endclass

// The shared reference model deliberately accepts one START per channel. This
// coverage testcase reuses a channel after it completes, so it uses a local
// APB+coverage environment instead of changing that shared component.
class dma_stride_coverage_env extends apb_pkg::apb_env #(dma_pkg::APB_AW, dma_pkg::APB_DW);
  `uvm_component_utils(dma_stride_coverage_env)
  dma_axi_coverage_collector coverage;

  // 名称：new；功能：构造支持通道复用的 stride 覆盖 APB environment。
  // 行为：仅建立 component 层级；agent 和 collector 在 build_phase 创建。类型：UVM component 构造函数。
  function new(string name = "dma_stride_coverage_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：build_phase；功能：创建基础 APB 环境及本 testcase 独有的 DMA AXI 覆盖 collector。
  // 行为：先让基类创建 APB agent/sequencer，再以本 environment 为父节点创建 coverage；不连接 analysis port。
  // 类型：UVM build phase function。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    coverage = dma_axi_coverage_collector::type_id::create("coverage", this);
  endfunction
  // 名称：connect_phase；功能：将 APB monitor 的观测事务送入 coverage collector。
  // 行为：保留基类连接，并连接 agent.monitor.ap 至 coverage.apb_imp；AXI 事务连接由 tc_dma_stride::connect_phase 完成。
  // 类型：UVM connect phase function。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    agent.monitor.ap.connect(coverage.apb_imp);
  endfunction
endclass

class tc_dma_stride extends apb_pkg::apb_base_test;
  `uvm_component_utils(tc_dma_stride)
  virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_vif;
  axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_cfg;
  axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_ag;
  dma_stride_coverage_env stride_env;

  // 名称：new；功能：构造二维 stride 定向覆盖 test。
  // 行为：仅调用基类构造函数；私有 environment 与 AXI agent 在 build_phase 阶段建立。类型：UVM component 构造函数。
  function new(string name = "tc_dma_stride", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：create_env；功能：覆写 APB base test 的环境工厂，返回允许通道完成后复用的 stride 专用 environment。
  // 返回：dma_stride_coverage_env，静态类型保持为基类 apb_env 以匹配父类接口；该环境额外拥有 coverage collector。
  // 类型：virtual factory function；调用者：apb_base_test 的 build 流程。
  virtual function apb_pkg::apb_env #(dma_pkg::APB_AW, dma_pkg::APB_DW) create_env();
    return dma_stride_coverage_env::type_id::create("env", this);
  endfunction
  // 名称：build_phase；功能：取得 AXI 虚接口、取得实际创建的 stride environment，并配置/创建主动 AXI slave agent。
  // 行为：AXI agent 使用 OKAY 响应和初始化后的 DMA memory pattern，使本测试只覆盖合法 stride；若 vif 或 environment 类型缺失则 fatal。
  // 配置对象先创建、后通过 config_db 注入 axi_agent，保证 agent 创建时即可取到 cfg。类型：UVM build phase function。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::get(this, "", "axi_vif", axi_vif))
      `uvm_fatal("TC_DMA_STRIDE", "Cannot get AXI virtual interface")
    if (!$cast(stride_env, env)) `uvm_fatal("TC_DMA_STRIDE", "Coverage-only APB env was not created")
    axi_cfg = axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_cfg");
    axi_cfg.vif = axi_vif;
    axi_cfg.is_active = UVM_ACTIVE;
    axi_cfg.default_rresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.default_bresp = axi_pkg::AXI_RESP_OKAY;
    axi_cfg.memory.initialize_dma_pattern();
    axi_ag = axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_agent", this);
    uvm_config_db #(axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::set(this, "axi_agent", "cfg", axi_cfg);
  endfunction
  // 名称：connect_phase；功能：把 AXI 读/写实际事务及背压事件接入 stride environment 的被动 coverage collector。
  // 行为：调用基类连接后，将 act_rd 与 act_wr 共用 analysis_export，并将 bp 接到 bp_imp；不接 reference model 或 scoreboard。
  // 类型：UVM connect phase function。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    axi_ag.act_rd.connect(stride_env.coverage.analysis_export);
    axi_ag.act_wr.connect(stride_env.coverage.analysis_export);
    axi_ag.bp.connect(stride_env.coverage.bp_imp);
    axi_ag.wresp.connect(stride_env.coverage.wresp_imp);
    axi_ag.rresp.connect(stride_env.coverage.rresp_imp);
  endfunction
  // 名称：run_phase；功能：在 UVM run 阶段启动 stride 覆盖 sequence，并用 objection 将仿真存活时间精确包住 sequence 执行。
  // 行为：创建 dma_stride_coverage_sequence，使用本测试私有 APB environment 的 sequencer 启动；启动前 raise objection，
  // sequence 返回后立即 drop objection。私有 environment 允许已完成通道被再次 START，同时 collector 从 APB/AXI agent
  // 接收被动观测事务；本 task 不配置传输内容，也不直接处理覆盖数据。
  // 类型：UVM phase task；调用者：UVM phase scheduler。
  task run_phase(uvm_phase phase);
    dma_stride_coverage_sequence seq;
    phase.raise_objection(this);
    seq = dma_stride_coverage_sequence::type_id::create("seq");
    seq.start(env.agent.sequencer);
    phase.drop_objection(this);
  endtask
endclass

// This closure sequence uses the same coverage-only environment as the stride
// test.  The shared reference model intentionally accepts one START per
// channel, whereas this sequence must reuse channels and issue one BUSY-time
// START write.  Each legal transfer is still checked for normal completion.
class dma_config_closure_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_config_closure_sequence)

  function new(string name = "dma_config_closure_sequence");
    super.new(name);
  endfunction

  task run_config_transaction(
    input int unsigned ch,
    input bit [31:0] src,
    input bit [31:0] dst,
    input int unsigned x_size,
    input int unsigned blen,
    input bit repeat_start_while_busy,
    input bit write_config_while_busy
  );
    bit [31:0] ctrl;
    bit err_code_stabilization_timed_out;

    active[ch] = 1'b1;
    completed[ch] = 1'b0;
    errored[ch] = 1'b0;
    ctrl = (blen << 8) | 32'h1;
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_ADDR_OFF, src);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_ADDR_OFF, dst);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_X_SIZE_OFF, x_size);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_Y_SIZE_OFF, 32'd2);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_STRIDE_OFF, x_size);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_DST_STRIDE_OFF, x_size);
    check_dma_channel_idle(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
      ch, "TC_DMA_CONFIG_CLOSURE");
    configure_and_start_dma_channel(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl);
    if (repeat_start_while_busy) begin
      `uvm_warning("DMA_EXPECTED_FS_VIOLATION",
        $sformatf("CH%0d intentionally receives START while BUSY for undefined-behavior coverage", ch))
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl | 32'h2);
    end
    if (write_config_while_busy) begin
      `uvm_warning("DMA_EXPECTED_FS_VIOLATION",
        $sformatf("CH%0d intentionally receives a configuration write while BUSY for undefined-behavior coverage", ch))
      apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_SRC_ADDR_OFF, src);
    end

    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[ch] + dma_pkg::CH_STATUS_OFF,
      ch, "TC_DMA_CONFIG_CLOSURE", completed[ch], errored[ch], err_code_stabilization_timed_out);
    if (completed[ch])
      clear_dma_channel_interrupts(dma_pkg::CH_BASE[ch] + dma_pkg::CH_INT_STA_OFF);
  endtask

  task apb_read_expect_slverr(input bit [dma_pkg::APB_AW-1:0] addr);
    apb_pkg::apb_transaction #(dma_pkg::APB_AW, dma_pkg::APB_DW) tr;
    tr = apb_pkg::apb_transaction #(dma_pkg::APB_AW, dma_pkg::APB_DW)::type_id::create("invalid_apb_read");
    start_item(tr);
    tr.addr = addr;
    tr.data = '0;
    tr.write = 1'b0;
    finish_item(tr);
    if (!tr.slverr)
      `uvm_error("TC_DMA_CONFIG_CLOSURE", $sformatf("APB read 0x%0h did not return PSLVERR", addr))
  endtask

  task apb_write_expect_slverr(
    input bit [dma_pkg::APB_AW-1:0] addr,
    input bit [dma_pkg::APB_DW-1:0] data
  );
    apb_pkg::apb_transaction #(dma_pkg::APB_AW, dma_pkg::APB_DW) tr;
    tr = apb_pkg::apb_transaction #(dma_pkg::APB_AW, dma_pkg::APB_DW)::type_id::create("invalid_apb_write");
    start_item(tr);
    tr.addr = addr;
    tr.data = data;
    tr.write = 1'b1;
    finish_item(tr);
    if (!tr.slverr)
      `uvm_error("TC_DMA_CONFIG_CLOSURE", $sformatf("APB write 0x%0h did not return PSLVERR", addr))
  endtask

  // 名称：sample_start_without_ch_en；功能：产生 START 先于 CH_EN 的非法
  // CH_CTRL 时序，用于 CG_UNDEFINED 的定向覆盖；不把该行为当作正常 DMA 启动。
  task sample_start_without_ch_en(input int unsigned ch);
    bit [31:0] ctrl;
    ctrl = (4'd3 << 8);
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl);
    `uvm_warning("DMA_EXPECTED_FS_VIOLATION",
      $sformatf("CH%0d intentionally receives START before CH_EN for undefined-behavior coverage", ch))
    apb_write(dma_pkg::CH_BASE[ch] + dma_pkg::CH_CTRL_OFF, ctrl | 32'h2);
  endtask

  task body();
    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h1);

    // The DUT drives PSLVERR for an unmapped CSR address; use its real APB
    // response rather than a BFM-injected transaction.
    apb_read_expect_slverr(12'h0f0);
    apb_write_expect_slverr(12'h0f0, 32'hc0de_0001);

    // Fill the seven remaining CG_CONFIG bins.  The first transfer is 2 beats
    // (x_beats.short) and the extra START is intentionally issued while busy.
    run_config_transaction(0, 32'h0000_0800, 32'h0000_2000, 16, 8, 1'b1, 1'b1); // ch0:long, short X
    run_config_transaction(1, 32'h0000_0c00, 32'h0000_2400, 64, 0, 1'b0, 1'b0); // ch1:one
    run_config_transaction(1, 32'h0000_1000, 32'h0000_2800, 64, 8, 1'b0, 1'b0); // ch1:long
    run_config_transaction(2, 32'h0000_1400, 32'h0000_2c00, 64, 0, 1'b0, 1'b0); // ch2:one
    run_config_transaction(3, 32'h0000_1800, 32'h0000_3000, 64, 0, 1'b0, 1'b0); // ch3:one
    run_config_transaction(3, 32'h0000_1c00, 32'h0000_3400, 64, 8, 1'b0, 1'b0); // ch3:long

    // Parameterized short-BLEN sweep closes channel×short without relying on
    // error-path configuration samples.
    for (int unsigned ch = 0; ch < dma_pkg::NUM_CH; ch++)
      run_config_transaction(ch, 32'h0000_0400 + ch * 32'h400,
                              32'h0000_2400 + ch * 32'h400, 64, 1, 1'b0, 1'b0);

    // Both regions start in the final 32-byte window of a 4KB page.  The
    // 32-byte transfer remains page-safe while its burst start hits near_4kb.
    run_config_transaction(0, 32'h0000_0fe0, 32'h0000_2fe0, 32, 3, 1'b0, 1'b0);

    // BLEN=16 beats, X=25 beats: each row has one full burst then a 9-beat
    // tail (AXI LEN=8), which is the CG_BURST partial:long classification.
    run_config_transaction(2, 32'h0000_0800, 32'h0000_2800, 200, 15, 1'b0, 1'b0);

    // Keep CH_EN low in both writes; the second write asserts START and must
    // hit the explicit START-without-CH_EN undefined-behavior coverage bin.
    sample_start_without_ch_en(0);
  endtask
endclass

class tc_dma_config_closure extends tc_dma_stride;
  `uvm_component_utils(tc_dma_config_closure)

  function new(string name = "tc_dma_config_closure", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    dma_config_closure_sequence seq;
    phase.raise_objection(this);
    seq = dma_config_closure_sequence::type_id::create("seq");
    seq.start(env.agent.sequencer);
    phase.drop_objection(this);
  endtask
endclass

class tc_dma_axi_backpressure extends dma_base_test;
  `uvm_component_utils(tc_dma_axi_backpressure)
  // 名称：new；功能：构造 AXI 背压覆盖 test。
  // 行为：仅调用 dma_base_test 构造函数；负载规模和 ready/response 延迟策略由两个 configure 函数设定。
  // 类型：UVM component 构造函数。
  function new(string name = "tc_dma_axi_backpressure", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：configure_sequence；功能：覆写基类 sequence 配置，放大正常 DMA 流量以产生更多独立的 AR/AW/W 阻塞机会。
  // 行为：启用全部通道，设置 512-byte × 8-row、stride=512、最大 burst=15；只修改传入 sequence 的配置字段，
  // 不启动 sequence，也不改变 AXI 随机 ready 机制本身。类型：virtual configuration function；调用者：dma_base_test 的 build/启动流程。
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count = dma_pkg::NUM_CH;
    // Reasonable traffic expansion increases independent AR/AW/W stall
    // opportunities without altering the existing random-ready mechanism.
    seq.x_bytes = 512; seq.y_rows = 8; seq.stride_value = 512; seq.burst_len_value = 15;
  endfunction
  // 名称：configure_axi；功能：覆写 AXI slave 模型配置，定向制造读、写地址、写数据和响应通路的背压。
  // 行为：采用 round-robin 读调度，针对 AR/AW/W 产生有限次精确 16-cycle
  // ready stall，设置 R/B 延迟与间隔，并针对 ID=2 施加额外 R/B stall；
  // require_id_activity_mask 确保各 ID 均有活动。类型：virtual configuration function；调用者：dma_base_test 配置 axi_cfg 时。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = axi_pkg::AXI_SCHED_ROUND_ROBIN;
    axi_cfg.random_arready_stall = 1'b1;
    axi_cfg.random_awready_stall = 1'b1;
    axi_cfg.random_wready_stall = 1'b1;
    axi_cfg.forced_arready_stall_cycles = 16;
    axi_cfg.forced_awready_stall_cycles = 16;
    axi_cfg.forced_wready_stall_cycles = 16;
    axi_cfg.forced_arready_stall_events = 8;
    axi_cfg.forced_awready_stall_events = 8;
    axi_cfg.forced_wready_stall_events = 8;
    axi_cfg.r_start_delay = 16;
    axi_cfg.r_gap_min = 4; axi_cfg.r_gap_max = 15;
    axi_cfg.b_delay_min = 4; axi_cfg.b_delay_max = 15;
    axi_cfg.channel_stall_id = 2;
    axi_cfg.channel_r_stall_cycles = 24;
    axi_cfg.channel_b_stall_cycles = 24;
    axi_cfg.require_id_activity_mask = 4'b1111;
  endfunction
endclass

// Companion instance for the same traffic profile.  It retains the legacy
// random request-channel stalls so the merged coverage includes the natural
// zero-outstanding, medium-length episode that cannot coexist reliably with
// the deterministic long-stall window in one run.
class tc_dma_axi_backpressure_baseline extends tc_dma_axi_backpressure;
  `uvm_component_utils(tc_dma_axi_backpressure_baseline)

  function new(string name = "tc_dma_axi_backpressure_baseline", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_axi();
    super.configure_axi();
    axi_cfg.forced_arready_stall_events = 0;
    axi_cfg.forced_awready_stall_events = 0;
    axi_cfg.forced_wready_stall_events = 0;
  endfunction
endclass

// Reuses the existing four-channel pipelined traffic, but drives the slave
// into the high response-latency and high R interbeat-gap classifications.
class tc_dma_axi_response_latency extends tc_dma_axi_backpressure;
  `uvm_component_utils(tc_dma_axi_response_latency)

  function new(string name = "tc_dma_axi_response_latency", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_sequence(dma_smoke_sequence seq);
    super.configure_sequence(seq);
    seq.terminal_poll_budget = 24576;
  endfunction

  virtual function void configure_axi();
    super.configure_axi();
    axi_cfg.resp_delay_cycles = 64;
    axi_cfg.r_gap_min = 16;
    axi_cfg.r_gap_max = 16;
  endfunction
endclass

// Expected-error coverage retains its own APB environment.  CFG_* modes add
// only the RM-to-scoreboard SETUP-status path; AXI response-error checking
// remains outside this environment until its dedicated data-phase model exists.
class dma_error_coverage_env extends apb_pkg::apb_env #(dma_pkg::APB_AW, dma_pkg::APB_DW);
  `uvm_component_utils(dma_error_coverage_env)
  dma_axi_coverage_collector coverage;
  dma_ref_model setup_ref_model;
  dma_error_status_scoreboard setup_sb;
  csr_status_checker csr_checker;
  dma_irq_monitor irq_monitor;
  dma_irq_checker irq_checker;
  bit setup_status_check_enabled;

  // 名称：new；功能：构造预期错误路径专用的 APB+coverage environment。
  // 行为：仅建立 UVM component 层级；无 scoreboard/reference model 的连接策略在 connect_phase 明确实现。
  // 类型：UVM component 构造函数。
  function new(string name = "dma_error_coverage_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：build_phase；功能：创建基础 APB 资源以及错误路径覆盖 collector。
  // 行为：先执行基类 build，再创建 coverage；collector 后续接收 APB monitor 和 AXI agent 的实际事件。
  // 类型：UVM build phase function。
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    coverage = dma_axi_coverage_collector::type_id::create("coverage", this);
    setup_ref_model = dma_ref_model::type_id::create("setup_ref_model", this);
    setup_sb = dma_error_status_scoreboard::type_id::create("setup_sb", this);
    csr_checker = csr_status_checker::type_id::create("csr_checker", this);
    irq_monitor = dma_irq_monitor::type_id::create("irq_monitor", this);
    irq_checker = dma_irq_checker::type_id::create("irq_checker", this);
    setup_sb.ref_model = setup_ref_model;
  endfunction
  // 名称：connect_phase；功能：将 APB 监测事务接入错误路径 coverage collector 和 setup RM，同时刻意不启用通用 APB mirror 连接。
  // 行为：错误 testcase 会访问 self-clearing START/W1C CSR，通用 mirror 无法精确反映其副作用；因此 sequence 用显式 APB 读回检查。
  // setup RM 始终观察 APB，以便 scoreboard 校验 global enable；只有 setup-error 状态 observation 受路径门控。
  // 类型：UVM connect phase function。
  function void connect_phase(uvm_phase phase);
    // This expected-error test reads self-clearing START and W1C registers.
    // The generic APB mirror cannot model those side effects, so keep it
    // detached here; csr_checker performs the explicit architectural checks.
    agent.monitor.ap.connect(coverage.apb_imp);
    agent.monitor.ap.connect(setup_ref_model.apb_imp);
    agent.monitor.ap.connect(csr_checker.apb_imp);
    agent.monitor.ap.connect(irq_checker.apb_imp);
    irq_monitor.ap.connect(irq_checker.irq_imp);
    setup_ref_model.status_err_ap.connect(setup_sb.status_err_imp);
  endfunction
endclass

class dma_expected_error_coverage_sequence extends dma_smoke_sequence;
  `uvm_object_utils(dma_expected_error_coverage_sequence)
  bit err_irq_enable;
  bit mask_nonzero;
  bit config_src_misaligned;
  bit config_dst_misaligned;
  bit config_xsize_misaligned;
  bit config_xsize_zero;
  int unsigned post_error_settle_polls;
  bit config_stride_short;
  bit [3:0] expected_error_code;
  bit defer_w1c = 1'b0;
  bit error_observed;
  bit [3:0] observed_err_code;
  // Defaults preserve every pre-existing tc_dma_error configuration.  IRQ
  // directed tests override only these values to exercise the FS TC07/08
  // 64-byte, BLEN=7 case.
  int unsigned transfer_x_size = 40;
  int unsigned transfer_burst_len = 3;
  bit [dma_pkg::APB_DW-1:0] observed_status;
  bit [dma_pkg::APB_DW-1:0] observed_int_status;

  // 名称：new；功能：构造预期错误的覆盖 sequence，并保留由 test 注入的错误路径控制字段。
  // 行为：仅调用 super.new(name)；err_irq_enable、mask_nonzero 与错误选择/错误码由 tc_dma_error::run_phase 赋值。
  // 类型：UVM object 构造函数。
  function new(string name = "dma_expected_error_coverage_sequence");
    super.new(name);
  endfunction

  // 名称：body；功能：发起一笔预期失败的 DMA，并从 APB 可见 CSR 验证错误状态、中断状态、配置保持及 W1C 清除语义。
  // 行为：根据父 test 预先设置的四个控制位选择对齐错误或短 stride 配置，或让 AXI agent 回送错误响应；写入 DMA/通道配置并 START，
  // 然后最多轮询 8192 次等待 CH_STATUS.ERR（若出现 DONE 或超时而未 ERR 则报错）。确认出错后读取 CH_STATUS、
  // CH_INT_STA、DMA_INT_STA、DMA_INT_MSK 和 CH_CTRL，对比 expected_error_code、ERR_IRQ_EN 与 mask 配置。最后向
  // CH_INT_STA.ERR_INT(bit 1) 写 1 执行 W1C，并验证通道中断、聚合中断及 CH_STATUS.ERR 均已清除。
  // 类型：UVM sequence body task；调用者：tc_dma_error::run_phase。该 task 仅做 APB 架构可见性检查，不探测 irq_o。
  task body();
    bit [dma_pkg::APB_DW-1:0] status;
    bit [dma_pkg::APB_DW-1:0] int_status;
    bit [dma_pkg::APB_DW-1:0] dma_int_status;
    bit [dma_pkg::APB_DW-1:0] int_mask;
    bit [dma_pkg::APB_DW-1:0] ch_ctrl;
    bit [31:0] ctrl;
    bit err_code_stabilization_timed_out;

    apb_write(dma_pkg::DMA_CTRL_ADDR, 32'h1);
    apb_write(12'h00c, mask_nonzero ? 32'h1 : 32'h0);
    active[0] = 1'b1;
    ctrl = (transfer_burst_len << 8) | (err_irq_enable << 5) | 32'h1;
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_SRC_ADDR_OFF,
      config_src_misaligned ? 32'h0000_0004 : 32'h0000_0000);
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_DST_ADDR_OFF,
      config_dst_misaligned ? 32'h0000_2004 : 32'h0000_2000);
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_X_SIZE_OFF,
      config_xsize_zero ? 32'd0 :
      (config_xsize_misaligned ? 32'd44 : (config_stride_short ? 32'd64 : transfer_x_size)));
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_Y_SIZE_OFF,
      config_stride_short ? 32'd3 : 32'd2);
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_SRC_STRIDE_OFF,
      config_stride_short ? 32'd32 : 32'd64);
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_DST_STRIDE_OFF, 32'd64);
    check_dma_channel_idle(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF,
      0, "TC_DMA_ERROR");
    configure_and_start_dma_channel(dma_pkg::CH_BASE[0] + dma_pkg::CH_CTRL_OFF, ctrl);

    wait_for_dma_channel_terminal(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF,
      0, "TC_DMA_ERROR", completed[0], errored[0], err_code_stabilization_timed_out);
    if (err_code_stabilization_timed_out) return;

    // Keep status reads only as a liveness guard for the passive CSR checker;
    // status/interrupt pass-fail decisions are made outside this sequence.
    for (int unsigned poll = 0; poll < 8192; poll++) begin
      apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF, status);
      if (status[7:4] != '0) break;
    end
    apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_INT_STA_OFF, int_status);
    apb_read(dma_pkg::DMA_INT_STA_ADDR, dma_int_status);
    apb_read(dma_pkg::DMA_INT_MSK_ADDR, int_mask);
    apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_CTRL_OFF, ch_ctrl);
    error_observed = status[2] && !status[1] && !status[0];
    observed_err_code = status[7:4];
    observed_status = status;
    observed_int_status = int_status;
    if (defer_w1c) return;

    // W1C only ERR_INT (bit 1), as specified by FS.  Do not also clear DONE.
    apb_write(dma_pkg::CH_BASE[0] + dma_pkg::CH_INT_STA_OFF, 32'h2);
    apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_INT_STA_OFF, int_status);
    apb_read(dma_pkg::DMA_INT_STA_ADDR, dma_int_status);
    apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF, status);
    // A deliberately delayed response may have an already-accepted opposite
    // direction request in flight when the DUT reports the error.  Keep this
    // directed test alive long enough for the passive AXI monitor to observe
    // that response before report_phase checks outstanding queues.
    for (int unsigned poll = 0; poll < post_error_settle_polls; poll++)
      apb_read(dma_pkg::CH_BASE[0] + dma_pkg::CH_STATUS_OFF, status);
  endtask
endclass

// One test class is reused with +FCOV_ERROR_PATH=R_SLVERR/R_DECERR/
// B_SLVERR/B_DECERR/CFG_ALIGN/CFG_STRIDE_SHORT. This sweeps error bins without changing the
// normal environment or creating one source file per error path.
class tc_dma_error extends apb_pkg::apb_base_test;
  `uvm_component_utils(tc_dma_error)
  virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_vif;
  axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_cfg;
  axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW) axi_ag;
  dma_error_coverage_env error_env;
  string error_path;
  bit err_irq_enable, mask_nonzero, config_stride_short;
  bit config_src_misaligned, config_dst_misaligned;
  bit config_xsize_misaligned, config_xsize_zero;
  int unsigned post_error_settle_polls;
  bit [3:0] expected_error_code;
  bit setup_status_check_enabled;

  // 名称：new；功能：构造可由 +FCOV_ERROR_PATH 参数复用的错误路径覆盖 test。
  // 行为：仅调用基类构造函数；命令行解析、AXI 错误注入和 environment 创建均在后续 phase 处理。
  // 类型：UVM component 构造函数。
  function new(string name = "tc_dma_error", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  // 名称：create_env；功能：覆写父类环境工厂，选择不连接常规 scoreboard 的预期错误 coverage environment。
  // 返回：dma_error_coverage_env（以 apb_env 基类接口返回）；它允许 sequence 对错误 CSR 做直接架构检查。
  // 类型：virtual factory function；调用者：apb_base_test 的 build 流程。
  virtual function apb_pkg::apb_env #(dma_pkg::APB_AW, dma_pkg::APB_DW) create_env();
    return dma_error_coverage_env::type_id::create("env", this);
  endfunction
  // 名称：build_phase；功能：依据 +FCOV_ERROR_PATH 选择错误注入方式、预期错误码和中断配置，并创建主动 AXI agent。
  // 行为：获取 AXI vif 与 error environment；读取命令行参数（缺省 R_SLVERR），case 中将读/写 SLVERR/DECERR 配为 AXI 默认响应，
  // 或选择对齐/短 stride 的纯配置错误。随后初始化 memory、创建 agent，并把 axi_cfg 注入 config_db；未知参数立即 fatal。
  // 类型：UVM build phase function。
  function void build_phase(uvm_phase phase);
    uvm_cmdline_processor clp;
    super.build_phase(phase);
    if (!uvm_config_db #(virtual axi_if #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::get(this, "", "axi_vif", axi_vif))
      `uvm_fatal("TC_DMA_ERROR", "Cannot get AXI virtual interface")
    if (!$cast(error_env, env)) `uvm_fatal("TC_DMA_ERROR", "Coverage-only APB env was not created")
    axi_cfg = axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_cfg");
    axi_cfg.vif = axi_vif;
    axi_cfg.is_active = UVM_ACTIVE;
    axi_cfg.memory.initialize_dma_pattern();
    clp = uvm_cmdline_processor::get_inst();
    if (!clp.get_arg_value("+FCOV_ERROR_PATH=", error_path)) error_path = "R_SLVERR";
    case (error_path)
      "R_SLVERR": begin axi_cfg.inject_rresp_enable = 1'b1; axi_cfg.inject_rresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.inject_rresp_id = 0; axi_cfg.inject_rresp_beat = 1; expected_error_code = 4'd1; err_irq_enable = 0; mask_nonzero = 0; end
      "R_DECERR": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_rresp = axi_pkg::AXI_RESP_DECERR; expected_error_code = 4'd1; err_irq_enable = 1; mask_nonzero = 1; end
      "B_SLVERR": begin axi_cfg.inject_bresp_enable = 1'b1; axi_cfg.inject_bresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.inject_bresp_id = 0; axi_cfg.inject_bresp_index = 0; expected_error_code = 4'd2; err_irq_enable = 1; mask_nonzero = 0; end
      "B_DECERR": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_DECERR; expected_error_code = 4'd2; err_irq_enable = 0; mask_nonzero = 1; end
      "R_SLVERR_DELAY64": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_rresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.resp_delay_cycles = 64; post_error_settle_polls = 128; expected_error_code = 4'd1; err_irq_enable = 0; mask_nonzero = 0; end
      "R_DECERR_DELAY64": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_rresp = axi_pkg::AXI_RESP_DECERR; axi_cfg.resp_delay_cycles = 64; post_error_settle_polls = 128; expected_error_code = 4'd1; err_irq_enable = 1; mask_nonzero = 1; end
      "B_SLVERR_DELAY64": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.resp_delay_cycles = 64; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 1; mask_nonzero = 0; end
      "B_DECERR_DELAY64": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_DECERR; axi_cfg.resp_delay_cycles = 64; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 0; mask_nonzero = 1; end
      "B_SLVERR_DELAY8": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.resp_delay_cycles = 8; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 1; mask_nonzero = 0; end
      "B_DECERR_DELAY8": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_DECERR; axi_cfg.resp_delay_cycles = 8; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 0; mask_nonzero = 1; end
      "B_SLVERR_DELAY32": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_SLVERR; axi_cfg.resp_delay_cycles = 32; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 1; mask_nonzero = 0; end
      "B_DECERR_DELAY32": begin axi_cfg.enable_memory_model = 1'b0; axi_cfg.default_bresp = axi_pkg::AXI_RESP_DECERR; axi_cfg.resp_delay_cycles = 32; post_error_settle_polls = 128; expected_error_code = 4'd2; err_irq_enable = 0; mask_nonzero = 1; end
      "CFG_ALIGN": begin config_src_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_DST": begin config_dst_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_XSIZE": begin config_xsize_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_SRC_DST": begin config_src_misaligned = 1'b1; config_dst_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_SRC_XSIZE": begin config_src_misaligned = 1'b1; config_xsize_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_DST_XSIZE": begin config_dst_misaligned = 1'b1; config_xsize_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_ALL": begin config_src_misaligned = 1'b1; config_dst_misaligned = 1'b1; config_xsize_misaligned = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_ALIGN_OVER_CFG": begin config_src_misaligned = 1'b1; config_xsize_zero = 1'b1; expected_error_code = 4'd3; err_irq_enable = 1; mask_nonzero = 1; end
      "CFG_STRIDE_SHORT": begin config_stride_short = 1'b1; expected_error_code = 4'd4; err_irq_enable = 1; mask_nonzero = 1; end
      default: `uvm_fatal("TC_DMA_ERROR", $sformatf("Unsupported FCOV_ERROR_PATH=%s", error_path))
    endcase
    setup_status_check_enabled = (error_path == "CFG_ALIGN" ||
                                  error_path == "CFG_ALIGN_DST" ||
                                  error_path == "CFG_ALIGN_XSIZE" ||
                                  error_path == "CFG_ALIGN_SRC_DST" ||
                                  error_path == "CFG_ALIGN_SRC_XSIZE" ||
                                  error_path == "CFG_ALIGN_DST_XSIZE" ||
                                  error_path == "CFG_ALIGN_ALL" ||
                                  error_path == "CFG_ALIGN_OVER_CFG" ||
                                  error_path == "CFG_STRIDE_SHORT");
    error_env.setup_status_check_enabled = setup_status_check_enabled;
    axi_ag = axi_pkg::axi_agent #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW)::type_id::create("axi_agent", this);
    uvm_config_db #(axi_pkg::axi_config #(dma_pkg::AXI_IW, dma_pkg::AXI_AW, dma_pkg::AXI_DW))::set(this, "axi_agent", "cfg", axi_cfg);
  endfunction
  // 名称：connect_phase；功能：把错误 testcase 的实际 AXI 读写及背压观测事件接入 error coverage collector。
  // 行为：调用父类连接后，将实际 AXI 事务同时送入 coverage、已有 RM/SCB 错误状态链路；
  // 因为本测试的成功条件是预期错误的架构状态，而非正常 DMA 数据搬运。类型：UVM connect phase function。
  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // setup_ref_model observes every APB write to validate GLBL_EN.  It also
    // snapshots a legal START, so give it the initialized image even when
    // this testcase disables the driver's memory model and injects a default
    // AXI error response.  The child RM is created after this test's build.
    error_env.setup_ref_model.memory = axi_cfg.memory;
    axi_ag.act_rd.connect(error_env.setup_ref_model.act_rd_imp);
    axi_ag.act_wr.connect(error_env.setup_ref_model.act_wr_imp);
    axi_ag.act_rd.connect(error_env.coverage.analysis_export);
    axi_ag.act_wr.connect(error_env.coverage.analysis_export);
    axi_ag.bp.connect(error_env.coverage.bp_imp);
    axi_ag.wresp.connect(error_env.coverage.wresp_imp);
    axi_ag.rresp.connect(error_env.coverage.rresp_imp);
  endfunction
  // 名称：run_phase；功能：把 build_phase 解析出的错误路径参数传给预期错误 sequence，并在其运行期间保持 UVM objection。
  // 行为：创建 dma_expected_error_coverage_sequence，将 ERR_IRQ_EN、中断掩码是否非零、对齐/stride 配置错误选择和
  // 期望错误码逐一赋给 sequence；随后在私有 error coverage environment 的 APB sequencer 上启动。raise/drop objection
  // 确保仿真不会在 sequence 完成前结束。具体的 AXI 错误注入在 build_phase 对 axi_cfg 的配置中已完成，本 task 不重复配置。
  // 类型：UVM phase task；调用者：UVM phase scheduler。
  task run_phase(uvm_phase phase);
    dma_expected_error_coverage_sequence seq;
    phase.raise_objection(this);
    seq = dma_expected_error_coverage_sequence::type_id::create("seq");
    seq.err_irq_enable = err_irq_enable;
    seq.mask_nonzero = mask_nonzero;
    seq.config_src_misaligned = config_src_misaligned;
    seq.config_dst_misaligned = config_dst_misaligned;
    seq.config_xsize_misaligned = config_xsize_misaligned;
    seq.config_xsize_zero = config_xsize_zero;
    seq.post_error_settle_polls = post_error_settle_polls;
    seq.config_stride_short = config_stride_short;
    seq.expected_error_code = expected_error_code;
    fork
      begin
        wait (error_env.setup_ref_model.started[0]);
        error_env.setup_ref_model.expected_err_code[0] = dma_err_code_e'(expected_error_code);
        error_env.setup_ref_model.err_code_valid[0] = 1'b1;
      end
    join_none
    seq.start(env.agent.sequencer);
    error_env.setup_sb.set_dma_results(seq.active, seq.completed, seq.errored);
    phase.drop_objection(this);
  endtask
endclass
