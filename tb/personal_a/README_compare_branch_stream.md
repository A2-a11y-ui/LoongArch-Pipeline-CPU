# A compare branch direct IF stream
SID 2024218356: 356 and 113.

No RTL changes. This tests the formal v08 datapath core with a redirect-aware ideal instruction source, not the I-cache wrapper. Do not claim cache miss overlap coverage from this test.

Run in Windows PowerShell from repository root:

```powershell
.\tb\personal_a\run_a_branch_stream.ps1 -Repo (Get-Location).Path -VivadoBin 'D:\Vivado\2019.1\bin'
```

Expected (software-decoded reference only; XSim not yet run): 15 WB, 8 branch resolutions, 6 redirects, 1 store, 4 DMEM requests/responses. Two real dual forwarding selections, two effective load-use bubbles, nonzero MEM/branch overlap, six valid younger IF/ID instructions flushed (ST.B=2 ST.H=2 ST.W=1 ADDI.W=1), all 32 registers correct, zero errors.

The script logs source SHA256, Git HEAD/status/diff, compile/elab/sim and branch_stream_events.csv outside repository. A coverage miss is a failure; preserve log and do not relax the check.
