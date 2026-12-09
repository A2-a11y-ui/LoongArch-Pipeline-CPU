# A 2024218356: cross-cache-line compare branch test

Simulation only; no RTL changes. Four taken branches at 0x100c, 0x102c, 0x104c, 0x106c skip whole cold fall-through lines and target the following line. Uses real pipeline_cpu_fpga, icache_if_adapter, icache_2way_latency, imem_bram and DMEM. No force, mock cache, or injected redirect.

Expected architecture: 20 delivered instructions, 4 resolved/taken branches, 15 WB, 1 store, 2 DMEM requests and responses, 32 final registers, done=1 fault=0. Wrong-path ST.B/ST.H/ST.W/ADDI.W must never be delivered. The scoreboard and exact delivered PC/instruction checks are both required.

Each redirect must overlap a cold miss launch or active miss of the fall-through request, enter DRAIN, block response and request handshakes during drain, issue the first new request at the correct target, and deliver the target first. Cold launch must refill exactly four words before new request. LAUNCH and ACTIVE are counted separately: only their sum=4 is required. ACTIVE=0 does NOT demonstrate redirect during an already-running refill; existing adapter directed tests may cover this independently but are not equivalent to an integrated branch. Never weaken coverage if overlap does not occur: inspect events and waveform first.

Run from repo with Windows PowerShell 5.1:
` .\tb\personal_a\run_a_branch_cache.ps1 -Repo "D:\CPU_Project\LoongArch-Pipeline-CPU" -VivadoBin "D:\Vivado\2019.1\bin" `

Output goes to a new external review_evidence directory. ROM is copied into run directory. Files: branch_cache_events.csv, branch_cache_arch_events.csv, summary.csv, logs, sources.csv, rom_hash.csv, git status/head/diff. The test is generated and independently checked against instruction semantics, not yet compiled/run in Vivado.
