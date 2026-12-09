#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# T11 (de25/SPEC.md 2.3, 2.6): DDR3Mux behind de25_ddram_split, never reset (tb/de25/n64_split_tb.sv).
#   GHDL turns rtl/DDR3Mux.vhd into a Verilog netlist; Icarus runs the bench's four cases with the split's rst tied
#   to 0 (as N64.sv has it: all must pass) and tied to RESET through 2 flops (cases 2 and 3 must fail).
#   It also checks that N64.sv's split instance has the bench's window and .rst(1'b0).
# usage: tb/de25/n64_split.sh
# env:   DE25_TB_OUT (default tb/out/de25); DE25_TB_IMAGE (host without Icarus >= 12); N64_SPLIT_NOPS (default 400);
#        N64_SPLIT_SEEDS (default "1 2 3", case 1 only); N64_SPLIT_REV: take rtl/ files from this commit
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/split
NOPS=${N64_SPLIT_NOPS:-400}
SEEDS=${N64_SPLIT_SEEDS:-1 2 3}
if [ -z "${DE25_TB_INNER:-}" ]; then
	command -v ghdl >/dev/null || { echo "tb/de25/n64_split.sh: needs ghdl" >&2; exit 2; }
	rm -rf "$O"; mkdir -p "$O/src" "$O/lib"
	for f in functions.vhd SyncFifoFallThrough.vhd DDR3Mux.vhd; do
		if [ -n "${N64_SPLIT_REV:-}" ]; then git show "$N64_SPLIT_REV:rtl/$f" > "$O/src/$f"; else cp "rtl/$f" "$O/src/$f"; fi
	done
	(
		ghdl -a --std=08 -frelaxed --work=mem --workdir="$O/lib" "$O/src/SyncFifoFallThrough.vhd"
		ghdl -a --std=08 -frelaxed --workdir="$O/lib" -P"$O/lib" "$O/src/functions.vhd" "$O/src/DDR3Mux.vhd"
		ghdl synth --std=08 -frelaxed --workdir="$O/lib" -P"$O/lib" -guse2Xclock="'1'" --out=verilog DDR3Mux > "$O/ddr3mux.v"
	) > "$O/synth.log" 2>&1 || { echo "FAIL ghdl synth ($O/synth.log)"; tail -20 "$O/synth.log"; exit 1; }
	# N64.sv's instance must be the one the bench models
	blk=$(sed -n '/^de25_ddram_split #/,/^);/p' N64.sv)
	for want in "A_LO(29'h0618_0000)" "A_HI(29'h0800_0000)" ".rst(1'b0)" ".clk(clk_2x)"; do
		printf '%s' "$blk" | grep -qF "$want" || { echo "FAIL N64.sv: the de25_ddram_split instance lacks $want"; exit 1; }
	done
	echo "ok   N64.sv split instance: A [0x0618_0000, 0x0800_0000), clk_2x, rst 1'b0"
	if ! iverilog -V 2>/dev/null | grep -q 'version 1[2-9]'; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/n64_split.sh: needs Icarus Verilog >= 12, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="${DE25_TB_OUT:-tb/out/de25}" \
			-e N64_SPLIT_NOPS="$NOPS" -e N64_SPLIT_SEEDS="$SEEDS" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/n64_split.sh
	fi
fi
SRC="tb/de25/n64_split_tb.sv sys/de25/de25_ddram_split.sv $O/ddr3mux.v"
for v in rst0 rstR; do
	D=""; [ $v = rstR ] && D="-DSPLIT_RST_RESET"
	# shellcheck disable=SC2086
	iverilog -g2012 $D -s n64_split_tb -o "$O/$v.vvp" $SRC > "$O/$v.err" 2>&1 ||
		{ echo "FAIL compile $v ($O/$v.err)"; grep -i error "$O/$v.err" | head -20; exit 1; }
done
rc=0
run() {   # variant case seed -> prints the verdict line, keeps the log
	vvp -n "$O/$1.vvp" +CASE="$2" +NOPS="$NOPS" +SEED="$3" > "$O/$1-c$2-s$3.log" 2>&1 || true
	grep -E '^(PASS|FAIL)' "$O/$1-c$2-s$3.log" | tail -1
}
for c in 1 2 3 4; do
	ss=1; [ $c = 1 ] && ss=$SEEDS
	for s in $ss; do
		r=$(run rst0 $c $s)
		case "$r" in
			PASS*) echo "ok   rst 0, case $c seed $s: $r"; grep '^  ' "$O/rst0-c$c-s$s.log" | sed 's/^/     /';;
			*) echo "FAIL rst 0, case $c seed $s: $r ($O/rst0-c$c-s$s.log)"; grep -E 'ERROR|HANG' "$O/rst0-c$c-s$s.log" | head -10; rc=1;;
		esac
	done
done
# the control: with the split reset from RESET (PSX's form) cases 2 and 3 must fail
for c in 1 2 3 4; do
	r=$(run rstR $c 1)
	h=$(grep -m1 HANG "$O/rstR-c$c-s1.log" || true)
	case "$c:$r" in
		[23]:FAIL*) echo "ok   rst RESET, case $c fails as it must: $h";;
		[23]:*) echo "FAIL rst RESET, case $c did not fail: the bench does not see the fault ($O/rstR-c$c-s1.log)"; rc=1;;
		*) echo "note rst RESET, case $c: $r${h:+ ($h)}";;
	esac
done
[ $rc = 0 ] && echo "PASSED: n64_split" || echo "FAILED: n64_split"
exit $rc
