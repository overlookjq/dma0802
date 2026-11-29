# 2D-DMA AXI Agent 与 Smoke Test 说明

## 1. 目的与范围

本目录原有的 APB UVM 组件用于配置 DMA CSR。本次新增的 AXI 组件用于连接
`dma_top` 的 AXI4 master 端口，使 2D-DMA 可以在仿真中实际发起并完成读写传输。

当前实现的范围如下：

- 支持 AXI4 五个基本通道：AW、W、B、AR、R。
- AXI agent 的角色是 **slave agent**；DMA DUT 是 AXI master。
- 支持 burst 事务采集、ID 记录、AXI ready/valid backpressure。
- 提供默认的 `OKAY` 响应和全零读数据，因此 DMA 数据通路可以完成。
- monitor 将每一笔完成的 read/write burst 通过 analysis port 输出。
- interface 内置 AW/W/AR/B/R 在阻塞时保持稳定的 SVA assertion，以及本 smoke
  使用的 AXI 属性和响应码检查。

当前不包含 memory model、reference model 或完整的写后读数据预测。smoke test 使用
轻量 `dma_smoke_scoreboard` 收集实际 APB/AXI monitor 事务，检查配置、AXI 属性、
burst/行地址和 R-to-W 数据顺序；它不模拟 DUT 内部时序或 FIFO 深度。

## 2. 文件结构

| 文件 | 职责 |
| --- | --- |
| `axi_if.sv` | AXI4 信号、driver/monitor clocking block、协议 assertions。 |
| `axi_transaction.sv` | burst 级事务定义：ID、地址、LEN、SIZE、BURST、数据数组、STRB、响应。 |
| `axi_config.sv` | agent 配置、virtual interface、默认读数据及 B/R 响应码。 |
| `axi_driver.sv` | AXI slave BFM；接受 DMA 请求，并返回默认 B/R 响应。 |
| `axi_monitor.sv` | 将 AW/W/B、AR/R 重组为完整 read/write burst 并输出。 |
| `axi_agent.sv` | 组装 monitor；active 模式下同时创建 driver。 |
| `axi_pkg.sv` | AXI UVM package。 |
| `dma_smoke_sequence.sv` | APB 配置并启动 CH0 的两行 2D DMA 传输。 |
| `dma_smoke_scoreboard.sv` | 复用 APB scoreboard，汇总 APB 配置和 AXI 完成 burst，并输出 smoke PASS/FAIL。 |
| `dma_smoke_test.sv` | 汇总 AXI monitor 输出并检查测试结果。 |
| `dma_tb_top.sv` | 完整 DMA DUT、APB/AXI interface、时钟复位和 UVM config-db 连接。 |
| `dma_smoke.f` | 完整 RTL 与 TB 的编译 filelist。 |

原 `tb_top.sv` 与 `tb.f` 保持不变，仍可用于原先仅 CSR 的 APB smoke test。

## 3. AXI Slave Agent 行为

### 3.1 Driver

`axi_driver` 是响应式 slave BFM，并不从 sequencer 获取 sequence item：
请求由 DUT 自动发起，driver 仅在总线上响应。

写通路的行为为：

1. `AWREADY` 拉高并在 `AWVALID && AWREADY` 时缓存 AW 元数据。
2. 仅在存在已接受 AW 时拉高 `WREADY`，依次接受 W beat。
3. 在 `WLAST` 或达到 `AWLEN + 1` beat 时形成写 burst。
4. 返回与 AW ID 对应的 B 响应；默认 `BRESP=OKAY`。

读通路的行为为：

1. `ARREADY` 拉高并在 `ARVALID && ARREADY` 时接受读请求。
2. 对 `ARLEN + 1` 个 beat 依次驱动 R 通道。
3. 最后一拍驱动 `RLAST=1`；每拍等待 `RREADY`。
4. 默认 `RDATA='0`、`RRESP=OKAY`。

默认响应由 `axi_config` 配置：

```systemverilog
axi_cfg.default_rdata = '0;
axi_cfg.default_rresp = AXI_RESP_OKAY;
axi_cfg.default_bresp = AXI_RESP_OKAY;
```

将来接入 memory/reference model 时，应让读响应数据根据 AR 地址产生，并在写
burst 完成时更新模型；AXI interface、monitor 和当前 smoke test 的连接方式无需改变。

### 3.2 Monitor

monitor 只在 valid/ready 同时为高时采样：

- AW 与后续 W beat 配对，B 握手后输出完整 write transaction。
- AR 与后续 R beat 按 RID 配对，RLAST 握手后输出完整 read transaction。
- 发现 W 没有对应 AW、B 没有完成的写请求、R 没有对应 AR、或 WLAST/RLAST
  与 LEN 不一致时报告 `uvm_error`。

完成事务从 `axi_agent.monitor.ap` 输出，并连接到 `dma_smoke_scoreboard`。APB monitor
继续连接同一个环境中的继承 scoreboard，因此不需要修改 monitor 或重复采集事务。

### 3.3 Interface Assertions

`axi_if.sv` 包含以下断言：

- 当 `AWVALID=1 && AWREADY=0` 时，AW 的控制字段必须稳定。
- 当 `WVALID=1 && WREADY=0` 时，WDATA/WSTRB/WLAST 必须稳定。
- 当 `ARVALID=1 && ARREADY=0` 时，AR 的控制字段必须稳定。
- 当 `BVALID=1 && BREADY=0` 时，BID/BRESP 必须稳定。
- 当 `RVALID=1 && RREADY=0` 时，RID/RDATA/RRESP/RLAST 必须稳定。
- 有效 AW/AR 必须使用 `SIZE=3'b011` 和 `BURST=INCR`。
- 每个有效 W beat 的 `WSTRB` 必须为 `8'hFF`。
- 每个 R/B 握手的 `RRESP`/`BRESP` 必须为 `OKAY`。

monitor 保留对 `WLAST`/`RLAST` 与对应 `AWLEN`/`ARLEN` 的一致性检查。

这些 assertion 在 `dma_tb_top` 的 `axi_vif` 上自动生效；VCS 编译时必须带
`-assert svaext`。

## 4. Smoke Test 行为

测试名为 `dma_smoke_test`。它通过 APB 配置 CH0：

| 字段 | 值 |
| --- | --- |
| 源地址 | `0x0000_1000` |
| 目的地址 | `0x0000_2000` |
| X size | 40 bytes |
| Y size | 2 rows |
| 源/目的 stride | 64 bytes |
| burst 配置 | `BURST_LEN=3` |
| 控制位 | `DONE_IRQ_EN=1`、`CH_EN=1` 与 `START=1` 的最终完整 `CH_CTRL` 写入 |

每个 40-byte 行含 5 个 64-bit beat：一个 4-beat 完整 burst（`LEN=3`）和一个
1-beat 行尾缩短 burst（`LEN=0`）。sequence 轮询 CH0 `STATUS`：`STATUS[1]` 为
DONE，`STATUS[2]` 为 ERR。完成后 test 会检查：

1. DMA 已完成且未报告 CSR 错误。
2. DMA 启动后至少出现一次 AXI read 与一次 AXI write，且 write 完成前已接收 read beat。
3. 每个读/写 burst 的地址、LEN 和传输字节数均不越过当前行；按 64-byte stride 进入下一行。
4. 非行尾 burst 的 `LEN=3`，行尾缩短 burst 的 `LEN=剩余 beat 数-1`，且 `LEN` 不大于 `BURST_LEN`。
5. 总 read beat 数与总 write beat 数一致，并完整覆盖两行。
6. 事务响应与逐拍 SVA 均要求 `OKAY`；写 strobe 必须全字节有效。

### 4.1 Smoke Scoreboard

`dma_smoke_scoreboard` 通过 factory 替换环境原有的 `apb_scoreboard`，保留原 APB
analysis-port 连接，并额外接收 AXI monitor 的完整 burst。它检查：

- APB 实际写入了全局使能、CH0 源/目的地址、X/Y size、两个 stride 和最终 CH_CTRL；
  `GLBL_EN`、`CH_EN` 已置位，且 `START` 是最后一次 APB 寄存器写。
- 每个已完成 AXI burst 的 SIZE、INCR 属性、响应、LEN/beat 数、WSTRB、行边界及
  基于 APB 配置得到的行地址/stride。
- 每个 read burst 的 RDATA 依次进入轻量队列，并与后续 write burst 的 WDATA 比较；
  队列为空时写出、数据不符或测试结束残留数据均报错。
- DMA DONE、AR/AW/R/W/B 活动、读写 beat 总数和已完成行数。

现有 interface SVA 继续负责逐周期的 RRESP、BRESP、LAST 和稳定性检查。scoreboard
在 `report_phase` 输出 `DMA_SMOKE_SCOREBOARD FINAL PASS` 或 `FINAL FAIL`，包含 APB
配置写数、AR/AW burst 数、R/W beat 数、B 响应数、完整/缩短 burst 数、行数、数据比较数
和错误数。

上述检查不要求写数据非零，因为当前 AXI slave BFM 的读数据为零。

## 5. 编译与运行

### 5.0 VM 中最常用的两套命令

以下命令对应已验证通过的 VM 目录结构：`/home/jjt/axi/tb`、
`/home/jjt/axi/rtl` 与 `/home/jjt/axi/sim`。

#### 无波形快速运行

在 VM 终端直接执行：

```bash
cd /home/jjt/axi/sim
make build DUMP_WAVE=0 COV=0
make sim DUMP_WAVE=0 COV=0 tc=dma_smoke_test seed=1
```

#### 带 FSDB 波形运行

```bash
cd /home/jjt/axi/sim
make build DUMP_WAVE=1 COV=0
make sim DUMP_WAVE=1 COV=0 tc=dma_smoke_test seed=1
make wave DUMP_WAVE=1 tc=dma_smoke_test seed=1
```

波形文件生成后位于：

```text
/home/jjt/axi/sim/wave/dma_smoke_test_1.fsdb
```

### 5.1 前提

- 从 `apb0719` 目录执行命令。
- 安装支持 UVM 1.2 和 SVA 的 VCS。
- `dma_smoke.f` 使用上一级 `../try/design/rtl/` 中的完整 DMA RTL，其中 `.svp`
  文件为受保护 RTL；应使用支持该保护格式的商业仿真器。

### 5.2 VCS 编译

```powershell
vcs -full64 -sverilog -ntb_opts uvm-1.2 -assert svaext `
    -timescale=1ns/1ps -top dma_tb_top -f dma_smoke.f -o simv
```

若需要波形，可在编译命令中加入环境中已有的 Verdi PLI 参数和：

```text
+define+DUMP_WAVE
```

### 5.3 运行

```powershell
./simv +UVM_TESTNAME=dma_smoke_test +UVM_VERBOSITY=UVM_MEDIUM
```

若定义了 `DUMP_WAVE`，可指定输出文件：

```powershell
./simv +UVM_TESTNAME=dma_smoke_test +WAVE_FILE=wave/dma_smoke.fsdb
```

预期日志包含：

```text
UVM_INFO ... DMA_SMOKE_TEST ... PASS summary: read_bursts=... write_bursts=...
```

并且不应出现 `UVM_ERROR`、AXI assertion error 或 `DMA_TB_TOP` timeout。

## 6. 常见问题

### 6.1 本机 Icarus 无法运行

Icarus 不完整支持本工程使用的 UVM、clocking block、完整 SVA 以及受保护 `.svp`
RTL；这是工具能力限制，不代表 smoke test 的 VCS 编译流程有问题。请使用 VCS、
Questa 或支持对应加密格式的仿真器。

### 6.2 DMA 没有 AXI 事务

检查以下项：

1. APB `DMA_CTRL[0]` 已写为 1。
2. CH0 控制寄存器写入包含 `START` 位。
3. `presetn` 和 `aresetn` 都已经释放。
4. `dma_tb_top` 已使用，而不是原来的仅 CSR `tb_top`。
5. 仿真命令的 top 为 `dma_tb_top`，filelist 为 `dma_smoke.f`。

### 6.3 将来加入 reference model

建议新增独立 memory/reference model：

1. 订阅 AXI monitor 的完成事务。
2. 对 write transaction 按 WSTRB 更新字节存储。
3. 对 read transaction 根据地址产生期望数据，并检查 RDATA。
4. 根据 2D 配置把源地址、目的地址、X/Y size 与 stride 计算为端到端期望结果。

保持 AXI agent 为 slave BFM、reference model 为独立组件，后续替换默认全零读响应时
不会影响 APB agent 或 UVM 拓扑。
