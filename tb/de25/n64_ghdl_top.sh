#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# T07b (de25/SPEC.md 6.2): GHDL analyses the DE25 VHDL file set, in de25/files_de25.qip's order and libraries, and
# elaborates n64top. The SystemVerilog RAM forms (de25/rtl/n64_ram_a5.sv) are not visible to GHDL: n64_a5_tdp is the
# bench model (tb/de25/n64_a5_tdp_model.vhd); the other four component forms are port-only stub entities made from
# n64_ram_a5.vhd's component declarations, so every instance's port and generic map is bound and checked.
# usage: tb/de25/n64_ghdl_top.sh      env: DE25_TB_OUT (default tb/out/de25)
set -eu
cd "$(dirname "$0")/../.."
command -v ghdl >/dev/null || { echo "n64_ghdl_top: needs ghdl" >&2; exit 2; }
O=${DE25_TB_OUT:-tb/out/de25}/ghdl_top
rm -rf "$O"; mkdir -p "$O/lib/mem" "$O/lib/work"
python3 -I - de25/files_de25.qip de25/rtl/n64_ram_a5.vhd "$O" <<'PYEOF'
import os, re, sys
qip, pkg, O = sys.argv[1:4]
lst = {'mem': [], 'work': []}
for l in open(qip):
    m = re.match(r'\s*set_global_assignment\s+-name\s+VHDL_FILE\s+\[file join \$::quartus\(qip_path\)\s+(\S+)\s*\]\s+-library\s+(\w+)', l)
    if m:
        lst[m.group(2)].append(os.path.normpath(os.path.join('de25', m.group(1))))
# stub entities for the SV forms
t = open(pkg).read()
stubs = []
for m in re.finditer(r'component\s+(n64_a5_(\w+))\s*(.*?)end component;', t, re.S):
    if m.group(1) == 'n64_a5_tdp': continue
    body = m.group(3)
    stubs.append('library ieee; use ieee.std_logic_1164.all;\nentity %s is\n%s\nend entity;\narchitecture stub of %s is begin end architecture;' % (m.group(1), body, m.group(1)))
open(O + '/sv_stubs.vhd', 'w').write('\n'.join(stubs) + '\n')
# GHDL rejects a to_integer() actual on a range-constrained integer port (VI_videoout.vhd:625-647 -> VI_overlay's
# i_pixel_out_x/y); Quartus accepts it. The bench analyses a copy with those two port subtypes widened to integer.
ov = open('rtl/VI_overlay.vhd').read()
ov, n = re.subn(r'(i_pixel_out_[xy]\s*:\s*in\s+)integer range \d+ to \d+', r'\1integer', ov)
assert n == 2
open(O + '/VI_overlay.vhd', 'w').write(ov)
lst['work'] = [O + '/VI_overlay.vhd' if f == 'rtl/VI_overlay.vhd' else f for f in lst['work']]
for k in lst:
    open('%s/%s.list' % (O, k), 'w').write('\n'.join(lst[k]) + '\n')
PYEOF
A="-Wno-hide -Wno-shared -Wno-elaboration"
a() { l=$1; shift; ghdl -a --std=08 -frelaxed -fsynopsys $A --work=$l --workdir="$O/lib/$l" -P"$O/lib/mem" -P"$O/lib/work" "$@"; }
{
	# the RAM forms are entities of the library that instantiates them: tdp model and stubs in both
	for l in mem work; do a $l tb/de25/n64_a5_tdp_model.vhd "$O/sv_stubs.vhd"; done
	a mem $(cat "$O/mem.list")
	a work $(cat "$O/work.list")
	ghdl -e --std=08 -frelaxed -fsynopsys --work=work --workdir="$O/lib/work" -P"$O/lib/mem" -P"$O/lib/work" -o "$O/n64top" n64top
} > "$O/log" 2>&1 && { echo "files: $(cat "$O/mem.list" "$O/work.list" | wc -l) analysed, n64top elaborated"; echo "PASSED: n64_ghdl_top"; } \
	|| { grep -v warning "$O/log" | head -30; echo "FAILED: n64_ghdl_top ($O/log)"; exit 1; }
