# EGO1 B 侧实跑记录

2026-12-09，Vivado/XSim 2019.1 (win64)，Build 2552052。基线为 `8fa41f2839dfdd802918ad904173afca2d3dcd78`，被测源码提交为 `60f9a03b74133a0a1f687ef031e2fd1a427492dd`。使用 Mock A 和临时 ID 0。

## XSim

9 项全部通过。两个可用用例在 5 次正常 CPU 执行中全部通过。两种注入各完成 5 次实际 CPU 执行，Checker 每次返回 FAIL。不可用用例和故障注入使用各自的预期结果进入测试断言。[XSim 原始运行日志与汇总](xsim/sim_summary.csv)

| 测试 | 实际检查与覆盖 | 错误 |
| --- | --- | ---: |
| [Bank 和 ROM](xsim/bank.sim.txt) | 1902 检查。2 个可用、148 个未烧录和 106 个非法 ID。3 个取消阶段、13 次 ROM 访问 | 0 |
| [Checker](xsim/checker.sim.txt) | 53 检查，8 个判定。覆盖缺失 WB、额外 WB/Store、错误终点、Fault、finish 同拍/之后和中止隔离 | 0 |
| [板级顶层联合仿真](xsim/joint.sim.txt) | 252 检查。A→B→A、同 ID 重跑、1 次 Store 事务中止、1 次不可用、结算保持、数码管扫描。5 次正常 PASS、5 次错 Golden 拒绝、5 次错 Bank 拒绝 | 0 |
| [ISA45](xsim/isa45.sim.txt) | 45/45 指令，59/59 WB、5/5 Store、15/15 分支 | 0 |
| [B25 个人整机](xsim/personal_b25.sim.txt) | 4864 检查，95/95 EX、66 WB、16 Store，10 个预期 Fault | 0 |
| [B25 连续供指](xsim/subword_stream.sim.txt) | 739 检查，3 次 Reset-Abort、6 次 Load-use | 0 |
| [B25 位宽单元](xsim/width_unit.sim.txt) | 353 检查 | 0 |
| [多周期 DMEM](xsim/dmem_latency.sim.txt) | 104 检查 | 0 |
| [旧 FPGA Demo Smoke](xsim/smoke.sim.txt) | 23/23 WB、2/2 Store、4/4 DMEM | 0 |

Mock A 联合仿真中，临时 A 用例 RUN 为 68 周期，B AND/V0 为 129 周期。仿真使用缩短的输入整形时间。原始输出位于 `build/ego1_b/20261209_173030_734_Sim_Default/`，归档日志统一用 UTF-8 并去除行尾空白。[XSim 输入 SHA-256](xsim/sources.csv)

## 综合与实现

`ego1_b_top`，XC7A35T-CSG324-1，`USE_MOCK_A=1`、`TEST_INJECT=0`，100 MHz。默认布局布线后的物理优化达到 **WNS +0.009 ns、TNS 0.000 ns、WHS +0.037 ns、THS 0.000 ns**，setup 和 hold 各 0 个违例端点。[布线后时序](implementation/timing_post_route.rpt)

| 阶段 | LUT | FF | BRAM Tile | DSP |
| --- | ---: | ---: | ---: | ---: |
| 综合 | 3755 | 3025 | 0 | 0 |
| 布线后 | 3763 | 2987 | 0 | 0 |

布线后 LUT 中，3591 个用于逻辑，172 个用于分布式存储，占用 48 个 IOB。[综合资源](implementation/utilization_synth.rpt) · [布线后资源](implementation/utilization_post_route.rpt)

DRC 0 项违例，CDC 识别出 7 组深度为 2 的 ASYNC_REG 同步器，均是物理按键、SW7、复位输入。时序检查无未约束内部端点。[DRC](implementation/drc_post_route.rpt) · [CDC](implementation/cdc_post_route.rpt)

综合阶段 50 条为裁剪无用的子模块端口位或指令字段，另有 1 条 Bank FSM 内部寄存器裁剪。路由器在最终物理优化之前报过 1 条估计时序 warning，最终时序以布线后报告为准。在被测提交上用默认脚本独立复跑，得到了相同的余量和资源占用。本次归档取自该复跑，原始报告、完整实现日志及 DCP 位于 `build/ego1_b/20261209_173500_432_Implementation_Default/`。[实现日志摘录](implementation/console_excerpt.txt) · [实现输入 SHA-256](implementation/sources.csv)

可选 `-Strategy Retiming` 也通过 100 MHz，WNS +0.050 ns、TNS 0.000 ns、WHS +0.052 ns、THS 0.000 ns，布线后 3832 LUT、3544 FF、0 BRAM、0 DSP。原始日志和报告在 `build/ego1_b/20261209_172950_389_Implementation_Retiming/`。[Retiming 实跑摘要](implementation/retiming_summary.txt)

已通过的时序对应 Mock A，setup 余量为 9 ps。正式 A 接入并替换临时 ID 0 后需复跑联合 XSim、综合和实现。本轮没有 EGO1 实板验收数据。
