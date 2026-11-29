#!/usr/bin/env bash
# Full local check of a moonlight-ios checkout (macOS + full Xcode): unsigned device IPAs
# (tools/build-ios.sh) + simulator launch smoke test (tools/smoke-ios-sim.sh). Used as the build
# gate of `tools/merge-feature.sh ios`. Usage: tools/check-ios.sh [path] [ios|tvos|all]
# Prints a final "RESULT : OK|FAILED" covering both steps.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
SRC="${1:-$WS_ROOT/mine/moonlight-ios}"; WHICH="${2:-all}"
RC=0
"$WS_TOOLS/build-ios.sh" "$SRC" "$WHICH" || RC=1
if [[ $RC -eq 0 ]]; then KEEP_SUBMODULES=1 "$WS_TOOLS/smoke-ios-sim.sh" "$SRC" "$WHICH" || RC=1; fi
echo "================ check-ios summary ================"
if [[ $RC -ne 0 ]]; then echo "RESULT : FAILED"; exit 1; fi
echo "RESULT : OK"
