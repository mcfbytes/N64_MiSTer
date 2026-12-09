#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/Shiftreg_a5.vhd and de25/rtl/cpu_mul_a5.vhd against Intel's altshift_taps and altmult_add (T06).
# The VHDL is translated to a Verilog netlist by GHDL (--synth), then iverilog runs it beside Intel's model.
# usage: tb/de25/n64_small.sh ALTERA_MF_V     (Intel's altera_mf.v, not in this repository)
# env:   N64_MUL_PAIRS (default 1000000), DE25_TB_IMAGE (iverilog image when the host has none), GHDL
set -eu
cd "$(dirname "$0")/../.."
mf=$(readlink -f "${1:?usage: tb/de25/n64_small.sh ALTERA_MF_V}")
GHDL=${GHDL:-ghdl}
pairs=${N64_MUL_PAIRS:-1000000}
sd=${N64_SCRATCH:-/mnt/source/scratch-n64-t06}
out=$(mktemp -d "$sd.XXXXXX"); trap 'rm -rf "$out"' EXIT
here=$PWD
# name|USE_BRAM|DEPTH|BITS: the two core sites (rtl/RDP_pipeline.vhd:443, 446: 6+1 x 26 bits, 7+1 x 36 bits) and corners
CFGS="0|1|7|26 1|1|8|36 2|0|1|8 3|0|2|5 4|1|3|9 5|0|16|12 6|1|64|1 7|0|5|31"
echo '`timescale 1ns/1ps' > "$out/tb.sv"
for c in $CFGS; do
	IFS='|' read n ub depth bits <<EOT
$c
EOT
	hint=MLAB; [ "$ub" = 1 ] && hint=RAM_BLOCK_TYPE=M10K || hint=RAM_BLOCK_TYPE=MLAB
	cat > "$out/sr_w$n.vhd" <<EOT
library ieee; use ieee.std_logic_1164.all;
entity sr_w$n is port (clk, clk_en : in std_logic; data_in : in std_logic_vector($bits-1 downto 0); data_out : out std_logic_vector($bits-1 downto 0)); end entity;
architecture a of sr_w$n is begin
 i : entity work.Shiftreg generic map (USE_BRAM => '$ub', DEPTH => $depth, BITS => $bits) port map (clk, clk_en, data_in, data_out);
end architecture;
EOT
	$GHDL --synth --std=08 -frelaxed --out=verilog --workdir="$out" de25/rtl/Shiftreg_a5.vhd "$out/sr_w$n.vhd" -e sr_w$n > "$out/sr_w$n.v" 2> "$out/sr_w$n.err" || { cat "$out/sr_w$n.err"; exit 1; }
	sed -e "s/@N@/$n/g; s/@UB@/$ub/g; s/@DEPTH@/$depth/g; s/@BITS@/$bits/g; s/@HINT@/$hint/" tb/de25/n64_small_tb.sv.in >> "$out/tb.sv"
done
$GHDL --synth --std=08 -frelaxed --out=verilog --workdir="$out" de25/rtl/cpu_mul_a5.vhd -e cpu_mul > "$out/cpu_mul.v"
cat tb/de25/n64_small_tb.sv >> "$out/tb.sv"
echo "module tb_end; initial #$((pairs * 20 + 400000)) \$finish; endmodule" >> "$out/tb.sv"
cp "$mf" "$out/altera_mf.v"
only=${N64_SMALL_ONLY:-all}; tops="-s tb_end"; [ "$only" != sr ] && tops="$tops -s tb_mul"; [ "$only" != mul ] && for c in $CFGS; do tops="$tops -s tb_sr${c%%|*}"; done
run="iverilog -g2012 -DMUL_PAIRS=$pairs -o $out/tb.vvp $tops $out/tb.sv $out/sr_w*.v $out/cpu_mul.v $out/altera_mf.v 2>&1 | grep -v 'coerced to inout\|sorry: constant selects\|timescale' ; vvp -n $out/tb.vvp | grep -v '^\$finish'"
if command -v iverilog >/dev/null 2>&1; then sh -c "$run" | tee "$out/log"
else docker run --rm -u "$(id -u):$(id -g)" -v "$here:/w:ro" -v "$out:$out" -w /w "${DE25_TB_IMAGE:?no iverilog: set DE25_TB_IMAGE}" sh -c "$run" | tee "$out/log"; fi
want=9; [ "$only" = sr ] && want=8; [ "$only" = mul ] && want=1
[ "$(grep -c '^PASS ' "$out/log")" = "$want" ] && ! grep -q '^FAIL\|MISMATCH' "$out/log" && echo "PASSED: n64_small" || { echo "FAILED: n64_small"; exit 1; }
