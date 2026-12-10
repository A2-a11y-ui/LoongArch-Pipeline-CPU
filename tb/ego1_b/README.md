# EGO1 ISA45 A/B 联合验收

ISA45 基线为 `8fa41f2839dfdd802918ad904173afca2d3dcd78`，集成了 PR #51 的 `1d32e5eeab66f3fbd1545ccb3e4e0434b9cfec62` 和 PR #50 的 `608cec0dc2171a0c7d21aedfadefc9e65df3473a`。顶层为 `ego1_b_top`，目标器件为 XC7A35T-CSG324-1，输入时钟为 100 MHz。按键和接口遵循《EGO1 按键控制器与 FPGA 顶层接口规范 V1.1》。

G31V 以 [PR #52](https://github.com/A2-a11y-ui/LoongArch-Pipeline-CPU/pull/52) 的 `2c60f8503a65cb09992a509b2565199d34fb872b` 为基线，复用 A 的 `6c3f8c08f73e6b3e5a111daee5c029bdc3334e22` 候选。150 项集成从 [PR #55](https://github.com/A2-a11y-ui/LoongArch-Pipeline-CPU/pull/55) 的 `7676741735e5a84fbd2a864db67286653a46097c` 继续。实测和现场流程见 [150 项验证记录](evidence/final150/README.md) 与 [JTAG 验收](JTAG_ACCEPTANCE.md)。

## 用例

待选 ID 为 `owner × 75 + opcode_idx × 3 + variant`。150 个镜像覆盖 A 的 V0/V1/V2（ID 0–74）和 B 的 V0/V1/V2（ID 75–149）。150–255 在响应沿返回 unavailable。`ENABLE_A_ADDW=0` 可单独停用 ID 0。每项长度、终点和事件数见 [A 75 项 Manifest](../personal_a/handoff_75/case_manifest.csv)、[B V0](../personal_b/v0/cases.csv) 与 [B V1/V2](../personal_b/v12/cases.csv)。

| ID | 用例 | ROM 字基址 | 真长 / 补齐 | 程序终点 | WB / Store / Branch / DMEM / MDU | 期望显示 |
| ---: | --- | ---: | --- | --- | --- | --- |
| 0 | A ADD.W/V0 | 0 | 3 / 4 字 | `0000100C` | 3 / 0 / 0 / 0 / 0 | `000001D5` |
| 75 | B AND/V0 | 8 | 13 / 16 字 | `00001034` | 9 / 2 / 1 / 4 / 0 | `00000001` |

ID 0 使用 PR #51 的正式用例，写入 `r3=356`、`r4=113`，再执行 `ADD.W r5,r3,r4` 验证 `r5=469`。联合台架从 [正式 ROM](../personal_a/programs/a_case000_addw_v0.mem) 和 [独立 Golden](../personal_a/golden_a_case000_addw_v0.csv) 读取预期，核对真实 CPU 取指和写回。B 用例先用真实指令将学号 `78A71F01` 写入地址 0，再将 `369 & 139 = 1` 写入第 1 字节。整字读回应为 `78A70101`，接着用 LD.BU 读回 `01`，并与 AND 的结果再次做 AND。BEQ 位于 Cache Line 末字 `101C`，顺序取指从 `1020` 开始回填。Adapter 收到重定向后排空原请求，再从 `1024` 交付 ST.B。`1020` 的 ST.W 若提交会产生额外 Store 和 DMEM 事件，也会破坏读回值。

| PC | ID 0 机器码 | ID 75 机器码 |
| --- | --- | --- |
| `1000` | `02859003` | `14F14E21` |
| `1004` | `0281C404` | `03BC0421` |
| `1008` | `00101065` | `0285C402` |
| `100C` | `02800000`（填充） | `02822C03` |
| `1010` | | `00148C44` |
| `1014` | | `29800001` |
| `1018` | | `02800406` |
| `101C` | | `58000886` |
| `1020` | | `29800000` |
| `1024` | | `29000404` |
| `1028` | | `28800005` |
| `102C` | | `2A000407` |
| `1030` | | `00149C88` |

`personal_test_rom.v` 同步读取 2048 字打包 ROM。PR #55 原有物理字 0–783 保持一致，A 的 V1/V2 追加到物理字 1123。Bank 分别交付物理字基址、可执行真长、Cache Line 分配长度、终点、退休数、事件数和展示寄存器。Checker 为 WB、Store、Branch、Fault 和 A 的 MDU 分别同步读取下一条参考。

## V1.1 联合接口

- 板级入口为 `rtl/fpga/ego1_b/ego1_b_top.v`。默认 `USE_MOCK_A=0`，通过 V1.1 端口连接正式的 `button_conditioner`、`owner_switch_conditioner` 和 `ego1_test_controller`。B 侧入口为 `ego1_b_validation`。
- B 只用 `active_case_id` 响应。A 在 PREP 先保持 `case_req=0` 并采到 `case_ready=0`，随后拉高请求直到响应或取消。B 从首次采到高请求到采样响应共四个上升沿，available 在 ready 之前一拍准备。低请求取消所有未握手工作。同 ID 新请求独立。只在可用响应沿、CPU 复位有效时更新 Bank。
- A 在响应后提供至少四个 ARM 复位沿。首沿给 `check_init`，同时完成旧结果清除。之后 RUN 和 CHECK 都保持 `run_enable=1`、`cpu_rst=0`。RUN 收到 `program_done` 后，CHECK 首沿给单拍 `check_finish`。在没有新事件时，A 最早在 finish 后第三个采样沿看到 `check_done`。正式控制器建议使用规范默认的 4096 周期 CHECK 超时。
- Wrapper 使用独立 G31V Core 变体，共用 ISA45 的译码、流水寄存器、I-Cache、DMEM 和迭代 MDU。各轮 ARM 清理 PC、Cache 和未完成存储事务。DMEM 内容跨 CPU 复位保留。Checker 逐条核对 WB、Store 和 Branch 的完整记录，也核对 DMEM/MDU 次数、顺序、Fault、退休数和程序终点。A 的 MDU 另外核对 Start 的 PC、Op 和两个操作数，以及 Result 的 PC 和数据。XSim 核对执行 PC、机器码、退休 PC 序列和全部 GPR。B AND/V0 用整字读回检查窄写结果。
- Core 在分支解析沿阻断 IF 交付并清除 IF/ID 有效位。Wrapper 沿用一个 Redirect 寄存器，下一拍通知 PC 和双槽 Adapter。Adapter 撤销队列中旧路径指令，完成已受理的物理 Cache 回填后才接受新路径。ROM 只在 Cache Line 粒度计算 Bank 偏移，直接保留组内两位地址。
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
.\scripts\ego1_b\run.ps1 -Mode Sim -Waveform -VivadoBin 'D:/Xilinx/Vivado/2019.1/bin'
python -B scripts/ego1_b/pack_g31v.py --check
.\scripts\ego1_b\run.ps1 -Mode Sim -Only bank,checker,joint,stress,pins,a75_g31v,b25_v0,b25_v12,isa45,isa45_g31v,personal_b25_g31v,subword_stream_g31v,smoke -Waveform
.\scripts\ego1_b\run.ps1 -Mode Netlist
.\scripts\ego1_b\run.ps1 -Mode Implementation -Strategy Explore -Bitstream
```

脚本从自身目录定位 checkout。每次在 `build/ego1_b/` 新建带时间的运行目录，保存 XSim 编译、展开与运行日志、输入 SHA-256、源码基线、事件 CSV、综合与实现报告、引脚、时钟及 CDC 检查、DCP。`-Waveform` 为正式联合台架保存 `joint.vcd`，含握手、ARM、CPU 提交与结算信号。`Netlist` 分别运行 RTL 与综合后功能网表的引脚台架，并比较完整输出轨迹的 SHA-256。仿真中的物理按键整形和扫描周期采用缩短参数。时序满足时，`-Bitstream` 才调用 Vivado 的 DRC 和 bitstream 生成。

板级性能对照口径及调试构建方案见 [退休周期观测](BOARD_PERFORMANCE.md)。历史记录见 [PR #52 正式联合验证](evidence/integration/README.md)、[PR #53 G31V 验证](evidence/g31v/README.md) 与 [PR #54 50 项 V0](evidence/b25_v0/README.md)。
