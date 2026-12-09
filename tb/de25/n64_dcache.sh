#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# T05 (de25/SPEC.md 5.4): the data cache relay against the DE10 RAM, in GHDL (n64_dcache_tb.vhd); results in
# de25/bench/t05-dcache.md. Sweeps L 2..60 x FASTRAM 0/1 x DATACACHEFORCEWEB 0/1, and GAPS 1 on every fourth L.
# usage: tb/de25/n64_dcache.sh ALTERA_MF_VHD_DIR   (Intel's altera_mf.vhd and altera_mf_components.vhd; not committed)
# env:   DE25_TB_OUT (default tb/out/de25); N64_DCACHE_OPS (default 4000); N64_DCACHE_JOBS (default 8);
#        N64_DCACHE_L (default "2 3 ... 60"); N64_DCACHE_SEED (default 1)
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/n64_dcache.sh ALTERA_MF_VHD_DIR}
O=${DE25_TB_OUT:-tb/out/de25}/dcache
OPS=${N64_DCACHE_OPS:-4000}
JOBS=${N64_DCACHE_JOBS:-8}
LS=${N64_DCACHE_L:-$(seq -s ' ' 2 60)}
SEED=${N64_DCACHE_SEED:-1}
command -v ghdl >/dev/null || { echo "tb/de25/n64_dcache.sh: needs ghdl" >&2; exit 2; }
rm -rf "$O"; mkdir -p "$O/run"
# one directory per library: the same source in two libraries would clash as one object file
for l in altera_mf mem ref a5 work; do mkdir -p "$O/lib/$l"; done
P="-P$O/lib/altera_mf -P$O/lib/mem -P$O/lib/ref -P$O/lib/a5 -P$O/lib/work"
a() { l=$1; shift; ghdl -a --std=08 -frelaxed -fsynopsys -Wno-hide -Wno-shared -Wno-elaboration -Wno-binding \
	--work=$l --workdir="$O/lib/$l" $P "$@"; }
(
	a altera_mf "$mf/altera_mf_components.vhd" "$mf/altera_mf.vhd"
	a mem rtl/dpram.vhd rtl/RamMLAB.vhd rtl/SyncFifoFallThrough.vhd rtl/SyncFifoFallThroughMLAB.vhd
	a ref rtl/functions.vhd rtl/dpram.vhd rtl/cpu_datacache.vhd
	a a5 rtl/functions.vhd tb/de25/n64_a5_tdp_model.vhd de25/rtl/n64_ram_a5.vhd rtl/cpu_datacache.vhd
	a work rtl/functions.vhd rtl/DDR3Mux.vhd rtl/memorymux.vhd tb/de25/n64_dcache_tb.vhd
	ghdl -e --std=08 -frelaxed -fsynopsys -Wno-binding --workdir="$O/lib/work" $P -o "$O/n64_dcache_tb" n64_dcache_tb
) > "$O/compile.log" 2>&1 || { echo "FAIL compile ($O/compile.log)"; grep -v warning "$O/compile.log" | head -30; exit 1; }
for l in $LS; do
	for f in 0 1; do for w in 0 1; do
		g=0; [ $((l % 4)) -eq 0 ] && g=1
		echo "$l $f $w $g"
	done; done
done > "$O/cases"
# each run in its own directory: rtl/cpu_datacache.vhd's simulation export writes a file in the working directory
export N64_SEED="$SEED" N64_OPS="$OPS"
xargs -P "$JOBS" -L 1 sh -c 'd="$0/run/L$1_F$2_W$3_G$4"; mkdir -p "$d"; cd "$d" &&
	"$0/n64_dcache_tb" -gL=$1 -gFASTRAM=$2 -gFORCEWB=$3 -gGAPS=$4 -gSEED=$((N64_SEED + $1)) -gNOPS=$N64_OPS \
	--ieee-asserts=disable > log 2>&1; grep "^RUN" log || echo "RUN L=$1 FASTRAM=$2 FORCEWB=$3 GAPS=$4 no result FAIL"' \
	"$(cd "$O" && pwd)" < "$O/cases" > "$O/runs.txt" 2>&1 || true
sort -V "$O/runs.txt" > "$O/runs.sorted"; mv "$O/runs.sorted" "$O/runs.txt"
n=$(grep -c '^RUN' "$O/runs.txt" || true); bad=$(grep -c 'FAIL$' "$O/runs.txt" || true)
python3 -I - "$O/runs.txt" <<'PYEOF'
import re, sys
rows = [dict(re.findall(r'(\w+)=([^ ]+)', l)) for l in open(sys.argv[1]) if l.startswith('RUN') and 'no result' not in l]
if not rows: sys.exit(0)
num = lambda k: [int(r[k]) for r in rows if k in r]
mr = [v for v in num('margin_read_ps') if v < 2**62]; mw = [v for v in num('margin_write_ps') if v < 2**62]
md = [v for v in num('de10_margin_ps') if v < 2**62]
print('runs %d, fills %d, relayed words %d, used reads %d, used writebacks %d, explained transients %d' % (
    len(rows), sum(num('fills')), sum(num('relayed')), sum(num('used_reads')), sum(num('used_wb')), sum(num('explained'))))
print('smallest margin, relay write to a used read of that word: %.3f ns' % (min(mr) / 1000.0) if mr else 'no read margin')
print('smallest margin, relay write to a port B write of that word: %.3f ns' % (min(mw) / 1000.0) if mw else 'no write margin')
print('smallest DE10 margin, word taken to a used read of it: %.3f ns' % (min(md) / 1000.0) if md else '')
print('largest holding occupancy %d; lock at %s ns' % (max(num('occ_max')), sorted(set(r['lock_ns'] for r in rows))))
ph = {}
for r in rows:
    ph.setdefault(r['L'], [[0] * 4, [0] * 4])
    for w, part in enumerate(r['phases'].split('/')):
        for p, v in enumerate(part.split(',')): ph[r['L']][w][p] += int(v)
miss = ['L=%s word %d edge %d' % (l, w, p) for l, h in ph.items() for w in range(2) for p in range(4) if h[w][p] == 0]
print('arrival phases (clk_2x edge in the 32 ns frame, both words of a fill): %s' %
      ('all 4 at every L' if not miss else 'missing ' + ', '.join(miss)))
PYEOF
echo "runs $n, failed $bad ($O/runs.txt)"
[ "$n" -gt 0 ] && [ "$bad" -eq 0 ] && echo "PASSED: n64_dcache" || { grep 'FAIL$' "$O/runs.txt" | head; echo "FAILED: n64_dcache"; exit 1; }
