#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# T25 (de25/SPEC.md 5.6): DE25 error bits 29-31, in GHDL.
#  1. G1's bench (n64_floor_tb.vhd) and a random-traffic bench (n64_errbits_tb.vhd) run through n64_errbits_lockstep.vhd:
#     the a3139ec DDR3Mux, the tree's at DE25_ERRBITS default and at '1', every output compared on both clk_2x edges.
#  2. n64_errbits_tb.vhd: bits 29/30 pulse exactly when a full FIFO drops a write (FIFO occupancy rebuilt by the bench).
#  3. rtl/n64top.vhd: the bit 29-31 latches, extracted as text into a small entity and driven directly.
# usage: tb/de25/n64_errbits.sh      env: DE25_TB_OUT (default tb/out/de25); N64_ERRBITS_SEEDS (default "1 2 3")
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/errbits
BASE=a3139ec
command -v ghdl >/dev/null || { echo "tb/de25/n64_errbits.sh: needs ghdl" >&2; exit 2; }
rm -rf "$O"; mkdir -p "$O/src"
for f in functions.vhd SyncFifoFallThrough.vhd memorymux.vhd; do cp "rtl/$f" "$O/src/$f"; done
git show "$BASE:rtl/DDR3Mux.vhd" > "$O/src/DDR3Mux_base.vhd"
python3 -I - "$O/src" <<'PYEOF'
import re, sys
d = sys.argv[1]
old = open(d + '/DDR3Mux_base.vhd').read()
new = open('rtl/DDR3Mux.vhd').read()
def body(t):   # the package stays with the tree's copy, so both entities use one pDDR3
    i = t.index('end package;') + len('end package;')
    return t[i:]
assert body(old).count('entity DDR3Mux is') == 1 and body(new).count('entity DDR3Mux is') == 1
pk_old, pk_new = old[:old.index('end package;')], new[:new.index('end package;')]
assert pk_old == pk_new, 'package pDDR3 changed since a3139ec'
ren = lambda t, n: t.replace('entity DDR3Mux is', 'entity %s is' % n).replace('architecture arch of DDR3Mux is', 'architecture arch of %s is' % n)
open(d + '/DDR3Mux_a3139ec.vhd', 'w').write(ren(body(old), 'DDR3Mux_a3139ec'))
open(d + '/DDR3Mux_t25.vhd', 'w').write(ren(new, 'DDR3Mux_t25'))
# the n64top error-code block: the bit 0-31 latches and their generate statements, cut out as text
t = open('rtl/n64top.vhd').read()
a = t.index('   -- error codes\n   process'); b = t.index('   process (clk1x)', a)
blk = t[a:b]
sigs = sorted(set(re.findall(r'process \(reset_intern_1x, (\w+)', blk)) - {'pll_unlocked'})
g = re.search(r'DE25_ERRBITS\s*:\s*std_logic\s*:=\s*\'0\'', t)
assert g, 'n64top: DE25_ERRBITS generic with default 0 not found'
assert re.search(r'pll_unlocked\s*:\s*in\s+std_logic\s*:=\s*\'0\'', t), "n64top: pll_unlocked input with default '0' not found"
ent = ['package n64top_errcode_pkg is',
       '   constant NEV : integer := %d;' % len(sigs),
       '   constant IDX_VIFB : integer := %d;' % sigs.index('errorDDR3_VIFB'),
       '   constant IDX_RDPF : integer := %d;' % sigs.index('errorDDR3_RDPFIFO'),
       'end package;',
       'library ieee;', 'use ieee.std_logic_1164.all;', 'use ieee.numeric_std.all;',
       'entity n64top_errcode is', "   generic (DE25_ERRBITS : std_logic := '0');",
       '   port (reset_intern_1x : in std_logic; pll_unlocked : in std_logic := \'0\';',
       '         ev : in std_logic_vector(%d downto 0); errorCode_o : out unsigned(31 downto 0));' % (len(sigs) - 1),
       'end entity;', 'architecture x of n64top_errcode is',
       "   signal errorCode : unsigned(31 downto 0) := (others => '0');"]
ent += ['   signal %s : std_logic;' % s for s in sigs]
ent += ['begin'] + ['   %s <= ev(%d);' % (s, i) for i, s in enumerate(sigs)] + [blk, '   errorCode_o <= errorCode;', 'end architecture;']
open(d + '/n64top_errcode.vhd', 'w').write('\n'.join(ent) + '\n')
open(d + '/n64top_errcode.sigs', 'w').write('\n'.join(sigs) + '\n')
PYEOF
G="ghdl -a --std=08 -frelaxed -Wno-hide -Wno-shared --workdir=$O -P$O"
(
	$G --work=mem "$O/src/SyncFifoFallThrough.vhd"
	$G "$O/src/functions.vhd" "$O/src/DDR3Mux_t25.vhd" "$O/src/DDR3Mux_a3139ec.vhd" tb/de25/n64_errbits_lockstep.vhd \
		"$O/src/memorymux.vhd" tb/de25/n64_floor_tb.vhd tb/de25/n64_errbits_tb.vhd \
		"$O/src/n64top_errcode.vhd" tb/de25/n64_errbits_top_tb.vhd
	for e in n64_floor_tb n64_errbits_tb n64_errbits_top_tb; do
		ghdl -e --std=08 -frelaxed --workdir="$O" -P"$O" -o "$O/$e" $e
	done
) > "$O/compile.log" 2>&1 || { echo "FAIL compile ($O/compile.log)"; cat "$O/compile.log"; exit 1; }
rc=0
check() {   # $1 log, $2 label
	if grep -q 'error\|FAIL\|MISMATCH' "$1" || ! grep -q '(report note): PASS' "$1"; then
		echo "FAIL $2 ($1)"; grep 'error\|FAIL\|MISMATCH' "$1" | head -20; rc=1
	else
		echo "ok   $2: $(grep -o 'lockstep compares [0-9]*, mismatches [0-9]*\|bit 29 pulses [0-9]*, bit 30 pulses [0-9]*' "$1" | tr '\n' ' ')"
	fi
}
# 1. G1's stimulus through the lockstep; its tables must still equal de25/bench/g1-floor.md
"$O/n64_floor_tb" -gOUTMD="$O/tables.md" -gOUTCSV="$O/runs.csv" -gLMAX=96 > "$O/floor.log" 2>&1 || true
MD=de25/bench/g1-floor.md B='<!-- n64_floor.sh tables begin -->' E='<!-- n64_floor.sh tables end -->'
awk -v b="$B" -v e="$E" '$0 == e { p = 0 } p; $0 == b { p = 1 }' "$MD" > "$O/doc-tables.md"
if grep -q 'MISMATCH\|error\|FAIL' "$O/floor.log" || ! grep -q '(report note): PASS' "$O/floor.log"; then
	echo "FAIL G1 stimulus in lockstep ($O/floor.log)"; grep 'MISMATCH\|error\|FAIL' "$O/floor.log" | head; rc=1
elif ! cmp -s "$O/tables.md" "$O/doc-tables.md"; then
	echo "FAIL G1 tables differ from $MD"; diff "$O/doc-tables.md" "$O/tables.md" | head -20; rc=1
else
	echo "ok   G1 stimulus: $(grep -c '^cpu' "$O/runs.csv") CPU and $(grep -c '^rcp' "$O/runs.csv") RCP runs, three DDR3Mux in lockstep, tables equal $MD"
fi
# 2. random traffic
for s in ${N64_ERRBITS_SEEDS:-1 2 3}; do
	"$O/n64_errbits_tb" -gSEED="$s" > "$O/rand-$s.log" 2>&1 || true
	check "$O/rand-$s.log" "random traffic, seed $s"
	grep -o 'fifo [0-9]: pushes.*' "$O/rand-$s.log" | sed 's/^/       /'
done
# 3. n64top's latches
"$O/n64_errbits_top_tb" > "$O/top.log" 2>&1 || true
if grep -q 'error\|FAIL' "$O/top.log" || ! grep -q '(report note): PASS' "$O/top.log"; then
	echo "FAIL n64top error-code block ($O/top.log)"; grep 'error\|FAIL' "$O/top.log" | head; rc=1
else
	echo "ok   n64top error-code block: bits 29-31 at DE25_ERRBITS '1', constant 0 at the default"
fi
if [ "$rc" = 0 ]; then echo "PASSED: n64_errbits"; else echo "FAILED: n64_errbits"; exit 1; fi
