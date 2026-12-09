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
exec sh tb/de25/de10_same.sh "$BASE"
