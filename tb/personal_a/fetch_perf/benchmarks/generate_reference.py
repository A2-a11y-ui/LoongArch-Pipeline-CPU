from pathlib import Path
import zipfile,csv,hashlib
dst=Path(__file__).resolve().parent
# Program construction: instructions in architectural operand order.
I={'ADDI.W':0x02800000,'ANDI':0x03400000,'LD.W':0x28800000,'ST.W':0x29800000}; R={'ADD.W':0x00100000,'XOR':0x00158000,'MUL.W':0x001c0000}; B={'BEQ':0x58000000,'BNE':0x5c000000,'BLT':0x60000000}
programs=[('P08_raw_loop',[
 ('ADDI.W',3,0,356),('ADDI.W',4,0,113),('ADDI.W',5,0,64),('ADDI.W',6,0,0),
 ('ADD.W',3,3,4),('ADDI.W',6,6,1),('BNE',6,5,4),('ADDI.W',7,3,0)]),
 ('P09_array_sum',[
 ('ADDI.W',3,0,356),('ADDI.W',4,0,113),('ADDI.W',5,0,0),('ADDI.W',6,0,64),
 ('ST.W',3,5,0),('ADD.W',3,3,4),('ADDI.W',5,5,4),('BNE',5,6,4),
 ('ADDI.W',5,0,0),('ADDI.W',7,0,0),('LD.W',8,5,0),('ADD.W',7,7,8),('ADDI.W',5,5,4),('BNE',5,6,10),('ST.W',7,0,128),('ADDI.W',9,7,0)]),
 ('P10_mixed_loop',[
 ('ADDI.W',3,0,0),('ADDI.W',4,0,12),('ADDI.W',5,0,113),('ADDI.W',6,0,356),('ADDI.W',7,0,0),
 ('ADDI.W',3,3,1),('MUL.W',8,3,5),('ANDI',9,3,1),('BEQ',9,0,10),('ADD.W',7,7,6),('ADD.W',7,7,8),('BEQ',0,0,13),('ST.W',6,0,252),('BLT',3,4,5),('ST.W',7,0,128),('ADDI.W',10,7,0)])]
base=0x1000

def encode(op,a,b,c,pc):
 if op in I: return I[op]|((c&0xfff)<<10)|(b<<5)|a
 if op in R: return R[op]|(c<<10)|(b<<5)|a
 return B[op]|(((c-pc)&0xffff)<<10)|(a<<5)|b

def sext(n,b):return n-(1<<b) if n&(1<<(b-1)) else n

def interpret(words):
 g=[0]*32;m=[0]*256;pc=0;ret=[];wb=[];stores=[];br=[];md=dm=0
 while pc!=len(words):
  assert 0<=pc<len(words) and len(ret)<2000
  w=words[pc];p=base+4*pc;ret.append(p);rd=w&31;rj=(w>>5)&31;rk=(w>>10)&31;imm=sext((w>>10)&4095,12);nxt=pc+1;out=None
  op=w&0xffc00000;op3=w&0xffff8000;opb=w&0xfc000000
  if op==0x02800000:out=g[rj]+imm
  elif op==0x03400000:out=g[rj]&((w>>10)&4095)
  elif op==0x28800000 or op==0x29800000:
   addr=g[rj]+imm;assert addr%4==0 and 0<=addr<1024;dm+=1
   if op==0x28800000:out=m[addr//4]
   else:m[addr//4]=g[rd];stores.append((p,addr,g[rd]))
  elif op3==0x00100000:out=g[rj]+g[rk]
  elif op3==0x00158000:out=g[rj]^g[rk]
  elif op3==0x001c0000:out=g[rj]*g[rk];md+=1
  elif opb in (0x58000000,0x5c000000,0x60000000):
   take={0x58000000:g[rj]==g[rd],0x5c000000:g[rj]!=g[rd],0x60000000:sext(g[rj],32)<sext(g[rd],32)}[opb]
   if take:nxt=pc+sext((w>>10)&65535,16)
   br.append((p,int(take),base+4*nxt if take else 0))
  else:raise ValueError(hex(w))
  if out is not None and rd:g[rd]=out&0xffffffff;wb.append((p,rd,g[rd]))
  pc=nxt
 return g,m,ret,wb,stores,br,md,dm

def h(v):return f"32'h{v:08x}"
rows=[];vh=[]
for k,(name,prog) in enumerate(programs):
 words=[encode(*inst,i) for i,inst in enumerate(prog)];g,m,ret,wb,st,br,md,dm=interpret(words)
 if k==0:assert g[7]==356+64*113 and len(ret)==197
 if k==1:assert g[9]==m[32]==sum(356+i*113 for i in range(16)) and m[:16]==[356+i*113 for i in range(16)]
 if k==2:assert g[10]==m[32]==sum(i*113 for i in range(1,13))+6*356 and m[63]==0 and md==12
 d=dst/name;d.mkdir(exist_ok=True)
 padded=words+[0x02800000]*(256-len(words));(d/'program.mem').write_text(''.join(f'{w:08x}\n' for w in padded))
 (d/'program_listing.txt').write_text('\n'.join(f'{base+i*4:08x} {w:08x} {op} r{a}, r{b}, '+(f'0x{base+4*c:08x}' if op in B else str(c) if op in I else f'r{c}') for i,((op,a,b,c),w) in enumerate(zip(prog,words)))+'\n')
 with (d/'golden_events.csv').open('w',newline='') as f:
  wr=csv.writer(f);wr.writerow(['event','pc','field1','field2']);
  for typ,arr in [('RETIRE',[(p,0,0) for p in ret]),('WB',wb),('STORE',st),('BR',br)]:
   wr.writerows((typ,f'{p:08x}',f'{a:08x}',f'{b:08x}') for p,a,b in arr)
 rows.append([k,name,len(words),len(ret),len(wb),len(st),len(br),sum(b[1] for b in br),md,dm,g[[7,9,10][k]]])
 vh.append(f'{k}: begin\n    n_words={len(words)}; n_ret={len(ret)}; n_wb={len(wb)}; n_st={len(st)}; n_br={len(br)}; n_redirect={sum(b[1] for b in br)}; n_mdu={md}; n_dmem={dm};')
 for i,w in enumerate(words):vh.append(f'    rom_gold[{i}]={h(w)};')
 for i,x in enumerate(ret):vh.append(f'    ret_gold[{i}]={h(x)};')
 for label,arr in [('wb',wb),('st',st),('br',br)]:
  for i,(p,a,b) in enumerate(arr):vh.append(f'    {label}_pc[{i}]={h(p)}; {label}_a[{i}]={h(a)}; {label}_b[{i}]={h(b)};')
 for i,v in enumerate(g):
  if v:vh.append(f'    gpr_gold[{i}]={h(v)};')
 for i,v in enumerate(m):
  if v:vh.append(f'    ram_gold[{i}]={h(v)};')
 vh.append('end')
(dst/'fetch_bench_gold.vh').write_text('\n'.join(vh)+'\n')
with (dst/'manifest.csv').open('w',newline='') as f:
 w=csv.writer(f);w.writerow(['Case','Workload','ProgramWords','Retired','WB','Store','Branch','Redirect','MDU','DMEM','Signature']);w.writerows(rows)
print(rows)
# Keep an independent offline generator with package, rather than require Python for Vivado.
