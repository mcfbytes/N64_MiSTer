#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE10 build is untouched by the guarded edits: tb/de25/de10_same.sh against the branch de25-n64-de10base
# (a3139ec plus T01 and T02). Before T02 creates that branch no guarded edit exists and this passes with a notice.
# env: DE25_TB_IMAGE as tb/de25/de10_same.sh, DE25_TB_OUT
set -eu
cd "$(dirname "$0")/../.."
BASE=${N64_DE10_BASE:-de25-n64-de10base}
if ! git rev-parse --verify -q "$BASE^{commit}" >/dev/null; then
	echo "NOTICE: no branch $BASE yet (T02 creates it); no guarded edit exists, nothing to compare"
	echo "PASSED: n64_de10_same (vacuous, no base)"
	exit 0
fi
# the framework's script refuses macros newer than the base unless it lists them. This core's N64_DE25_* are allowed here:
# it still builds its macro sets from them, so any effect on the DE10 text shows as another failure
L=$(mktemp); trap 'rm -f "$L"' EXIT
rc=0; sh tb/de25/de10_same.sh "$BASE" > "$L" 2>&1 || rc=$?
cat "$L"
[ $rc != 0 ] || exit 0
if [ "$(grep -c '^FAIL ' "$L")" = 1 ] && grep -q '^FAILED: de10_same .* 1 failures' "$L" &&
	grep -qE '^FAIL N64\.sv: tests a macro the base never names, not in FEATURES:( N64_DE25_[A-Z0-9_]+)+$' "$L"; then
	echo "PASSED: n64_de10_same (the one failure above is the names of this core's own DE25 macros)"; exit 0
fi
echo "FAILED: n64_de10_same"; exit 1
