#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv without MISTER_DE25 (the DE10's controller) and with it, on one random traffic of the three channels
# (n64_sdram_tb.sv): every SDRAM pin and output equal in every cycle, B's read data right, tRCD 2 clocks.
# Then two planted faults in the DE25 copy (tRCD 1; no second write beat), which the bench must catch.
# usage: tb/de25/n64_sdram.sh [REQUESTS]   (default 200000)
# env:   DE25_TB_OUT (default tb/out/de25); DE25_TB_IMAGE, an image with Icarus Verilog when the host has none
set -eu
cd "$(dirname "$0")/../.."
N=${1:-200000}
O=${DE25_TB_OUT:-tb/out/de25}/n64_sdram
if [ -z "${DE25_TB_INNER:-}" ] && ! command -v iverilog >/dev/null 2>&1; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/n64_sdram.sh: needs Icarus Verilog, or DE25_TB_IMAGE" >&2; exit 2; }
	mkdir -p "$O"; OA=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)
	case $OA in "$PWD"|"$PWD"/*) V="";; *) V="-v $OA:$OA";; esac
	exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="${DE25_TB_OUT:-tb/out/de25}" \
		$V -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/n64_sdram.sh "$N"
fi
mkdir -p "$O"

# side NAME MODULE [defines]: rtl/sdram.sv as that build reads it, as module MODULE. Icarus has no "inout reg":
# the DE10 text's SDRAM_DQ register becomes dq_r driving the wire, in this copy only.
side() {
	n=$1 m=$2; shift 2
	iverilog -E "$@" -o "$O/$n.pp" rtl/sdram.sv
	if grep -q 'inout  reg \[15:0\] SDRAM_DQ' "$O/$n.pp"; then
		sed -e "s/^module sdram\$/module $m/" -e 's/inout  reg \[15:0\] SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
			-e 's/SDRAM_DQ *<=/dq_r <=/' \
			-e 's/^reg \[13:0\] refresh_count = /reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\nreg [13:0] refresh_count = /' \
			"$O/$n.pp" > "$O/$n.sv"
		[ "$(grep -c 'dq_r <=' "$O/$n.sv")" -eq 3 ] && grep -q 'assign SDRAM_DQ = dq_r' "$O/$n.sv" ||
			{ echo "FAIL n64_sdram: the DE10 text's SDRAM_DQ register was not found as expected"; exit 1; }
	else sed -e "s/^module sdram\$/module $m/" "$O/$n.pp" > "$O/$n.sv"; fi
	grep -q "^module $m\$" "$O/$n.sv" || { echo "FAIL n64_sdram: no module sdram in rtl/sdram.sv"; exit 1; }
}
# run NAME B-FILE REQUESTS STRICT
run() {
	iverilog -g2012 -Pn64_sdram_tb.N="$3" -Pn64_sdram_tb.STRICT="$4" -s n64_sdram_tb -o "$O/$1.vvp" \
		tb/de25/n64_sdram_tb.sv tb/de25/n64_sdram_model.sv sys/de25/de25_sdram_clk.sv "$O/de10.sv" "$2"
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 < /dev/null || true
}
# plant NAME FROM TO: a copy of the DE25 side with one text change, which must happen exactly as often as stated
plant() {
	sed -e "s/$2/$3/" "$O/de25.sv" > "$O/$1.sv"
	cmp -s "$O/de25.sv" "$O/$1.sv" && { echo "FAIL n64_sdram: plant $1 found nothing to change"; exit 1; }
	return 0
}

side de10 sdram_a
side de25 sdram_b -DMISTER_DE25
grep -q 'de25_sdram_clk' "$O/de25.sv" && ! grep -q 'de25_sdram_clk' "$O/de10.sv" ||
	{ echo "FAIL n64_sdram: de25_sdram_clk is not in the DE25 text alone"; exit 1; }

run same "$O/de25.sv" "$N" 1
grep '^requests\|^ch1\|^reads\|^init' "$O/same.log" || true
if grep -q '^PASS$' "$O/same.log" && ! grep -q '^FAIL\|DIFF\|^TIMEOUT\|^TRCD\|^DATA' "$O/same.log"; then
	echo "ok   the DE25 build against the DE10's: $N requests, every pin and output the same every cycle; tRCD 2"
else
	grep -m5 'DIFF\|^TIMEOUT\|^TRCD\|^DATA' "$O/same.log" || true
	echo "FAIL n64_sdram ($O/same.log)"; exit 1
fi

# the bench must see a 1-clock tRCD and a missing second write beat
plant trcd1 'state      <= STATE_WAIT;' 'state      <= STATE_RW1;'
run trcd1 "$O/trcd1.sv" 3000 0
if grep -q '^FAIL$' "$O/trcd1.log" && grep -q '^TRCD 1 ' "$O/trcd1.log"; then
	echo "ok   planted tRCD 1 is caught: $(grep -m1 '^TRCD' "$O/trcd1.log")"
else echo "FAIL n64_sdram: a 1-clock tRCD passed ($O/trcd1.log)"; exit 1; fi

plant beat2 ' || state == STATE_RW2;' ';'
run beat2 "$O/beat2.sv" 3000 0
if grep -q '^FAIL$' "$O/beat2.log" && grep -q 'DIFF' "$O/beat2.log"; then
	echo "ok   planted missing second write beat is caught: $(grep -m1 '^reads' "$O/beat2.log")"
else echo "FAIL n64_sdram: a missing second write beat passed ($O/beat2.log)"; exit 1; fi
echo "PASS tb/de25/n64_sdram.sh"
