#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# VHDL has no preprocessor, so the DE10-byte-identical rule is checked here (de10_same.sh reads Verilog only):
#  (a) every de25/rtl/*_a5.vhd entity has the original's name, generics and ports (text, comments and blanks aside);
#  (b) every generic or input port added to a shared rtl/*.vhd since upstream 5725381 (T20's merge) has a default, and N64.sv's DE10
#      instance (outside MISTER_DE25 guards) sets none of the added names;
#  (c) tb/de25/n64_copies.sh (T06), when it exists.
# usage: tb/de25/n64_vhdl_rules.sh [ROOT]   (ROOT: a scratch tree with rtl/, de25/, N64.sv; git history comes from this repository)
# env:   N64_VHDL_BASE (default 5725381, the upstream commit merged last)
set -eu
here=$(cd "$(dirname "$0")/../.." && pwd)
GITDIR=$(git -C "$here" rev-parse --absolute-git-dir)
root=$(cd "${1:-$here}" && pwd)
cd "$root"
rc=0
python3 -I - "$GITDIR" "${N64_VHDL_BASE:-5725381}" <<'PYEOF' || rc=$?
import glob, os, re, subprocess, sys
gitdir, base = sys.argv[1:3]
fails = 0
def fail(m):
    global fails; fails += 1; print('FAIL ' + m)
def strip(t): return re.sub(r'--[^\n]*', '', t)
def clauses(body):
    out = {}
    for kw in ('generic', 'port'):
        m = re.search(r'\b%s\s*\(' % kw, body, re.I)
        if not m: out[kw] = []; continue
        i, d, j = m.end(), 1, m.end()
        while d:
            d += {'(': 1, ')': -1}.get(body[j], 0); j += 1
        items, depth, cur = [], 0, ''
        for ch in body[i:j - 1]:
            depth += {'(': 1, ')': -1}.get(ch, 0)
            if ch == ';' and depth == 0: items.append(cur); cur = ''
            else: cur += ch
        if cur.strip(): items.append(cur)
        out[kw] = items
    return out
def entities(text):
    res = {}
    for m in re.finditer(r'\bentity\s+(\w+)\s+is\b(.*?)\bend\s+(?:entity\s*)?(?:\1)?\s*;', strip(text), re.I | re.S):
        c = clauses(m.group(2))
        norm = lambda l: [re.sub(r'\s+', '', x).lower() for x in l]
        res[m.group(1).lower()] = {k: norm(v) for k, v in c.items()}
    return res
def item_names(item):
    return [n.lower() for n in item.split(':')[0].replace('signal', '').split(',') if n.strip()]
def parse_items(items):
    out = {}
    for it in items:
        head, _, rest = it.partition(':')
        for n in head.split(','):
            out[n.strip().lower()] = rest
    return out
def show(path):
    r = subprocess.run(['git', '--git-dir', gitdir, 'show', '%s:%s' % (base, path)], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None
orig = {}
for f in sorted(glob.glob('rtl/*.vhd')):
    for k, v in entities(open(f, errors='replace').read()).items(): orig.setdefault(k, (f, v))
# (a)
a5 = sorted(f for f in glob.glob('de25/rtl/*_a5.vhd') if os.path.basename(f) != 'ram_a5.vhd')   # ram_a5.vhd is the Template's, not N64's
for f in a5:
    ents = entities(open(f, errors='replace').read())
    if not ents: fail('%s: declares no entity' % f)
    for k, v in ents.items():
        if k not in orig: fail('%s: entity %s is not in any rtl/*.vhd' % (f, k)); continue
        if v != orig[k][1]:
            fail('%s: entity %s differs in generics or ports from %s' % (f, k, orig[k][0]))
print('rule (a): %d replacement file(s) checked' % len(a5))
# (b)
added = 0
for f in sorted(glob.glob('rtl/*.vhd')):
    old = show(f)
    if old is None: continue   # a file new since the base is DE25-side or not shared
    oe, ne = entities(old), entities(open(f, errors='replace').read())
    for k, nv in ne.items():
        if k not in oe: continue
        for kw in ('generic', 'port'):
            om = set(n for it in oe[k][kw] for n in [it.split(':')[0]])
            for it in nv[kw]:
                name = it.split(':')[0]
                if name in om: continue
                added += 1
                d = it.split(':', 1)[1] if ':' in it else ''
                if kw == 'port' and not (d.startswith('in') and not d.startswith('inout')): continue   # an output needs no default
                if ':=' not in it: fail('%s: %s %s of %s is new since %s and has no default' % (f, kw, name, k, base))
                bare = name.split(',')
                srcsv = re.sub(r'(?ms)^[ \t]*`ifdef\s+MISTER_DE25\b.*?^[ \t]*`(?:else|endif)', '', open('N64.sv', errors='replace').read()) if os.path.exists('N64.sv') else ''
                for b in bare:
                    if re.search(r'\.\s*%s\s*\(' % re.escape(b), srcsv, re.I) and k in srcsv.lower():
                        fail('N64.sv: a DE10 instance sets %s, new on %s' % (b, k))
print('rule (b): %d generic/port addition(s) since %s checked' % (added, base))
sys.exit(1 if fails else 0)
PYEOF
if [ -x tb/de25/n64_copies.sh ]; then sh tb/de25/n64_copies.sh || rc=1; else echo "rule (c): tb/de25/n64_copies.sh not present yet (T06)"; fi
if [ "$rc" = 0 ]; then echo "PASSED: n64_vhdl_rules"; else echo "FAILED: n64_vhdl_rules"; exit 1; fi
