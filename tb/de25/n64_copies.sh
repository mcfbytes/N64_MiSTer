#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# de25/rtl/RSP_divtable_a5.vhd must be rtl/RSP_divtable.vhd with only the ramstyle "M10K" line changed to "M20K".
# usage: tb/de25/n64_copies.sh [ROOT]
set -eu
cd "${1:-$(dirname "$0")/../..}"
o=rtl/RSP_divtable.vhd; c=de25/rtl/RSP_divtable_a5.vhd
[ -f "$c" ] || { echo "FAIL $c missing"; exit 1; }
want='   attribute ramstyle of divtable : signal is "M10K";'
n=$(grep -c -F -x "$want" "$o" || true)
[ "$n" = 1 ] || { echo "FAIL $o: expected exactly one ramstyle M10K line, found $n"; exit 1; }
sed "s/\"M10K\";\$/\"M20K\";/" "$o" > "$c.expect.$$"
if cmp -s "$c.expect.$$" "$c"; then rm -f "$c.expect.$$"; echo "PASS n64_copies: $c = $o with M10K -> M20K"
else diff "$o" "$c" | head -20; rm -f "$c.expect.$$"; echo "FAIL n64_copies: $c differs from $o beyond the ramstyle line"; exit 1; fi
