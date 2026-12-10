"""A25 release regression and handoff. Python 3.8+, Windows PowerShell/Vivado 2019.1.
--check-inputs is read-only and never claims simulation PASS.
"""
import argparse, csv, datetime, hashlib, pathlib, re, shutil, subprocess, sys, zipfile, locale
P = pathlib.Path
CANDIDATE = '6c3f8c08f73e6b3e5a111daee5c029bdc3334e22'
BASE = 'ca5d1ab'
PC0 = 0x1000
MASK = 0xffffffff
INSTRUCTIONS = 'ADD.W SUB.W ADDI.W SLT SLTU SLTI SLL.W SRL.W SRA.W BEQ BNE B BL JIRL BLT BGE BLTU BGEU SLTUI MUL.W MULH.W DIV.W MOD.W XORI LU12I.W'.split()
PLANS = [
 ('a25_v0','run_batch1.ps1',0,0,9,'CASES=9/9 WB=24/24 FETCH=24/24'),
 ('a25_v0_branch','run_batch2.ps1',0,9,9,'CASES=9/9 WB=29/29 BR=9/9 REDIRECT=9/9'),
 ('a25_v0_final','run_batch3.ps1',0,18,7,'CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4'),
 ('a25_v1_arith','run_v1_batch1.ps1',1,0,9,'CASES=9/9 WB=26/26 FETCH=26/26 ERRORS=0 WARNINGS=0'),
 ('a25_v1_branch','run_v1_batch2.ps1',1,9,9,'CASES=9/9 WB=34/34 BR=15/15 REDIRECT=9/9 ERRORS=0 WARNINGS=0'),
 ('a25_v1_final','run_v1_batch3.ps1',1,18,7,'CASES=7/7 WB=17/17 FETCH=17/17 MDU_START=4/4 MDU_RESULT=4/4 ERRORS=0 WARNINGS=0'),
 ('a25_v2_arith','run_v2_batch1.ps1',2,0,9,'CASES=9 CONFIGURATIONS=18/18 WB=144/144 FETCH=144/144 EX=144/144 G31V_WB_A=9/9 MEM_B=7/7 DUAL=9/9 RESULT_MEM=9/9 ERRORS=0 WARNINGS=0'),
 ('a25_v2_branch','run_v2_batch2.ps1',2,9,9,'CASES=9 CONFIGURATIONS=18/18 WB=90/90 BR=38/38 REDIRECT=26/26 RETIRE=124/124 G31V_FIRST_FLUSH=9/9 G31V_FIRST_FWD=7/7 ERRORS=0 WARNINGS=0'),
 ('a25_v2_final','run_v2_batch3.ps1',2,18,7,'CASES=7 CONFIGURATIONS=14/14 WB=112/112 FETCH=112/112 EX=112/112 MDU_START=16/16 MDU_RESULT=16/16 G31V_FIRST_MDU_FWD=4/4 SECOND_MDU_FWD=4/4 DUAL=2/2 RESULT_MEM=7/7 ERRORS=0 WARNINGS=0')]

def require(ok, msg):
    if not ok: raise RuntimeError(str(msg))
def H(x): return f'{x & MASK:08X}'
def sx(x,n): return x-(1<<n) if x&(1<<(n-1)) else x
def text(p):
    b=P(p).read_bytes()
    return b.decode('utf-16') if b.startswith((b'\xff\xfe',b'\xfe\xff')) else b.decode('utf-8-sig',errors='strict')
def rows(p): return list(csv.DictReader(text(p).splitlines()))
def sha(p): return hashlib.sha256(P(p).read_bytes()).hexdigest().upper()
def csvout(p, rs, fields=None):
    with P(p).open('w',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=fields or list(rs[0]));w.writeheader();w.writerows(rs)
def seq(rs, cid):
    r=sorted([x for x in rs if int(x['CaseId'])==cid],key=lambda x:int(x['Index']))
    require([int(x['Index']) for x in r]==list(range(len(r))),f'Bad index {cid}')
    return r

def interpret(words):
    """Independent architectural model for exactly the instruction subset in A25."""
    r=[0]*32; pc=PC0; end=pc+4*len(words); wb=[]; br=[]; md=[]; trace=[]; names=[]
    while pc!=end:
        require(PC0<=pc<end and pc%4==0 and len(trace)<256,'Invalid program control flow')
        w=words[(pc-PC0)//4]; trace.append((pc,w)); nxt=pc+4
        rd=w&31; a=r[(w>>5)&31]; b=r[(w>>10)&31]; imm=(w>>10)&4095; si=sx(imm,12); sa=sx(a,32); sb=sx(b,32); op=w>>15; top=w>>26; value=None; name=None; mdu=None
        if w>>25==0x0a: name='LU12I.W';value=((w>>5)&0xfffff)<<12
        elif w>>22==0x0a:name='ADDI.W';value=a+si
        elif w>>22==0x08:name='SLTI';value=int(sa<si)
        elif w>>22==0x09:name='SLTUI';value=int(a<(si&MASK))
        elif w>>22==0x0f:name='XORI';value=a^imm
        elif top in (0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b):
            take=True; off=4*sx((w>>10)&0xffff,16)
            if top==0x13:name='JIRL';nxt=(a+off)&MASK;value=pc+4
            elif top in (0x14,0x15):
                name='B' if top==0x14 else 'BL';nxt=(pc+4*sx(((w&1023)<<16)|((w>>10)&0xffff),26))&MASK
                if top==0x15:rd=1;value=pc+4
            else:
                name,take={0x16:('BEQ',a==r[rd]),0x17:('BNE',a!=r[rd]),0x18:('BLT',sa<sx(r[rd],32)),0x19:('BGE',sa>=sx(r[rd],32)),0x1a:('BLTU',a<r[rd]),0x1b:('BGEU',a>=r[rd])}[top]
                if take:nxt=(pc+off)&MASK
            br.append((pc,int(take),nxt if take else 0))
        elif op in (0x38,0x39,0x40,0x41):
            name,mdu={0x38:('MUL.W',0),0x39:('MULH.W',1),0x40:('DIV.W',3),0x41:('MOD.W',5)}[op]
            if op==0x38:value=sa*sb
            elif op==0x39:value=(sa*sb)>>32
            else:
                require(sb!=0 and not (sa==-(1<<31) and sb==-1),'Unspecified division result')
                q=abs(sa)//abs(sb);q=-q if (sa<0)!=(sb<0) else q
                value=q if op==0x40 else sa-q*sb
            md.append((pc,mdu,a,b,value&MASK))
        else:
            require(op in (0x20,0x22,0x24,0x25,0x2e,0x2f,0x30),f'Unsupported word {H(w)}')
            name,value={0x20:('ADD.W',a+b),0x22:('SUB.W',a-b),0x24:('SLT',int(sa<sb)),0x25:('SLTU',int(a<b)),0x2e:('SLL.W',a<<(b&31)),0x2f:('SRL.W',a>>(b&31)),0x30:('SRA.W',sa>>(b&31))}[op]
        names.append(name)
        if value is not None and rd:
            r[rd]=value&MASK;wb.append((pc,rd,r[rd]))
        pc=nxt
    return wb,br,md,trace,r,names

def load_cases(root):
    personal=root/'tb/personal_a'; allcases={}
    for batch,script,v,first,count,marker in PLANS:
        d=personal/batch; cs=rows(d/'cases.csv'); branch=(d/'golden_wb.csv').exists()
        gold=rows(d/('golden_wb.csv' if branch else 'golden.csv'))
        brrows=rows(d/'golden_branch.csv') if (d/'golden_branch.csv').exists() else []
        traces=rows(d/'golden_trace.csv') if (d/'golden_trace.csv').exists() else []
        ids=[3*i+v for i in range(first,first+count)]
        require([int(c['CaseId']) for c in cs]==ids,batch+' IDs')
        for rr in (gold,brrows,traces):require(all(int(x['CaseId']) in ids for x in rr),batch+' unexpected Golden ID')
        for c,cid in zip(cs,ids):
            require(c['Instruction']==INSTRUCTIONS[cid//3],f'Instruction mapping {cid}')
            mem=(d/c['Mem']).resolve();require(mem.is_relative_to(personal.resolve()) if hasattr(mem,'is_relative_to') else personal.resolve() in mem.parents,'ROM outside personal_a')
            s=text(mem).split(); require(all(re.fullmatch('[0-9a-fA-F]{8}',x) for x in s),f'ROM syntax {cid}')
            words=[int(x,16) for x in s]; n=int(c['ProgramWords']);end=PC0+4*n
            require(n>0 and len(words)==(n+3)//4*4 and words[n:]==[0x02800000]*(len(words)-n),f'ROM size/padding {cid}')
            require(int(c.get('RomWords',len(words)))==len(words) and int(c.get('EndPC',H(end)),16)==end,f'ROM metadata {cid}')
            wb,br,md,trace,regs,names=interpret(words[:n]);g=seq(gold,cid)
            require(c['Instruction'] in names,f'Target not executed {cid}')
            require(wb==[(int(x['PC'],16),int(x['Rd']),int(x['Data'],16)) for x in g],f'WB model mismatch {cid}')
            for x in g:
                if 'Word' in x:require(int(x['Word'],16)==words[(int(x['PC'],16)-PC0)//4],f'Golden word mismatch {cid}')
            expectedbr=[(int(x['PC'],16),int(x['Taken']),int(x['Target'],16)) for x in seq(brrows,cid)]
            if batch=='a25_v0_branch':expectedbr=[(int(c['BranchPC'],16),int(c['Taken']),int(c['BranchTarget'],16))]
            require(br==expectedbr,f'Branch model mismatch {cid}')
            if traces:require(trace==[(int(x['PC'],16),int(x['Word'],16)) for x in seq(traces,cid)],f'Trace mismatch {cid}')
            for key,val in [('WBCount',len(wb)),('BranchCount',len(br)),('RedirectCount',sum(x[1] for x in br)),('MduCount',len(md)),('RetireCount',len(trace))]:
                if key in c:require(int(c[key])==val,f'{key} mismatch {cid}')
            rd=int(c.get('TargetRd',5));require(regs[rd]==int(c['TargetData'],16) and wb[-1][1:]==(rd,regs[rd]),f'Target mismatch {cid}')
            allcases[cid]=dict(batch=batch,c=c,mem=mem,n=n,words=words,wb=wb,br=br,md=md,trace=trace,regs=regs,rd=rd)
    require(sorted(allcases)==list(range(75)),'Incomplete IDs')
    for key,expected in [('wb',320),('br',43),('md',16)]:require(sum(len(x[key]) for x in allcases.values())==expected,f'Combined {key}')
    require(sum(sum(y[1] for y in x['br']) for x in allcases.values())==31,'Combined redirect')
    print('A25 INPUT MODEL PASS CASES=75 WB=320 BR=43 REDIRECT=31 MDU=16 (not RTL simulation)')
    return allcases

def git(root,*args):return subprocess.check_output(['git','-C',str(root),*args],encoding='utf-8',errors='strict').strip()
def clean(root,head):require(git(root,'rev-parse','HEAD')==head and not git(root,'status','--porcelain'),f'Wrong HEAD/dirty checkout: {root}')
def check_hashes(p,allowed,field):
    rs=rows(p);require(bool(rs),f'Empty hash records {p}');out={}
    for r in rs:
        f=P(r['Path']).resolve();require(any(f==a or a in f.parents for a in allowed),f'Hash path outside allowed roots: {f}')
        require(sha(f)==r[field].upper(),f'Hash mismatch: {f}');out[f]=r[field].upper()
    return out

def actual_events(log):
    wb=[(int(p,16),int(d),int(v,16)) for p,d,v in re.findall(r'(?im)^WB pc=([0-9a-f]+) rd=(\d+) data=([0-9a-f]+) cycle=\d+',log)]
    br=[(int(p,16),int(t),int(v,16)) for p,t,v in re.findall(r'(?im)^BR pc=([0-9a-f]+) taken=(\d+) target=([0-9a-f]+) cycle=\d+',log)]
    ms=[(int(o),int(a,16),int(b,16)) for o,a,b in re.findall(r'(?im)^MDU START (?:PC=[0-9a-f]+ )?OP=(\d+) A=([0-9a-f]+) B=([0-9a-f]+)',log)]
    mr=[int(x,16) for x in re.findall(r'(?im)^MDU RESULT (?:PC=[0-9a-f]+ )?DATA=([0-9a-f]+)',log)]
    return wb,br,ms,mr

def check_log(log,cid,c):
    require(re.search(rf'(?m)^A25 .*?CASE={cid} VERIFIED PASS\s*$',log),f'Case {cid}: missing PASS')
    require(not re.search(r'(?im)^\s*(?:Fatal:|ERROR\b|WARNING:|V09 SB FAIL)',log),f'Case {cid}: simulation error/warning')
    wb,br,ms,mr=actual_events(log)
    require(wb==c['wb'] and br==c['br'],f'Case {cid}: actual WB/BR mismatch')
    require(ms==[(x[1],x[2],x[3]) for x in c['md']] and mr==[x[4] for x in c['md']],f'Case {cid}: actual MDU mismatch')

def invoke(script,binpath,logfile):
    cmd=['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',str(script),'-VivadoBin',binpath]
    enc=locale.getpreferredencoding(False)
    with subprocess.Popen(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT) as proc, logfile.open('w',encoding='utf-8') as out:
        for raw in iter(proc.stdout.readline,b''):
            line=raw.decode(enc,errors='replace');out.write(line);out.flush();print(line,end='',flush=True)
        require(proc.wait()==0,f'Child failed: {script}')

def archive(src,dest):
    payload=sorted(p for p in src.rglob('*') if p.is_file() and p!=src/'sha256.csv')
    csvout(src/'sha256.csv',[dict(File=p.relative_to(src).as_posix(),SHA256=sha(p)) for p in payload])
    with zipfile.ZipFile(dest,'x',compression=zipfile.ZIP_DEFLATED) as z:
        for p in payload+[src/'sha256.csv']:z.write(p,p.relative_to(src).as_posix())
    with zipfile.ZipFile(dest) as z:
        require(z.testzip() is None and len(z.namelist())==len(payload)+1,'Archive CRC/file count')
        for p in payload+[src/'sha256.csv']:require(hashlib.sha256(z.read(p.relative_to(src).as_posix())).hexdigest().upper()==sha(p),'Archive SHA mismatch')
    print(f'ARCHIVE VERIFIED {dest} FILES={len(payload)+1} SHA256={sha(dest)}')

def run(root,binpath,cases,resume=None):
    require(not sys.flags.optimize,'Do not use Python optimization flags')
    head=git(root,'rev-parse','HEAD');clean(root,head)
    require(git(root,'branch','--show-current')=='feature/a25-v1-v2','Unexpected branch')
    subprocess.run(['git','-C',str(root),'merge-base','--is-ancestor',BASE,head],check=True)
    subprocess.run(['git','-C',str(root),'diff','--exit-code',BASE,head,'--','rtl','rtl_test_only','tb/pipeline_cpu/v09_commit_scoreboard.v','tb/personal_a/a25_v0','tb/personal_a/a25_v0_branch','tb/personal_a/a25_v0_final'],check=True)
    parent=root.parent/'review_evidence';parent.mkdir(exist_ok=True)
    if resume:
        resume=resume.resolve();require(resume.parent==parent.resolve() and resume.name.startswith('a25_all_'),'Invalid recovery directory')
        require(text(resume/'evidence/git_head.txt').strip()==head,'Recovery HEAD mismatch')
    out=parent/('a25_all_'+datetime.datetime.now().strftime('%Y%m%d_%H%M%S_%f'));out.mkdir()
    print('Release evidence directory:',out,flush=True)
    evout=out/'evidence';evout.mkdir();(evout/'git_head.txt').write_text(head+'\n',encoding='ascii')
    candidate=(root.parent/'LoongArch-A25V2-G31V').resolve();clean(candidate,CANDIDATE)
    inputpaths={p.resolve() for plan in PLANS for p in (root/'tb/personal_a'/plan[0]).rglob('*') if p.is_file()}
    inputpaths.update(x['mem'] for x in cases.values());inputpaths.add(P(__file__).resolve())
    snapshot={p:sha(p) for p in inputpaths}; allhash={};configs=[];runlist=[]
    for batch,script,v,first,count,marker in PLANS:
        clean(root,head);clean(candidate,CANDIDATE)
        d=root/'tb/personal_a'/batch;logfile=evout/(batch+'.console.txt')
        oldlog=resume/'evidence'/(batch+'.console.txt') if resume else None
        if oldlog and oldlog.is_file():
            shutil.copy2(oldlog,logfile);print('REVALIDATING saved batch:',batch)
        else:
            invoke(d/script,binpath,logfile)
        log=text(logfile)
        batchnum=1 if first==0 else 2 if first==9 else 3
        require(f'A25 V{v} BATCH{batchnum} VERIFIED PASS '+marker in log,f'Missing final batch marker {batch}')
        matches=re.findall(r'(?m)^Evidence: (.+?)\s*$',log);require(matches,'Missing evidence path')
        ev=P(matches[-1].strip()).resolve();require(ev.parent==parent.resolve() and ev.name.startswith(f'a25_v{v}_batch{batchnum}_'),'Unexpected evidence path')
        require(text(ev/'git_head.txt').strip()==head,'Child HEAD mismatch')
        if v==2:require(text(ev/'candidate_head.txt').strip()==CANDIDATE,'Candidate HEAD mismatch')
        dest=evout/batch;dest.mkdir();summary=rows(ev/'summary.csv');shutil.copy2(ev/'summary.csv',dest/'summary.csv')
        if (ev/'comparison.csv').exists():shutil.copy2(ev/'comparison.csv',dest/'comparison.csv')
        groups=['BASE','G31V'] if v==2 else ['BASE'];ids=[3*i+v for i in range(first,first+count)]
        require(len(summary)==count*len(groups),'Summary row count')
        for group in groups:
            gd=ev/group if v==2 else ev; dd=dest/group;dd.mkdir()
            h=check_hashes(gd/'source_sha256.csv',[root,candidate] if group=='G31V' else [root],'SHA256');shutil.copy2(gd/'source_sha256.csv',dd/'source_sha256.csv')
            for p,digest in h.items():require(p not in allhash or allhash[p]==digest,f'Source changed {p}');allhash[p]=digest
            ss=[r for r in summary if r.get('Group','BASE')==group];require([int(r['CaseId']) for r in ss]==ids,'Summary IDs')
            for s in ss:
                cid=int(s['CaseId']);c=cases[cid];case=gd/f'case{cid:03}';cd=dd/case.name;cd.mkdir()
                require(s['Status']=='PASS' and s['Instruction']==c['c']['Instruction'] and s['Target'].upper()==c['c']['TargetData'].upper(),'Summary status/target')
                for k,val in [('WB',len(c['wb'])),('BR',len(c['br'])),('Redirect',sum(x[1] for x in c['br'])),('MduStart',len(c['md'])),('MduResult',len(c['md'])),('Retire',len(c['trace'])),('EX',len(c['trace']))]:
                    if k in s:require(int(s[k])==val,f'Case {cid} summary {k}')
                require(c['mem'] in h and h[c['mem']]==snapshot[c['mem']],f'Missing ROM hash {cid}')
                hashes=check_hashes(case/'simulation_input_sha256.csv',[case.resolve()],'Hash')
                require(hashes.get((case/'program.mem').resolve())==snapshot[c['mem']],f'ROM copy mismatch {cid}')
                require(len(hashes)>=2,'Missing simulation input hashes')
                for fn in ['compile.txt','elaborate.txt','simulation.txt']:
                    src=case/fn;contents=text(src);require(not re.search(r'(?im)^\s*(?:WARNING:|ERROR\b|Fatal:)',contents),f'{cid} tool diagnostic {fn}');shutil.copy2(src,cd/fn)
                check_log(text(case/'simulation.txt'),cid,c)
                shutil.copy2(case/'simulation_input_sha256.csv',cd/'simulation_input_sha256.csv')
                for p in hashes:shutil.copy2(p,cd/p.name)
                configs.append(dict(CaseId=cid,Group=group,Instruction=s['Instruction'],WB=len(c['wb']),Branch=len(c['br']),Redirect=sum(x[1] for x in c['br']),MduStart=len(c['md']),MduResult=len(c['md']),Target=s['Target'],LastCycle=s.get('LastRetire',s.get('LastWB','')),Done=s.get('Done',''),FetchObserved=s.get('FetchObserved',s.get('Fetch','')),Status='PASS',Evidence=str(case)))
        runlist.append(dict(Batch=batch,Head=head,CandidateHead=CANDIDATE if v==2 else '',Evidence=str(ev)))
        csvout(evout/'batch_evidence.csv',runlist);csvout(evout/'configurations.csv',configs)
        clean(root,head);clean(candidate,CANDIDATE)
    require(len(configs)==100 and len({(x['CaseId'],x['Group']) for x in configs})==100,'Configuration count')
    for key,val in [('WB',493),('Branch',62),('Redirect',44),('MduStart',24),('MduResult',24)]:require(sum(x[key] for x in configs)==val,f'Combined {key}')
    for p,h in {**allhash,**snapshot}.items():require(sha(p)==h,f'Input changed {p}')
    csvout(evout/'source_sha256.csv',[dict(Path=str(p),SHA256=h) for p,h in sorted({**allhash,**snapshot}.items(),key=lambda x:str(x[0]))])
    hand=out/'handoff';hand.mkdir();manifest=[];wbs=[];brs=[];mds=[];trs=[];gprs=[]
    for cid,c in sorted(cases.items()):
        name=f'case{cid:03}.mem';shutil.copy2(c['mem'],hand/name);br=c['br'];singleton=br[0] if len(br)==1 else None
        basecfg=next(x for x in configs if x['CaseId']==cid and x['Group']=='BASE')
        manifest.append(dict(CaseId=cid,Instruction=c['c']['Instruction'],Variant=f'V{cid%3}',Mem=name,PCBase=H(PC0),ProgramWords=c['n'],RomWords=len(c['words']),EndPC=H(PC0+4*c['n']),WBCount=len(c['wb']),StoreCount=0,BranchCount=len(br),BranchPC=H(singleton[0]) if singleton else '',Taken=singleton[1] if singleton else '',BranchTarget=H(singleton[2]) if singleton else '',RedirectCount=sum(x[1] for x in br),MduStartCount=len(c['md']),MduResultCount=len(c['md']),DmemCount=0,TargetRd=c['rd'],TargetData=H(c['regs'][c['rd']]),FetchObserved=basecfg['FetchObserved'],Status='PASS',Validation='static_wrapper_XSim_BASE_G31V' if cid%3==2 else 'static_wrapper_XSim_BASE',SourceHead=head,RetireCount=len(c['trace']),FaultCount=0,CandidateHead=CANDIDATE if cid%3==2 else ''))
        wbs.extend(dict(CaseId=cid,Index=i,PC=H(p),Rd=rd,Data=H(data)) for i,(p,rd,data) in enumerate(c['wb']))
        brs.extend(dict(CaseId=cid,Index=i,PC=H(p),Taken=t,Target=H(target)) for i,(p,t,target) in enumerate(br))
        mds.extend(dict(CaseId=cid,Index=i,PC=H(p),Op=op,A=H(a),B=H(b),Result=H(result)) for i,(p,op,a,b,result) in enumerate(c['md']))
        trs.extend(dict(CaseId=cid,Index=i,PC=H(p),Word=H(w)) for i,(p,w) in enumerate(c['trace']))
        gprs.extend(dict(CaseId=cid,Rd=i,Data=H(data)) for i,data in enumerate(c['regs']))
    for fn,rs in [('case_manifest.csv',manifest),('golden_wb.csv',wbs),('golden_branch.csv',brs),('golden_mdu.csv',mds),('golden_trace.csv',trs),('golden_gpr.csv',gprs),('configurations.csv',configs)]:csvout(hand/fn,rs)
    (hand/'README.txt').write_text(f'''A25 release, owner A, Case IDs 0..74. Each instruction index i has ID 3*i+variant.\nSource HEAD: {head}\nG31V candidate: {CANDIDATE}\n75 ROMs, 320 WB, 43 Branch, 31 Redirect, 16 MDU operations (unique cases, not doubled).\nV0/V1 BASE; V2 BASE and G31V. 100 static XSim configurations (fresh run or revalidated same-HEAD evidence). NOT dynamic Bank or physical board PASS.\nAll addresses and data are 8-digit hexadecimal without 0x. Counts, IDs, Index, Rd, Op, Taken are decimal.\nProgramWords excludes padding; RomWords includes padding; EndPC is exclusive. RetireCount is independent model count, not ROM length or FetchObserved.\nKeep PCBase=0x1000 for every case when packing. Preserve V0 ROM/Golden; revalidate existing B fixtures.\nBranchPC/Taken/BranchTarget only populated for exactly one branch event. ALWAYS use golden_branch.csv ordered by Index, including not-taken target zero, for all branch cases. Multiple events must not be collapsed.\nMDU table: 0 MUL.W, 1 MULH.W, 3 DIV.W, 5 MOD.W; ordered start operands and expected result. Existing hardware Checker may only check counts/WB; do not claim full operand coverage without implementing it.\nNo Store, DMEM transactions or faults in these 75 programs. Architectural registers start zero; r0 immutable. golden_gpr and golden_trace are independent model outputs cross-checked against existing WB/BR Golden; full trace observed explicitly in V2 branch tests, not every V0/V1 case.\nTargetRd/TargetData are display values, not a substitute for full event checks. Do not run padding as an instruction.\nConfigurations.csv contains actual static test results; LastCycle is last WB or last retirement, NOT controller RUN cycles.\nIntegrate in a separate branch, preserve B75, re-run full dynamic Checker and timing. Keep physical board acceptance separate.\n''',encoding='ascii')
    shutil.copy2(P(__file__),evout/'run_a25_all.py')
    for plan in PLANS:
        d=root/'tb/personal_a'/plan[0]; dd=evout/'test_sources'/plan[0];shutil.copytree(d,dd)
    clean(root,head);clean(candidate,CANDIDATE)
    archive(evout,out/'a25_all_evidence.zip');archive(hand,out/'a25_75_handoff.zip')
    print('A25 ALL VERIFIED PASS CASES=75/75 CONFIGURATIONS=100/100 WB=493/493 BR=62/62 REDIRECT=44/44 MDU_START=24/24 MDU_RESULT=24/24 ERRORS=0 WARNINGS=0')
    print('Evidence:',out)

def main():
    p=argparse.ArgumentParser();p.add_argument('--root',type=P,default=P(__file__).resolve().parents[2]);p.add_argument('--vivado-bin',default=r'D:\Vivado\2019.1\bin');p.add_argument('--check-inputs',action='store_true');p.add_argument('--resume-from',type=P);args=p.parse_args();root=args.root.resolve()
    cases=load_cases(root)
    if not args.check_inputs:run(root,args.vivado_bin,cases,args.resume_from)
if __name__=='__main__':
    try:main()
    except Exception as e:print('A25 RELEASE FAILED:',e,file=sys.stderr);sys.exit(1)
