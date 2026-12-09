# A01 — personal ADDI.W smoke test

Baseline: feature/pipeline-cpu-integration, f07c353 (PR #45).
This folder adds simulation-only files. No existing RTL is modified.

- `programs/a01_addi.mem`: one executable instruction, padded with 255 NOP words for BRAM initialization. PROGRAM_WORDS=1 prevents issuing padding.
- `golden_a.csv`: independently calculated expected values, not simulation evidence. The same expected values are registered in the scoreboard in the testbench.
- `tb_personal_a.v`: real pipeline_cpu_fpga + existing v09_commit_scoreboard.
- `results_a.csv`: created by the simulation; not included until a real run. Each run overwrites this A01 result.

If your repository root differs from D:/CPU_Project/LoongArch-Pipeline-CPU, edit both path parameters in the new testbench. Add the testbench to sim_1, use existing scoreboard, set simulation top to tb_personal_a, clear old sim_1 generic overrides, and Run All. Do not change the synthesis top or formal ROM.

Static review only; Vivado/xsim not executed in the preparation environment.
