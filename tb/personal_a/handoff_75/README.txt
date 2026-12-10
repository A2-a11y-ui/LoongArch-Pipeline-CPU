A25 release, owner A, Case IDs 0..74. Each instruction index i has ID 3*i+variant.
Source HEAD: 4a53759fcea86f0a1bf7eef8fd5f83423c89978f
G31V candidate: 6c3f8c08f73e6b3e5a111daee5c029bdc3334e22
75 ROMs, 320 WB, 43 Branch, 31 Redirect, 16 MDU operations (unique cases, not doubled).
V0/V1 BASE; V2 BASE and G31V. 100 static XSim configurations (fresh run or revalidated same-HEAD evidence). NOT dynamic Bank or physical board PASS.
All addresses and data are 8-digit hexadecimal without 0x. Counts, IDs, Index, Rd, Op, Taken are decimal.
ProgramWords excludes padding; RomWords includes padding; EndPC is exclusive. RetireCount is independent model count, not ROM length or FetchObserved.
Keep PCBase=0x1000 for every case when packing. Preserve V0 ROM/Golden; revalidate existing B fixtures.
BranchPC/Taken/BranchTarget only populated for exactly one branch event. ALWAYS use golden_branch.csv ordered by Index, including not-taken target zero, for all branch cases. Multiple events must not be collapsed.
MDU table: 0 MUL.W, 1 MULH.W, 3 DIV.W, 5 MOD.W; ordered start operands and expected result. Existing hardware Checker may only check counts/WB; do not claim full operand coverage without implementing it.
No Store, DMEM transactions or faults in these 75 programs. Architectural registers start zero; r0 immutable. golden_gpr and golden_trace are independent model outputs cross-checked against existing WB/BR Golden; full trace observed explicitly in V2 branch tests, not every V0/V1 case.
TargetRd/TargetData are display values, not a substitute for full event checks. Do not run padding as an instruction.
Configurations.csv contains actual static test results; LastCycle is last WB or last retirement, NOT controller RUN cycles.
Integrate in a separate branch, preserve B75, re-run full dynamic Checker and timing. Keep physical board acceptance separate.
