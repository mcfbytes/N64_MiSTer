#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The RAM site census of de25/SPEC.md section 5.4, and the guard on de25/rtl/n64_ram_a5.vhd's dispatch. It lists every
# instance of dpram, dpram_1clk, dpram_dif, dpram_dif_be, RamMLAB and Shiftreg in rtl/*.vhd with its generics, its
# clocks, the ports that write and the ports whose q is read, and puts each in one class of CLASSES. A site whose
# class has no row (or whose shape the row does not allow) fails the script: the dispatch picks an Agilex 5 form from
# the instance's generics and clocks, so it is right only while every site of a shape uses its ports as the row says.
# usage: tb/de25/n64_ram_sites.py [RTL_DIR] [--table]   (default rtl; --table prints one line per site, else a summary)
import glob, os, re, sys

args = [a for a in sys.argv[1:] if not a.startswith('--')]
rtl = args[0] if args else 'rtl'
table = '--table' in sys.argv

# class -> (Agilex 5 form, what the site must look like)
CLASSES = {
    'sdp2c':    'simple dual-port, A writes and B reads on another clock (mixed width by the lane template)',
    'sdp1c':    'simple dual-port, one clock, B read-only',
    'tdp1c':    'inferred true dual-port, one clock, both ports write, equal width',
    'tdp1c_mw': 'lanes of true dual-port, one clock, both ports write, mixed width',
    'sdp_be':   'dpram_dif_be: simple dual-port with byte enables on the wide side, B read-only',
    'tdp_be':   'dpram_dif_be where port A also reads (RSP IMEM, q_a is used): mixed-width true dual-port with byte enables, one clock',
    'dcache':   'the CPU data cache: dpram(10,8), two clocks, both ports write (n64_ram_a5 relay, T05)',
    'mlab':     'RamMLAB: inferred MLAB, asynchronous read',
    'shiftreg': 'Shiftreg: inferred shift register / RAM, USE_BRAM 0 or 1',
}
# SPEC.md section 5.4's census by file: class -> {file: count}, from recon (r); differences are printed, not failed
SPEC = {
    'sdp2c':  {'cpu_instrcache.vhd': 1, 'RDP.vhd': 4, 'VI_videoout.vhd': 2},
    'tdp1c':  {'RSP.vhd': 1, 'PI_DD.vhd': 4},   # 949, 958, 967, 976
    'tdp1c_mw': {'PIF.vhd': 2, 'savemem.vhd': 1},
    'sdp_be': {'RSP.vhd': 1},   # the script finds it in tdp_be: port A reads too
    'dcache': {'cpu_datacache.vhd': 1},
}

def strip(s): return re.sub(r'--[^\n]*', '', s)

def pmap(body):
    out = {}
    for k, v in re.findall(r'(\w+)\s*=>\s*((?:[^,()]|\((?:[^()]|\([^()]*\))*\))+)', body or ''):
        out[k.lower()] = re.sub(r'\s+', ' ', v.strip())
    return out

def lit0(v): return v is None or re.fullmatch(r"'0'", v) is not None
def isopen(v): return v is None or v.lower() == 'open'

def intval(v):
    try: return int(v)
    except (TypeError, ValueError): return None

sites, bad = [], 0
pat = re.compile(r'entity\s+(?:\w+\.)?(dpram_1clk|dpram_dif_be|dpram_dif|dpram|RamMLAB|Shiftreg)\b\s*'
                 r'(?:generic\s+map\s*\((.*?)\)\s*)?port\s+map\s*\((.*?)\)\s*;', re.S | re.I)
for f in sorted(glob.glob(os.path.join(rtl, '*.vhd'))):
    b = os.path.basename(f)
    if b in ('dpram.vhd', 'RamMLAB.vhd', 'Shiftreg.vhd'): continue
    src = strip(open(f, encoding='latin-1').read())
    for m in pat.finditer(src):
        ent = m.group(1).lower(); g = pmap(m.group(2)); p = pmap(m.group(3))
        where = '%s:%d' % (b, src[:m.start()].count('\n') + 1)
        s = dict(where=where, file=b, ent=ent, g=g, p=p)
        if ent == 'rammlab': s['cls'] = 'mlab'
        elif ent == 'shiftreg': s['cls'] = 'shiftreg'
        else:
            ca = p.get('clock_a', p.get('clock')); cb = p.get('clock_b', p.get('clock'))
            W = {x for x in 'ab' if not lit0(p.get('wren_' + x))}
            R = {x for x in 'ab' if not isopen(p.get('q_' + x))}
            s.update(ca=ca, cb=cb, W=W, R=R)
            same = ca == cb
            if ent == 'dpram_dif_be':
                wa, wb = intval(g.get('data_width_a')), intval(g.get('data_width_b'))
                cls = ('tdp_be' if 'a' in R else 'sdp_be') if W == {'a'} and 'b' in R else None
            elif ent == 'dpram_dif':
                da, db = g.get('data_width_a'), g.get('data_width_b'); mixed = da != db
                if not same and W == {'a'} and 'b' in R: cls = 'sdp2c'
                elif same and W == {'a', 'b'}: cls = 'tdp1c_mw' if mixed else 'tdp1c'
                elif same and len(W) == 1 and (R - W): cls = 'sdp1c'
                else: cls = None
            else:   # dpram, dpram_1clk
                same = same or ent == 'dpram_1clk'
                shape = (g.get('addr_width'), g.get('data_width'))
                if not same and W == {'a'} and 'b' in R: cls = 'sdp2c'
                elif not same and W == {'b'} and 'a' in R: cls = 'sdp2c'
                elif not same and W == {'a', 'b'} and shape == ('10', '8'): cls = 'dcache'
                elif same and W == {'a', 'b'}: cls = 'tdp1c'
                elif same and len(W) == 1 and (R - W): cls = 'sdp1c'
                elif same and not W: cls = 'sdp1c'
                else: cls = None
            s['cls'] = cls
        sites.append(s)

for s in sites:
    if s['cls'] is None:
        bad += 1
        print('FAIL %s: %s generics %s: clocks %s/%s, writes %s, reads %s: no row of the table' %
              (s['where'], s['ent'], s['g'], s.get('ca'), s.get('cb'), sorted(s.get('W', [])), sorted(s.get('R', []))))
    elif table:
        gs = ' '.join('%s=%s' % kv for kv in s['g'].items())
        if s['ent'] in ('rammlab', 'shiftreg'):
            print('%-24s %-12s %-9s %s' % (s['where'], s['ent'], s['cls'], gs))
        else:
            print('%-24s %-12s %-9s clk %s/%s  writes %s  reads %s  %s' %
                  (s['where'], s['ent'], s['cls'], s['ca'], s['cb'], ''.join(sorted(s['W'])) or '-',
                   ''.join(sorted(s['R'])) or '-', gs))

for s in sites:
    if s['cls'] in ('sdp_be', 'sdp2c', 'sdp1c') and 'a' in s.get('R', ()):
        print('NOTE %s: the writing port A\'s q is connected; the single-write form must return it or the site must not use it' % s['where'])
print('-- census: %d sites' % len(sites))
for c in CLASSES:
    n = [s for s in sites if s['cls'] == c]
    byfile = {}
    for s in n: byfile[s['file']] = byfile.get(s['file'], 0) + 1
    print('%-9s %3d  %s' % (c, len(n), ', '.join('%s x%d' % kv for kv in sorted(byfile.items()))))
    exp = SPEC.get(c)
    if exp is not None:
        for fl in sorted(set(exp) | set(byfile)):
            if exp.get(fl, 0) != byfile.get(fl, 0):
                print('   SPEC DIFF %s: section 5.4 says %d in %s, the script finds %d' % (c, exp.get(fl, 0), fl, byfile.get(fl, 0)))
# the file list: every rtl/*.vhd is listed, replaced by a de25/rtl/<name>_a5.vhd or n64_ram_a5.vhd, or knowingly not listed
qip = os.path.join(os.path.dirname(os.path.abspath(rtl)), 'de25', 'files_de25.qip')
NOTLISTED = {'SyncFifo.vhd', 'SyncRam.vhd', 'SyncRamDual.vhd', 'SyncRamDualNotPow2.vhd', 'SyncRamDualByteEnable.vhd'}
REPLACED = {'dpram.vhd': 'n64_ram_a5.vhd', 'RamMLAB.vhd': 'n64_ram_a5.vhd', 'Shiftreg.vhd': 'Shiftreg_a5.vhd',
            'cpu_mul.vhd': 'cpu_mul_a5.vhd', 'RSP_divtable.vhd': 'RSP_divtable_a5.vhd'}
if os.path.exists(qip):
    listed = re.sub(r'(?m)^\s*#.*$', '', open(qip).read())
    for f in sorted(glob.glob(os.path.join(rtl, '*.vhd'))):
        b = os.path.basename(f)
        want = REPLACED.get(b, b)
        if b in NOTLISTED:
            if re.search(r'/' + re.escape(b) + r'\s', listed): bad += 1; print('FAIL %s is listed in files_de25.qip but must not be' % b)
        elif not re.search(r'/' + re.escape(want) + r'\s', listed):
            bad += 1; print('FAIL %s: neither it nor %s is in files_de25.qip' % (b, want))
    for lib, l in (('n64_ram_a5.vhd', 'mem'), ('n64_ram_a5.vhd', 'work'), ('SyncFifoFallThrough.vhd', 'mem'),
                   ('Shiftreg_a5.vhd', 'mem'), ('cpu_datacache.vhd', 'work')):
        if not re.search(r'/%s \] -library %s\b' % (re.escape(lib), l), listed): bad += 1; print('FAIL %s not listed in library %s' % (lib, l))
    print('-- files_de25.qip: %d VHDL entries checked against rtl/*.vhd' % len(re.findall('VHDL_FILE', listed)))
print('%s: n64_ram_sites, %d site(s) with no row' % ('FAILED' if bad else 'PASSED', bad))
sys.exit(1 if bad else 0)
