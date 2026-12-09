# 队员 B 访存扩展与个人指令验证

2026-12-09 在 `feature/personal-isa-b25` 上运行，起点为 `origin/feature/pipeline-cpu-integration` 的 `f07c353`（PR #45）。仿真工具为 Vivado XSim 2019.1，SW Build 2552052。

## RTL 与接口

- [访存译码](../../rtl/common/load_store_decode_b25.v)只识别新增的六条 2RI12 指令。V0.8 数据通路复用基址加 si12 的地址计算。Store 的第二源寄存器来自指令低五位，数据走现有的转发 B。
- [V0.8 数据通路](../../rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v)将宽度和 Load 无符号标志随 ID/EX 的有效槽传到 [EX/MEM](../../rtl/common/ex_mem_reg.v)。这两个字段和它们对应的指令一起保持或失效。MEM 使用字节地址选 lane 并完成扩展，MEM/WB 接收最终 32 位结果。
- [DMEM](../../rtl/memory_cache/dmem_latency.v)锁存请求宽度，合法 Load 回传所在的字。Store 的 byte enable 只在成功响应的 `resp_fire` 边沿写入选中的 lane。Store 提交记录仍报告完整的源寄存器值和有效字节地址。
- Byte 可位于四个 lane。Half 要求 `addr[0]=0`，Word 要求 `addr[1:0]=0`。天然对齐后用 `addr[31:2] < WORDS` 检查地址范围。错位、越界和保留宽度编码返回错误响应，CPU 上报诊断并禁止该笔写回或 Store。该项目的故障接口没有 CSR 陷阱处理。
- Reset 取消未消耗的响应及未提交的写入，保留此前的 RAM 内容。旧的 DMEM 命名端口实例默认使用字访问。EX/MEM 的新增端口可由旧命名端口实例省略，XSim 可能报告未连接端口。
- [Vivado 源清单](../../scripts/v09/add_v09_fpga_sources.tcl)包含独立译码模块。主译码、立即数生成、ID/EX、MEM/WB、FPGA 顶层与 XDC 沿用基线文件。

### 冻结审查

- `addr[1:0]` 分别定位小端字节 lane 0 到 3，`addr[1]` 选择对齐半字的低半或高半。Load 用 24 位或 16 位扩展到 32 位。Store 使用 4 位写掩码，仅写入命中的 8 位切片。范围判断使用完整的 30 位字索引，避免高位截断造成地址别名。
- `ex_mem_read` 同样覆盖窄 Load，Load-use 与转发无需按操作码分流。ID/EX 的宽度与符号属性和 payload 一起保持，Flush 后由 `ex_valid` 屏蔽。EX/MEM 停顿时连同 `mem_valid` 保持同一笔事务。
- `mem_request_accepted` 区分请求和响应，响应就绪不依赖 `mem_stall`。DMEM 只有在有效且无错误的响应握手边沿写 RAM，Reset 会取消未提交的事务。审查未发现新增锁存器、意外截断、组合环或仿真专用 RTL 路径。
- 与 `f07c353` 比较确认 PR #45 的 Golden、ROM 和已有 Testbench 逐文件一致。本轮复核原有 XSim 日志，RTL 和测试断言保持验证时的版本。

## 机器码与测试场景

固定操作码使用掩码 `0xFFC00000`，完整指令为 `base | ((si12 & 0xFFF) << 10) | (rj << 5) | rd`。行为和字段见 [LoongArch Reference Manual，第 2.2.5.1 节及附录](https://loongson.github.io/LoongArch-Documentation/LoongArch-Vol1-EN.html)，固定编码另与 [GNU Binutils opcode 表](https://gnu.googlesource.com/binutils-gdb/+/e814012b2b108743e21b7ef2799310a0f4e0a86d/opcodes/loongarch-opc.c#878)交叉核对。

| 指令 | 固定编码 | 程序 PC / 指令字 | 代表场景 | B25 合法响应 / 预期故障 |
| --- | --- | --- | --- | ---: |
| LD.B | `28000000` | `101C / 28000804` | 读学号字的偏移 2，写 `r4=FFFFFFA7` | 7 / 1 |
| LD.BU | `2A000000` | `1020 / 2A000805` | 同一字节，写 `r5=000000A7` | 4 / 1 |
| LD.H | `28400000` | `1040 / 2840000A` | 读偏移 0 的 `8B01`，写 `r10=FFFF8B01` | 6 / 2 |
| LD.HU | `2A400000` | `1044 / 2A40000B` | 读同一半字，写 `r11=00008B01` | 5 / 1 |
| ST.B | `29000000` | `1038 / 29000403` | 把 `b=139` 的低字节写偏移 1，`78A71F01 → 78A78B01` | 7 / 1 |
| ST.H | `29400000` | `1058 / 29400802` | 把 `a=369` 的低半字写偏移 2，`718B8B00 → 01718B00` | 5 / 2 |

学号 2024218369 由 `LU12I.W` 与 `ORI` 构造为 `78A71F01`，再由 `ST.W` 写入地址 0。地址 0 到 3 的初始字节依次为 `01 1F A7 78`。程序通过 `ADDI.W` 生成 `a=369` 和 `b=139`，将它们用作 Store、逻辑、加法、分支以及无符号 MDU 的操作数。最终内存核对地址 4、8、12 的 `a`、`b`、`a+b`。

| 测试 | 重点 |
| --- | --- |
| [LD.B 机器码](programs/ldb.mem)、[Golden](programs/ldb.golden) | 12 字 FPGA 程序，核对学号、字节符号扩展、依赖结果及 LD.W/ST.W。先在只有 LD.B 译码时运行两层验证，原始输出在 [ldb-first](logs/ldb-first)。 |
| [个人 B25 机器码](programs/personal_b25.mem)、[Golden](programs/personal_b25.golden) | 97 字 ROM，通过真实 I-Cache 和同步 ROM 执行 95 条正确路径指令。覆盖个人 25 类、两条错路径窄 Store、字节 `80/7F`、半字 `8000/7FFF`、si12 两端、r0、RAM 尾端、错位和越界。10 次故障及 `fault_sticky=1` 是预期结果。 |
| [连续供指程序](programs/subword_stream.mem)、[固定参考与测试](tb_personal_b_stream.v) | 先分别复位中止已接受的 LD.B、响应待消费的 ST.B、已接受的 ST.H，再从头运行 19 字。定向观察六次 Load-use 气泡，覆盖窄 Load 到 Store 地址/数据、ALU、MDU 的依赖，以及多周期 MEM 对 IF 的背压。 |
| [宽度单测](tb_personal_b_width_unit.v) | 检查六条译码、请求锁存、精确延迟、四个字节 lane、两个半字 lane、错误无副作用、响应保持、Reset 与精确一次提交。 |

FPGA 测试的 Golden 每行依次为 `事件 PC 指令字 rd 值 附加字段`，数字为十六进制。`LD/ST/LF/SF` 的附加字段为有效地址，`LF/SF` 分别表示 Load/Store 故障。`BR` 用重定向目标或 0 表示方向，`RAM` 用最后两列表示最终字和值的地址。两个 FPGA 程序使用同一 [Testbench](tb_personal_b_fpga.v)，逐条检查执行 PC/指令字以及 DMEM 请求/响应，并复用现有独立 WB/Store scoreboard。

冻结时按 PC 将 95 条已核对的 EX 事件与 ROM 逐字比对，再按机器字重新分类，确认 25/25 类均有正常执行。未进入 EX 的 PC 为 `0x114C` 和 `0x1150`，分别是 taken BEQ 后的两条错路径 Store。

## 实际运行的 XSim 回归

在干净 PR #45 基线上，原多周期 DMEM 单测先执行了 104 项检查，0 错误。加入六条指令后的全部结果如下。对于旧 Testbench 未输出统一断言总数的条目，表中保留其实际输出的检查规模。新 FPGA/连续供指测试的 `CHECKS` 是 Testbench 自身计数，WB/Store scoreboard 数单列给出。[基线 DMEM 日志](logs/ldb-first/baseline_dmem.txt)

| 测试（原始 XSim 输出） | 断言数或核对规模 | 结果 | 错误 |
| --- | --- | --- | ---: |
| [LD.B 单测](logs/final/ldb_unit.txt) | 118 项，13 请求 / 12 响应 | PASS | 0 |
| [LD.B 整机](logs/final/ldb_fpga.txt) | 855 项，EX 12/12，WB 9/9，Store 3/3 | PASS | 0 |
| [六条译码与宽度单测](logs/final/width_unit.txt) | 353 项，33 请求 / 30 响应，8 次 Store | PASS | 0 |
| [个人 25 类整机](logs/final/personal_b25.txt) | 4864 项，EX 95/95，WB 66/66，Store 16/16，DMEM 54/54，预期故障 10/10 | PASS | 0 |
| [连续供指与 Reset-Abort](logs/final/subword_stream.txt) | 739 项，WB 13/13，Store 6/6，6 次气泡，3 次中止 | PASS | 0 |
| [原 DMEM](logs/final/dmem.txt) | 14 条通过记录 | PASS | 0 |
| [原多周期 DMEM](logs/final/dmem_latency.txt) | 104 项，8 请求 / 6 响应，2 次中止 | PASS | 0 |
| [原 EX/MEM](logs/final/ex_mem.txt) | 20 场景、220 字段检查 | PASS | 0 |
| [V0.3 LD.W/ST.W](logs/final/loadstore_v03.txt) | 60 条输入，WB 43/43，Store 14/14，14 次 Stall | PASS | 0 |
| [V0.7 MEM Basic](logs/final/v07_basic.txt) | WB 10/10，Store 3/3，DMEM 7/7 | PASS | 0 |
| [V0.7 MEM Stress](logs/final/v07_stress.txt) | WB 8/8，Store 3/3，DMEM 6/6 | PASS | 0 |
| [V0.7 MEM Datapath Stress](logs/final/v07_datapath.txt) | WB 8/8，Store 3/3，DMEM 6/6，2 次 Load-use | PASS | 0 |
| [V0.7 Reset-Abort](logs/final/v07_abort.txt) | Store/Load 各中止一次，重启后 WB 10/10，Store 3/3 | PASS | 0 |
| [V0.7 MEM Fault](logs/final/v07_fault.txt) | WB 10/10，Store 2/2，故障 4/4，DMEM 8/8 | PASS | 0 |
| [V0.8 MDU 单测](logs/final/v08_mdu.txt) | 22 场景、227 项 | PASS | 0 |
| [V0.8 兼容 V0.7](logs/final/v08_legacy.txt) | WB 10/10，Store 3/3，DMEM 7/7 | PASS | 0 |
| [V0.8 MDU Basic](logs/final/v08_basic.txt) | WB 23/23，Store 2/2，MDU 15/15 | PASS | 0 |
| [V0.8 MDU Stress](logs/final/v08_stress.txt) | WB 31/31，Store 7/7，MDU 13/13，DMEM 14/14 | PASS | 0 |
| [V0.8 MDU Load-use](logs/final/v08_loaduse.txt) | WB 10/10，Store 5/5，MDU 2/2，4 次气泡 | PASS | 0 |
| [V0.8 Store/MDU Wait](logs/final/v08_store_wait.txt) | WB 4/4，Store 1/1，MDU 1/1，13 等待周期 | PASS | 0 |
| [V0.8 MDU Reset-Abort](logs/final/v08_abort.txt) | 3 次中止，重启后 WB 7/7，Store 1/1，MDU 2/2 | PASS | 0 |
| [V0.9 Smoke](logs/final/v09_smoke.txt) | WB 23/23，Store 2/2，MDU 15/15，DMEM 4/4 | PASS | 0 |
| [V0.9 Stage3](logs/final/v09_stage3.txt) | WB 29/29，Store 3/3，MDU 14/14，DMEM 6/6 | PASS | 0 |
| [PR #45 ISA34](logs/final/v09_isa34.txt) | 34/34 类，WB 48/48，Store 3/3，分支 7/7，DMEM 7/7 | PASS | 0 |

## Vivado 综合

Vivado 2019.1 用相同的 `ego1_top`、`xc7a35tcsg324-1`、97 字 B25 ROM 和仓库时钟及引脚约束综合 PR #45 基线和 B25。两次均为 0 错误、0 严重警告。基线整次命令报告 12 条普通警告，B25 报告 34 条。[实测综合对照摘录](logs/synthesis/audit.txt)

| 类别 | PR #45 / B25 | 结论 |
| --- | ---: | --- |
| `[Synth 8-3331]`，`imm_gen.inst[31:26]` | 12 / 12 | 基线已有。六个位各报两次，均超出该模块所需的立即数字段。 |
| `[Synth 8-3331]`，`load_store_decode_b25.inst[21:0]` | 0 / 22 | 新译码器按高十位匹配操作码，低 22 位仍由数据通路和立即数模块取用。 |

Vivado 同时输出一条 DMEM 字节使能模板提示 `[Synth 8-6851]`，级别为 INFO。两版 DMEM 均映射到 32 个 `RAM256X1S`。PR #45 到 B25 的综合资源为 2890 → 2980 LUT、2555 → 2566 FF、1 → 1 RAMB18E1，锁存器均为 0。完整原始综合日志和报告保存在工作区的 `build/personal_b/freeze-audit/`。

布局布线、100 MHz 实现后时序、bitstream 和 EGO1 板上运行仍待验证。

## 复现

在 personal-isa-b25 的 checkout 根目录以 PowerShell 调用。脚本用 XSim 的顶层参数给旧测试提供本 checkout 的 ROM 路径，旧 Testbench 和 Golden 文件无需修改。临时编译及默认日志路径为 `build/personal_b/xsim/`，`-EvidenceDir` 可指定新的日志目录。

```powershell
.\tb\personal_b\run_xsim.ps1 -Suite All -VivadoBin 'D:\Xilinx\Vivado\2019.1\bin'
.\tb\personal_b\run_xsim.ps1 -Only @('personal_b25', 'subword_stream', 'v09_isa34')
```

[综合审查 Tcl](synth_audit.tcl)从 V0.9 源清单读取 RTL，在独立的空目录执行 Vivado `-mode batch -source <synth_audit.tcl 的绝对路径> -log synth.log -nojournal`。默认综合 B25。比较基线时，从 `f07c353` 用 `git archive` 提取 `rtl`、`rtl_test_only` 和 `scripts/v09/add_v09_fpga_sources.tcl`，追加 `-tclargs <解包后的源码根目录>`。脚本为两次综合选用同一 B25 ROM，并在运行目录写出 `utilization.rpt`。

## 与队员 A 集成

审查的 A 远端实现为 `feature/personal-isa-a @ 490b0b0`，RTL 改动只有 `decoder.v` 的 SLTUI。测试分支 `test/personal-isa-a @ ec74703` 只有 A 的测试文件。两者与本次 B25 的改动路径均无重叠。

| 后续加入新条件分支时的交叉点 | 合并时的检查 |
| --- | --- |
| `decoder.v` 的 `branch_type` → 数据通路的 `legacy_branch_type`、`d_branch_type` → `id_ex_reg.id_branch_type/ex_branch_type` → `branch_resolve_v04.branch_type` | 统一编码和位宽，核对数据通路 `supported_instruction` 与 resolver `resolve_valid` 的有效类型。当前两处上限均为 5。 |
| ID 的 `d_rs2_addr`、`d_rs2_used` 与 `d_branch_type` | 保留 A 分支操作数的使用标志，以及窄 Store 从指令低五位取第二源的覆盖逻辑。 |
| `front_stall`、`branch_redirect`、ID/EX Flush 和 EX/MEM 的 `ex_mem_size`、`ex_load_unsigned`、`mem_mem_size`、`mem_load_unsigned` | Redirect 清除年轻槽的有效位。较老的 MEM 事务保留至响应握手，验证错路径窄 Store 不产生请求或提交。 |
| `add_v09_fpga_sources.tcl` | 若 A 新增 RTL 模块，源清单同时纳入 A 和 B 的依赖。 |

A 的后续分支扩展合入后应重跑其定向用例、ISA34、B25 及连续供指用例。
