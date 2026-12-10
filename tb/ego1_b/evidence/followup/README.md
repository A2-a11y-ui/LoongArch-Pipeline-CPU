# EGO1 B 侧复审与板级产物

使用 Vivado/XSim 2019.1 Build 2552052，器件 XC7A35T-CSG324-1。复审起点为 PR #50 的 `e3fa29216e48d1c011010cb11a6c564b251de958`，RTL 与测试提交为 `4667f9200a0e194f4e4eb168bbca7f3576c155b9`。各运行目录的输入清单保留实际文件 SHA-256。各组实跑的 RTL、XDC 和对应台架文件均与此提交一致。最初的 XSim 和 Default 实现开始后，PowerShell 入口增加了压测和网表模式，原有调用参数保持一致。

## RTL 复审

- Case Bank 以采样到的请求电平为界。取消优先于提交元数据，已锁存 Bank 在下一次可用握手前保持。同 ID 第二次请求只能经由新的 LOOKUP、准备及响应序列。系统复位清空事务和 Bank 有效位。
- ARM 清空 Checker 的旧计数并冻结本轮 Golden。结算需要采样事件和输入事件都已排空，发布边沿仍拒绝新的 raw 事件。CPU 复位保留已发布结果，系统复位清除结果。运行中止撤销未发布结算。
- 观察到旧像素在 `result_valid` 失效后还能留到数据页扫描帧结束。现在失效帧立即关闭位选，等新帧装载后恢复显示。用同一引脚台架替换回旧 Display RTL 会触发 5 项断言错误，涵盖重跑忙态仍显示旧值和不可用结果显示旧数据。[修复前负对照](xsim/display-before.sim.txt)
- Wrapper 在 Core 解析分支的边沿阻断 IF 握手，在后一拍向 PC 和 Adapter 交付寄存的重定向。这将 Core 分支计算与外围 PC 更新拆开。原 Cache 的 DRAIN 继续完成回填，不交付旧响应。ROM 地址按 Cache Line 计算 Bank 偏移，保留组内字索引。V1.1 接口和稳定 Core、I-Cache、DMEM RTL 沿用原定义。

## XSim 结果

| 测试 | 实际检查数 | 结果 |
| --- | ---: | --- |
| [Bank/ROM](xsim/bank.sim.txt) | 1902 | PASS，错误 0 |
| [Checker](xsim/checker.sim.txt) | 53 | PASS，错误 0 |
| [原顶层联合台架](xsim/joint.sim.txt) | 252 | PASS，错误 0 |
| [真实 CPU 事务及回填压测](xsim/stress.sim.txt) | 890 | PASS，错误 0 |
| [引脚 RTL](xsim/pins-rtl.sim.txt) | 1508 | PASS，错误 0 |
| [引脚综合后功能网表](xsim/pins-funcsim.sim.txt) | 1508 | PASS，错误 0 |

压测完成 12 组紧邻的 A→B→A、6 次 B 选择连续执行，加上边界和恢复场景共 50 次 PASS。记录 3 个预期超时（PREP、RUN、CHECK）、2 个预期 Checker FAIL（错 Golden、错物理 Bank）、1 次回填排空中系统复位。观测到 finish 处在最后一次真实 WB 的前一拍、同拍和后一拍。29 次重定向交付时 Cache 已进入旧行回填。28 次完整排空后从 `1024` 继续，另一次被系统复位中止。正常路径中 `1020` 的 Store 从未提交。

引脚检查使用相同的短整形和扫描参数，分别运行 RTL 与 Vivado `write_verilog -mode funcsim` 功能网表。双方 2285 拍完整输出轨迹的 SHA-256 完全相同。本轮复跑了受影响的 B 侧用例，ISA45/B25 的既有覆盖见首轮记录。[网表对比摘要](xsim/netlist-summary.txt) · [Vivado 2019.1 UG900](https://docs.amd.com/api/khub/documents/QCRVcSh2Cc~lfQV_XuN5HQ/content#page=170)

## 时序、资源与 ROM

| 100 MHz 配置 | WNS (ns) | TNS (ns) | WHS (ns) | LUT | FF | BRAM Tile | DSP |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PR #50 首轮 Default | +0.009 | 0.000 | +0.037 | 3763 | 2987 | 0 | 0 |
| 本轮 Default | +0.046 | 0.000 | +0.045 | 3807 | 2989 | 0 | 0 |
| 本轮 Explore | +0.107 | 0.000 | +0.045 | 3819 | 2989 | 0 | 0 |

首轮最差 setup 路径为 Core 的 WB valid 到 IF/ID 指令寄存器复位输入。本轮 Default 最差 setup 路径是 Core 中 EX `rs2` 到 EX/MEM ALU 结果寄存器，9.918 ns 路径的 7.818 ns 来自布线。外围寄存化减少了 Core 到 PC/Adapter 的组合路径，Core 内部余量仍依赖布局布线。各策略使用相同 10 ns 时钟和异常约束。[本轮 Default 布线时序](default/timing_post_route.rpt) · [资源](default/utilization_post_route.rpt) · [Core 关键路径](default/paths_core_post_route.rpt)

Explore 用相同的综合选项，对布局、物理优化和布线采用探索指令。它在本轮提高了 61 ps 的 setup 余量，适合作为当前 Mock A 板级准备配置。可选综合 Retiming 尝试在 16.4 分钟时仍未生成综合报告，已停止，未纳入时序比较。[本轮 Explore 布线时序](explore/timing_post_route.rpt) · [资源](explore/utilization_post_route.rpt) · [关键路径](explore/paths_post_route.rpt)

两个镜像按四字对齐后总共占 24 字（768 bit，含填充）。同步端口后的小 `case` 常量表由 Vivado 映射为 LUT/FF。综合报告中的分布式 RAM 来自 I-Cache 和 DMEM。扩充时先用紧凑的 Bank 目录和程序实际总字数估算容量。程序表明显扩大后，可用初始化文件加同步数组读端口推断 BRAM，只复位响应有效位，并重跑回填、取消、Bank 切换及时序验证。[实际存储映射](default/memory_mapping.txt)

## 引脚、CDC 与 bitstream

对照 EGO1 V2.2 手册核对 CLK、RESET、SW7、S0–S4、16 个 LED、16 根段选和 8 根位选。Vivado 审计逐一确认 48 个不同 PACKAGE_PIN、LVCMOS33、10 ns 输入时钟及 3.3 V 配置电压。CDC 识别 7 个双触发器同步器，时序报告 0 个未约束内部端点。[引脚审计](default/pin_audit.csv) · [CDC](default/cdc_post_route.rpt) · [EGO1 V2.2 硬件手册](https://e-elements.readthedocs.io/zh/ego1_v2.2/EGo1.html)

Default 和 Explore 都在 100 MHz 时序通过后成功生成 bitstream，文件各 2,192,118 字节。两种策略的 Bitgen DRC 均为 0 个错误、1 个 `PLBUFGOPT-1` warning，来自物理优化后的级联 BUFG。[文件路径和 SHA-256](bitstreams.csv) · [Default Bitgen DRC](default/drc_bitstream.rpt) · [Explore Bitgen DRC](explore/drc_bitstream.rpt)

## A/B 正式集成

本轮核对远程分支和 PR refs，最新仍为 B 侧 PR #50。A 的正式控制器 PR 和正式 ID 0 镜像作为后续集成输入。当前 bitstream 使用 Mock A 和临时 ID 0。正式源文件到位后，可用 `-AControllerRtl` 在集成 checkout 中启用 `USE_MOCK_A=0`。正式 A/B 联合与 EGO1 按键消抖、数码管物理位序仍待实测。
