# EGO1 G31V B25 全量用例实测

被测源码为 `57605ee8169791efed5e3fa8ff30cfd7686b709e`。基线为 PR #54 的 `787ab5b140e8f9ee3cbe45ee945545d1b986aca0`。Vivado/XSim 2019.1，2026-12-10。综合与实现输入的 SHA-256 与上述源码核对一致。B25 两套快照在该源码提交上复跑，其他相关回归使用同一版 RTL 和各自的最终台架。

## 用例和 Golden

- B 的 V0、V1、V2 各 25 项，ID 75–149 连续可用。A 的 25 个 V0 保持可选，A 的 V1/V2 返回 unavailable。1024 字指令 ROM 的分配范围截至物理字 783，前 284 个字与 PR #54 完全一致。每个 Bank 仍按四字对齐，每次取指只允许本 Bank 的真实程序窗口及末行回填填充。
- V1 覆盖零/全掩码、最高符号位、移位量 0 和 31、有符号立即数两端、32 位算术回绕、无符号 MDU 边界、分支比较，以及最后一个合法 DMEM 位置、错位／越界和窄写邻字节。八个访存 V1 各有两次预期 DMEM Fault，并自然排空到准确终点。Checker 逐项核对 Fault 的 Load/Store 分类、PC、完整地址和数量，同时校验故障指令的 WB／Store 副作用被屏蔽。
- V2 使用真实数据依赖、连续写回、Load→ALU、Load→Store 相关、MDU 串行运算和跨 Cache Line 取指。除 BEQ 外的 24 项均观测到 Load-use 气泡，25 项均观测到真实前递和至少两条 Cache Line。BEQ/V2 检查前向与后向分支、正在回填时重定向、第一条目标指令及错误路径 Store 未提交。DIV.WU/V2 另覆盖在途复位和恢复重跑。
- 独立参考按汇编操作数解释结果，生成 EX、WB、Store、分支、DMEM 和 Fault 轨迹。对照包含有效地址、小端字节读写和最后完成位置。既有 A/B V0 固定参考和程序保持原值。[B V1/V2 目录](../../../personal_b/v12/cases.csv) · [逐事件参考](../../../personal_b/v12/events.txt) · [LoongArch Volume 1](https://loongson.github.io/LoongArch-Documentation/LoongArch-Vol1-EN.html)

## XSim 2019.1

最终验收包含 11 项相关 RTL 回归与 2 项 RTL／功能网表引脚仿真，各项均通过。回归与 B25 的最终复跑分开归档。

| 验证 | 实测结果 |
| --- | --- |
| B25 V0 | 25/25，6365 项检查，0 错误。 |
| B25 V1/V2 | V1 25/25、V2 25/25，合计 19733 项检查，0 错误。51 次正常运行包含 BEQ/V2 恢复复跑，核对 EX 451、WB 346、Store 70、分支 14、DMEM 150 对、MDU 15 和预期 Fault 16。 |
| B25 定向负例 | 50 次坏 WB Golden、1 次错 Bank、1 次故障地址篡改、1 次故障事件遗漏均被拒绝。最后一个 Fault 被漏采时，Checker 报告实际 1、期望 2。 |
| A25 V0 | 25/25，1631 项检查，0 错误。 |
| Bank、Checker、联合与压力 | 分别为 2044、53、317、640 项检查。Bank 的 256 项枚举含 100 可用、50 不可用、106 非法。A→B→A、同 ID 重跑、请求取消、错误注入、回填中 Redirect 和 Reset-Abort 通过。 |
| ISA45 与冻结 B25 | ISA45 45/45。冻结 B25 FPGA 用例 3721 项，EX 95/95，WB 66、Store 16、DMEM 54 对、预期 Fault 10。连续供指 739 项，包含 6 次 Load-use 和 3 次复位中止。 |
| 引脚及网表 | RTL 和功能网表各 2504 项检查，3474 个完整引脚采样 SHA-256 一致。引脚仿真从 ID 147 通过 S3 进入 ID 149 并显示 `0000000D`。 |

[B25 最终汇总](xsim/b25_summary.csv) · [其余回归汇总](xsim/regression_summary.csv) · [联合波形](xsim/joint.vcd) · [网表比对](netlist/netlist_summary.txt)

## 100 MHz Implementation

顶层 `ego1_b_top`，器件 `xc7a35tcsg324-1`，正式 A 控制器。

| 镜像 | WNS（ns） | TNS（ns） | WHS（ns） | LUT | FF | RAMB18 | RAMB36 | DSP | Bitstream |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| PR #54 Explore，50 项 | +0.211 | 0.000 | +0.049 | 4315 | 3144 | 4 | 0 | 0 | [冻结参考](../b25_v0/README.md) |
| 本轮 Explore，100 项 | +0.131 | 0.000 | +0.043 | 4067 | 3141 | 6 | 1 | 0 | 已生成 |
| 本轮 Retiming，100 项 | +0.090 | 0.000 | +0.024 | 4061 | 3365 | 6 | 1 | 0 | 已生成 |

Explore 的 4 个 BRAM Tile 包含 1 个 RAMB36E1 指令 ROM、3 个 RAMB18E1 Bank 元数据 ROM、2 个 RAMB18E1 WB Golden 与 1 个 RAMB18E1 Store Golden。分支和 Fault 参考使用小型查找表。布线后静态时序的 setup、hold、脉宽违例数为 0。两种策略的布线后 DRC、Bitstream DRC 均为 0。CDC 各识别 7 个双级同步器，引脚审计各核对 48 个端口。两份镜像通过本机 SHA-256 和器件头检查，现场验证待做。[BRAM 原语审计](explore/bram_cells.txt) · [Explore 时序](explore/timing_post_route.rpt) · [Retiming 时序](retiming/timing_post_route.rpt) · [Bitstream 清单](bitstreams.csv)

## 复跑和观测

```powershell
python -B scripts/ego1_b/pack_g31v.py --check
.\scripts\ego1_b\run.ps1 -Mode Sim -Only bank,checker,joint,stress,pins,a25_g31v,b25_v0,b25_v12,isa45,personal_b25_g31v,subword_stream_g31v -Waveform
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Retiming -Bitstream
```

Vivado 全量日志、DCP 和镜像留在各自隔离的 build 目录。归档报告统一文本行尾。实板后续使用独立调试构建采集最后退休周期及完整 RUN 周期，正式接口保持原有显示与 V1.1 定义。[退休周期观测方案](../../BOARD_PERFORMANCE.md)
