#!/usr/bin/env bash
# Merge a reviewed feat branch into vibe, build-verify, push, clean up.
#   tools/merge-feature.sh <qt|android|common-c> <feat-branch> [backlog-id] [merge message]
# Safe with several devboxes: starts from origin/vibe (fast-forward), pushes only after a green
# build, and if the push is rejected because origin/vibe moved (another devbox merged), merges
# origin/vibe into the local vibe (no rebase), rebuilds and retries (max 3 tries). Never
# force-pushes. Aborts (leaving the merge in progress for manual resolution) on conflicts.
# Pushes vibe only if the build prints "RESULT : OK". The backlog row is set to done and shared
# via ws_commit_push. MERGE_BUILD_CMD='<shell cmd>' replaces the build (repo path in $1; must
# print "RESULT : OK") — for tests / custom checks.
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
MAX_TRIES=3
cd "$ROOT" || exit 1
g() { git -C "$REPO" "$@"; }

g fetch -q origin || exit 1
g checkout -q vibe || exit 1
if ! g merge -q --ff-only origin/vibe; then
  echo "!! local vibe in $REPO has commits not on origin/vibe; push or drop them first"; exit 1
fi
if ! g merge -q --no-ff "origin/$BR" -m "$MSG"; then
  echo "!! merge conflicts in $REPO — resolve manually (merge left in progress)"; exit 1
fi

build() {  # -> 0 if green; log path in $LOG
  g submodule update -q --init --recursive
  LOG=$(mktemp "${TMPDIR:-/tmp}/merge-feature.XXXXXX")
  if [[ -n "${MERGE_BUILD_CMD:-}" ]]; then
    bash -c "$MERGE_BUILD_CMD" merge-build "$REPO" > "$LOG" 2>&1
  elif [[ ${#BUILD[@]} -gt 0 ]]; then
    "${BUILD[@]}" "$REPO" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} > "$LOG" 2>&1
  else
    local B; B=$(mktempdir merge-cc)
    { cmake -S "$REPO" -B "$B" -DBUILD_ABI_REGRESSION_TESTS=ON && cmake --build "$B" -j"$(ncpu)" && (cd "$B" && ctest) && echo "RESULT : OK"; } > "$LOG" 2>&1
  fi
  tail -3 "$LOG"
  grep -q "RESULT : OK" "$LOG"
}

try=1
while :; do
  if ! build; then
    echo "!! build failed; vibe NOT pushed (local merge commit kept; 'git reset --hard origin/vibe' to drop). log: $LOG"; exit 1
  fi
  if g push -q origin vibe; then break; fi
  # Rejected: did origin/vibe move (another devbox merged), or is it something else?
  g fetch -q origin || exit 1
  if g merge-base --is-ancestor origin/vibe vibe; then
    echo "!! push of vibe failed and origin/vibe did not move (auth/network/protection?)"; exit 1
  fi
  if [[ $try -ge $MAX_TRIES ]]; then
    echo "!! origin/vibe keeps moving; gave up after $MAX_TRIES tries (local vibe is green but unpushed)"; exit 1
  fi
  try=$((try + 1))
  echo ">> origin/vibe moved (another devbox pushed); merging it and rebuilding (try $try/$MAX_TRIES)"
  if ! g merge -q --no-ff origin/vibe -m "Merge origin/vibe into vibe (concurrent push)"; then
    echo "!! conflicts merging origin/vibe in $REPO — resolve manually (merge left in progress), rebuild, push"; exit 1
  fi
done

WT="$ROOT/worktrees/${BR#feat/}"
[[ -d "$WT" ]] && g worktree remove --force "$WT"
if [[ -n "$ID" ]]; then
  git pull -q --rebase --autostash origin "$(git symbolic-ref -q --short HEAD)" || true
  sed_inplace -E "s/^\| $ID \| (.*) \| (review|todo|in-progress[^|]*) \| /| $ID | \1 | done | /" docs/backlog.md
  ws_commit_push "backlog: $ID done (merged $BR into $1 vibe)" docs/backlog.md ||
    echo "!! vibe pushed, but sharing the backlog update failed — run tools/ws-commit.sh manually"
fi
echo "merged $BR into $REPO vibe: $(g log --oneline -1)"
