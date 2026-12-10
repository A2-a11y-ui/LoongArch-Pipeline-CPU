# 150 项用例的 Checker 覆盖范围

A 的冻结提交为 `4a53759fcea86f0a1bf7eef8fd5f83423c89978f`。交接包的 SHA-256 为 `5165BB3ED2EA8DB9500B54206F1408BCAEC943D2F1F9FC785BEDFAC19785E091`。冻结 Tag `a25-75-cases-verified` 指向同一提交。生成器核验包内清单的 83 项文件哈希，每次打包都比对原 A V0 的完整 ROM、WB、Branch、MDU 计数、终点和显示值。PR #55 的程序 ROM 物理字 0–783 逐字一致，B 的参考文件保持原样。

| 字段 | 软件参考 | FPGA 观测 | 硬件 Checker | XSim 补充 |
| --- | --- | --- | --- | --- |
| Bank、程序真长、Cache 补齐长度 | A Manifest；B Case 目录 | Case ID、物理基址、ProgramWords、RomWords | 握手和 ID；取指和回填各用对应长度 | 全 ID、事务取消、错 Bank、ROM 高位和越界 |
| 结束 PC | A EndPC；B 程序窗口终点 | Wrapper 排空后生成 stop_pc | 每次运行对照参考终点 | 同时检查没有执行填充、复位和结果保持 |
| WB PC、Rd、32 位数据 | A 320 行；B 独立参考 | Core WB 提交 | A/B 逐条匹配，拒绝遗漏和额外事件 | A75 和 B 的 ID 76–149 有独立 WB 序列检查；ID 75 另核对最终 GPR、指定 WB 和 RAM 读回 |
| Branch PC、Taken、Target | A 43 行；B 有序参考 | EX PC、Branch 解析、Taken 和 Target | A/B 按索引逐条匹配；未跳转目标为 0 | A 的第二条 Branch PC 错误、连续分支、真实回填过程中的 Redirect、错误路径隔离 |
| MDU Start PC、Op、A、B | A 16 个操作；B 有指令和事件数 | 实际 Start、EX PC、MDU Op 和前递后操作数 | A 逐字段匹配；A/B 校验 Start/Result 次数和先后 | A 对照第二次 Start 的操作数；B 的独立 Golden 缺少操作数流 |
| MDU Result PC、32 位结果 | A 16 个操作；B 结果由 WB 提供 | 实际 Result、EX PC 和 MDU 输出 | A 逐次匹配；B 锁定次数、顺序及最终 WB | A 注入第二次 Result 错误；B 另覆盖除零和 MDU 中止 |
| Store PC、字节地址和数据 | A 计数为 0；B 有逐条参考 | DMEM 合法响应提交时的 Store 事件 | A 检查空流；B 完整匹配 | Store 事件对应物理提交，窄写邻接字节保护、读回和复位中止 |
| DMEM 请求/响应次数、顺序、地址和方向 | A 为 0；B 有事务参考 | 握手、MEM 地址和读写方向 | 计数和先后；Store、Fault 地址逐事件匹配 | B 对照请求方向与地址、响应归属；常规 Load 请求地址的逐事件比较在 XSim 执行 |
| Fault 次数、类别、PC、地址和 sticky | A 为 0；B 有逐条参考 | Wrapper 归集真实 Fault | 数量、事件负载及 sticky | 错误 Fault 地址和遗漏 Fault 均被拒绝 |
| 退休数、逐条 PC 和机器码 | A 357 条退休记录；B 有执行参考 | MEM/WB 有效槽；Core 的 PC 和机器码 | 比较总数；WB、Store、Branch、Fault 和 A 的 MDU 同时检查对应 PC | A/B 核对 EX 的 PC/机器码及按序到达 WB 的 PC；B Fault 按流水槽完成计数 |
| 最终 GPR、展示值 | A 2400 个 GPR 值及 TargetRd/Data；B 从独立 WB 求终值 | 实际寄存器堆和 WB 事件 | 对指定寄存器检查最后写回值，并对照完整 WB | CPU 清除前逐项检查 32 个 GPR；板上未实现逐项扫读寄存器堆 |

各事件流独立维护顺序。A 的 MDU 参考在对应 Result 后前进，供同一次操作的 Start 和 Result 使用。正式镜像保留 V1.1 `run_cycles` 的排空计数语义。性能台架从释放 CPU reset 后第一个有效时钟沿开始计数，到最后一次 MEM/WB 有效槽结束。
