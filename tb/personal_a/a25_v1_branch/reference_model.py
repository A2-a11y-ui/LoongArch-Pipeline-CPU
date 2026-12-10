from pathlib import Path
import zipfile,csv,io
import sys
d=Path(sys.argv[1]);d.mkdir(parents=True,exist_ok=True)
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
cases=[]
for cid,op,a,b,scenario in [(28,'BEQ',addi(3,0,356),addi(4,0,113),'unequal: not taken'),(31,'BNE',addi(3,0,-1),addi(4,0,-1),'equal: not taken'),(43,'BLT',lu(3,0x80000),lu(4,0x80000),'equal signed minimum: not taken'),(46,'BGE',lu(3,0x80000),addi(4,0,1),'signed negative vs positive: not taken'),(49,'BLTU',addi(3,0,-1),addi(4,0,1),'unsigned maximum vs one: not taken'),(52,'BGEU',addi(3,0,0),lu(4,0x80000),'unsigned zero vs high bit: not taken')]:
 cases.append((cid,op,scenario,[a,b,cond(op,3,4,8),addi(5,0,469),addi(5,5,1)]))
for cid,op in [(34,'B'),(37,'BL')]:cases.append((cid,op,'negative offs26; link for BL',[jump('B',12),addi(5,0,469),jump('B',16),jump(op,-8),addi(7,0,-1),addi(7,0,-2),addi(5,5,1)]))
cases.append((40,'JIRL','negative offs16; non-r1 link',[lu(3,1),addi(3,3,24),jump('B',12),addi(5,0,469),jump('B',12),jirl(6,3,-12),addi(7,0,-1),addi(5,5,1)]))
cases.sort()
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
manifest=[];gold=[];branches=[];listing=[];totalw=totalb=totalr=0
for cid,op,scenario,prog in cases:
 words=[w for w,a in prog];wb,br,trace,r=interpret(words);assert r[5]==470 and r[7]==0
 if cid in (34,37):assert br==[(0x1000,1,0x100c),(0x100c,1,0x1004),(0x1008,1,0x1018)]
 elif cid==40:assert br==[(0x1008,1,0x1014),(0x1014,1,0x100c),(0x1010,1,0x101c)]
 else:assert br==[(0x1008,0,0)] and len(wb)==4
 if cid==37:assert r[1]==0x1010
 if cid==40:assert r[6]==0x1018
 name=f'case{cid:03}.mem';(d/name).write_text('\n'.join(map(H,words+[0x02800000]*(8-len(words))))+'\n')
 red=sum(t for p,t,a in br);manifest.append([cid,op,name,len(words),8,len(wb),len(br),red,H(base+4*len(words)),5,H(r[5]),scenario]);totalw+=len(wb);totalb+=len(br);totalr+=red
 for i,(p,rd,v) in enumerate(wb):gold.append([cid,i,H(p),rd,H(v)])
 for i,(p,t,v) in enumerate(br):branches.append([cid,i,H(p),t,H(v)])
 for i,(w,a) in enumerate(prog):listing.append([cid,i,H(base+4*i),H(w),a,'EXECUTED' if base+4*i in trace else 'WRONG_PATH'])
 print(cid,op,'WB',len(wb),'BR',len(br),'RED',red,'trace',','.join(map(H,trace)))
assert (totalw,totalb,totalr)==(34,15,9)
def writecsv(name,head,rows):
 with (d/name).open('w',newline='') as f:csv.writer(f).writerows([head]+rows)
writecsv('cases.csv','CaseId Instruction Mem ProgramWords RomWords WBCount BranchCount RedirectCount EndPC TargetRd TargetData Scenario'.split(),manifest)
writecsv('golden_wb.csv','CaseId Index PC Rd Data'.split(),gold)
writecsv('golden_branch.csv','CaseId Index PC Taken Target'.split(),branches)
writecsv('listing.csv','CaseId Index PC Word Assembly Role'.split(),listing)
