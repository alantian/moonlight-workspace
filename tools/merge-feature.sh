#!/usr/bin/env bash
# Merge a reviewed feat branch into vibe, build-verify, push, clean up.
#   tools/merge-feature.sh <qt|android|common-c> <feat-branch> [backlog-id] [merge message]
# Aborts (leaving the merge in progress for manual resolution) on conflicts.
# Pushes vibe only if the build prints "RESULT : OK".
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
case "${1:-}" in
  qt) REPO=mine/moonlight-qt; BUILD=("$WS_TOOLS/build-qt.sh") ; BUILD_ARGS=() ;;
  android) REPO=mine/moonlight-android; BUILD=("$WS_TOOLS/build-android.sh") ; BUILD_ARGS=(build connectedCheck) ;;
  common-c) REPO=mine/moonlight-common-c; BUILD=() ; BUILD_ARGS=() ;;
  *) echo "usage: $0 <qt|android|common-c> <branch> [backlog-id] [msg]"; exit 2 ;;
esac
[[ -n "${2:-}" ]] || { echo "usage: $0 <qt|android|common-c> <branch> [backlog-id] [msg]"; exit 2; }
BR="$2"; ID="${3:-}"; MSG="${4:-Merge $BR}"
cd "$ROOT" || exit 1
git -C "$REPO" fetch -q origin || exit 1
git -C "$REPO" checkout -q vibe || exit 1
git -C "$REPO" merge -q --ff-only origin/vibe 2>/dev/null
if ! git -C "$REPO" merge -q --no-ff "origin/$BR" -m "$MSG"; then
  echo "!! merge conflicts in $REPO — resolve manually (merge left in progress)"; exit 1
fi
git -C "$REPO" submodule update -q --init --recursive
LOG=$(mktemp)
if [[ ${#BUILD[@]} -gt 0 ]]; then
  "${BUILD[@]}" "$REPO" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} > "$LOG" 2>&1
else
  B=$(mktemp -d); { cmake -S "$REPO" -B "$B" -DBUILD_ABI_REGRESSION_TESTS=ON && cmake --build "$B" -j"$(ncpu)" && (cd "$B" && ctest) && echo "RESULT : OK"; } > "$LOG" 2>&1
fi
tail -3 "$LOG"
if ! grep -q "RESULT : OK" "$LOG"; then
  echo "!! build failed; vibe NOT pushed (local merge commit kept; 'git reset --hard origin/vibe' to drop). log: $LOG"; exit 1
fi
git -C "$REPO" push -q origin vibe || exit 1
WT="$ROOT/worktrees/${BR#feat/}"
[[ -d "$WT" ]] && git -C "$REPO" worktree remove --force "$WT"
if [[ -n "$ID" ]]; then
  sed_inplace -E "s/^\| $ID \| (.*) \| (review|todo|in-progress) \| /| $ID | \1 | done | /" docs/backlog.md
fi
echo "merged $BR into $REPO vibe: $(git -C "$REPO" log --oneline -1)"
