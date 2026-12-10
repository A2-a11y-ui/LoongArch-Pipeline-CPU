# EGO1 G31V 接入与验证

被测 RTL 提交为 `3d42341571d26d8c25a3e5417cd0d2fa3ef4c747`。基线为 PR #52 的 `2c60f8503a65cb09992a509b2565199d34fb872b`，A 候选为 `6c3f8c08f73e6b3e5a111daee5c029bdc3334e22`。接入仅在 `integration/ego1-g31v-performance`。Vivado 和 XSim 均为 2019.1，测试日期为 2026-12-10。

## 取指和 Bank

- PR #52 已启用 EX 前递。G31V 变体保留同样的前递和 Load-use interlock，引入并行分支比较、Valid-only IF/ID Flush 和两槽取指信用控制。原 ISA45 Core 和旧 FPGA Demo 保留。
- EX 在分支解析沿清除旧路径并阻断旧指令交付。Wrapper 的原有 `redirect_q` 和 `redirect_pc_q` 在同一沿采样，下一拍驱动 PC 和 Adapter。Adapter 以队列项和待完成的 Cache lookup 计信用，Redirect 使旧队列无效并排空在途回填。
- 真正的动态板级顶层继续使用正式 A 控制器、V1.1 握手、Bank、Checker 和显示。A 的 V0 ID 为 0、3、…、72，B 的 AND/V0 仍为 75。124 个其余逻辑 ID 返回 unavailable。程序真长与 Cache Line 填充分别处理。[用例表](../../g31v_a25_cases.csv)
- 板上指令镜像是 256×32 位同步 ROM，综合使用 1 个 RAMB18E1。A 的原始机器码和独立 Golden CSV 随提交保存。打包脚本校验长度、填充、WB 索引、分支终点和 ROM 地址，再生成板级目录及 Checker 数据。

## XSim 回归

完整回归用 15 个 XSim snapshot。另有 16 个性能 snapshot 和 2 个 RTL／功能网表引脚 snapshot。下列 FAIL 诊断和 Fault 均有明确的预期结果。各套件实际错误数为 0。[完整回归日志](xsim/sim_summary.csv)

| 验证 | 实际结果 |
| --- | --- |
| 动态 A25 V0 | 25/25，1631 项，WB 70/70，分支 9/9，MDU 4/4，Store 0。每个用例经正式控制器选取、执行并由 Checker 结算。 |
| B25 动态 Wrapper | 3721 项，EX 95/95，对照原 B25 个人 25 类程序与 Golden。WB 66，Store 16，DMEM 请求与响应各 54，预期 Fault 10。 |
| G31V 连续供指 | 739 项，6 次 Load-use、3 次 Reset-Abort，完成 13 个 WB、6 个 Store 和 13 对 DMEM 请求／响应。 |
| 联合顶层 | 317 项，5 次正常 PASS、5 次错误 Golden 拒绝、5 次错误 Bank 拒绝、1 次中止、1 个不可用 Case，24 个 ARM 沿。VCD 记录握手和取指信用状态。 |
| 压力 | 640 项，50 次成功运行、3 次预期超时、2 次注入判错、1 次回填中复位。29 次回填重定向中，28 次正常排空并交付正确目标，另一次在排空时复位。 |
| Bank 和 Checker | Bank 1929 项，遍历 256 个输入、3 个取消阶段、14 次 ROM 读。Checker 53 项，包含遗漏、额外事件、错误参考、终点、Fault 和结果保持。 |
| ISA45 | 原回归 45/45。动态 G31V 对同一程序再核对 RETIRE 77、WB 59、Store 5、Branch 15、MDU 7 和 DMEM 13。 |
| 旧路径 | 原 B25 整机、连续供指、DMEM、宽度单元测试和旧 FPGA Demo Smoke 均通过。 |
| 正式引脚和功能网表 | RTL 与功能网表各检查 1508 项，2191 个完整引脚采样的 SHA-256 一致。使用引脚级逻辑仿真，EGO1 实板验证待做。 [网表比对](netlist/netlist_summary.txt) |

B25 优化版复用原始台架与断言。脚本在运行目录内改接 DUT 和探针路径，原始 B25 Golden 保留。ISA45 原台架和 Golden 也保留。

## 四组程序周期

从释放 CPU 复位后的第一个采样沿计到最后一条指令在 WB 流水级退休的采样沿。退休包含无寄存器写回的分支和 Store。每种配置分别与独立 Golden 比对 507 条退休、339 次 WB、23 次 Store 和 147 次分支事件。

| 程序 | A 静态 ROM G01→G31V | 静态加速 | 正式动态 ROM PR52 取指→G31V | 动态加速 |
| --- | ---: | ---: | ---: | ---: |
| ISA45 | 836 → 662 | 1.263× | 797 → 612 | 1.302× |
| P08 RAW 循环 | 747 → 480 | 1.556× | 810 → 480 | 1.688× |
| P09 数组求和 | 872 → 654 | 1.333× | 735 → 496 | 1.482× |
| P10 混合循环 | 801 → 662 | 1.210× | 823 → 656 | 1.255× |
| **合计** | **3256 → 2458** | **1.325×** | **3165 → 2244** | **1.410×** |

静态数据来自 A 候选的固定 ROM Wrapper，DMEM 读写延迟为 8/11，复现了 A 的 3256→2458。动态测试使用正式 `pipeline_cpu_fpga_banked` 和板级默认 DMEM 延迟 4/5，由同一 ROM、Bank 偏移与程序窗口给两种取指配置供指。PR52 取指配置使用其单槽 Adapter、Core 和 Redirect 契约。基准程序的四个镜像用于测试台架，正式 Case 表仍为上述 26 项。动态 `program_done` 口径总计为 3237→2316 周期，含 Wrapper 排空开销。[静态数据](performance/static/summary.csv) · [动态数据](performance/dynamic/summary.csv)

## 100 MHz 实现

顶层为 `ego1_b_top`，器件为 XC7A35T-CSG324-1，`USE_MOCK_A=0`。

| 配置 | WNS / TNS (ns) | WHS (ns) | LUT | FF | BRAM18 | DSP | Bitstream |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| PR #52 Default | +0.108 / 0.000 | +0.037 | 3887 | 3027 | 0 | 0 | [基线记录](../integration/default/timing_post_route.rpt) |
| PR #52 Explore | +0.052 / 0.000 | +0.032 | 3890 | 3027 | 0 | 0 | [基线记录](../integration/explore/timing_post_route.rpt) |
| G31V Default | −0.094 / −1.964 | +0.052 | 4066 | 3048 | 1 | 0 | 时序门限未通过 |
| G31V Explore | +0.055 / 0.000 | +0.052 | 4065 | 3048 | 1 | 0 | 已生成 |
| G31V Retiming | +0.093 / 0.000 | +0.027 | 4062 | 3303 | 1 | 0 | 已生成 |

Default 的最差路径从 Core 的 WB 有效位到 Wrapper 的 Redirect 目标寄存器，路径延迟 9.982 ns，其中布线占 7.658 ns。Default 布线后另有两项 BUFG 串接警告。Explore 的最差 setup 路径在 Checker 的 Golden ID 至首个错误记录之间。Explore 用于首轮 G31V 实板交叉验证，其 setup 与 hold 裕量接近。Explore 和 Retiming 的布线后及 Bitstream DRC 均为 0，CDC 各有 7 项双级同步器的 CDC-3 Info，引脚审计各通过 48 个端口。[Default](default/timing_post_route.rpt) · [Explore](explore/timing_post_route.rpt) · [Retiming](retiming/timing_post_route.rpt)

Bitstream 各 2,192,118 字节。在同次 Vivado 的隔离运行目录中保留原件、DCP 和全量报告。仓库记录实际路径、SHA-256 和报告，归档文本统一编码和行尾。早期 Default/Explore 报告的 `git_head.txt` 记录当时已签出的 PR #52。其 `sources.csv` 的综合输入、XDC 和 Tcl 与上述被测 RTL 提交逐项核对一致，随后更新的 `run.ps1` 增加了 B25 台架适配。最终 XSim 回归及动态性能数据从被测 RTL 提交复跑。[Bitstream 清单](bitstreams.csv)

## 复跑

从本分支根目录执行。静态比较的 `-Candidate` 指向上述 A 候选的干净 checkout。

```powershell
python scripts/ego1_b/pack_g31v.py --check
.\scripts\ego1_b\run.ps1 -Mode Sim -Waveform
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\measure_g31v.ps1 -Mode Static -Candidate 'C:/path/to/A-candidate'
.\scripts\ego1_b\measure_g31v.ps1 -Mode Dynamic
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Retiming -Bitstream
```

## 实板待验证

通过 Hardware Manager 下载 Explore Bitstream。核对 SW7、S0–S4、S6、LED 和八位数码管极性及位序。运行 A ID 0、A 的分支与 MDU 用例、B ID 75、A→B→A、同 ID 重跑与 unavailable，观察结果 ID、实际／期望页和中止后的恢复。PR #52 保持独立，可先用于 EGO1 基础版验收。
