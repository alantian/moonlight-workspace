#!/usr/bin/env bash
# Check a moonlight-pyrowave checkout: run its own test entry point (tests/run.sh), which builds the
# shared core and runs the framing / gating / policy vectors. Gate of `tools/merge-feature.sh pyrowave`.
# Usage: tools/check-pyrowave.sh [path]   (default mine/moonlight-pyrowave). Prints RESULT : OK|FAILED.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
SRC="${1:-$WS_ROOT/mine/moonlight-pyrowave}"; SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
if [[ ! -x "$SRC/tests/run.sh" ]]; then echo "no tests/run.sh in $SRC"; echo "RESULT : FAILED"; exit 1; fi
if ( cd "$SRC" && OUT="$WS_ROOT/build/pyrowave-$(basename "$SRC")" tests/run.sh ); then echo "RESULT : OK"; else echo "RESULT : FAILED"; exit 1; fi
