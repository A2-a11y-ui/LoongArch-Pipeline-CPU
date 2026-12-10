# EGO1 G31V 50 项 V0 实测

被测源码提交为 `8656cd563a05b4a87bcb175924c7aa6a97b0f424`。Vivado 2019.1（Build 2552052），2026-12-10。目标 `xc7a35tcsg324-1`，顶层 `ego1_b_top`，正式 A 控制器，100 MHz。实现和功能网表的综合输入 SHA-256 已与该源码复核。XSim 输入中 A25 目录的 CRLF/LF 差异对应同一个 Git 文件内容。

## 用例和隔离

A 的 25 个 V0 和 B 的 AND/V0 保持原有指令和 Golden。新增 B ID 78、81、…、147 按 V1.1 顺序从冻结 B25 ROM 和事件参考中提取。ANDI/XORI 将已验证的立即数运算换接学号源寄存器，使用独立整数运算生成对应的期望值。已归档的原 B25 程序和 Golden 保留。[B 用例目录](../../../personal_b/v0/cases.csv) · [选段来源](../../../personal_b/v0/case_sources.csv) · [逐事件参考](../../../personal_b/v0/events.txt)

- ROM 用 512×32 位，四字对齐后占用物理地址范围 0–283，包含对齐填充和旧版保留间隔。镜像边界、末行补齐和物理高位分别核对。100 个 V1/V2 逻辑 ID 仍可选并返回 unavailable。
- 各用例先写入自己的完整数据字，再进行窄写或读取。生成器重放独立的内存事件，检查地址、对齐、字节修改和符号扩展。XSim 在不清空 DMEM 的条件下连续执行这些用例。ID 126 的邻接字节通过 LD.W 核对为 `78A78B01`，ID 129 核对为 `01718B00`。
- Checker 并行采样事件和相应参考，并在下一拍比较完整 WB、Store、分支方向与目标。参考索引用每个流的下一索引，连续事件仍逐项匹配。XSim 另对照 B 的 EX PC/机器码、分支 PC、DMEM 请求/响应和目标指令的执行次数。

## XSim 2019.1

10 项相关回归和 2 项引脚级仿真均通过，错误数为 0。[仿真汇总](xsim/sim_summary.csv) · [联合波形](xsim/joint.vcd) · [网表比对](netlist/netlist_summary.txt)

| 验证 | 实际检查 |
| --- | --- |
| A25 V0 | 25/25，1631 项，WB 70/70、分支 9/9、MDU 4/4。 |
| B25 V0 | 25/25，6365 项。新增用例与一轮 ID 147 恢复复跑共核对 EX 104、WB 86、Store 14、分支 4、DMEM 22 对、MDU 3。24 项错误 Golden 及 1 项错 Bank 均被拒绝。另测 ST.H 接受请求后复位，旧 Store 保留，未完成的写入取消。 |
| Bank、Checker | Bank 1981 项，遍历 256 个 ID，包含 50 可用、100 不可用、106 非法。另查物理地址 511、越界和错位拒绝。Checker 定向 53 项。 |
| 联合、压力 | 联合 317 项，覆盖 A→B→A、重跑、错误 Bank/Golden、Reset-Abort 及保持结果。压力 640 项，50 次成功运行，29 次回填 Redirect，其中 28 次正常排空并交付目标，1 次排空中复位。 |
| ISA45、冻结 B25 | ISA45 45/45。B25 动态路径 3721 项，EX 95/95、WB 66、Store 16、DMEM 54/54、预期 Fault 10。G31V 连续供指 739 项，6 次 Load-use 和 3 次 Reset-Abort。 |
| RTL 与功能网表引脚 | 各 2006 项，包含从 B ID 75 通过 S0 环回到使用 ROM 高半区的 ID 147。2824 个 LED/段线/位选完整采样逐字节一致。 |

## 100 MHz Implementation

| 镜像 | WNS（ns） | TNS（ns） | WHS（ns） | LUT | FF | BRAM18 | DSP | Bitstream |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| PR #53 Explore，26 项 | +0.055 | 0.000 | +0.052 | 4065 | 3048 | 1 | 0 | [冻结参考](../g31v/README.md) |
| 扩充版 Explore，50 项 | +0.211 | 0.000 | +0.049 | 4315 | 3144 | 4 | 0 | 已生成 |
| 扩充版 Retiming，50 项 | +0.086 | 0.000 | +0.042 | 4324 | 3265 | 4 | 0 | 已生成 |

50 项版的 4 个 RAMB18E1 包含 1 个指令 ROM 和 3 个 Bank 元数据 ROM，共占 2 个 BRAM Tile。与 PR #53 Explore 相比，Explore 增加 250 LUT、96 FF 和 3 个 RAMB18E1。两种实现的布线后和 Bitstream DRC 均为 0，CDC 均识别出 7 个已标记 ASYNC_REG 的同步器，引脚核对均通过 48 端口。选择本轮 Explore 作为现场候选。[Explore 时序](explore/timing_post_route.rpt) · [Retiming 时序](retiming/timing_post_route.rpt) · [镜像路径与 SHA-256](bitstreams.csv)

## 复现

```powershell
python -B scripts/ego1_b/pack_g31v.py --check
.\scripts\ego1_b\run.ps1 -Mode Sim -Only bank,checker,joint,stress,pins,a25_g31v,b25_v0,isa45,personal_b25_g31v,subword_stream_g31v -Waveform
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Retiming -Bitstream
```

Vivado 产物保留在隔离 build 目录。归档报告统一文本编码和行尾。本机 JTAG 只读查询发现 0 个目标，现场下载和物理按键、显示验收待做。[JTAG 验收手册](../../JTAG_ACCEPTANCE.md) · [JTAG 查询](jtag_discovery.txt)
