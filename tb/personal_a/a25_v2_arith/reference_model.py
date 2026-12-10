from pathlib import Path
import csv
P=Path(__file__).resolve().parent
MASK=0xffffffff
def signed(x,n):return x-(1<<n) if x&(1<<(n-1)) else x
def execute(w,r):
    rd=w&31; a=r[(w>>5)&31]; b=r[(w>>10)&31]; i=signed((w>>10)&4095,12)
    if w>>22==0x0a:v=a+i
    elif w>>22==0x08:v=int(signed(a,32)<i)
    else:
        op=w>>15
        if op==0x20:v=a+b
        elif op==0x22:v=a-b
        elif op==0x24:v=int(signed(a,32)<signed(b,32))
        elif op==0x25:v=int(a<b)
        elif op==0x2e:v=a<<(b&31)
        elif op==0x2f:v=a>>(b&31)
        elif op==0x30:v=signed(a,32)>>(b&31)
        else:raise ValueError(hex(w))
    assert rd!=0
    r[rd]=v&MASK
    return rd,r[rd]
cases=list(csv.DictReader((P/'cases.csv').open()));g=list(csv.DictReader((P/'golden.csv').open()))
assert len(cases)==9 and len(g)==72
for c in cases:
    rr=[0]*32; gold=[x for x in g if x['CaseId']==c['CaseId']]; words=[int(w,16) for w in (P/c['Mem']).read_text().split()]
    assert len(words)==len(gold)==8
    for j,(w,x) in enumerate(zip(words,gold)):
        assert int(x['Index'])==j and int(x['PC'],16)==0x1000+4*j and int(x['Word'],16)==w
        if j==6:
            stale=rr.copy();stale[3]=int(gold[4]['Data'],16)
            assert execute(w,stale)[1]!=int(x['Data'],16),c['CaseId']
        assert execute(w,rr)==(int(x['Rd']),int(x['Data'],16)),(c['CaseId'],j)
    assert rr[5]==int(c['TargetData'],16)
print('A25 V2 BATCH1 REFERENCE PASS CASES=9 WB=72 STALE_VALUE_DISTINGUISHED=9')
