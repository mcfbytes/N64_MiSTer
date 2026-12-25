#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# T11b (de25/SPEC.md 2.3): the port-A posted-write buffer de25/rtl/n64_ddr_apost.sv.
#   U  tb/de25/n64_apost_tb.sv: the buffer alone against a queue model, sizes 2^10 and 2^3; two planted faults
#      (a read not waiting for the writes, no full test) must fail it
#   S  tb/de25/n64_split_tb.sv with N64_TB_APOST: T11's bench with the buffer on A. Case 1 (N64_SPLIT_SEEDS) against
#      one memory and, seed 1, against the split without the buffer; cases 2-4 (T11's reset cases); case 5 (A stalled
#      30 us: B's commands go on) and case 6 (the buffer full: back-pressure, nothing lost). Controls: case 5 without
#      the buffer, and cases 2 and 3 with the split reset from RESET, must fail.
#   It also checks that N64.sv puts the buffer on A unless N64_DE25_NO_APOST.
# usage: tb/de25/n64_apost.sh
# env:   as tb/de25/n64_split.sh (DE25_TB_OUT, DE25_TB_IMAGE, N64_SPLIT_NOPS, N64_SPLIT_SEEDS, N64_SPLIT_REV)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/apost
NOPS=${N64_SPLIT_NOPS:-400}
SEEDS=${N64_SPLIT_SEEDS:-1 2 3}
if [ -z "${DE25_TB_INNER:-}" ]; then
	command -v ghdl >/dev/null || { echo "tb/de25/n64_apost.sh: needs ghdl" >&2; exit 2; }
	rm -rf "$O"; mkdir -p "$O/src" "$O/lib"
	for f in functions.vhd SyncFifoFallThrough.vhd DDR3Mux.vhd; do
		if [ -n "${N64_SPLIT_REV:-}" ]; then git show "$N64_SPLIT_REV:rtl/$f" > "$O/src/$f"; else cp "rtl/$f" "$O/src/$f"; fi
	done
	(
		ghdl -a --std=08 -frelaxed --work=mem --workdir="$O/lib" "$O/src/SyncFifoFallThrough.vhd"
		ghdl -a --std=08 -frelaxed --workdir="$O/lib" -P"$O/lib" "$O/src/functions.vhd" "$O/src/DDR3Mux.vhd"
		ghdl synth --std=08 -frelaxed --workdir="$O/lib" -P"$O/lib" -guse2Xclock="'1'" --out=verilog DDR3Mux > "$O/ddr3mux.v"
	) > "$O/synth.log" 2>&1 || { echo "FAIL ghdl synth ($O/synth.log)"; tail -20 "$O/synth.log"; exit 1; }
	blk=$(sed -n '/^`ifdef N64_DE25_NO_APOST/,/^`endif/p' N64.sv)
	for want in "n64_ddr_apost ddr_apost" ".clk(clk_2x)" ".s_we(dda_we)" ".m_we(DDRAM_WE)" ".m_busy(DDRAM_BUSY)"; do
		printf '%s' "$blk" | grep -qF "$want" || { echo "FAIL N64.sv: the port-A buffer hook lacks $want"; exit 1; }
	done
	echo "ok   N64.sv: n64_ddr_apost between the split's A side and DDRAM_* unless N64_DE25_NO_APOST"
	if ! iverilog -V 2>/dev/null | grep -q 'version 1[2-9]'; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/n64_apost.sh: needs Icarus Verilog >= 12, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="${DE25_TB_OUT:-tb/out/de25}" \
			-e N64_SPLIT_NOPS="$NOPS" -e N64_SPLIT_SEEDS="$SEEDS" -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/n64_apost.sh
	fi
fi
rc=0
verdict() { grep -E '^(PASS|FAIL)' "$1" | tail -1; }

# U: the buffer alone, and two planted faults
sed -e 's/^assign m_rd       = s_rd & drained;/assign m_rd       = s_rd;/' de25/rtl/n64_ddr_apost.sv > "$O/f_order.sv"
sed -e 's/^wire        full    = used\[AW\];/wire        full    = 1'"'"'b0;/' de25/rtl/n64_ddr_apost.sv > "$O/f_full.sv"
for f in f_order f_full; do cmp -s "$O/$f.sv" de25/rtl/n64_ddr_apost.sv && { echo "FAIL fault $f did not apply"; exit 1; }; done
for v in "10 de25/rtl/n64_ddr_apost.sv u10" "3 de25/rtl/n64_ddr_apost.sv u3" "10 $O/f_order.sv f_order" "3 $O/f_full.sv f_full"; do
	set -- $v
	iverilog -g2012 -DAPOST_AW="$1" -s n64_apost_tb -o "$O/$3.vvp" tb/de25/n64_apost_tb.sv "$2" > "$O/$3.err" 2>&1 ||
		{ echo "FAIL compile $3 ($O/$3.err)"; head "$O/$3.err"; exit 1; }
	vvp -n "$O/$3.vvp" > "$O/$3.log" 2>&1 || true
	r=$(verdict "$O/$3.log")
	case "$3:$r" in
		u*:PASS*) echo "ok   U size 2^$1: $r"; grep -E '^(random|stall|throughput|total)' "$O/$3.log" | sed 's/^/     /';;
		u*:*) echo "FAIL U size 2^$1: $r ($O/$3.log)"; grep ERROR "$O/$3.log" | head; rc=1;;
		f*:FAIL*) echo "ok   U planted fault $3 fails: $(grep -m1 ERROR "$O/$3.log")";;
		f*:*) echo "FAIL U planted fault $3 not caught ($O/$3.log)"; rc=1;;
	esac
done

# S: T11's bench with the buffer on A
# the split's rst on RESET, as N64.sv has it; early: a split that drops its count as soon as RESET rises, the control
sed 's/^wire        gone  = .*/wire        gone  = rst;/' sys/de25/de25_ddram_split.sv > "$O/split_early.sv"
! cmp -s "$O/split_early.sv" sys/de25/de25_ddram_split.sv || { echo "FAIL the early-clear edit matched nothing"; exit 1; }
R=-DSPLIT_RST_RESET
for v in "ap -DN64_TB_APOST $R" "apref -DN64_TB_APOST -DN64_TB_REF_STRAIGHT $R" "st $R" "early -DN64_TB_APOST $R"; do
	set -- $v; n=$1; shift
	S=sys/de25/de25_ddram_split.sv; [ $n != early ] || S="$O/split_early.sv"
	SRC="tb/de25/n64_split_tb.sv $S de25/rtl/n64_ddr_apost.sv $O/ddr3mux.v"
	# shellcheck disable=SC2086
	iverilog -g2012 "$@" -s n64_split_tb -o "$O/$n.vvp" $SRC > "$O/$n.err" 2>&1 ||
		{ echo "FAIL compile $n ($O/$n.err)"; grep -i error "$O/$n.err" | head; exit 1; }
done
run() {   # build case seed
	vvp -n "$O/$1.vvp" +CASE="$2" +NOPS="$NOPS" +SEED="$3" > "$O/$1-c$2-s$3.log" 2>&1 || true
	verdict "$O/$1-c$2-s$3.log"
}
show() { grep '^  ' "$1" | sed 's/^/     /'; }
for c in 1 1r 2 3 4 5 6; do
	b=ap; cc=$c; ss=1
	[ "$c" = 1 ] && ss=$SEEDS
	[ "$c" = 1r ] && { b=apref; cc=1; }
	for s in $ss; do
		r=$(run $b $cc $s); l="$O/$b-c$cc-s$s.log"
		case "$r" in
			PASS*) echo "ok   S $b case $cc seed $s: $r"; show "$l";;
			*) echo "FAIL S $b case $cc seed $s: $r ($l)"; grep -E 'ERROR|HANG' "$l" | head; rc=1;;
		esac
	done
done
r=$(run st 5 1)
case "$r" in
	FAIL*) echo "ok   control: case 5 without the buffer fails: $(grep -m1 'B commands' "$O/st-c5-s1.log" | sed 's/^ *//')";;
	*) echo "FAIL control: case 5 passes without the buffer; the case does not see the coupling"; rc=1;;
esac
for c in 2 3; do
	r=$(run early $c 1)
	case "$r" in
		FAIL*) echo "ok   control: case $c with the buffer and the early clear fails: $(grep -m1 HANG "$O/early-c$c-s1.log")";;
		*) echo "FAIL control: case $c passes with the early clear"; rc=1;;
	esac
done
[ $rc = 0 ] && echo "PASSED: n64_apost" || echo "FAILED: n64_apost"
exit $rc
