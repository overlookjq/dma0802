import uvm_pkg::*;
`include "uvm_macros.svh"
import axi_pkg::*;

class dma_mc_inorder extends dma_base_test;
  `uvm_component_utils(dma_mc_inorder)
  // 名称：new；功能：构造多通道顺序基准压力测试；行为：仅建立 UVM component 层级，实际流量和 AXI 策略由覆写函数配置。类型：构造函数。
  function new(string name="dma_mc_inorder", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_sequence；功能：配置四通道的小型二维正常搬运，作为各压力测试共享的并发流量基线。
  // 行为：设置 4 个活动通道、每行 64 byte、2 行、stride=128；只修改基类创建的 sequence 参数，不启动 sequence。类型：virtual 配置函数。
  virtual function void configure_sequence(dma_smoke_sequence seq);
    seq.active_channel_count = 4; seq.x_bytes = 64; seq.y_rows = 2; seq.stride_value = 128;
  endfunction
endclass

class dma_rd_interleave_rr extends dma_mc_inorder;
  `uvm_component_utils(dma_rd_interleave_rr)
  // 名称：new；功能：构造轮询式读数据交织测试。行为：仅转发实例名和父节点给基类。类型：构造函数。
  function new(string name="dma_rd_interleave_rr", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：要求 AXI slave 以 round-robin 调度读响应，制造跨 ID 的合法 R 通道交织。
  // 行为：设置 r_schedule_mode 并开启 require_r_interleave，后者使测试在未实际观察到交织时失败。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = AXI_SCHED_ROUND_ROBIN; axi_cfg.require_r_interleave = 1'b1;
  endfunction
endclass

class dma_rd_interleave_random extends dma_mc_inorder;
  `uvm_component_utils(dma_rd_interleave_random)
  // 名称：new；功能：构造随机合法读数据交织测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_rd_interleave_random", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：随机选择可响应的读请求，并叠加 AR ready stall 与短 R beat 间隔以扩大合法交织状态空间。
  // 行为：选择 RANDOM_LEGAL，AR 可随机停顿，R gap 限于 0..2，且要求最终发生读交织。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = AXI_SCHED_RANDOM_LEGAL; axi_cfg.random_arready_stall = 1'b1;
    axi_cfg.r_gap_min = 0; axi_cfg.r_gap_max = 2; axi_cfg.require_r_interleave = 1'b1;
  endfunction
endclass

class dma_b_reorder extends dma_mc_inorder;
  `uvm_component_utils(dma_b_reorder)
  // 名称：new；功能：构造写响应重排测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_b_reorder", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：在多个写响应就绪后以反向顺序发送 B 响应，验证 DMA 对跨 ID B 重排的处理。
  // 行为：固定 12-cycle B 延迟，至少累积 4 笔 pending 后调度，并要求实际发生 B reorder。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.b_schedule_mode = AXI_SCHED_REVERSE_READY; axi_cfg.b_delay_min = 12; axi_cfg.b_delay_max = 12;
    axi_cfg.b_min_pending_for_schedule = 4; axi_cfg.require_b_reorder = 1'b1;
  endfunction
endclass

class dma_rw_independent_stall extends dma_mc_inorder;
  `uvm_component_utils(dma_rw_independent_stall)
  // 名称：new；功能：构造读写通路独立背压测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_rw_independent_stall", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：分别在 AR、AW、W ready 与 R/B 响应路径施加短随机停顿，覆盖读写相互独立的阻塞组合。
  // 行为：开启三类 request ready stall，R gap 上限为 3，B 延迟范围为 0..3。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.random_arready_stall = 1'b1; axi_cfg.random_awready_stall = 1'b1; axi_cfg.random_wready_stall = 1'b1;
    axi_cfg.r_gap_max = 3; axi_cfg.b_delay_min = 0; axi_cfg.b_delay_max = 3;
  endfunction
endclass

class dma_outstanding_saturate extends dma_mc_inorder;
  `uvm_component_utils(dma_outstanding_saturate)
  // 名称：new；功能：构造 outstanding 请求饱和测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_outstanding_saturate", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：延迟 R/B 响应以堆积多个未完成 burst，并确保四个 AXI ID 都有活动。
  // 行为：round-robin 读调度，R 起始与 B 响应均延迟 16 周期，require_id_activity_mask=1111。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = AXI_SCHED_ROUND_ROBIN; axi_cfg.r_start_delay = 16;
    axi_cfg.b_delay_min = 16; axi_cfg.b_delay_max = 16;
    axi_cfg.require_id_activity_mask = 4'b1111;
  endfunction
endclass

class dma_channel_isolation_stall extends dma_mc_inorder;
  `uvm_component_utils(dma_channel_isolation_stall)
  // 名称：new；功能：构造单通道隔离阻塞测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_channel_isolation_stall", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：仅延迟 ID=2 的读和写响应，检查该通道受阻时其他通道仍可前进。
  // 行为：采用 round-robin 读调度，并设置 ID=2 的 R stall=24、B stall=12。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = AXI_SCHED_ROUND_ROBIN; axi_cfg.channel_stall_id = 2;
    axi_cfg.channel_r_stall_cycles = 24; axi_cfg.channel_b_stall_cycles = 12;
  endfunction
endclass

class dma_fifo_near_full_resume extends dma_mc_inorder;
  `uvm_component_utils(dma_fifo_near_full_resume)
  // 名称：new；功能：构造接近 FIFO 满载后恢复的流量测试。行为：仅调用基类构造函数。类型：构造函数。
  function new(string name="dma_fifo_near_full_resume", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：通过早期读数据供给与随机 W ready 阻塞制造内部压力，并观察后续恢复能力。
  // 行为：round-robin 读调度、W 可随机停顿，R 起始延迟 4，beat 间隔最大 1。类型：virtual 配置函数。
  virtual function void configure_axi();
    axi_cfg.r_schedule_mode = AXI_SCHED_ROUND_ROBIN; axi_cfg.random_wready_stall = 1'b1;
    axi_cfg.r_start_delay = 4; axi_cfg.r_gap_max = 1;
  endfunction
endclass

class dma_random_legal_interleave extends dma_rd_interleave_random;
  `uvm_component_utils(dma_random_legal_interleave)
  // 名称：new；功能：构造随机合法读写交织综合压力测试。行为：仅调用父类构造函数。类型：构造函数。
  function new(string name="dma_random_legal_interleave", uvm_component parent=null); super.new(name,parent); endfunction
  // 名称：configure_axi；功能：继承随机读交织配置，并额外让 B 调度、AW/W ready 与 B 延迟随机化。
  // 行为：先调用 super 保留读交织要求，再选择 RANDOM_LEGAL B 调度，开启 AW/W stall，B 延迟上限为 3。类型：virtual 配置函数。
  virtual function void configure_axi();
    super.configure_axi(); axi_cfg.b_schedule_mode = AXI_SCHED_RANDOM_LEGAL;
    axi_cfg.random_awready_stall = 1'b1; axi_cfg.random_wready_stall = 1'b1; axi_cfg.b_delay_max = 3;
  endfunction
endclass

class dma_axi_backpressure_test extends dma_rw_independent_stall;
  `uvm_component_utils(dma_axi_backpressure_test)
  // 名称：new；功能：构造与 dma_rw_independent_stall 同配置的兼容别名测试。
  // 行为：仅调用父类构造函数，因此完全复用其独立 AR/AW/W/R/B 背压策略，不增加额外配置。类型：构造函数。
  function new(string name="dma_axi_backpressure_test", uvm_component parent=null); super.new(name,parent); endfunction
endclass
