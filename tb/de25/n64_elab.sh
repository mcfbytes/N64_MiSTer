#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top, sys_top_de25 and N64.sv (emu) under the macro sets of de25/SPEC.md section 4.2, with n64top
# replaced by a Verilog stub made from its VHDL entity and N64.sv's instance, and the framework's bench stubs.
# It stands where the Template's tb/de25/top.sh stood. Elaboration only: no simulation runs.
#   p1        phase 1, the release build (N64_DE25_MPAL included)
#   p1-mema    p1 with the low-latency DDRAM2 port (memory test build A, N64_DE25.qsf's macros on that branch)
#   p1-memb    p1-mema with N64_DE25_CONSOLEWAITS (build B)
#   p1-meme    p1-memb with the console CPU and drawing speed macros (builds E, F)
#   p1-ddr1   phase 1 without MISTER_DE25_DDRAM2 (the fallback build: the core's RAM on DDRAM)
#   p2        phase 1 plus every phase 2 macro
#   p1-noapost phase 1 with N64_DE25_NO_APOST (port A straight through, fit lever 7)
#   p1-nompal  phase 1 without N64_DE25_MPAL (pll2's fallback: input 2 tied low)
#   p1-dbg     phase 1 with N64_DE25_DBGSTAT (the debug status word), p1-ddr1-dbg the same without DDRAM2
# A module the DE25 files do not define yet (pll, pll2, pll_cfg_small) is stubbed and listed as STUBBED; an
# implicit net, or any compile error, fails the arm. Missing GHDL (it makes sys/ascal's netlist) exits 2.
# usage: tb/de25/n64_elab.sh [ARM...]     env: DE25_TB_OUT (default tb/out/de25), DE25_TB_IMAGE (host without iverilog >= 12)
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}
ARMS=${*:-p1 p1-mema p1-memb p1-meme p1-ddr1 p2 p1-noapost p1-nompal p1-dbg p1-ddr1-dbg}
mkdir -p "$O"
if [ -z "${DE25_TB_INNER:-}" ]; then
	if command -v ghdl >/dev/null && { [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; }; then
		ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
			-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
			-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err" && mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
	fi
	if ! iverilog -V 2>/dev/null | grep -q 'version 1[2-9]'; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/n64_elab.sh: needs Icarus Verilog >= 12, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w \
			"$DE25_TB_IMAGE" sh tb/de25/n64_elab.sh $ARMS
	fi
fi
[ -f "$O/ascal_nl.v" ] || { echo "tb/de25/n64_elab.sh: DID NOT RUN: no $O/ascal_nl.v (GHDL on the host makes it)" >&2; exit 2; }
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"

# bench copies, as tb/de25/top.sh makes them: ddr_svc with ram_bcnt a reg, osd.v with zeroed registers, ascal's netlist
sed 's/^\(\toutput\)  \[7:0\] ram_bcnt,/\1 reg [7:0] ram_bcnt,/' sys/ddr_svc.sv > "$O/ddr_svc_tb.sv"
# Icarus cannot elaborate a3139ec's .sd_lba('{sd_lba}) and .sd_buff_din('{sd_buff_din}); the copy drops both
python3 -I - N64.sv "$O/N64.sv" <<'PYEOF'
import re, sys
t, n = re.subn(r"\.(sd_lba|sd_buff_din)\('\{\w+\}\),", '', open(sys.argv[1]).read())
assert n == 2, n
open(sys.argv[2], 'w').write(t)
PYEOF
python3 -I - sys/osd.v "$O/osd_tb.v" "$O/ascal_nl.v" "$O/ascal_wrap.sv" <<'PYEOF'
import re, sys
src, dst, nl, wrap = sys.argv[1:5]
def z(m):
    names = [n.strip() for n in m.group(3).split(',')]
    if any('=' in n or '[' in n for n in names): return m.group(0)
    return m.group(1) + m.group(2) + ', '.join(n + ' = 0' for n in names) + ';'
open(dst, 'w').write(re.sub(r'^(\s*(?:\(\*[^*]*\*\)\s*)?reg\s+)((?:\[[^\]]+\]\s*)?)([\w\s,]+);', z, open(src).read(), flags=re.M))
s = open(nl).read()
if re.search(r'^module ascal\b', s, re.M):
    s = re.sub(r'^module ascal\b', 'module ascal_nl', s, count=1, flags=re.M)
    s = re.sub(r"(\d+)'b[Xx]\b", r"\1'b0", s)
    open(nl, 'w').write(s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
w = ['`timescale 1ns/1ps', 'module ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "",',
     '  DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (']
w.append(',\n'.join('  %s wire %s %s' % p for p in ports))
w.append(');')
w.append('ascal_nl nl(%s);' % ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports))
w.append('endmodule')
open(wrap, 'w').write('\n'.join(w) + '\n')
PYEOF

# n64top's Verilog stub: directions and widths from the VHDL entity, the port names N64.sv's instance connects
python3 -I - rtl/n64top.vhd "$O/n64top_stub.sv" <<'PYEOF'
import re, sys
src, dst = sys.argv[1:3]
t = re.sub(r'--[^\n]*', '', open(src, errors='replace').read())
body = re.search(r'\bentity\s+n64top\s+is\b(.*?)\bend\s+(?:entity\s*)?(?:n64top)?\s*;', t, re.I | re.S).group(1)
i = re.search(r'\bport\s*\(', body, re.I).end(); d = 1; j = i
while d:
    d += {'(': 1, ')': -1}.get(body[j], 0); j += 1
items, depth, cur = [], 0, ''
for ch in body[i:j - 1]:
    depth += {'(': 1, ')': -1}.get(ch, 0)
    if ch == ';' and depth == 0: items.append(cur); cur = ''
    else: cur += ch
items.append(cur)
ports = []
for it in items:
    m = re.match(r'\s*([\w\s,]+?)\s*:\s*(in|out|inout)\s+(.*?)(?::=.*)?$', it.strip(), re.I | re.S)
    if not m: continue
    rng = re.search(r'\(\s*(\d+)\s+(downto|to)\s+(\d+)\s*\)', m.group(3), re.I)
    w = '[%s:%s] ' % ((rng.group(1), rng.group(3)) if rng.group(2).lower() == 'downto' else (rng.group(3), rng.group(1))) if rng else ''
    if not rng and '(' in m.group(3): w = '/*width not literal*/ '
    for n in m.group(1).split(','):
        ports.append(({'in': 'input', 'out': 'output', 'inout': 'inout'}[m.group(2).lower()], w, n.strip()))
g = re.search(r'\bgeneric\s*\((.*?)\)\s*;\s*port\b', body, re.I | re.S)
gens = re.findall(r'(\w+)\s*:(?!=)', g.group(1)) if g else []
o = ['// generated by tb/de25/n64_elab.sh', 'module n64top #(%s) (' % ', '.join('parameter %s = 1\'b0' % n for n in gens)]
o.append(',\n'.join('  %s wire %s%s' % p for p in ports)); o.append(');')
for d, w, n in ports:
    if d == 'output': o.append('assign %s = 0;' % n)
o.append('endmodule')
open(dst, 'w').write('\n'.join(o) + '\n')
PYEOF

stubbed=""
: > "$O/n64_elab_stubs.sv"
for m in pll pll2 pll_cfg_small; do
	if ! grep -lqE "^module[[:space:]]+$m\b" de25/rtl/*.sv de25/rtl/*.v 2>/dev/null; then
		stubbed="$stubbed $m"
	fi
done
if [ -n "$stubbed" ]; then
	echo "STUBBED (no DE25 file defines them yet):$stubbed"
	python3 -I - "$O/n64_elab_stubs.sv" $stubbed <<'PYEOF'
import re, sys
dst, mods = sys.argv[1], sys.argv[2:]
o = []
for m in mods:
    t = open('rtl/%s.v' % m, errors='replace').read()
    h = re.search(r'^module\s+%s\b.*?\);' % m, t, re.M | re.S).group(0)
    h = re.sub(r'\binput\s+wire\b', 'input wire', h)
    o.append(h + '\nendmodule')
open(dst, 'w').write('\n'.join(o) + '\n')
PYEOF
fi
DESRC=""
for f in de25/rtl/*.sv de25/rtl/*.v; do
	[ -f "$f" ] || continue
	case "$f" in *_a5.sv|*ram_a5.sv) continue;; esac   # the RAM forms are VHDL-side; n64top is stubbed
	DESRC="$DESRC $f"
done

# the framework's one-output de25_pll_core stub becomes N64's four outputs, and the video PLLs and selector are added
python3 -I - tb/de25/de25_stubs.sv "$O/de25_stubs_n64.sv" <<'PYEOF'
import re, sys
t = open(sys.argv[1]).read()
t, n = re.subn(r'^module de25_pll_core\(.*?^endmodule\n', '', t, flags=re.M | re.S)
assert n == 1
t = t.replace('`default_nettype wire', '')
t += """module de25_pll_core(input wire refclk, input wire rst, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire outclk_3, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign outclk_2 = refclk; assign outclk_3 = refclk;
assign locked = 1'b1;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = permit_cal & ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = 1'b1;
endmodule
module de25_pll_vid_alt2(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = 1'b1;
endmodule
module de25_clkmux4(input wire inclk0x, input wire inclk1x, input wire inclk2x, input wire inclk3x,
	input wire [1:0] clkselect, input wire ena, output wire outclk);
assign outclk = ena ? (clkselect[1] ? (clkselect[0] ? inclk3x : inclk2x) : (clkselect[0] ? inclk1x : inclk0x)) : 1'b0;
endmodule
`default_nettype wire
"""
open(sys.argv[2], 'w').write(t)
PYEOF

SRC="$O/de25_stubs_n64.sv tb/de25/lp4b_emif_stub.sv tb/de25/hps_subsys_bfm.sv tb/de25/audio_out_stub.sv de25/de25_top.sv
 sys/de25/sys_top_de25.sv sys/de25/de25_rst_sync.sv sys/de25/de25_fb_regs.sv sys/de25/hps_lw_bridge_a5.sv
 sys/de25/axi4_answer_all.sv sys/de25/lw_gp.sv sys/de25/de25_save_dirty.sv sys/de25/de25_osd_status.sv sys/de25/de25_pll_guard.sv sys/lw_cdc.sv sys/lw_sys_window.sv sys/lw_pad.sv sys/lw_evt.sv
 sys/lw_sector.sv sys/lw_lane.sv sys/lw_osd.sv sys/lw_blk_mux.sv sys/hps_io.sv
 sys/de25/de25_f2h_ocram.sv sys/hps_ocram_master.sv sys/ocram_axi.sv sys/ocram_arb.sv sys/ocram_evt_wr.sv
 sys/hps_ocram_rx.sv sys/ocram_xing.sv sys/ocram_ring_rd.sv sys/ocram_bind.sv sys/ocram_mnt_wr.sv sys/ocram_osd_wr.sv
 sys/ocram_blk_req.sv sys/de25/de25_fb_scan.sv sys/de25/de25_hdmi_out.sv sys/de25/ddr_axi4.sv sys/de25/de25_lp4b.sv
 sys/de25/de25_ddram_split.sv sys/de25/de25_vbuf_route.sv sys/de25/de25_sdram_clk.sv sys/de25/de25_h2f_ram.sv
 sys/de25/de25_pclk.sv sys/de25/de25_pll_seq.sv sys/de25/de25_vadj.sv sys/de25/de25_i2c_host.sv
 sys/de25/ddr_ll.sv sys/de25/de25_axi_join.sv sys/lw_words.sv sys/de25/de25_i2c_guard.sv sys/de25/de25_i2c_tguard.sv sys/de25/de25_fcount.sv
 sys/scanlines.v sys/shadowmask.sv sys/math.sv $O/osd_tb.v $O/ddr_svc_tb.sv $O/ascal_wrap.sv $O/ascal_nl.v
 $O/N64.sv rtl/sdram.sv rtl/savestate_ui.sv rtl/N64_SNAC.v $O/n64top_stub.sv $O/n64_elab_stubs.sv $DESRC"
TXPS=$(sed -n 's/^PIX_TX_PS=\([0-9][0-9]*\)$/\1/p' de25/ip/make-ip.sh)
BASE="-DDE25_PIX_TX_PS=$TXPS -DMISTER_DE25 -DMISTER_LW -DMISTER_DE25_VIDEO -DMISTER_DE25_SI5332
 -DMISTER_LW_PAD -DMISTER_OCRAM -DMISTER_OCRAM_OSD -DMISTER_OCRAM_FIO
 -DMISTER_OCRAM_FIO_GAP=5 -DMISTER_FB -DMISTER_DOWNSCALE_NN -DMISTER_DISABLE_ALSA -DMISTER_DISABLE_YC
 -DMISTER_DISABLE_VGA_SCALER -DMISTER_DISABLE_DOWNSCALE"
MPAL="-DN64_DE25_MPAL"
DDR2="-DMISTER_DE25_DDRAM2"
MEMA="$DDR2 -DMISTER_DE25_DDRAM2_LL -DMISTER_DE25_DDRAM2_FAST -DMISTER_DE25_DDRAM2_AP -DN64_DE25_MEMTEST"
P2="-DMISTER_OCRAM_SECTOR_SLOT=1 -DMISTER_OCRAM_SECTOR_FRAME=128 -DMISTER_OCRAM_SECTOR_GAP=2 -DMISTER_OCRAM_BLKSZ=2
 -DMISTER_OCRAM_MOUNT0_SLOT=0 -DMISTER_OCRAM_MOUNT_FRAME=128 -DMISTER_OCRAM_EVT -DMISTER_LW_KBM -DMISTER_DE25_DDRAM2_CPU"
rc=0
for arm in $ARMS; do
	case "$arm" in
		p1) D="$BASE $MPAL $DDR2";;
		p1-mema) D="$BASE $MPAL $MEMA";;
		p1-memb) D="$BASE $MPAL $MEMA -DN64_DE25_CONSOLEWAITS";;
		p1-meme) D="$BASE $MPAL $MEMA -DN64_DE25_MEMTEST -DN64_DE25_CONSOLEWAITS -DN64_DE25_CONSOLECPU -DN64_DE25_CONSOLEADD -DN64_DE25_CONSOLERDP -DN64_DE25_CONSOLESI";;
		p1-ddr1) D="$BASE $MPAL";;
		p2) D="$BASE $MPAL $DDR2 $P2";;
		p1-noapost) D="$BASE $MPAL $DDR2 -DN64_DE25_NO_APOST";;
		p1-nompal) D="$BASE $DDR2";;
		p1-dbg) D="$BASE $MPAL $DDR2 -DN64_DE25_DBGSTAT";;
		p1-ddr1-dbg) D="$BASE $MPAL -DN64_DE25_DBGSTAT";;
		*) echo "n64_elab: unknown arm $arm" >&2; exit 2;;
	esac
	# shellcheck disable=SC2086
	if ! iverilog -g2012 -Wimplicit $D -I . -I "$O" -I sys/de25 -I sys -s de25_top -o "$O/n64_elab_$arm.vvp" $SRC \
			> "$O/n64_elab_$arm.err" 2>&1; then
		echo "FAIL elab $arm: compile ($O/n64_elab_$arm.err)"; grep -E 'error|syntax' "$O/n64_elab_$arm.err" | head -15 | sed 's/^/  /'; rc=1; continue
	fi
	if grep -q 'implicit definition' "$O/n64_elab_$arm.err"; then
		echo "FAIL elab $arm: an implicit net:"; grep 'implicit definition' "$O/n64_elab_$arm.err" | sort -u | head | sed 's/^/  /'; rc=1; continue
	fi
	echo "PASS elab $arm"
done
[ "$rc" = 0 ] && echo "PASSED: n64_elab ($ARMS)" || echo "FAILED: n64_elab"
exit $rc
