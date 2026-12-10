# EGO1 正式 A/B 联合验证

2026-12-10 使用 Vivado/XSim 2019.1 Build 2552052，器件 XC7A35T-CSG324-1。ISA45 基线为 `8fa41f2839dfdd802918ad904173afca2d3dcd78`。A 取 PR #51 的 `1d32e5eeab66f3fbd1545ccb3e4e0434b9cfec62`，B 取 PR #50 的最新 `608cec0dc2171a0c7d21aedfadefc9e65df3473a`。

生产顶层 `ego1_b_top` 使用 `USE_MOCK_A=0`、`TEST_INJECT=0`。正式 RTL 提交为 `6e62c46804b4f27be057e8a1a8709e95c9987b6f`。波形脚本及 ARM 每拍断言提交为 `45b831674afcb5a3924467deefe12e0267d664bb`。各日志旁保留了实际输入 SHA-256。两次实现和网表使用相同正式 RTL。

## XSim

本轮归档 **18 次 XSim 通过**。包括 12 项集成回归、4 项 A 侧模块和控制链验证，以及 RTL 与综合后功能网表各一次引脚验证。完整批次的第一次 `joint` 启动遇到 XSim 2019.1 对 Windows Tcl 批处理路径的转义问题。脚本改为从运行目录加载后复跑通过，最后为 24 个 ARM 复位沿逐拍增加断言。[最终结果索引](xsim/validation_summary.csv) · [首次批次](xsim/initial-suite-summary.csv) · [最终波形](xsim/joint.vcd)

| 用例 | 实际结果 |
| --- | --- |
| [Bank / ROM](xsim/bank.sim.txt) | 1905 项，错误 0。两例可用，覆盖 148 个未实现 ID、106 个非法 ID、三种取消时点 |
| [Checker](xsim/checker.sim.txt) | 53 项，错误 0。八种判定，包括提前结算请求周围的 WB、缺失或额外事件及错误终点 |
| [正式 A/B 联合顶层](xsim/joint.sim.txt) | 315 项，错误 0。五次正常 PASS，错 Golden 与错 Bank 各拒绝五次，覆盖一次不可用和一次 Store 中止 |
| [正式 A/B 事务压测](xsim/stress.sim.txt) | 864 项，错误 0。50 次 PASS、3 个预期超时、2 个预期 Checker FAIL、1 次回填中止。29 次重定向命中回填，28 次完成排空并交付目标 |
| [板级引脚 RTL](xsim/pins.sim.txt) | 1508 项，错误 0 |
| [A 正式 ADD.W](xsim/a_addw.sim.txt) | FETCH 3/3，WB 3/3，Store 0/0，`r5=000001D5`，错误 0 |
| [A 按键](xsim/a-button.sim.txt)、[人员选择](xsim/a-owner.sim.txt)、[六状态协议](xsim/a-controller.sim.txt)、[端到端](xsim/a-e2e.sim.txt) | 分别 23、302、259、1213 项，错误均为 0 |
| [RTL 与综合后网表](xsim/netlist-summary.txt) | 两边各 1508 项，错误 0，2237 拍对照轨迹完全相同 |

联合顶层逐字读入 PR #51 的 A 正式 ROM 和独立 Golden，确认 `1000/1004/1008` 三次取指和三次写回，终点为 `100C`。B 用例实际提交全字写和字节写，随后读得 `78A70101` 与 `01`。波形包含 A→B→A、同 ID 重跑、请求归零、ARM、Checker 单脉冲和新鲜 verdict。重定向屏蔽旧行响应，排空后从正确目标恢复取指。

## 原功能回归

| 用例 | 实测覆盖 | 错误 |
| --- | --- | ---: |
| [ISA45](xsim/isa45.sim.txt) | 45/45 指令，WB 59/59，Store 5/5，分支 15/15 | 0 |
| [B25 个人整机](xsim/personal_b25.sim.txt) | 4864 项，EX 95/95，WB 66，Store 16，10 项预期 Fault | 0 |
| [B25 连续供指](xsim/subword_stream.sim.txt) | 739 项，3 次 Reset-Abort 和 6 次 Load-use | 0 |
| [B25 访存位宽](xsim/width_unit.sim.txt) | 353 项 | 0 |
| [多周期 DMEM](xsim/dmem_latency.sim.txt) | 104 项 | 0 |
| [旧 FPGA Demo Smoke](xsim/smoke.sim.txt) | WB 23/23，Store 2/2，DMEM 4/4 | 0 |

## 100 MHz 实现与 Bitstream

| 策略 | WNS (ns) | TNS (ns) | WHS (ns) | LUT | FF | BRAM Tile | DSP |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Default | +0.108 | 0.000 | +0.037 | 3887 | 3027 | 0 | 0 |
| Explore | +0.052 | 0.000 | +0.032 | 3890 | 3027 | 0 | 0 |

两种策略在同一个 10 ns 约束下完成布线并生成 bitstream。布线及 Bitgen DRC 违例均为 0，均核验了 48 个 LVCMOS33 引脚。CDC 报告识别 7 组两级同步器，其中按钮和拨码的首级触发器均位于 `g_real_a`。时序报告中未约束内部端点为 0。两份 `.bit` 各 2,192,118 字节。[Default 时序](default/timing_post_route.rpt) · [Explore 时序](explore/timing_post_route.rpt) · [Bitstream 路径及 SHA-256](bitstreams.csv)

## 复现与实板步骤

```powershell
.\scripts\ego1_b\run.ps1 -Mode Sim -Waveform
.\tb\ego1_a\run_stage4.ps1 -Repo (Get-Location).Path -VivadoBin 'D:/Xilinx/Vivado/2019.1/bin' -EvidenceRoot (Join-Path (Get-Location).Path 'build/ego1_b')
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Default -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
```

原始命令日志、编译与展开日志、DCP、波形和 bitstream 位于 checkout 的 `build/ego1_b/` 对应运行目录。独立 A 侧测试使用其原有台架。引脚功能网表和 RTL 对照使用短整形及扫描参数。正式生产 bitstream 使用顶层默认参数。

实板应先通过 JTAG 核对器件并加载 Default 产物，再验证 S6 复位、SW7 A→B→A、S2 同 ID 重跑、S3 不可用及 S4 结果切页。现场记录按键消抖、数码管位序和 LED 的 PASS/FAIL 对应关系。
