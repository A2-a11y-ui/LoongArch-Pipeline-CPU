param(
    [string]$Repo=(Join-Path $PSScriptRoot '../../..'),
    [string]$VivadoBin='D:\Vivado\2019.1\bin',
    [string]$Stage2Evidence='D:\CPU_Project\review_evidence\a_fetch_stage2_20261210_124849_828',
    [string]$CreditEvidence='D:\CPU_Project\review_evidence\a_fetch_stage4c1_20261210_160919_300',
    [string]$Stage4C2Evidence='D:\CPU_Project\review_evidence\a_fetch_stage4c2_20261210_161946_677'
)
$ErrorActionPreference='Stop'
$Repo=(Resolve-Path -LiteralPath $Repo).Path
$VivadoBin=(Resolve-Path -LiteralPath $VivadoBin).Path
$head=(& git -C $Repo rev-parse HEAD).Trim()
if($LASTEXITCODE -ne 0 -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Commit sources first; worktree must be clean'}
$expected=@{
    'rtl/memory_cache/icache_if_adapter.v'='B6CF48660BFDF3A5AD6F8A558FBB307F3D230808D4DAB6859388C7343E7D234F'
    'rtl/memory_cache/icache_2way_latency.v'='54070C1613A54B81A12BB7FC9718B475BC1C41C01E06EA9D2A17DB1C12A5ACC3'
    'rtl/fpga/imem_bram.v'='5CFC4A53BDA6FA45A592E7BC0D3386373F2276A9DDFBAC44C5B9B702F25CD69E'
    'rtl/common/pc_if_controller.v'='D2D9266650AFD4B49037D128071F1A48141F90DCF1AD4473D06E2137DD2BA0EA'
    'rtl/common/pipeline_control_unit.v'='5A91B01424B286CBD071391F313C160A4D1B85317596956FAD2CECABB0B89C97'
    'tb/personal_a/programs/v09_isa45_full.mem'='30DE74682888F0E18C347B432035DFC23340C93745B3C8E9E2F5694D9E1F208F'
    'tb/personal_a/golden_v09_isa45.csv'='3E796E88A9B732F1961C948C20648BB916EF9ADCB94C7ACE23025FA3FEBF6905'
    'rtl/fpga/pipeline_cpu_fpga.v'='B48AE63D59293097A8CD2B206CE9B3817CCBD90A9B8242F27C882CE4D971D56B'
    'rtl_test_only/icache_if_adapter_fast_a.v'='6CCB2E60F7709A89834254590A26FFBDBD1E183F0B51E78C4B76E9D2F023EE02'
    'tb/personal_a/forwarding/golden_isa45_retire.csv'='5BEEA06272B368F1797761BD46622BD0029D6B464E796CC70840F600529F23C0'
    'rtl_test_only/branch_resolve_v04.v'='1EDC13A04AE4DC1702A096857EC3BDACB4D0159D2B038F3709655F8EAA7687C6'
    'rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v'='3F694CB7C0F52D14BCC349742BFFB3E668D9DACE3BA9CCF116388C88645E2A8F'
    'rtl_test_only/pipeline_cpu_fpga_fetch_a.v'='BBF214D2BA13284E351D8CCB00A1298902952B46543332CE4D4BD9424602FB05'
    'tb/personal_a/fetch_perf/tb_a_fetch_isa45.v'='32AFB1C51B8872475B6659575D4FADA7779C9EA80E3D0C7203648C5F8D094C8E'
    'rtl_test_only/icache_if_adapter_credit_a.v'='522897B4107440A0382AE0C58DD53CD734711D8544BFDDE29462B01D40DF166D'
    'rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v'='AD8A3FDCABFAF6E5B2591F71D62162B89E88FA61D43AA0A5BD831052C2AC5C52'
    'tb/personal_a/fetch_perf/tb_a_fetch_timing_isa45.v'='1E6F5F601940368A0E183D5F24817229C9FF6EB77D117F779E1BA5144A050A3C'
 }
function Get-NormalizedHash([string]$path){
    $b=[Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText($path).Replace("`r`n","`n"))
    $s=[Security.Cryptography.SHA256]::Create()
    try {return ([BitConverter]::ToString($s.ComputeHash($b))).Replace('-','')} finally {$s.Dispose()}
}
foreach($k in $expected.Keys){
    if((Get-NormalizedHash (Join-Path $Repo $k)) -ne $expected[$k]){throw "Frozen source mismatch: $k; do not overwrite existing RTL"}
}
foreach($ev in @($Stage2Evidence,$CreditEvidence,$Stage4C2Evidence)){
    $priorHead=(Get-Content (Join-Path $ev 'git_head.txt') -Raw).Trim()
    & git -C $Repo merge-base --is-ancestor $priorHead $head
    if($LASTEXITCODE -ne 0){throw "Evidence HEAD not ancestor: $ev"}
}
$old=@(Import-Csv (Join-Path $Stage2Evidence 'summary.csv'))
if($old.Count -ne 4 -or @($old|Where-Object {$_.Status -ne 'PASS'}).Count -ne 0 -or @($old|Where-Object {$_.Group -eq 'G11' -and [int]$_.Cycles -eq 685}).Count -ne 1){throw 'Stage2 evidence incomplete'}
foreach($r in (Import-Csv (Join-Path $Stage2Evidence 'sources.csv'))){
    if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Stage2 source changed: $($r.File)"}
}
foreach($r in (Import-Csv (Join-Path $CreditEvidence 'source_hashes.csv'))){
    if((Get-FileHash -LiteralPath (Join-Path $Repo $r.Path) -Algorithm SHA256).Hash -ne $r.SHA256){throw "Credit source changed: $($r.Path)"}
}
$prior=@(Import-Csv (Join-Path $Stage4C2Evidence 'summary.csv'))
if($prior.Count -ne 3 -or @($prior|Where-Object Status -ne 'PASS').Count -ne 0){throw 'Missing validated Stage4C2 results'}
foreach($r in (Import-Csv (Join-Path $Stage4C2Evidence 'sources.csv'))){
    if((Get-FileHash -LiteralPath $r.File -Algorithm SHA256).Hash -ne $r.SHA256){throw "Stage4C2 source changed: $($r.File)"}
}
if((Get-NormalizedHash (Join-Path $Repo 'rtl/common/if_id_reg.v')) -ne 'E91E98BE9EA6496B00E1CAE253FD3E57CD4EFF102AB84633873148827CE02343'){throw 'Original IFID mismatch'}
$candidate=Join-Path $PSScriptRoot 'candidates/valid_only/if_id_reg.v'
$unit=Join-Path $PSScriptRoot 'tb_a_ifid_valid_only.v'
if((Get-NormalizedHash $candidate) -ne 'B27B477AEA84327CF5D02164A7B036372690E3CFEA1279CF5F4C92CAE9CE772A' -or (Get-NormalizedHash $unit) -ne 'CDD9FE3EB62A9F057DAC6675C73CF95D3AA1231A8D26CD78F5AEF167EBAEBEB1'){throw 'Candidate/unit source mismatch'}

$rtl=@(
'rtl/common/pc_if_controller.v','rtl/common/pipeline_control_unit.v','rtl/memory_cache/icache_if_adapter.v','rtl/memory_cache/icache_2way_latency.v',
'rtl/fpga/imem_bram.v','rtl_test_only/pipeline_cpu_fpga_fetch_timing_a.v','rtl_test_only/icache_if_adapter_fast_a.v','rtl_test_only/icache_if_adapter_credit_a.v','tb/pipeline_cpu/v09_commit_scoreboard.v',
'tb/personal_a/fetch_perf/candidates/valid_only/if_id_reg.v','rtl/common/id_ex_reg.v','rtl/common/ex_mem_reg.v','rtl/common/mem_wb_reg.v',
'rtl/common/decoder.v','rtl/common/load_store_decode_b25.v','rtl/common/regfile.v','rtl/common/forwarding_unit.v','rtl/common/load_use_hazard_unit.v',
'rtl/memory_cache/imm_gen.v','rtl/memory_cache/dmem_latency.v','rtl/alu_branch/alu.v','rtl/alu_branch/mdu_iterative.v',
'rtl_test_only/branch_resolve_v04.v','rtl_test_only/mdu_decode_v08.v','rtl_test_only/pipeline_cpu_core_v08_mdu_datapath.v',
 'tb/personal_a/fetch_perf/tb_a_fetch_timing_isa45.v')
$files=@($rtl | ForEach-Object {(Resolve-Path -LiteralPath (Join-Path $Repo $_)).Path})
$rom=Join-Path $Repo 'tb/personal_a/programs/v09_isa45_full.mem'
$gold=Join-Path $Repo 'tb/personal_a/golden_v09_isa45.csv'
$retire=Join-Path $Repo 'tb/personal_a/forwarding/golden_isa45_retire.csv'
$hashFiles=$files+@($unit,(Join-Path $Repo 'rtl/common/if_id_reg.v'),(Join-Path $Repo 'rtl/fpga/pipeline_cpu_fpga.v'),(Join-Path $Repo 'rtl/common/cpu_defs.vh'),$rom,$gold,$retire,$PSCommandPath)
foreach($tool in @('xvlog','xelab','xsim')){if(!(Test-Path -LiteralPath (Join-Path $VivadoBin "$tool.bat"))){throw "Missing $tool"}}
$run=Join-Path (Split-Path $Repo -Parent) ('review_evidence\a_fetch_stage4c6_isa45_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Path $run | Out-Null
$head | Set-Content (Join-Path $run 'git_head.txt')
& git -C $Repo status --short --branch | Set-Content (Join-Path $run 'git_status.txt')
$hashes=@($hashFiles | ForEach-Object {[pscustomobject]@{File=$_;SHA256=(Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash}})
$hashes | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'sources.csv')
foreach($f in @($rom,$gold,$retire)){Copy-Item -LiteralPath $f -Destination $run}
$g=@(Import-Csv (Join-Path $run 'golden_v09_isa45.csv'))
$r=@(Import-Csv (Join-Path $run 'golden_isa45_retire.csv'))
if($r.Count -ne 77 -or $g.Count -ne 79){throw 'Golden count mismatch'}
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
try {
    $udir=Join-Path $run 'ifid_unit'
    New-Item -ItemType Directory -Path $udir | Out-Null
    $refText=[IO.File]::ReadAllText((Join-Path $Repo 'rtl/common/if_id_reg.v'))
    if(([regex]::Matches($refText,'\bmodule\s+if_id_reg\s*\(')).Count -ne 1){throw 'Original module name mismatch'}
    $refText=[regex]::Replace($refText,'\bmodule\s+if_id_reg\s*\(','module if_id_reg_reference (')
    $refFile=Join-Path $udir 'if_id_reg_reference.v'
    [IO.File]::WriteAllText($refFile,$refText,[Text.Encoding]::ASCII)
    Push-Location -LiteralPath $udir
    try {
        Invoke-XTool 'xvlog' @('-sv',$refFile,$candidate,$unit) 'compile.console.txt'
        Invoke-XTool 'xelab' @('tb_a_ifid_valid_only','-s','ifid_unit','-timescale','1ns/1ps') 'elab.txt'
        Invoke-XTool 'xsim' @('ifid_unit','-runall') 'sim.txt'
        if((Get-Content 'sim.txt' -Raw) -notmatch '(?m)^FETCH4C6 IFID VERIFIED PASS STEPS=16384 VALID=\d+ FLUSH=\d+ FLUSH_STALL=\d+ INVALID_NONZERO=\d+ ERRORS=0\s*$'){throw 'IFID unit PASS missing'}
    } finally {Pop-Location}
    foreach($group in @("21","31")){
        $fast=[int]$group.Substring(0,1)
        $mode=[int]$group.Substring(1,1)
        $dir=Join-Path $run "G${group}V"
        New-Item -ItemType Directory -Path $dir | Out-Null
        Copy-Item -LiteralPath (Join-Path $run 'v09_isa45_full.mem') -Destination $dir
        Push-Location -LiteralPath $dir
        try {
            $inc=@();foreach($d in @('rtl/common','rtl/alu_branch','rtl_test_only')){$inc+=@('-i',(Join-Path $Repo $d))}
            Invoke-XTool 'xvlog' (@('-sv')+$inc+$files) 'compile.console.txt'
            Invoke-XTool 'xelab' @('tb_a_fetch_timing_isa45','-s','fwd4_sim','-timescale','1ns/1ps','-generic_top',('"MODE={0}"' -f $mode),'-generic_top',('"FAST={0}"' -f $fast)) 'elab.txt'
            Invoke-XTool 'xsim' @('fwd4_sim','-runall') 'sim.txt'
            $txt=Get-Content -LiteralPath 'sim.txt' -Raw
            if($txt -notmatch '(?m)^ALL TESTS PASSED \(V0\.9 FPGA CPU ISA45 instruction regression; load-use directed coverage separate\)\s*$'){throw "Missing ISA45 PASS mode=$mode"}
            if($txt -notmatch '(?m)^V09 ISA45 RESULT TYPES=45/45 WB=59/59 STORE=5/5 BR=15/15 REDIRECT=9 MDU=7/7 DMEM=13/13 LOAD_USE=\d+ CACHE_HIT=\d+ CACHE_MISS=\d+ OTHER_ERRORS=0 SB_ERRORS=0\s*$'){throw "ISA45 count mismatch mode=$mode"}
            $actual=@(Import-Csv 'isa45_events.csv')
            foreach($type in 'WB','STORE','BR'){
                $a=@($actual | Where-Object {$_.event -eq $type});$b=@($g | Where-Object {$_.event -eq $type})
                if($a.Count -ne $b.Count){throw "$type count mismatch mode=$mode"}
                for($i=0;$i -lt $b.Count;$i++){
                    if($a[$i].pc -ne $b[$i].pc -or $a[$i].field1 -ne $b[$i].field1 -or $a[$i].field2 -ne $b[$i].field2){throw "$type golden mismatch mode=$mode index=$i"}
                }
            }
            if($actual.Count -ne $g.Count){throw 'Unexpected extra architectural event'}
            $rr=@([regex]::Matches($txt,"(?m)^FWD4 RETIRE MODE=$mode INDEX=(\d+) PC=([0-9a-fA-F]{8}) CYCLE=(\d+)\s*$"))
            if($rr.Count -ne 77){throw 'Retirement trace count mismatch'}
            $last=0
            for($i=0;$i -lt 77;$i++){
                $v=$rr[$i].Groups
                if([int]$v[1].Value -ne $i -or $v[2].Value -ne $r[$i].PC -or [int]$v[3].Value -le $last){throw "Retirement trace mismatch mode=$mode index=$i"}
                $last=[int]$v[3].Value
            }
            $m=@([regex]::Matches($txt,"(?m)^FWD4 RESULT MODE=$mode RETIRED=77 CYCLES=(\d+) RAW_STALL=(\d+) LOAD_BUBBLE=(\d+) OVERLAP=(\d+) MEM_HOLD=(\d+) MDU_HOLD=(\d+) IF_HOLD=(\d+) FWD_MEM=(\d+) FWD_WB=(\d+) SHADOW=(\d+) CACHE_HIT=(\d+) CACHE_MISS=(\d+) REFILL_WORDS=(\d+) BACKING=(\d+)\s*$"))
            if($m.Count -ne 1){throw 'Missing or repeated performance result'}
            $v=$m[0].Groups
            if([int]$v[1].Value -ne $last){throw 'Cycle boundary mismatch'}
            if($mode -eq 1 -and [int]$v[2].Value -ne 0){throw 'ON interlock unexpectedly active'}
            if($mode -eq 0 -and ([int]$v[8].Value -ne 0 -or [int]$v[9].Value -ne 0 -or [int]$v[10].Value -ne 0)){throw 'OFF forwarding unexpectedly active'}
            $im=@([regex]::Matches($txt,"(?m)^FETCH2 IF FAST=$fast MODE=$mode REQ=(\d+) RESP=(\d+) CANCEL=(\d+) OVERLAP=(\d+) EMPTY_READY=(\d+) DELIVERY=(\d+)\s*$"))
            if($im.Count -ne 1){throw 'IF accounting marker missing'}
            $iv=$im[0].Groups
            if([int]$iv[1].Value -ne ([int]$iv[2].Value+[int]$iv[3].Value)){throw 'IF accounting mismatch'}
            if($fast -eq 1 -and $last -ne 685){throw 'Frozen G11 cycle mismatch'}
            $rd=@([regex]::Matches($txt,"(?m)^FETCH4C2 REDIRECT FAST=$fast COUNT=9 RAW_EDGE_REQUESTS=(\d+) MAX_INFLIGHT=(\d+)\s*$"))
            if($rd.Count -ne 1){throw 'Redirect coverage missing'}
            $rv=$rd[0].Groups
            if($fast -ne 3 -and [int]$rv[1].Value -ne 0){throw 'Direct redirect accepted request'}
            $warnings=@(Select-String -Path 'compile.console.txt','elab.txt','sim.txt' -Pattern 'WARNING:').Count
            $results += [pscustomobject]@{Group="G${group}V";RawRedirectRequests=[int]$rv[1].Value;MaxInflight=[int]$rv[2].Value;Fast=$fast;Mode=$mode;Requests=[int]$iv[1].Value;Responses=[int]$iv[2].Value;Canceled=[int]$iv[3].Value;IfOverlap=[int]$iv[4].Value;EmptyReady=[int]$iv[5].Value;Delivery=[int]$iv[6].Value;Instructions=77;WB=59;Store=5;Branch=15;Cycles=$last;CPI=[math]::Round($last/77,4);RawStall=[int]$v[2].Value;LoadBubble=[int]$v[3].Value;Overlap=[int]$v[4].Value;MemHold=[int]$v[5].Value;MduHold=[int]$v[6].Value;IfHold=[int]$v[7].Value;FwdMem=[int]$v[8].Value;FwdWb=[int]$v[9].Value;Shadow=[int]$v[10].Value;CacheHit=[int]$v[11].Value;CacheMiss=[int]$v[12].Value;RefillWords=[int]$v[13].Value;Backing=[int]$v[14].Value;Warnings=$warnings;Status='PASS'}
            $historic=@($prior|Where-Object Group -eq "G$group")
            if($historic.Count -ne 1){throw 'Missing historic group'}
            $new=$results[-1]
            foreach($p in $new.PSObject.Properties){
                if($p.Name -ne 'Group' -and [string]$p.Value -ne [string]($historic[0].($p.Name))){throw "IFID candidate counter mismatch G$group $($p.Name): old=$($historic[0].($p.Name)) new=$($p.Value)"}
            }
            $oldTrace=@(Get-Content (Join-Path $Stage4C2Evidence "G$group\sim.txt") | Where-Object {$_ -match '^FWD4 RETIRE '})
            $newTrace=@(Get-Content 'sim.txt' | Where-Object {$_ -match '^FWD4 RETIRE '})
            if($oldTrace.Count -ne 77 -or $newTrace.Count -ne 77 -or ($oldTrace -join "`n") -cne ($newTrace -join "`n")){throw 'Retirement cycle trace mismatch'}
            Write-Host "FETCH4C6 G${group}V VERIFIED PASS RETIRED=77 WB=59 STORE=5 BR=15 WARNINGS=$warnings"
        } finally {Pop-Location}
    }
    foreach($h in $hashes){if((Get-FileHash -LiteralPath $h.File -Algorithm SHA256).Hash -ne $h.SHA256){throw 'Source changed during run'}}
    if((& git -C $Repo rev-parse HEAD).Trim() -ne $head -or @(& git -C $Repo status --porcelain).Count -ne 0){throw 'Repository changed during run'}
    $results | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $run 'summary.csv')
    $results | Format-List | Out-Host
    Write-Host 'FETCH STAGE4C6 ISA45 VERIFIED PASS GROUPS=2/2 RETIRED=154 WB=118 STORE=10 BR=30 EXACT_RETIRE_TRACE=2/2 ERRORS=0'
} finally {Write-Host "Evidence: $run"}
