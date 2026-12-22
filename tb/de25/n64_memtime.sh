#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# CPU read times as nemu64-test's timing tests see them, from the real cpu, memorymux and DDR3Mux in GHDL, against the
# boards' measured figures (the bench's calibration) and a console's (the CONSOLEWAITS builds). de25/bench/memtime.md
# usage: tb/de25/n64_memtime.sh       env: DE25_TB_OUT (default tb/out/de25), N64_MEMTIME_N (samples, 150), N64_MEMTIME_J (16)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "n64_memtime: needs ghdl" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/memtime; N=${N64_MEMTIME_N:-150}
rm -rf "$O"; mkdir -p "$O/mem" "$O/work"; O=$(cd "$O" && pwd)
F="--std=08 -frelaxed -fsynopsys -Wno-hide -Wno-shared -Wno-elaboration -Wno-binding -P$O/mem -P$O/work"
{
	ghdl -a $F --work=mem --workdir="$O/mem" tb/de25/n64_memtime_rams.vhd rtl/SyncFifoFallThrough.vhd rtl/SyncFifoFallThroughMLAB.vhd &&
	ghdl -a $F --work=work --workdir="$O/work" tb/de25/n64_memtime_rams.vhd rtl/functions.vhd rtl/export.vhd rtl/divider.vhd de25/rtl/cpu_mul_a5.vhd \
		rtl/cpu_instrcache.vhd rtl/cpu_datacache.vhd rtl/cpu_TLB_instr.vhd rtl/cpu_TLB_data.vhd rtl/cpu_cop0.vhd \
		rtl/cpu_FPU_sqrt.vhd rtl/cpu_FPU.vhd rtl/cpu.vhd rtl/DDR3Mux.vhd rtl/memorymux.vhd tb/de25/n64_memtime_tb.vhd &&
	ghdl -e --std=08 -frelaxed -fsynopsys -Wno-binding --workdir="$O/work" -P"$O/mem" -P"$O/work" -o "$O/tb" n64_memtime_tb
} > "$O/compile.log" 2>&1 || { echo "FAIL compile ($O/compile.log)"; grep error "$O/compile.log" | head; exit 1; }
for k in uncw uncd dfill dirty icold iwarm sw1 sw4 uncw4; do python3 -I tb/de25/n64_memtime.py $k "$O/$k.hex"; done
# rows: name, DIST, L, CONSOLEWAITS, FASTRAM
cat > "$O/one.sh" <<'EOS'
O=$1 N=$2 k=$3 n=$4
mkdir -p "$O/$n.$k" && cd "$O/$n.$k"   # rtl/export.vhd leaves files in the working directory
timeout 300 "$O/tb" -gPROG="$O/$k.hex" -gDIST=$5 -gL=$6 -gCW="'$7'" -gFASTRAM="'$8'" -gNREC=$N --ieee-asserts=disable > "$O/$n.$k.log" 2>&1
grep '^P' "$O/$n.$k.log" | sed 1,4d | awk '{print $2}' | sort -n | awk -v t="$n $k" \
	'{a[NR]=$1; s+=$1} END {if (NR) printf "%s %d %d %.2f %d\n", t, a[1], a[int(NR/2)+1], s/NR, a[NR]}' > "$O/$n.$k.r"
EOS
for r in "de10 10 0 0 0" "de25old 0 46 0 0" "A 25 0 0 0" "B 25 0 1 0" "Afast 25 0 0 1" "Bfast 25 0 1 1"; do
	for k in uncw uncd dfill dirty icold iwarm sw1 sw4 uncw4; do echo "$O $N $k $r"; done
done | xargs -P "${N64_MEMTIME_J:-16}" -L1 sh "$O/one.sh"
python3 -I - "$O" <<'PYEOF'
import glob, sys
R = {}
for f in glob.glob(sys.argv[1] + '/*.r'):
    for l in open(f):
        n, k, lo, med, mean, hi = l.split(); R[n, k] = (int(lo), int(med), float(mean), int(hi))
kinds = 'uncw uncd dfill dirty icold iwarm sw1 sw4 uncw4'.split(); rows = 'de10 de25old A B Afast Bfast'.split(); bad = 0
def ck(what, got, lo, hi):
    global bad; ok = lo <= got <= hi; bad += not ok; print('%s %s: %.2f in %.2f..%.2f' % ('ok  ' if ok else 'FAIL', what, got, lo, hi))
if len(R) != len(kinds) * len(rows): print('FAIL a run is missing: %d of %d' % (len(R), len(kinds) * len(rows))); sys.exit(1)
print('CPU cycles, median / mean\n| Read | ' + ' | '.join(rows) + ' |')
for k in kinds: print('| %s | ' % k + ' | '.join('%d / %.2f' % R[n, k][1:3] for n in rows) + ' |')
ifill = {n: (R[n, 'icold'][1] - R[n, 'iwarm'][1], R[n, 'icold'][2] - R[n, 'iwarm'][2]) for n in rows}
print('| icold - iwarm | ' + ' | '.join('%d / %.2f' % ifill[n] for n in rows) + ' |')
# the boards' medians, 2026-12-22 (/ DE25 before the new port): the bench must reproduce them within a cycle
for n, w in (('de10', dict(uncw=33, dfill=34, dirty=68, i=32)), ('de25old', dict(uncw=48, dfill=49, dirty=83, i=48))):
    for k in w: ck('%s %s median, board %d' % (n, k, w[k]), ifill[n][0] if k == 'i' else R[n, k][1], w[k] - 1, w[k] + 1)
# a console: nemu64-test cache.rs (range minimum, median +-1), mod.rs "~43 extra cycles", systembench U64R 37 / U32R 34
ck('B uncw minimum, console 32', R['B', 'uncw'][0], 32, 34); ck('B uncw median, console 32', R['B', 'uncw'][1], 31, 33)
ck('B uncw mean, console 32.54', R['B', 'uncw'][2], 31.54, 33.54)
ck('B dfill minimum, console 41', R['B', 'dfill'][0], 41, 42); ck('B dfill median, console 41', R['B', 'dfill'][1], 40, 42)
ck('B dfill mean, console 42.5', R['B', 'dfill'][2], 41.5, 43.5)
ck('B I fill median, console about 43', ifill['B'][0], 42, 44)
ck('B uncd - uncw mean, console 3', R['B', 'uncd'][2] - R['B', 'uncw'][2], 2, 4)
for k in ('uncw', 'iwarm', 'sw1', 'sw4', 'uncw4'): ck('B %s as A' % k, R['B', k][2], R['A', k][2], R['A', k][2])
for k in kinds: ck('Fast RAM access: B %s as A' % k, R['Bfast', k][2], R['Afast', k][2], R['Afast', k][2])
print('%s: n64_memtime, %d failed' % ('FAILED' if bad else 'PASSED', bad)); sys.exit(bad != 0)
PYEOF
