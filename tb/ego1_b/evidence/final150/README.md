# EGO1 ISA45 150 项动态验收

在 Vivado/XSim 2019.1（Build 2552052）中使用正式 A 控制器、动态 ROM、G31V CPU 和 FPGA Checker。A、B 各 75/75，每人三种变体各 25/25。逐用例记录包含实际 Checker 判定、退休、WB、Store、Branch、MDU 和 GPR 校验数量。[150 项实测记录](cases.csv) · [逐字段覆盖](coverage.md)

## XSim

| 测试 | 结果 | 断言检查 | Golden 检查 | 错误 |
| --- | --- | ---: | ---: | ---: |
| A V0/V1/V2 | 75/75；4 项负例被拒绝 | 13,182 | 3,509 | 0 |
| B V0 | 25/25 | 7,453 | 1,138 | 0 |
| B V1/V2 | 50/50；16 次预期 Fault | 22,275 | 3,206 | 0 |
| Bank | 150 个可用 ID、106 个非法 ID、3 个取消点 | 2,257 | — | 0 |
| Checker | 8 个结算结果 | 53 | — | 0 |
| 物理顶层联合 | A→B→A、同 ID 重跑、错 Golden、错 Bank、不可用响应和 Reset-Abort | 317 | — | 0 |
| 压力 | 50 次成功、29 次回填中 Redirect、3 种超时 | 640 | — | 0 |
| 顶层引脚 | 8 次结果，包括 A V1、B V2 和高位物理地址的 A V2 | 3,499 | — | 0 |
| ISA45 原 Wrapper 与 G31V | 各 45/45；各 WB 59/59、Store 5/5、Branch 15/15 | 见各日志 | — | 0 |
| B25 G31V 原整机 | WB 66/66、Store 16/16、Fault 10 | 3,721 | — | 0 |
| 窄访存 G31V 流测试 | WB 13/13、Store 6/6、Abort 3 次 | 739 | — | 0 |
| 旧 FPGA Demo Smoke | WB 23/23、Store 2/2、MDU 15/15 | 见日志 | — | 0 |

上述为 13 个功能回归配置。三个全量用例台架在每个成功 ID 的首次运行共执行 7,853 项 Golden 比较。一次事件元组或一次 GPR 比较计作一项；故障注入、重复运行和基准对照组另计。全部 150 项实测共观察到 900 个退休槽、745 次 WB、54 次 Branch、34 次 MDU Result、86 次 Store、4,800 个最终 GPR 比较。B 的 16 次预期 Fault 计入预期事件。A 的四类负例为第二条 Branch 的错误 PC、第二次 MDU Start 的错误操作数、第二次 MDU Result 的错误数据和遗漏一个退休事件。[XSim 汇总](xsim/sim_summary.csv) · [A75 日志](xsim/a75_g31v.sim.txt) · [B V0 日志](xsim/b25_v0.sim.txt) · [B V1/V2 日志](xsim/b25_v12.sim.txt)

综合网表引脚对照使用缩短的消抖和扫描参数，在 RTL 和功能网表中施加相同物理引脚刺激并比较每个采样沿。默认和 Retiming 两种综合策略各执行两次 XSim，每组 4,663 行轨迹逐字节相同。联合 XSim 的波形保存在对应本地运行目录的 `joint.vcd`。[默认网表对照](netlist/netlist_summary.txt) · [Retiming 网表对照](netlist_retiming/netlist_summary.txt)

## 存储和 100 MHz 实现

程序镜像为 2048×32，分配地址范围 0–1123，其中 340 字用于新增 A V1/V2。各 Bank 按四字对齐，回填可读各自合法填充，Core 的 ProgramWords 窗口限定可执行指令。Golden 表为 WB 745/1024×45、Store 86/128×50、Branch 54/64×18、Fault 16/16×43、MDU 16/16×107，其中斜线左侧为占用条数。两版路由均将程序 ROM 映射为 2 个 RAMB36，WB 为 1 个 RAMB36 和 1 个 RAMB18，Store 为 1 个 RAMB18，Case 目录为 4 个 RAMB18。Branch、Fault、MDU 参考使用逻辑资源。[Explore BRAM 位置](explore/bram_cells.csv) · [Retiming BRAM 位置](retiming/bram_cells.csv)

| 策略 | WNS / TNS（ns） | WHS / THS（ns） | LUT / FF | RAMB18 / RAMB36 / DSP |
| --- | ---: | ---: | ---: | ---: |
| Explore | +0.043 / 0.000 | +0.025 / 0.000 | 4328 / 3353 | 6 / 3 / 0 |
| Retiming | +0.294 / 0.000 | +0.024 / 0.000 | 4334 / 3749 | 6 / 3 / 0 |

两种策略均完成布线和 Bitstream。XC7A35T-CSG324-1 的 48 个引脚全部匹配 XDC 和 LVCMOS33，时钟周期为 10 ns。两版 DRC 和 Bitstream DRC 均为 0，CDC 各有 7 条已同步外部输入的 CDC-3 Info。Retiming 增加了 setup 余量，最短 hold 余量为 24 ps。各镜像为 2,192,118 字节，文件位置与 SHA-256 见清单。[Explore 报告](explore/timing_post_route.rpt) · [Retiming 报告](retiming/timing_post_route.rpt) · [Bitstream 清单](bitstreams.csv)

## 性能

25 个 A V2 在同一动态 ROM 和独立参考下比较 PR #52 取指 datapath 与 G31V。逐条核对相同的退休 PC、EX 机器码、WB、Branch、MDU 和最终 GPR。实际最后退休总周期为 **1,575 → 1,221**，约 **1.290×**。同批正式控制器的 G31V `run_cycles` 总计 **1,671**，包括终点排空。A 交接包的静态测试记录为 1,563 → 1,221，动态基线的 12 周期差出现在 9 个含分支的用例。[逐用例动态性能](a_v2_dynamic_cycles.csv) · [A 静态证据](../../../personal_a/handoff_75/configurations.csv)

旧四负载以相同输入复跑两个动态 Wrapper，各有 4 个 XSim 配置通过。最后退休总周期为 **3,165 → 2,244**。其中 ISA45 为 797 → 612，RAW loop 为 810 → 480，array sum 为 735 → 496，mixed loop 为 823 → 656。[四负载比较](performance/comparison.csv) · [原始基准结果](performance/summary.csv)

## 复跑与实体板验收

```powershell
python -B scripts/ego1_b/pack_g31v.py --check
.\scripts\ego1_b\run.ps1 -Mode Sim -Only bank,checker,joint,stress,pins,a75_g31v,b25_v0,b25_v12,isa45,isa45_g31v,personal_b25_g31v,subword_stream_g31v,smoke -Waveform
python -B scripts/ego1_b/summarize_150.py <XSim运行目录> <结果输出目录>
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Netlist -Strategy Retiming
.\scripts\ego1_b\measure_g31v.ps1 -Mode Dynamic
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Retiming -Bitstream
```

实体板尚待验收。JTAG 首轮使用 Retiming，下载前核验镜像 SHA-256 并确认器件。核对 S6 复位、SW7 和 S0–S4 导航、同 ID 重跑、切换待选 ID 后的结果保持、LED 与 8 位数码管位序。先抽测 A ID 29 多分支、A ID 59 多 MDU、A ID 74 高位 ROM、B ID 75 窄写读回、B ID 106 预期 Fault 和 B ID 149 Redirect，再按逐用例表完成现场记录。板上性能对照按退休周期观测说明实施。[JTAG 操作](../../JTAG_ACCEPTANCE.md) · [板级性能观测](../../BOARD_PERFORMANCE.md)

各报告旁的 `sources.csv` 记录实际执行时的文件哈希。最终 RTL 和镜像数据与两版布线、功能网表使用的输入一致。测试驱动后续登记了 G31V ISA45 台架和 Retiming 网表策略，G31V ISA45 的来源单独归档。[ISA45 G31V 来源](xsim/isa45_g31v/sources.csv)
