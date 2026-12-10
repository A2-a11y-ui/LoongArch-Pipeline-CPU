# EGO1 基础版、G31V 与 50 项 V0 的现场验收

PR #52 的 `2c60f8503a65cb09992a509b2565199d34fb872b` 是 PR #53 的直接集成基线。PR #53 的 `6ce4769a52356c81d1382946a05171160f46ee91` 使用相同的板级端口和 XDC。2026-12-10 远程核对时，两条 PR 均为开放 Draft。当前扩充分支以 PR #53 为基线构建独立镜像。[PR #52](https://github.com/A2-a11y-ui/LoongArch-Pipeline-CPU/pull/52) · [PR #53](https://github.com/A2-a11y-ui/LoongArch-Pipeline-CPU/pull/53)

## 冻结镜像核验

镜像头均为 `7a35tcsg324`，每份 2,192,118 字节。Vivado 目标为 `xc7a35tcsg324-1`，正式 A 控制器，约束为 100 MHz。

| 版本与策略 | WNS / TNS（ns） | WHS（ns） | LUT / FF / BRAM18 / DSP | 本机文件 SHA-256 |
| --- | ---: | ---: | ---: | --- |
| PR #52 Default | +0.108 / 0.000 | +0.037 | 3887 / 3027 / 0 / 0 | `38083E4E50D656C2C212CA9D30651B983FEBEB0843A3339FC3F17E6AC8157C7A` |
| PR #52 Explore | +0.052 / 0.000 | +0.032 | 3890 / 3027 / 0 / 0 | `BBC48FAA855C39EC737307EA58B33F4BA45D5ED3FB1986FFB142EA556495D959` |
| PR #53 Explore | +0.055 / 0.000 | +0.052 | 4065 / 3048 / 1 / 0 | `C5BD731F789E230421E6E369998D953B8308E20EF9D944E40E59BBEA419DF23D` |
| PR #53 Retiming | +0.093 / 0.000 | +0.027 | 4062 / 3303 / 1 / 0 | `35FE591F46AB212F4F97F5F52309635E7CB82113C753F958EE8C3FC25F04A68A` |

四份本机文件的大小、器件头和 SHA-256 均已复核。PR #53 的 Explore 和 Retiming 的 setup、hold 违例数与 Bitstream DRC 违例数均为 0。Explore 的 setup 余量仅 55 ps，最差路径从 Checker 的 Golden ID 到首条错误记录。Retiming 的 hold 余量仅 27 ps，短路径包括分支类型到重定向寄存器。基础版首轮使用 PR #52 Default，G31V 冻结版首轮使用 PR #53 Explore。PR #53 Default 的 WNS/TNS 为 −0.094/−1.964 ns，正式验收镜像选择 Explore 或 Retiming。[PR #52 清单](evidence/integration/bitstreams.csv) · [PR #53 清单](evidence/g31v/bitstreams.csv) · [50 项 V0 实测](evidence/b25_v0/README.md)

## 引脚和准备

使用 EGO1 V2.2 的 USB 转 JTAG 接口 J6 连接有数据功能的 USB 线，确认电源指示灯 D18。Vivado Hardware Manager 中用 **Open Target → Auto Connect** 连接本机硬件服务，确认链上只有一块待验收的 EGO1 和一个 XC7A35T。JTAG 配置本轮直接下载 `.bit` 至 FPGA，断电后需要重新下载。配置完成时检查 D24。[EGO1 V2.2 用户手册](https://e-elements.readthedocs.io/zh/ego1_v2.2/EGo1.html) · [Vivado 2019.1 UG908](https://docs.amd.com/v/u/2019.1-English/ug908-vivado-programming-debugging)

| 功能 | 信号 | 封装引脚 |
| --- | --- | --- |
| 板载 100 MHz | `clk` | P17 |
| 系统复位 S6 | `sys_rst_n`，低有效 | P15 |
| 人员 SW7 | `owner_raw`，0 为 A，1 为 B | P5 |
| S0–S4，按索引升序 | `btn_raw[0..4]` | R11、R17、R15、V1、U4 |
| LED0–15 | `led[0..15]` | K3、M1、L1、K6、J5、H5、H6、K1、K2、J2、J3、H4、J4、G3、G4、F6 |
| 段线两组，按索引升序 | `seg0[0..7]`，`seg1[0..7]` | B4、A4、A3、B1、A1、B3、B2、D5；D4、E3、D3、F4、F3、E2、D2、H2 |
| 数码管位选，按索引升序 | `digit[0..7]` | G2、C2、C1、H1、G1、F1、E1、G6 |

48 个端口使用 LVCMOS33。段线、位选、LED 均为高有效。逻辑 digit 0 显示最低十六进制位。现场按实际板卡核对位置和位序。[板级 XDC](../../rtl/fpga/ego1_b/ego1_b_pins.xdc)

## 逐版下载

从扩充分支根目录执行以下 PowerShell。如果迁移到另一台电脑，设置两份冻结 worktree 的路径，并把对应镜像放到清单中的相对位置。

```powershell
$worktrees = Join-Path $env:USERPROFILE '.codex/worktrees'
$base = Join-Path $worktrees 'ego1-ab-validation/LoongArch-Pipeline-CPU'
$g31v = Join-Path $worktrees 'ego1-g31v-performance/LoongArch-Pipeline-CPU'
$baseImage = Import-Csv (Join-Path $base 'tb/ego1_b/evidence/integration/bitstreams.csv') |
    Where-Object Strategy -eq Default
$g31vImage = Import-Csv (Join-Path $g31v 'tb/ego1_b/evidence/g31v/bitstreams.csv') |
    Where-Object Strategy -eq Explore
.\scripts\ego1_b\program_jtag.ps1 -Bitstream (Join-Path $base $baseImage.File) -SHA256 $baseImage.SHA256 -Preflight
.\scripts\ego1_b\program_jtag.ps1 -Bitstream (Join-Path $g31v $g31vImage.File) -SHA256 $g31vImage.SHA256 -Preflight
```

先下载 PR #52 并完成下表的两项基础 Case 和切换检查。

```powershell
.\scripts\ego1_b\program_jtag.ps1 -Bitstream (Join-Path $base $baseImage.File) -SHA256 $baseImage.SHA256
```

再下载 PR #53，重复同一清单并检查新增的 A V0。

```powershell
.\scripts\ego1_b\program_jtag.ps1 -Bitstream (Join-Path $g31v $g31vImage.File) -SHA256 $g31vImage.SHA256
```

50 项 V0 版使用 [本轮 Bitstream 清单](evidence/b25_v0/bitstreams.csv) 中通过时序的镜像。脚本把 SHA-256、器件和 JTAG 日志写入 `build/ego1_b/*_JTAG/`。使用 Hardware Manager 时，选择相同的已验 SHA-256 文件，通过 **Program Device** 下载。JTAG 的 `CONFIGURED` 记录只代表 FPGA 成功配置。

## 按键、显示和结果核对

1. 每次下载后按 S6 并释放，等 SW7 稳定。按住 S2 跨系统复位，再释放，确认不会意外起跑。随后单按 S2 启动。
2. S1／S0 选择后一条／前一条，S3 切换 V0/V1/V2，S4 依次切换摘要、实际值、期望值和诊断页。PASS 时检查 LED9 与 LED10，FAIL 时检查 LED9 与 LED11。LED7:0 显示状态对应 ID，LED13 显示待选人员。
3. 按下表记录每版的结果 ID、实际和期望显示，并从 A ID 0 切到 B ID 75 再切回 A。先观察旧结果标签保持，按 S2 后观察新结果。连续两次执行同一个 ID，再按 S6 检查结果清除并重跑。
4. 50 项版补验 B 的窄访问、MDU 和 Cache Line 末字分支，尤其确认从不同用例切回同一地址时，程序自初始化让显示可重复。快速程序的在途回填、DMEM 复位中止和注入检测由周期精确 XSim 覆盖。现场若要定位到指定事务边沿，需使用触发采集或外部定相复位信号。

| 操作 | PR #52 | PR #53 | 50 项 V0 |
| --- | --- | --- | --- |
| SW7=A 后直接启动 ID 0 | PASS `000001D5` | PASS `000001D5` | PASS `000001D5` |
| SW7=B 后直接启动 ID 75 | PASS `00000001` | PASS `00000001` | PASS `00000001` |
| A 初始位置按一次 S1 后启动 ID 3 | Unavailable | PASS `000000F3` | PASS `000000F3` |
| B 初始位置按一次 S0 后启动 ID 147 | Unavailable | Unavailable | PASS `000001FC` |
| B 从 ID 75 按 13 次 S1 后启动 ID 114 | Unavailable | Unavailable | PASS `FFFFFFA7` |
| B 从 ID 75 按 18 次 S1 后启动 ID 129 | Unavailable | Unavailable | PASS `01718B00` |
| 任一人员初始位置按一次 S3 后启动 V1 | Unavailable，诊断原因 2 | 同左 | 同左 |

现场记录填入板卡型号与版本、实际镜像 SHA-256、工作区提交、操作者、日期、每项实际显示和照片。以上均为待执行的预期结果。本机 Vivado 2019.1 的 JTAG 发现查询返回 0 个目标。[A V0 目录](g31v_a25_cases.csv) · [新增 B V0 目录](../personal_b/v0/cases.csv)
