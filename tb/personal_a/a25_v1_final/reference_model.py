"""Verify actual ROM words against independently specified Golden. No DUT imports."""
import csv
from pathlib import Path
ROOT = Path(__file__).resolve().parent
MASK = 0xffffffff

def sx(x, n):
    return x - (1 << n) if x & (1 << (n-1)) else x

def step(w, r):
    rd = w & 31
    a = r[(w >> 5) & 31]
    b = r[(w >> 10) & 31]
    i = (w >> 10) & 0xfff
    op = w >> 15
    mdu = 0
    if w >> 25 == 0x0a:
        value = ((w >> 5) & 0xfffff) << 12
    elif w >> 22 == 0x0a:
        value = a + sx(i, 12)
    elif w >> 22 == 0x09:
        value = int(a < (sx(i, 12) & MASK))
    elif w >> 22 == 0x0f:
        value = a ^ i
    elif op in (0x38, 0x39, 0x40, 0x41):
        mdu = 1
        sa, sb = sx(a, 32), sx(b, 32)
        if op == 0x38:
            value = sa * sb
        elif op == 0x39:
            value = (sa * sb) >> 32
        else:
            assert sb != 0, 'Undefined ISA division result is not a fixed Golden'
            q = abs(sa) // abs(sb)
            if (sa < 0) != (sb < 0):
                q = -q
            value = q if op == 0x40 else sa - q * sb
    else:
        raise ValueError(f'Unsupported word {w:08X}')
    assert rd != 0
    r[rd] = value & MASK
    return rd, r[rd], mdu

def verify():
    cases = list(csv.DictReader((ROOT/'cases.csv').open()))
    gold = list(csv.DictReader((ROOT/'golden.csv').open()))
    assert [int(c['CaseId']) for c in cases] == [55,58,61,64,67,70,73]
    count = mdu_count = 0
    for c in cases:
        rows = [g for g in gold if g['CaseId'] == c['CaseId']]
        rom = [int(s, 16) for s in (ROOT/c['Mem']).read_text().splitlines()]
        n = int(c['ProgramWords'])
        assert len(rom) == int(c['RomWords']) == 4 and len(rows) == n
        assert rom[n:] == [0x02800000]*(4-n)
        assert int(c['EndPC'], 16) == 0x1000 + n*4
        r = [0]*32
        m = 0
        for j, g in enumerate(rows):
            assert int(g['Index']) == j and int(g['PC'], 16) == 0x1000+4*j
            assert int(g['Word'], 16) == rom[j]
            rd, data, hit = step(rom[j], r)
            assert (rd, data) == (int(g['Rd']), int(g['Data'],16)), (c['CaseId'], j, rd, hex(data))
            m += hit
            count += 1
        assert r[int(c['TargetRd'])] == int(c['TargetData'], 16)
        assert m == int(c['MduCount'])
        mdu_count += m
        print(c['CaseId'], c['Instruction'], c['TargetData'], 'PASS')
    assert count == len(gold) == 17 and mdu_count == 4
    print('REFERENCE VERIFIED CASES=7 WB=17 MDU=4')

if __name__ == '__main__':
    verify()
