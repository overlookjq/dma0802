# DMA0802 Functional Coverage 增量修改说明

## 基线确认

`dma0807` 与 `DMA0802_UVM修改说明.md` 所述版本不一致：前者仍是较早的扁平 test 组织，缺少 `dma_env.sv`、`dma_base_test.sv`、`dma_normal_tests.sv` 和 `dma_stress_tests.sv` 的组件化结构。

本次以 `C:\Users\10484\Desktop\verilog_project\uvm\dma0802` 为唯一修改基线；它保留了说明文档中已有的 per-ID outstanding 检查、源/目的 memory 分区以及 4KB 边界检查。

## 新增文件

- `axi_bp_observation.sv`：AXI monitor 发布的只读 backpressure 观察对象。
- `dma_axi_coverage.sv`：`dma_axi_coverage_collector`，继承 `uvm_subscriber`，不驱动 DUT、不改写 transaction。

## 修改的已有文件

- `axi_pkg.sv`：使 AXI agent、monitor 可见 backpressure observation 类型。
- `axi_monitor.sv`：只增加 `bp_ap`。它在一次 `VALID && !READY` 连续停顿结束时发布一个 observation；既有读写 burst transaction 的采样、组包和发布逻辑不变。
- `axi_agent.sv`：将 monitor 的 `bp_ap` 透传成 agent 的 `bp` analysis port。
- `dma_env.sv`：创建 collector，并以 fan-out 方式订阅既有 APB monitor、AXI completed read/write transaction 和 BP observation。reference model 与 scoreboard 的连接保持不变。
- `dma_smoke.f`：在 `dma_env.sv` 之前编译 collector。

## 数据流

```text
APB monitor.ap ----------------------------> coverage.apb_imp
AXI monitor act_rd/act_wr -> AXI agent ----> coverage.analysis_export
AXI monitor.bp_ap -> AXI agent.bp ---------> coverage.bp_imp
```

这些都是单向 analysis TLM 广播，collector 删除后不会改变原验证环境的行为。

## 已实现 coverage

- `CG_CONFIG`：channel、BURST_LEN、X/Y 分类、地址/X 对齐、DONE/ERR IRQ 配置；cross 为 `channel × BURST_LEN`。
- `CG_STRIDE`：src/dst stride 正负号、单行/连续/带间隔/负 stride/过短 stride 的关系；低维 cross 为 src×dst sign、relation×Y。
- `CG_BURST`：已完成 AXI read/write burst 的 ARLEN/AWLEN、方向、完整/部分 burst、4KB 边界窗口；cross 为 direction×length、full/partial×length。
- `CG_AXI_BP`：AR/AW/W/R/B 连续 backpressure 时长和当时 outstanding 分类；cross 为 channel×stall class、stall class×outstanding class。
- `CG_ERROR`：完成 transaction 的 read RRESP / write BRESP、方向、ERR_IRQ_EN 和 interrupt-mask 是否非零；cross 为 direction×response。
- `CG_UNDEFINED`：AXI 4KB 跨页作为 illegal bin；以及 BUSY 时 APB 配置写/START 写的观察分类。

## 暂未实现的数据

- FIFO level：是 RTL 内部状态，现有 transaction 未发布。
- CDC phase/event：现有 APB/AXI transaction 无法可靠恢复内部同步事件。
- arbitration request set/winner：仅有最终 AXI ID，无法得到同周期内部请求集合。
- interrupt mask 的逐 error-source 对应：现有 APB transaction 仅能可靠得到寄存器整体值。

以上均以明确 TODO 留在 collector 中；未为 coverage 直接采 DUT/interface 信号，亦未改动既有 sequence、driver、scoreboard、reference model 或 testcase 的激励行为。

## 验证状态

已在虚拟机 `/home/jjt/axi` 执行 VCS T-2022.06 编译与回归：

- 编译命令：`cd /home/jjt/axi/sim && make build DUMP_WAVE=0 COV=1 DEBUG=0`
- 回归：15 个既有 smoke、normal、stress testcase，`PASS=15/15`，`UVM_ERROR=0`、`UVM_FATAL=0`。
- 每个 testcase 的 `report_phase` 均直接输出：`CG_CONFIG`、`CG_STRIDE`、`CG_BURST`、`CG_AXI_BP`、`CG_ERROR`、`CG_UNDEFINED` 的 instance coverage。

为通过 VCS 的严格 package 解析，另外在 `dma_ref_model.sv`、`dma_smoke_scoreboard.sv`、`dma_base_test.sv` 将 7 处 AXI 枚举常量改为 `axi_pkg::` 显式限定；这仅消除 `dma_pkg`/`axi_pkg` 的同名 wildcard-import 歧义，不改变任何 RTL 或验证行为。

## 15 项回归的 bin 并集合并结果

本工程的 VCS `-cm` 只会把 line/cond/fsm/tgl/branch/assert 写入 VDB，不会持久化 class-based SystemVerilog covergroup bins；该虚拟机上的 URG 对任意 VDB 都会在初始化时崩溃。因此 collector 增加了纯被动的 `DMA_FCOV_BIN` manifest：每次 `report_phase` 输出本次实际命中的命名 bin。合并时对 15 个 testcase 日志中的 key 做集合并集，再按 covergroup 中已定义且可计分的 bin 数重算；4KB illegal bin 仍不进入得分分母。

合并范围为：`dma_smoke_test`、4 项 normal test 与 10 项 stress test，均为 seed 1，且全部 PASS。

| Covergroup | 合并后的 coverage |
| --- | ---: |
| CG_CONFIG | 49.52% |
| CG_STRIDE | 52.04% |
| CG_BURST | 85.00% |
| CG_AXI_BP | 58.67% |
| CG_ERROR | 53.33% |
| CG_UNDEFINED | 50.00% |

关键缺口：`CG_CONFIG` 尚未覆盖更多 BURST_LEN、IRQ 与对齐组合；`CG_ERROR` 仅命中 OKAY response；`CG_AXI_BP` 仅命中 3/5 AXI 通道及部分 cross；`CG_UNDEFINED` 的 4KB page-safe 已满，但现有合法 testcase 没有 BUSY 时 APB 配置/START 写。

## Coverage closure testcase 增量

新增 `dma_coverage_tests.sv`，并只在 `dma_smoke.f` 中加入该文件；未修改 DUT、interface、driver、monitor、scoreboard、reference model、performance checker、既有 testcase 或既有 sequence。

- `tc_dma_config_burst`：四通道并发覆盖 BLEN=0/4/8/15、X/Y 分类、full/partial burst、四种 IRQ 配置和非零 mask；与既有 BLEN=3 testcase 合并后补齐全部 BLEN 分类。
- `tc_dma_stride`：在 Y=3 的合法条件下覆盖 src/dst `+/+`、`+/-`、`-/+`、`-/-`，并保留 `abs(stride) >= X_SIZE`。
- `tc_dma_axi_backpressure`：只设置既有 AXI config 的 ready-stall、R gap、B delay 和 channel stall 参数；不修改 driver。
- `tc_dma_error`：一个参数化 test class。以 `+FCOV_ERROR_PATH=R_SLVERR/R_DECERR/B_SLVERR/B_DECERR/CFG_ALIGN` 运行五种模式；它使用 test-local coverage-only APB env，因此预期错误不会进入正常数据 scoreboard。错误响应仅由已有 `axi_config.enable_memory_model/default_rresp/default_bresp` 配置产生。

新增 3 个正常 testcase 和 `tc_dma_error` 的 5 个参数模式均已通过 VCS 仿真，未出现 UVM error/fatal。

将原 15 项回归和上述 8 个 coverage 运行模式的 bin-manifest 再次做并集后，结果为：

| Covergroup | 合并后的 coverage |
| --- | ---: |
| CG_CONFIG | 92.86% |
| CG_STRIDE | 66.30% |
| CG_BURST | 98.33% |
| CG_AXI_BP | 58.67% |
| CG_ERROR | 100.00% |
| CG_UNDEFINED | 50.00% |

`CG_ARB` 未新增 testcase：当前 collector 对它保留 TODO，现有 APB/AXI transaction 只发布最终 AXI ID，不能可靠得到同周期内部 request set 与仲裁 winner，不能以猜测 RTL 内部信号的方式伪造 coverage。
