#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates the DE10 build's sys_top.v with N64.sv (emu) under N64.qsf's macros, in Icarus: the sys.qip files less
# those tb/sys_stubs.sv stands in for, n64top as a stub made by tb/de25/n64_elab.sh's method, and the DE10 PLL and
# reconfig modules (altera_pll inside) as stubs from their own headers. Fails on a compile error, an implicit net
# or a port width warning at emu. Elaboration only (de25/SPEC.md T02); the DE10 Quartus compile is the real proof.
# usage: tb/de25/n64_elab10.sh     env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE (host without iverilog >= 12)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/elab10
if [ -z "${DE25_TB_INNER:-}" ]; then
	rm -rf "$O" && mkdir -p "$O"
	printf '`define BUILD_DATE "000000"\n' > "$O/build_id.v"
	# tb/sys_stubs.sv less its one-output pll (the Template's); N64's pll, pll2 and pll_cfg_small from their headers
	python3 -I - tb/sys_stubs.sv "$O/sys_stubs_n64.sv" "$O/n64_pll_stubs.sv" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
t, n = re.subn(r'^module pll\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t += '''
// the signals the stand-ins read from top_tb, held idle: elaboration only
module top_tb;
reg [31:0] gp_out = 0, awaddr = 0, wdata = 0, araddr = 0;
reg h2f_rst_n = 1, clk_100m = 0, clk_audio = 0, clk_hdmi = 0, clk_sys = 0, awvalid = 0, wvalid = 0, arvalid = 0, rready = 0;
sys_top sys_top();
endmodule
'''
open(sys.argv[2], 'w').write(t)
o = []
for m in ('pll', 'pll2', 'pll_cfg_small'):
    s = open('rtl/%s.v' % m, errors='replace').read()
    o.append(re.search(r'^module\s+%s\b.*?\);' % m, s, re.M | re.S).group(0) + '\nendmodule')
open(sys.argv[3], 'w').write('\n'.join(o) + '\n')
PYEOF
	# n64top's stub: tb/de25/n64_elab.sh's generator, run on its own
	sed -n '/^# n64top.s Verilog stub/,/^PYEOF$/p' tb/de25/n64_elab.sh | sed '1d' |
		sed "s|\"\$O/n64top_stub.sv\"|\"$O/n64top_stub.sv\"|" > "$O/stubgen.sh"
	sh "$O/stubgen.sh"
	# bench copies for what Quartus takes and Icarus does not: N64.sv's one-element assignment patterns on hps_io's slot
	# arrays (dropped), its SNAC block's procedural writes to the USER_OUT and dataIn nets, sdram's inout reg
	mkdir -p "$O/base"; git show 5725381:N64.sv > "$O/N64_upstream.sv"
	python3 -I - N64.sv rtl/sdram.sv "$O" <<'PYEOF'
import re, sys
n64, sdr, O = sys.argv[1:4]
for src, dst in ((n64, O + '/N64.sv'), (O + '/N64_upstream.sv', O + '/base/N64.sv')):
    t = open(src).read()
    t, a = re.subn(r"\.(sd_lba|sd_buff_din)\('\{\w+\}\),", '', t)
    t, b = re.subn(r'^wire dataIn;', 'reg dataIn;', t, flags=re.M)
    t, c = re.subn(r'^(\t*)USER_OUT((?:\[\d\])?) <= ', r'\1USER_OUT_r\2 <= ', t, flags=re.M)
    t, d = re.subn(r'^(/+  SNAC  /+)$', r'\1\nreg [6:0] USER_OUT_r;\nassign USER_OUT = USER_OUT_r;', t, flags=re.M)
    assert (a, b, d) == (2, 1, 1) and c == 8, (src, a, b, c, d)
    if dst.endswith('/base/N64.sv'):   # upstream's list lacks the LFB inputs sys_top.v now connects; given here, so only widths differ
        t, e = re.subn(r'^(\s*input\s+\[11:0\] HDMI_HEIGHT,)$', r'\1\n\tinput [5:0] LFB_FMT, input [31:0] LFB_BASE,'
                        r' input [11:0] LFB_WIDTH, input [11:0] LFB_HEIGHT, input [13:0] LFB_STRIDE,', t, flags=re.M)
        assert e == 1
    open(dst, 'w').write(t)
t = open(sdr).read()
t, a = re.subn(r'inout  reg \[15:0\] SDRAM_DQ,', 'inout      [15:0] SDRAM_DQ,', t)
t, b = re.subn(r'SDRAM_DQ(\s*)<= ', r'SDRAM_DQ_r\1<= ', t)
t, c = re.subn(r'^assign SDRAM_nCS  = chip;', 'reg [15:0] SDRAM_DQ_r;\nassign SDRAM_DQ = SDRAM_DQ_r;\n\\g<0>', t, flags=re.M)
assert a == 1 and b >= 3 and c == 1, (a, b, c)
open(O + '/sdram.sv', 'w').write(t)
PYEOF
	[ -s "$O/n64top_stub.sv" ] || { echo "tb/de25/n64_elab10.sh: no n64top stub" >&2; exit 2; }
	if ! iverilog -V 2>/dev/null | grep -q 'version 1[2-9]'; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/n64_elab10.sh: needs Icarus Verilog >= 12, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="${DE25_TB_OUT:-tb/out/de25}" \
			-v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/n64_elab10.sh
	fi
fi
ESTUB="sys/yc_out.sv sys/mcp23009.sv sys/audio_out.sv sys/f2sdram_safe_terminator.sv sys/ddr_svc.sv"
F=""
for f in $(tr -d '\r' < sys/sys.qip |
		sed -n 's/^set_global_assignment -name \(SYSTEM\)\{0,1\}VERILOG_FILE *\[file join \$::quartus(qip_path) \([^] ]*\).*/\2/p'); do
	case " $ESTUB " in *" sys/$f "*) ;; *) F="$F sys/$f";; esac
done
D=$(sed -n 's/^set_global_assignment -name VERILOG_MACRO "\([A-Z0-9_]*\)=1"/-D\1/p' N64.qsf | tr '\n' ' ')
echo "macros (N64.qsf): $D"
# this tree's N64.sv, and upstream 5725381's (its own port list) in the same sys/: the warnings at the core, line numbers aside
elab() {   # dir
	# shellcheck disable=SC2086
	iverilog -g2012 -Wimplicit -Wportbind $D -I sys -I "$O" -s top_tb -o "$1/sys_top.vvp" $F "$O/sys_stubs_n64.sv" \
		"$O/n64_pll_stubs.sv" "$O/n64top_stub.sv" "$1/N64.sv" "$O/sdram.sv" rtl/savestate_ui.sv rtl/N64_SNAC.v > "$1/err" 2>&1 ||
		{ echo "FAIL n64_elab10: compile ($1/err)"; grep -E 'error|sorry' "$1/err" | head -20 | sed 's/^/  /'; return 1; }
	grep -E 'warning: (implicit definition|Port .* expects)' "$1/err" | sed -e 's/^[^:]*N64\.sv:[0-9]*:/N64.sv:/' \
		-e 's/^\([^:]*\):[0-9]*:/\1:/' | sort -u > "$1/w"
}
elab "$O/base" || true
elab "$O" || exit 1
echo "upstream's N64.sv (LFB inputs added) in this sys/, warnings this tree's N64.sv no longer gives:"
comm -23 "$O/base/w" "$O/w" | sed 's/^/  /'
if comm -13 "$O/base/w" "$O/w" | grep . > "$O/new"; then
	echo "FAIL n64_elab10: warnings upstream's N64.sv does not give:"; sed 's/^/  /' "$O/new"; exit 1
fi
if grep -E ' of emu ' "$O/w"; then echo "FAIL n64_elab10: a port width at emu"; exit 1; fi
echo "PASSED: n64_elab10 (sys_top.v and N64.sv elaborate for the DE10; $(grep -c . "$O/w") warnings, each one also given with upstream's N64.sv)"
