from pathlib import Path
import csv,sys
# Independent instruction decoding and architectural execution. Output is not derived from RTL.
d=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parent
d.mkdir(parents=True,exist_ok=True)
M=0xffffffff
base=0x1000
H=lambda x:f'{x&M:08X}'
addi=lambda rd,rj,i:(0x02800000|((i&0xfff)<<10)|(rj<<5)|rd,f'ADDI.W r{rd},r{rj},{i}')
lu=lambda rd,i:(0x14000000|((i&0xfffff)<<5)|rd,f'LU12I.W r{rd},0x{i:X}')
ops={'BEQ':0x58000000,'BNE':0x5c000000,'BLT':0x60000000,'BGE':0x64000000,'BLTU':0x68000000,'BGEU':0x6c000000}
def cond(op,a,b,off):return (ops[op]|((off//4&0xffff)<<10)|(a<<5)|b,f'{op} r{a},r{b},{off:+d}')
def jump(op,off):
 v=off//4&0x3ffffff;return ((0x50000000 if op=='B' else 0x54000000)|((v&0xffff)<<10)|(v>>16),f'{op} {off:+d}')
def jirl(rd,rj,off):return (0x4c000000|((off//4&0xffff)<<10)|(rj<<5)|rd,f'JIRL r{rd},r{rj},{off:+d}')
def sx(v,n):return v-(1<<n) if v&(1<<(n-1)) else v
def interpret(words):
 r=[0]*32;pc=base; wb=[];br=[];trace=[]
 while pc!=base+4*len(words):
  assert base<=pc<base+4*len(words) and (pc-base)%4==0 and len(trace)<40
  w=words[(pc-base)//4];trace.append(pc); nxt=pc+4;rd=w&31;rj=(w>>5)&31;op=w&0xfc000000; write=None
  if w&0xffc00000==0x02800000:write=(rd,(r[rj]+sx((w>>10)&4095,12))&M)
  elif w&0xfe000000==0x14000000:write=(rd,((w>>5)&0xfffff)<<12)
  elif op in (0x50000000,0x54000000):
   nxt=pc+4*sx(((w&1023)<<16)|((w>>10)&0xffff),26);br.append((pc,1,nxt));
   if op==0x54000000:write=(1,pc+4)
  elif op==0x4c000000:
   nxt=(r[rj]+4*sx((w>>10)&0xffff,16))&M;br.append((pc,1,nxt));write=(rd,pc+4)
  elif op in ops.values():
   a,b=r[rj],r[rd];take={0x58000000:a==b,0x5c000000:a!=b,0x60000000:sx(a,32)<sx(b,32),0x64000000:sx(a,32)>=sx(b,32),0x68000000:a<b,0x6c000000:a>=b}[op]
   if take:nxt=pc+4*sx((w>>10)&0xffff,16)
   br.append((pc,int(take),nxt if take else 0))
  else:raise ValueError(hex(w))
  if write and write[0]:r[write[0]]=write[1];wb.append((pc,*write))
  pc=nxt
 return wb,br,trace,r

# Six comparisons: first true, second false, with fresh operands in both instances.
cases=[]
for cid,op,a,b,new in [(29,'BEQ',7,7,8),(32,'BNE',7,8,8),(44,'BLT',-1,0,1),(47,'BGE',0,-1,-2),(50,'BLTU',1,-1,-1),(53,'BGEU',-1,1,0)]:
 p=[addi(3,0,a),addi(4,0,b),cond(op,3,4,8),addi(7,0,-99),addi(3,0,new),cond(op,3,4,8),addi(5,0,469),addi(5,5,1)]
 cases.append((cid,op,'taken then not taken; fresh operands',p))
cases.append((35,'B','two redirects; two poison writes skipped',[addi(3,0,356),addi(5,0,468),jump('B',8),addi(7,0,-99),addi(5,5,1),jump('B',8),addi(7,0,-98),addi(5,5,1)]))
cases.append((38,'BL','call, subroutine increment, return, skip subroutine',[addi(3,0,356),addi(5,0,467),jump('BL',16),addi(5,5,1),jump('B',20),addi(7,0,-99),addi(5,5,1),jirl(0,1,0),addi(7,0,-98),addi(5,5,1)]))
cases.append((41,'JIRL','fresh target and link r6; second redirect',[lu(3,1),addi(3,3,16),jirl(6,3,0),addi(7,0,-99),addi(5,0,469),jump('B',8),addi(7,0,-98),addi(5,5,1)]))
manifest=[];gold=[];branches=[];trace_rows=[];listing=[]
for cid,op,scenario,prog in sorted(cases):
 words=[w for w,a in prog];wb,br,trace,r=interpret(words)
 assert r[5]==470 and r[7]==0 and wb[-1]==(base+4*(len(words)-1),5,470)
 assert br[0][0]==0x1008 and br[0][1]==1
 if op in ops: assert br==[(0x1008,1,0x1010),(0x1014,0,0)]
 elif cid==35: assert br==[(0x1008,1,0x1010),(0x1014,1,0x101c)]
 elif cid==38: assert br==[(0x1008,1,0x1018),(0x101c,1,0x100c),(0x1010,1,0x1024)] and r[1]==0x100c
 elif cid==41: assert br==[(0x1008,1,0x1010),(0x1014,1,0x101c)] and r[6]==0x100c
 name=f'case{cid:03}.mem';romlen=(len(words)+3)//4*4
 (d/name).write_text('\n'.join(map(H,words+[0x02800000]*(romlen-len(words))))+'\n',encoding='ascii')
 manifest.append([cid,op,name,len(words),romlen,len(wb),len(br),sum(t for p,t,v in br),len(trace),H(base+4*len(words)),5,H(r[5]),int(op in ops),int(cid==41),scenario])
 for i,(p,rd,v) in enumerate(wb):gold.append([cid,i,H(p),rd,H(v)])
 for i,(p,t,v) in enumerate(br):branches.append([cid,i,H(p),t,H(v)])
 for i,p in enumerate(trace):trace_rows.append([cid,i,H(p),H(words[(p-base)//4])])
 for i,(w,a) in enumerate(prog):listing.append([cid,i,H(base+4*i),H(w),a,'EXECUTED' if base+4*i in trace else 'WRONG_PATH'])
def writecsv(name,head,rows):
 with (d/name).open('w',newline='',encoding='ascii') as f:csv.writer(f).writerows([head.split()]+rows)
writecsv('cases.csv','CaseId Instruction Mem ProgramWords RomWords WBCount BranchCount RedirectCount RetireCount EndPC TargetRd TargetData Conditional Jirl Scenario',manifest)
writecsv('golden_wb.csv','CaseId Index PC Rd Data',gold)
writecsv('golden_branch.csv','CaseId Index PC Taken Target',branches)
writecsv('golden_trace.csv','CaseId Index PC Word',trace_rows)
writecsv('listing.csv','CaseId Index PC Word Assembly Role',listing)
print('REFERENCE PASS',len(manifest),'WB',len(gold),'BR',len(branches),'RED',sum(m[7] for m in manifest),'RETIRE',len(trace_rows))
