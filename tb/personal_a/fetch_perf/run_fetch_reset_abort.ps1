param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage3Evidence='D:\CPU_Project\review_evidence\a_fetch_stage3_20261210_130307_263',
    [string]$Stage4C2Evidence='D:\CPU_Project\review_evidence\a_fetch_stage4c2_20261210_161946_677',
    [string]$Stage4C3Evidence='D:\CPU_Project\review_evidence\a_fetch_stage4c3_20261210_163228_379',
    [string]$Stage4C7Evidence='D:\CPU_Project\review_evidence\a_fetch_stage4c7_20261210_183701_326'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$Stage3Evidence=(Resolve-Path -LiteralPath $Stage3Evidence).Path
$Stage4C2Evidence=(Resolve-Path -LiteralPath $Stage4C2Evidence).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit sources first; worktree must be clean'}
foreach($ev in @($Stage3Evidence,$Stage4C2Evidence,$Stage4C3Evidence,$Stage4C7Evidence)){
    $priorHead=(Get-Content (Join-Path $ev 'git_head.txt') -Raw).Trim()
    & git -C $Repo merge-base --is-ancestor $priorHead $head
    if($LASTEXITCODE -ne 0){throw "Evidence HEAD not ancestor: $ev"}
    foreach($r in (Import-Csv (Join-Path $ev 'sources.csv'))){
        if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Validated source changed: $($r.File)"}
    }
}
if((Get-Content (Join-Path $Stage4C7Evidence 'git_head.txt') -Raw).Trim() -ne 'bcf42bb1c7fc62a5cfd389efa2789a8fcabfe504'){throw 'Stage4C7 version mismatch'}
$tim=@(Import-Csv (Join-Path $Stage4C7Evidence 'summary.csv') | Where-Object {$_.Group -eq 'G31V' -and $_.Stage -eq 'postroute' -and $_.FlowStatus -eq 'FLOW_COMPLETE'})
if($tim.Count -ne 1 -or [double]$tim[0].InternalSetupSlackNs -lt 0 -or [double]$tim[0].InternalHoldSlackNs -lt 0){throw 'Missing G31V closed evidence'}
$old=@(Import-Csv (Join-Path $Stage3Evidence 'summary.csv'))
$prev=@(Import-Csv (Join-Path $Stage4C2Evidence 'summary.csv'))
if($old.Count -ne 12 -or @($old|Where-Object {$_.Status -ne 'PASS'}).Count -ne 0){throw 'Incomplete Stage3 evidence'}
if($prev.Count -ne 3 -or @($prev|Where-Object {$_.Status -ne 'PASS' -or [int]$_.Instructions -ne 77}).Count -ne 0 -or (($prev.Group|Sort-Object) -join ',') -ne 'G11,G21,G31'){throw 'Incomplete Stage4C2 evidence'}
$history=@(Import-Csv (Join-Path $Stage4C3Evidence 'summary.csv'))
if($history.Count -ne 9 -or @($history|Where-Object Status -ne 'PASS').Count -ne 0){throw 'Missing Stage4C3 validation'}
$candidate=Join-Path $PSScriptRoot 'candidates/valid_only/if_id_reg.v'
$b=[Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText($candidate).Replace("`r`n","`n"))
$sha=[Security.Cryptography.SHA256]::Create()
try {$actualHash=([BitConverter]::ToString($sha.ComputeHash($b))).Replace('-','')} finally {$sha.Dispose()}
if($actualHash -ne 'B27B477AEA84327CF5D02164A7B036372690E3CFEA1279CF5F4C92CAE9CE772A'){throw 'Candidate IFID source mismatch'}
$rtl=@(
'rtl/common/pc_if_controller.v','rtl/common/pipeline_control_unit.v','rtl/memory_cache/icache_if_adapter.v','rtl/memory_cache/icache_2way_latency.v',
'rtl/fpga/imem_bram.v','rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v','rtl_test_only/icache_if_adapter_fast_a.v','rtl_test_only/icache_if_adapter_credit_a.v',
'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v','rtl/common/id_ex_reg.v','rtl/common/ex_mem_reg.v','rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v','rtl/common/load_store_decode_b25.v','rtl/common/regfile.v','rtl/common/forwarding_unit.v','rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v','rtl/memory_cache/dmem_latency.v','rtl/alu_branch/alu.v','rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v','rtl_test_only/mdu_decode_v08.v','rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
 'tb/personal_a/fetch_perf/tb_a_fetch_reset_abort.v')
$files=@($rtl | ForEach-Object {(Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path})

$bench=Join-Path $PSScriptRoot 'benchmarks'
$manifest=@(Import-Csv (Join-Path $bench 'manifest.csv'))
if($manifest.Count -ne 3 -or (($manifest.Case|Sort-Object) -join ',') -ne '0,1,2'){throw 'Benchmark manifest mismatch'}
$hashFiles=$files+@((Join-Path $Repo 'rtl/common/cpu_defs.vh'),$PSCommandPath)+@(Get-ChildItem -LiteralPath $bench -File -Recurse | ForEach-Object {$_.FullName})
$hashes=@($hashFiles|ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_fetch_reset_abort_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
$Stage3Evidence | Set-Content (Join-Path $run 'stage3_evidence.txt')
$Stage4C2Evidence | Set-Content (Join-Path $run 'stage4c2_evidence.txt')
$Stage4C7Evidence | Set-Content (Join-Path $run 'stage4c7_evidence.txt')
Copy-Item -LiteralPath (Join-Path $Stage3Evidence 'summary.csv') -Destination (Join-Path $run 'stage3_summary.csv')
$hashes | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
Copy-Item -LiteralPath $bench -Destination $run -Recurse
function Invoke-XTool([string]$Tool,[string[]]$Arguments,[string]$Log){
    $old=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        & (Join-Path $VivadoBin "$Tool.bat") @Arguments 2>&1 | ForEach-Object {$_.ToString()} | Tee-Object -FilePath $Log | ForEach-Object {Write-Host $_}
        $code=$LASTEXITCODE
    } finally {$ErrorActionPreference=$old}
    if($code -ne 0){throw "$Tool exit=$code; see $Log"}
    if((Get-Content -LiteralPath $Log -Raw) -match '(?im)^\s*(ERROR:|FATAL\b|FAIL\b)'){throw "$Tool error marker; see $Log"}
}

$results=@()
try{
    foreach($c in @($manifest | Where-Object {$_.Case -in @(0,2)})){
        $case=[int]$c.Case
        $inputs=Join-Path (Join-Path $run 'benchmarks') $c.Workload
        $gold=@(Import-Csv (Join-Path $inputs 'golden_events.csv'))
        foreach($group in @('31')){
            $fast=[int]$group.Substring(0,1); $mode=[int]$group.Substring(1,1)
            $dir=Join-Path $run ($c.Workload+"_G${group}V")
            New-Item -ItemType Directory -Path $dir | Out-Null
            Copy-Item -LiteralPath (Join-Path $inputs 'program.mem') -Destination $dir
            Push-Location -LiteralPath $dir
            try{
                $inc=@();foreach($p in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $p))}
                $inc+=@('-i',(Join-Path $run 'benchmarks'))
                Invoke-XTool 'xvlog' (@('-sv')+$inc+$files) 'compile.console.txt'
                Invoke-XTool 'xelab' @('tb_a_fetch_reset_abort','-s','fetch4c3_sim','-timescale','1ns/1ps','-generic_top',('"CASE_ID={0}"' -f $case),'-generic_top',('"FAST={0}"' -f $fast),'-generic_top',('"MODE={0}"' -f $mode)) 'elab.txt'
                Invoke-XTool 'xsim' @('fetch4c3_sim','-runall') 'sim.txt'
                $actual=@(Import-Csv 'bench_events.csv')
                if($actual.Count -ne $gold.Count){throw 'Event total mismatch'}
                foreach($type in @('RETIRE','WB','STORE','BR')){
                    $a=@($actual|Where-Object event -eq $type);$b=@($gold|Where-Object event -eq $type)
                    if($a.Count -ne $b.Count){throw "$type count mismatch"}
                    for($i=0;$i -lt $b.Count;$i++){
                        if($a[$i].pc -ne $b[$i].pc -or $a[$i].field1 -ne $b[$i].field1 -or $a[$i].field2 -ne $b[$i].field2){throw "$type mismatch $i"}
                    }
                }
                $txt=Get-Content 'sim.txt' -Raw
                $kinds=if($case -eq 0){@(0,1,2,4)}else{@(3)}
                $triggers=@([regex]::Matches($txt,'(?m)^FETCH4 RESET TRIGGER KIND=(\d+) '))
                if($triggers.Count -ne $kinds.Count){throw 'Abort trigger count mismatch'}
                for($j=0;$j -lt $kinds.Count;$j++){if([int]$triggers[$j].Groups[1].Value -ne $kinds[$j]){throw 'Abort trigger sequence mismatch'}}
                if($txt -notmatch "(?m)^FETCH4 RESET VERIFIED PASS CASE=$case ABORT_RESTARTS=$($kinds.Count) ERRORS=0\s*$"){throw 'Missing abort pass marker'}
                $matches=@([regex]::Matches($txt,'(?m)^FETCH4C3 RESULT CASE=\d+ FAST=\d+ MODE=\d+ .* ERRORS=0\s*$'))
                if($matches.Count -ne 1){throw 'Missing unique benchmark result'}
                $v=@{};foreach($m in [regex]::Matches($matches[0].Value,'([A-Z_0-9]+)=(\d+)')){$v[$m.Groups[1].Value]=[int]$m.Groups[2].Value}
                if($v.CASE -ne $case -or $v.FAST -ne $fast -or $v.MODE -ne $mode -or $v.RET -ne [int]$c.Retired -or $v.WB -ne [int]$c.WB -or $v.STORE -ne [int]$c.Store -or $v.BR -ne [int]$c.Branch -or $v.REDIRECT -ne [int]$c.Redirect -or $v.MDU -ne [int]$c.MDU -or $v.DMEM -ne [int]$c.DMEM -or $v.CYCLES -le 0 -or $v.REQ -ne ($v.RESP+$v.CANCEL)){throw 'Benchmark result mismatch'}
                $rd=@([regex]::Matches($txt,"(?m)^FETCH4C3 REDIRECT FAST=$fast COUNT=(\d+) RAW_EDGE_REQUESTS=(\d+) MAX_INFLIGHT=(\d+)\s*$"))
                if($rd.Count -ne 1){throw 'Missing redirect result'}
                $rv=$rd[0].Groups
                if([int]$rv[1].Value -ne [int]$c.Redirect -or ($fast -ne 3 -and [int]$rv[2].Value -ne 0) -or [int]$rv[3].Value -gt $(if($fast -eq 1){1}else{2})){throw 'Redirect coverage mismatch'}
                if($fast -eq 1){
                    $frozen=@($old|Where-Object {$_.Workload -eq $c.Workload -and $_.Group -eq 'G11'})
                    if($frozen.Count -ne 1 -or [int]$frozen[0].Cycles -ne $v.CYCLES){throw 'G11 frozen cycle mismatch'}
                    foreach($pair in @('Instructions:RET','WB:WB','Store:STORE','Branch:BR','RawStall:RAW','LoadBubble:LOAD','RawLoadOverlap:RAW_LOAD_OVERLAP','MemHold:MEM_HOLD','MduHold:MDU_HOLD','IfHold:IF_HOLD','EmptyReady:EMPTY_READY','FwdMem:FWD_MEM','FwdWb:FWD_WB','Shadow:SHADOW','Requests:REQ','Responses:RESP','Canceled:CANCEL','IfOverlap:IF_OVERLAP','CacheHit:HIT','CacheMiss:MISS','RefillWords:REFILL','Backing:BACKING')){
                        $k=$pair.Split(':');if([int]($frozen[0].($k[0])) -ne $v[$k[1]]){throw "Frozen G11 counter mismatch: $($k[0])"}
                    }
                }
                $warnings=@(Select-String -Path 'compile.console.txt','elab.txt','sim.txt' -Pattern 'WARNING:').Count
                $results += [pscustomobject]@{Workload=$c.Workload;Group="G${group}V";RawRedirectRequests=[int]$rv[2].Value;MaxInflight=[int]$rv[3].Value;Instructions=$v.RET;WB=$v.WB;Store=$v.STORE;Branch=$v.BR;Cycles=$v.CYCLES;CPI=[math]::Round($v.CYCLES/$v.RET,4);RawStall=$v.RAW;LoadBubble=$v.LOAD;RawLoadOverlap=$v.RAW_LOAD_OVERLAP;MemHold=$v.MEM_HOLD;MduHold=$v.MDU_HOLD;IfHold=$v.IF_HOLD;EmptyReady=$v.EMPTY_READY;FwdMem=$v.FWD_MEM;FwdWb=$v.FWD_WB;Shadow=$v.SHADOW;Requests=$v.REQ;Responses=$v.RESP;Canceled=$v.CANCEL;IfOverlap=$v.IF_OVERLAP;CacheHit=$v.HIT;CacheMiss=$v.MISS;RefillWords=$v.REFILL;Backing=$v.BACKING;Warnings=$warnings;Status='PASS'}
                $historic=@($history|Where-Object {$_.Workload -eq $c.Workload -and $_.Group -eq "G$group"})
                if($historic.Count -ne 1){throw 'Missing historic group'}
                $new=$results[-1]
                foreach($p in $new.PSObject.Properties){
                    if($p.Name -ne 'Group' -and [string]$p.Value -ne [string]($historic[0].($p.Name))){throw "IFID candidate counter mismatch $($c.Workload) G$group $($p.Name): old=$($historic[0].($p.Name)) new=$($p.Value)"}
                }
                Write-Host "FETCH4 RESET $($c.Workload) G${group}V VERIFIED PASS CYCLES=$($v.CYCLES)"
            }finally{Pop-Location}
        }
    }
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw 'Source changed during run'}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')
    $results | Format-Table Workload,Group,Instructions,Cycles,CPI,RawStall,FwdMem,FwdWb,Warnings,Status -AutoSize | Out-Host
    Write-Host 'FETCH RESET ABORT VERIFIED PASS WORKLOADS=2/2 CONFIGURATIONS=2/2 ABORT_RESTARTS=5 RETIRED=294 WB=193 STORE=1 BR=100 EXACT_COUNTERS=2/2 ERRORS=0'
}finally{Write-Host "Evidence: $run"}
