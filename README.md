# DMA0802

二维 DMA RTL 与 SystemVerilog UVM 验证工程。通过 APB 配置 DMA，使用 AXI 执行数据搬运。验证环境包含寄存器模型、参考模型、记分板、协议检查和功能覆盖率。

- `rtl/` 存放 DMA RTL。
- `tb/` 存放 UVM 验证环境、测试用例和编译文件列表。
- `sim/` 存放 VCS 仿真入口、回归脚本和覆盖率配置。

## 运行冒烟测试

在安装了 Synopsys VCS 和 GNU Make 的 Linux 环境中，从仓库根目录运行。将 `VCS` 的值替换成实际的 VCS 路径。

```sh
make -C sim smoke VCS=/path/to/vcs tc=dma_smoke_test seed=1 DUMP_WAVE=0
```

编译清单为 `tb/dma_smoke.f`，仿真日志位于 `sim/log/`。编译启用 UVM 1.2。启用 FSDB 波形时还需要配置 `VERDI_HOME`。

验证背景和结果见 [DMA AXI 冒烟指南](DMA_AXI_SMOKE_GUIDE.md) 和 [M7 代码覆盖率报告](sim/M7_Code_Coverage_Phase_A_Report.md)。
