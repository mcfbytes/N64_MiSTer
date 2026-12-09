#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 file lists (files.qip, rtl/*.qip, N64.qsf) name no file under de25/ or sys/de25/ and no DE25 macro or
# project: the DE10 build must not see the DE25 port. Stands where the Template's tb/offstate.sh stood.
# usage: tb/de25/n64_filelists.sh [ROOT]   (ROOT defaults to the repository, a scratch copy is used by the planted-violation test)
set -eu
cd "${1:-$(dirname "$0")/../..}"
fail=0
for f in files.qip rtl/*.qip N64.qsf; do
	[ -f "$f" ] || continue
	if hits=$(grep -nE '(^|[^A-Za-z0-9_])(sys/)?de25/|MISTER_DE25|N64_DE25|files_de25|de25_top' "$f"); then
		echo "FAIL $f names the DE25 port:"; echo "$hits" | sed 's/^/  /'; fail=1
	fi
done
# every file the DE10 lists name exists, and none of them is a DE25 file by location
for f in files.qip rtl/*.qip; do
	d=$(dirname "$f")
	for n in $(grep -oE '(qip_path\) )?[A-Za-z0-9_./-]+\.(vhd|v|sv|qip)' "$f" | sed 's/^qip_path) //' | sort -u); do
		[ -e "$d/$n" ] || [ -e "$n" ] || { echo "FAIL $f: $n does not exist"; fail=1; }
	done
done
if [ "$fail" = 0 ]; then echo "PASSED: n64_filelists (the DE10 lists name nothing under de25/ or sys/de25/)"; else echo "FAILED: n64_filelists"; exit 1; fi
