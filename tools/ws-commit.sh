#!/usr/bin/env bash
# Commit only the given paths in the workspace repo, then pull --rebase + push with retries
# (CLI for ws_commit_push in tools/lib/common.sh; for agents and humans alike).
#   tools/ws-commit.sh "<message>" <path>...
# Exit: 0 pushed (or nothing to do), 3 real conflict (commit kept locally), 1 other failure.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
[[ $# -ge 2 ]] || { echo "usage: $0 <message> <path>..." >&2; exit 2; }
cd "$WS_ROOT" || exit 1
ws_commit_push "$@"
