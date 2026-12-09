#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/n64_ram_a5.sv against Intel's models of the N64 core's Cyclone V RAMs (n64_ram_tb.sv), checks that
# n64_ram_a5.vhd's shape tables give every site in rtl/ its census class (n64_ram_sites.py), and analyses the VHDL.
# usage: tb/de25/n64_ram.sh ALTERA_MF_V
#   ALTERA_MF_V  Intel's altera_mf.v (Quartus's simulation library; not in this repository: Intel's licence)
# Runs iverilog on the host, or in the image DE25_TB_IMAGE (default de25-tb-iv:local) when there is none.
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/n64_ram.sh ALTERA_MF_V}
out=$(mktemp -d "${TMPDIR:-/tmp}/n64_ram.XXXXXX"); trap 'rm -rf "$out"' EXIT

python3 tb/de25/n64_ram_sites.py rtl --table > "$out/sites" || { cat "$out/sites"; exit 1; }
python3 -I - "$out/sites" de25/rtl/n64_ram_a5.vhd <<'PYEOF'
import re, sys
sites, vhd = open(sys.argv[1]).read(), open(sys.argv[2]).read()
vhd = re.sub(r'--[^\n]*', '', vhd)
# constant name -> census classes it may serve, per entity
FORMS = {'dpram': {'TDP': {'tdp1c'}, 'SDP': {'sdp1c', 'sdp2c'}, 'DCACHE': {'dcache'}},
         'dpram_dif': {'TDP_MW': {'tdp1c_mw'}, 'SDP': {'sdp1c', 'sdp2c'}},
         'dpram_dif_be': {'TDP_BE': {'tdp_be'}}}
GEN = {'dpram': ('addr_width', 'data_width'),
       'dpram_dif': ('addr_width_a', 'data_width_a', 'addr_width_b', 'data_width_b'),
       'dpram_dif_be': ('addr_width_a', 'data_width_a', 'addr_width_b', 'data_width_b', 'width_byteena_a',
                        'width_byteena_b')}
table = {}
for ent in FORMS:
    arch = re.search(r'architecture\s+a5\s+of\s+%s\s+is(.*?)\bbegin\b' % ent, vhd, re.S | re.I).group(1)
    for name, body in re.findall(r'constant\s+(\w+)\s*:\s*boolean\s*:=(.*?);', arch, re.S):
        for tup in re.findall(r'\(([^()]*)\)', body):
            kv = dict(re.findall(r'(\w+)\s*=\s*(\d+)', tup))
            key = (ent,) + tuple(kv.get(g) for g in GEN[ent])
            if key in table: print('FAIL %s: shape %s in two tables' % (ent, key[1:])); sys.exit(1)
            table[key] = name
bad = n = 0
for line in sites.splitlines():
    f = line.split()
    if len(f) < 3 or f[1] not in FORMS: continue
    n += 1
    g = dict(x.split('=', 1) for x in f if '=' in x)
    key = (f[1],) + tuple(g.get(x) for x in GEN[f[1]])
    form = table.get(key)
    if form is None or f[2] not in FORMS[f[1]][form]:
        bad += 1; print('FAIL %s: %s class %s, shape table gives %s' % (f[0], f[1], f[2], form))
print('%s: n64_ram dispatch, %d sites against %d shapes' % ('FAILED' if bad else 'PASSED', n, len(table)))
sys.exit(1 if bad else 0)
PYEOF

if command -v ghdl >/dev/null 2>&1; then
	mkdir -p "$out/ghdl" && ghdl -a --std=08 --workdir="$out/ghdl" --work=mem de25/rtl/n64_ram_a5.vhd
	echo "PASSED: n64_ram_a5.vhd analyses in GHDL"
else echo "n64_ram: no ghdl, VHDL analysis skipped"; fi

cp "$mf" "$out/altera_mf.v"
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/w:ro" -v "$out:$out" -w /w "${DE25_TB_IMAGE:-de25-tb-iv:local}" sh -c "$1"; fi
}
run "iverilog -g2012 -o $out/tb.vvp -s n64_ram_tb tb/de25/n64_ram_tb.sv de25/rtl/n64_ram_a5.sv $out/altera_mf.v 2>&1 | grep -v 'coerced to inout\|sorry: constant selects' ; vvp -n $out/tb.vvp | grep -v '^Warning\|^ *Time:\|^Info' | tail -${N64_RAM_TAIL:-12}" | tee "$out/log"
grep -q '^PASS ' "$out/log"
