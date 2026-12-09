#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# G1 (de25/SPEC.md 2.4): the CPU read floor and the RCP read cost at the DDR port, in GHDL.
#   tb/de25/n64_floor_tb.vhd drives memorymux + DDR3Mux against a DDR model of latency L = 1..N64_FLOOR_LMAX.
#   The tables it writes must equal the block between the markers in de25/bench/g1-floor.md; --update rewrites it.
# usage: tb/de25/n64_floor.sh [--update]
# env:   DE25_TB_OUT (default tb/out/de25); N64_FLOOR_REV: take the four rtl files from this commit, not the tree
#        (T25 runs it with a3139ec); N64_FLOOR_LMAX (default 96; any other value skips the comparison)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/floor
MD=de25/bench/g1-floor.md
LMAX=${N64_FLOOR_LMAX:-96}
command -v ghdl >/dev/null || { echo "tb/de25/n64_floor.sh: needs ghdl" >&2; exit 2; }
rm -rf "$O"; mkdir -p "$O/src"
for f in functions.vhd SyncFifoFallThrough.vhd DDR3Mux.vhd memorymux.vhd; do
	if [ -n "${N64_FLOOR_REV:-}" ]; then git show "$N64_FLOOR_REV:rtl/$f" > "$O/src/$f"; else cp "rtl/$f" "$O/src/$f"; fi
done
G="ghdl -a --std=08 -frelaxed -Wno-hide -Wno-shared --workdir=$O -P$O"
(
	$G --work=mem "$O/src/SyncFifoFallThrough.vhd"
	$G "$O/src/functions.vhd" "$O/src/DDR3Mux.vhd" "$O/src/memorymux.vhd" tb/de25/n64_floor_tb.vhd
	ghdl -e --std=08 -frelaxed --workdir="$O" -P"$O" -o "$O/n64_floor_tb" n64_floor_tb
) > "$O/compile.log" 2>&1 || { echo "FAIL compile ($O/compile.log)"; cat "$O/compile.log"; exit 1; }
"$O/n64_floor_tb" -gOUTMD="$O/tables.md" -gOUTCSV="$O/runs.csv" -gLMAX="$LMAX" > "$O/run.log" 2>&1 || true
if grep -q 'error\|FAIL' "$O/run.log" || ! grep -q '(report note): PASS' "$O/run.log"; then
	echo "FAIL bench ($O/run.log)"; grep 'error\|FAIL' "$O/run.log" | head -20; exit 1
fi
echo "ok   bench: $(grep -c '^cpu' "$O/runs.csv") CPU runs, $(grep -c '^rcp' "$O/runs.csv") RCP runs, L 1..$LMAX"
[ "$LMAX" = 96 ] || { echo "note: N64_FLOOR_LMAX=$LMAX, $MD not compared"; exit 0; }
B='<!-- n64_floor.sh tables begin -->' E='<!-- n64_floor.sh tables end -->'
if [ "${1:-}" = --update ]; then
	awk -v b="$B" -v e="$E" -v t="$O/tables.md" '
		$0 == b { print; while ((getline l < t) > 0) print l; skip = 1; next }
		$0 == e { skip = 0 } !skip' "$MD" > "$O/g1-floor.md" && cp "$O/g1-floor.md" "$MD"
	echo "updated $MD"
fi
awk -v b="$B" -v e="$E" '$0 == e { p = 0 } p; $0 == b { p = 1 }' "$MD" > "$O/doc-tables.md"
if cmp -s "$O/tables.md" "$O/doc-tables.md"; then echo "ok   $MD tables match the run"
else echo "FAIL $MD tables differ from the run:"; diff "$O/doc-tables.md" "$O/tables.md" | head -40; exit 1; fi
