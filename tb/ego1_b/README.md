# EGO1 ISA45 按键验收 B 侧

基线为 PR #49 合并提交 `8fa41f2839dfdd802918ad904173afca2d3dcd78`。新顶层为 `ego1_b_top`，目标器件为 XC7A35T-CSG324-1，输入时钟为 100 MHz。按键和接口遵循《EGO1 按键控制器与 FPGA 顶层接口规范 V1.1》。

## 用例

待选 ID 为 `owner × 75 + opcode_idx × 3 + variant`。150 个逻辑 ID 中当前有两个镜像。其余 148 个逻辑 ID 及 150–255 在请求响应沿返回 unavailable。用 `ENABLE_TEMP_A=0` 可停用 ID 0。

| ID | 用例 | ROM 字基址 | 真长 / 补齐 | 程序终点 | WB / Store / Branch / DMEM / MDU | 期望显示 |
| ---: | --- | ---: | --- | --- | --- | --- |
| 0 | 临时 A ADD.W/V0 | 0 | 5 / 8 字 | `00001014` | 4 / 1 / 0 / 2 / 0 | `000001D5` |
| 75 | B AND/V0 | 8 | 13 / 16 字 | `00001034` | 9 / 2 / 1 / 4 / 0 | `00000001` |

ID 0 是临时联调用例。它执行 `356 + 113 = 469` 后写入地址 0，再读回验证。B 用例复用既有 B25 学号和操作数，`369 & 139 = 1`。它先用真实指令将学号 `78A71F01` 写入地址 0，再将 AND 结果写入第 1 字节。整字读回应为 `78A70101`，接着用 LD.BU 读回 `01`，并与 AND 的结果再次做 AND。BEQ 位于 Cache Line 末字 `101C`，顺序取指从 `1020` 开始回填。Adapter 收到重定向后排空原请求，再从 `1024` 交付 ST.B。`1020` 的 ST.W 若提交会产生额外 Store 和 DMEM 事件，也会破坏读回值。两个程序都自行初始化地址 0，支持复位中止和同 ID 重跑。

| PC | ID 0 临时机器码 | ID 75 机器码 |
| --- | --- | --- |
| `1000` | `02859002` | `14F14E21` |
| `1004` | `0281C403` | `03BC0421` |
| `1008` | `00100C44` | `0285C402` |
| `100C` | `29800004` | `02822C03` |
| `1010` | `28800005` | `00148C44` |
| `1014` | | `29800001` |
| `1018` | | `02800406` |
| `101C` | | `58000886` |
| `1020` | | `29800000` |
| `1024` | | `29000404` |
| `1028` | | `28800005` |
| `102C` | | `2A000407` |
| `1030` | | `00149C88` |

`personal_test_rom.v` 提供注释后的机器码，`ego1_b_golden.v` 提供独立的逐事件参考值。`ego1_b_layout.vh` 记录映射和程序长度，`ego1_b_case_bank.v` 记录事件计数与最终展示值。从已验证的正式 A 程序替换 ID 0 时，同步更新这四处及联合测试的 A 预期。程序按四字对齐，地址对齐和填充边界在 ROM 层独立检查。

## 接给 A 的接口

- 板级接入点是 `rtl/fpga/ego1_b/ego1_b_top.v`。默认 `USE_MOCK_A=1` 用于独立联调。加入 A 的 `button_conditioner`、`owner_switch_conditioner` 和 `ego1_test_controller` 源码后，设置 `USE_MOCK_A=0`。三处 named port 接线与 V1.1 一致。B 对接层为 `ego1_b_validation`。
- B 只用 `active_case_id` 响应。A 在 PREP 先保持 `case_req=0` 并采到 `case_ready=0`，随后拉高请求直到响应或取消。B 从首次采到高请求到采样响应共四个上升沿，available 在 ready 之前一拍准备。低请求取消所有未握手工作。同 ID 新请求独立。只在可用响应沿、CPU 复位有效时更新 Bank。
- A 在响应后提供至少四个 ARM 复位沿。首沿给 `check_init`，同时完成旧结果清除。之后 RUN 和 CHECK 都保持 `run_enable=1`、`cpu_rst=0`。RUN 收到 `program_done` 后，CHECK 首沿给单拍 `check_finish`。在没有新事件时，A 最早在 finish 后第三个采样沿看到 `check_done`。正式控制器建议使用规范默认的 4096 周期 CHECK 超时。
- Wrapper 复用稳定 Core、I-Cache、DMEM。各轮 ARM 清理 PC、Cache 和未完成存储事务。DMEM 内容跨 CPU 复位保留。Checker 同时对照 WB 的 PC、rd、32 位数据与 Store 的 PC、地址、32 位数据。窄写实际效果由整字读回确认。还核对分支方向和目标、DMEM/MDU 事件数及顺序、Fault 和正确终点。稳定 Core 未导出分支 PC 和 Store 写掩码，当前两个用例用唯一分支及整字读回来覆盖。
- Core 解析分支的边沿阻断 IF 握手，后一拍由 Wrapper 向 PC 和 Adapter 交付已寄存的重定向。Adapter 保持 Cache 回填握手，仅丢弃重定向前的响应。ROM 的组内两位地址直接保留，只在 Cache Line 粒度计算 Bank 偏移。
- Checker 将事件采集、排空、结算分开，允许 finish 沿及之后的有效事件结算。CPU reset 保留已发布结果，系统 reset 或下一轮 init 清除结果。未发布的结算在运行中止时取消。`TEST_INJECT=1` 破坏第一条 WB Golden，`2` 选择错误物理 Bank。正常板级配置为 0。

## 板级与显示

使用新顶层专用 `ego1_b_pins.xdc`。S0/S1 上一条/下一条、S2 启动或重跑、S3 变体、S4 切页、SW7 选组、S6 复位。S5 是配置键。段线和位选均高有效。输出两组段线，每组四位。逻辑 digit 0 对应数值最低十六进制位，digit 7 对应最高位。硬件位序需按现场板卡核对。[EGO1 V2.2 硬件手册](https://e-elements.readthedocs.io/zh/ego1_v2.2/EGo1.html)

| 页 | 字段 |
| --- | --- |
| 0 摘要 | `CsRRPPr0`，`s` 为 idle=0、busy=1、pass=2、fail=3，`RR` 为状态对应 ID，`PP` 为待选 ID，`r` 为结果原因 |
| 1 实际值 | 8 位十六进制，有效的相符 Checker 快照 |
| 2 期望值 | 8 位十六进制，有效的相符 Checker 快照 |
| 3 诊断 | `DrEEvvvv`，`r` 为控制器结果原因，`EE` 为 Checker 错误，失败时 `vvvv` 为诊断 PC 低 16 位，其余结果显示 RUN 周期低 16 位 |

LED[7:0] 指示当前状态对应 ID，忙时为运行 ID，有结果时为结果 ID，否则为待选 ID。LED[8] busy、[9] result_valid、[10] PASS、[11] FAIL、[12] 可见 Checker 快照、[13] 待选人员 B、[14] 结果原因非零、[15] 心跳。原因 0/1 且 ID 对应本轮 Checker 才能显示实际值与期望值。启动后失效的数据帧在下一拍熄灭，直到装载新帧。原因 2–6 的数据页熄灭。Checker 错误码为 01 元数据、02 WB、03 Store、04 分支、05 DMEM、06 MDU、07 计数、08 终点，10–14 为 Fault 类别。

## 复跑

```powershell
.\scripts\ego1_b\run.ps1 -VivadoBin 'D:/Xilinx/Vivado/2019.1/bin'
.\scripts\ego1_b\run.ps1 -Mode Sim -Only bank,checker,joint,stress
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Default -Bitstream
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Retiming -Bitstream
```

脚本从自身目录定位 checkout。每次在 `build/ego1_b/` 新建带时间的运行目录，保存 XSim 编译、展开与运行日志、输入 SHA-256、源码基线、事件 CSV、综合与实现报告、引脚、时钟及 CDC 检查、DCP。旧测试沿用既有 Golden 和断言。`Netlist` 分别运行 RTL 与综合后功能网表的引脚级 Golden，并比较完整输出轨迹的 SHA-256。该仿真缩短了整形与扫描周期。时序满足时，`-Bitstream` 才调用 Vivado 的 DRC 和 bitstream 生成。

正式 A 源码加入集成 checkout 后，`-Mode Implementation -AControllerRtl @('相对路径1.v','相对路径2.v','相对路径3.v')` 会纳入这些文件并设置 `USE_MOCK_A=0`。现有行为和网表套件运行 Mock A。加入 A 的正式程序及独立 Golden 后再跑正式联合用例。

实跑结果见 [本轮复审和验证](evidence/followup/README.md) 与 [首轮 B 侧记录](evidence/README.md)。
