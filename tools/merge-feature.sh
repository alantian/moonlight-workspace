#!/usr/bin/env bash
# Merge a reviewed feat branch into integration, build-verify, push, clean up.
#   tools/merge-feature.sh <qt|android|common-c> <feat-branch> [backlog-id] [merge message]
# Aborts (leaving the merge in progress for manual resolution) on conflicts.
# Pushes integration only if the build prints "RESULT : OK".
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
case "$1" in
  qt) REPO=mine/moonlight-qt; BUILD=(tools/build-qt.sh) ; BUILD_ARGS=() ;;
  android) REPO=mine/moonlight-android; BUILD=(tools/build-android.sh) ; BUILD_ARGS=(build connectedCheck) ;;
  common-c) REPO=mine/moonlight-common-c; BUILD=() ; BUILD_ARGS=() ;;
  *) echo "usage: $0 <qt|android|common-c> <branch> [backlog-id] [msg]"; exit 2 ;;
esac
BR="$2"; ID="${3:-}"; MSG="${4:-Merge $BR}"
cd "$ROOT"
git -C "$REPO" fetch -q origin || exit 1
git -C "$REPO" checkout -q integration || exit 1
git -C "$REPO" merge -q --ff-only origin/integration 2>/dev/null
if ! git -C "$REPO" merge -q --no-ff "origin/$BR" -m "$MSG"; then
  echo "!! merge conflicts in $REPO — resolve manually (merge left in progress)"; exit 1
fi
git -C "$REPO" submodule update -q --init --recursive
LOG=$(mktemp)
if [[ ${#BUILD[@]} -gt 0 ]]; then
  "${BUILD[@]}" "$REPO" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} > "$LOG" 2>&1
else
  B=$(mktemp -d); { cmake -S "$REPO" -B "$B" -DBUILD_ABI_REGRESSION_TESTS=ON && cmake --build "$B" -j"$(nproc)" && (cd "$B" && ctest) && echo "RESULT : OK"; } > "$LOG" 2>&1
fi
tail -3 "$LOG"
if ! grep -q "RESULT : OK" "$LOG"; then
  echo "!! build failed; integration NOT pushed (local merge commit kept; 'git reset --hard origin/integration' to drop). log: $LOG"; exit 1
fi
git -C "$REPO" push -q origin integration || exit 1
WT="$ROOT/worktrees/${BR#feat/}"
[[ -d "$WT" ]] && git -C "$REPO" worktree remove --force "$WT"
if [[ -n "$ID" ]]; then
  sed -i "s/^| $ID | \(.*\) | \(review\|todo\|in-progress\) | /| $ID | \1 | done | /" docs/backlog.md
fi
echo "merged $BR into $REPO integration: $(git -C "$REPO" log --oneline -1)"
