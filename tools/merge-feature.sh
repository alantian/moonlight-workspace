#!/usr/bin/env bash
# Merge a reviewed feat branch into vibe, build-verify, push, clean up.
#   tools/merge-feature.sh <qt|android|common-c|ios|pyrowave> <feat-branch> [backlog-id] [merge message]
# Safe with several machines: starts from origin/vibe (fast-forward), pushes only after a green
# build, and if the push is rejected because origin/vibe moved (someone else merged), merges
# origin/vibe into the local vibe (no rebase), rebuilds and retries (max 3 tries). Never
# force-pushes. Aborts (leaving the merge in progress for manual resolution) on conflicts.
# Pushes vibe only if the build prints "RESULT : OK". The backlog row is set to done and shared
# via ws_commit_push. Safe to re-run: after success it is a no-op ("already merged", only redoes
# the idempotent backlog bookkeeping); after a failed build/push or an interruption it resumes
# from the existing local merge commit (if vibe is ahead only by that) — fix, then re-run.
# MERGE_BUILD_CMD='<shell cmd>' replaces the build (repo path in $1; must
# print "RESULT : OK") — for tests / custom checks.
# E2E (default ON for common-c / qt / android, owner 2026-11-30): after a green build, also run the
# local end-to-end stream tests (tools/e2e/run.sh, docs/E2E.md) against the merged common-c (Qt
# merges also exercise the just-built client via qt-headless, Android merges the just-built debug
# APK via android-headless, which other merges skip); a failing E2E run blocks the push
# like a failed build. E2E=0 skips it (say why in the report). Off by default when
# MERGE_BUILD_CMD is set (tool tests / custom checks) unless E2E=1.
# WIN (default ON for qt, owner 2026-12-01): after the green Linux build (before E2E), also build
# Windows x64 with MSVC under Wine (tools/build-qt-windows.sh, persistent build dir
# build/qt-win-moonlight-qt, so successive merges are incremental). FAILED blocks the push like a
# failed build; SKIP (no podman, not Linux x86_64, pins in tools/winbuild/versions.env out of date)
# is printed but does not block. WIN=0 skips it (say why in the report). Off by default when
# MERGE_BUILD_CMD is set unless WIN=1.
# WIN_BUILD_CMD='<shell cmd>' replaces tools/build-qt-windows.sh (repo path in $1; tool tests).
# WINVM (default ON for qt, 2026-12-03): after the Wine build, also build Windows x64 natively on the
# Windows VM (tools/build-qt-winvm.sh, CI's own steps incl. windeployqt + packaging, ~3.5 min) into
# build/qt-winvm-moonlight-qt, which the E2E step's qt-windows test then runs on the VM against both
# hosts (~2-2.5 min per host). FAILED blocks the push; SKIP (no WINVM_SSH configured, VM unreachable
# or busy, VM lacks Qt/VS) does not, and then qt-windows SKIPs too (the tool deletes the old package
# first). WINVM=0 skips both (say why). Off when MERGE_BUILD_CMD is set unless WINVM=1; non-qt
# merges never run qt-windows (E2E_WINVM=0: a Windows package from another build says nothing).
# WINVM_BUILD_CMD='<shell cmd>' replaces tools/build-qt-winvm.sh (repo path in $1; tool tests).
# The Windows verdict needs exit 0 AND its own last "RESULT : OK|SKIP" line (not the Linux log's).
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
case "${1:-}" in
  qt) REPO=mine/moonlight-qt; BUILD=("$WS_TOOLS/build-qt.sh") ; BUILD_ARGS=() ;;
  android) REPO=mine/moonlight-android; BUILD=("$WS_TOOLS/build-android.sh") ; BUILD_ARGS=(build connectedCheck) ;;
  common-c) REPO=mine/moonlight-common-c; BUILD=() ; BUILD_ARGS=() ;;
  ios) REPO=mine/moonlight-ios
       # iOS builds need macOS + Xcode; elsewhere the gate is the fork's CI for the feat branch head.
       if [[ "$(uname -s)" == Darwin ]]; then BUILD=("$WS_TOOLS/check-ios.sh"); BUILD_ARGS=()
       else BUILD=("$WS_TOOLS/check-ios-ci.sh"); BUILD_ARGS=("${2:-}"); fi ;;
  pyrowave) REPO=mine/moonlight-pyrowave; BUILD=("$WS_TOOLS/check-pyrowave.sh") ; BUILD_ARGS=() ;;
  *) echo "usage: $0 <qt|android|common-c|ios|pyrowave> <branch> [backlog-id] [msg]"; exit 2 ;;
esac
[[ -n "${2:-}" ]] || { echo "usage: $0 <qt|android|common-c|ios|pyrowave> <branch> [backlog-id] [msg]"; exit 2; }
BR="$2"; ID="${3:-}"; MSG="${4:-Merge $BR}"
MAX_TRIES=3
cd "$ROOT" || exit 1
g() { git -C "$REPO" "$@"; }

# Backlog row -> done + share it; idempotent (no-op when the row is already done and pushed).
bookkeeping() {
  local wt="$ROOT/worktrees/${BR#feat/}"
  [[ -d "$wt" ]] && g worktree remove --force "$wt"
  [[ -n "$ID" ]] || return 0
  git pull -q --rebase --autostash origin "$(git symbolic-ref -q --short HEAD)" || true
  sed_inplace -E "s/^\| $ID \| (.*) \| (review|todo|in-progress[^|]*) \| /| $ID | \1 | done | /" docs/backlog.md
  ws_commit_push "backlog: $ID done (merged $BR into $KIND vibe)" docs/backlog.md ||
    echo "!! vibe pushed, but sharing the backlog update failed — re-run this command (or tools/ws-commit.sh)"
}
KIND="$1"

op="$(git_inprogress "$REPO")"
[[ -z "$op" ]] || { echo "!! a $op is in progress in $REPO (interrupted run / unresolved conflict): finish it (git -C $REPO commit, or $op --continue) or abort it ($op --abort), then re-run"; exit 1; }
g fetch -q origin || exit 1
FEAT_TIP="$(g rev-parse -q --verify "refs/remotes/origin/$BR^{commit}")" || { echo "!! no origin/$BR in $REPO"; exit 1; }
g checkout -q vibe || exit 1
# Already merged (re-run after success): the feat tip is in origin/vibe off its first-parent line
# (merges are --no-ff). A tip ON the first-parent line is an empty branch: nothing to merge.
if g merge-base --is-ancestor "$FEAT_TIP" origin/vibe; then
  if g rev-list --first-parent origin/vibe | grep -x "$FEAT_TIP" >/dev/null; then
    echo "!! origin/$BR has no commits beyond origin/vibe; nothing to merge"; exit 1
  fi
  g merge -q --ff-only origin/vibe 2>/dev/null || echo ">> note: local vibe in $REPO differs from origin/vibe; left untouched"
  echo "already merged: origin/$BR is in origin/vibe of $REPO; nothing to build or push"
  bookkeeping
  exit 0
fi
# Resume: local vibe ahead of origin/vibe only by our earlier merge of this same feat tip (plus
# "merge origin/vibe" retry merges) = an earlier run stopped after merging (build failed, push
# failed, interrupted). Then skip the merge and go on with build -> push. Anything else: refuse.
resumable() {
  local fp c p n found=0
  fp="$(g rev-list --first-parent origin/vibe..vibe)"
  # every commit vibe adds that is not from the feat branch must be one of the mainline merges
  [[ "$(g rev-list origin/vibe..vibe "^$FEAT_TIP" | sort)" == "$(printf '%s\n' "$fp" | sort)" ]] || return 1
  for c in $fp; do
    p="$(g rev-list --parents -n1 "$c")"; n="$(echo "$p" | wc -w | tr -d ' ')"
    [[ "$n" -eq 3 ]] || return 1                    # a plain commit on vibe
    [[ "$(echo "$p" | cut -d' ' -f3)" == "$FEAT_TIP" ]] && found=1
  done
  [[ $found -eq 1 ]]
}
if [[ -z "$(g rev-list -1 origin/vibe..vibe)" ]]; then
  g merge -q --ff-only origin/vibe || { echo "!! cannot fast-forward local vibe in $REPO to origin/vibe"; exit 1; }
  if ! g merge -q --no-ff "origin/$BR" -m "$MSG"; then
    echo "!! merge conflicts in $REPO — resolve manually (merge left in progress), commit, then re-run this command (it resumes)"; exit 1
  fi
elif resumable; then
  echo ">> resuming: local vibe already has the merge of origin/$BR ($(g log -1 --format=%h vibe)); skipping the merge"
else
  echo "!! local vibe in $REPO has commits not on origin/vibe other than a merge of origin/$BR@${FEAT_TIP:0:9}:"
  g log --oneline --first-parent origin/vibe..vibe | sed 's/^/!!   /'
  echo "!! fix: push them first, or drop them with: git -C $REPO checkout vibe && git -C $REPO reset --hard origin/vibe"
  echo "!!   (if origin/$BR moved since your earlier merge, dropping the stale merge and re-running is right)"
  exit 1
fi

win_gate() {  # Windows x64 build of the merged qt tree; 1 only on a real failure
  local win_default=1 verdict t0 wlog rc=0
  [[ -n "${MERGE_BUILD_CMD:-}" ]] && win_default=0
  if [[ "${WIN:-$win_default}" != 1 ]]; then
    [[ "${WIN:-}" == 0 ]] && echo ">> WIN=0: Windows (MSVC/Wine) build skipped"
    return 0
  fi
  echo ">> windows: tools/build-qt-windows.sh $REPO"
  t0=$(date +%s)
  echo "== windows build (tools/build-qt-windows.sh) ==" >> "$LOG"
  # judge only the Windows step's own output + exit status ($LOG already holds the Linux RESULT : OK)
  wlog=$(mktemp "${TMPDIR:-/tmp}/merge-feature-win.XXXXXX")
  if [[ -n "${WIN_BUILD_CMD:-}" ]]; then bash -c "$WIN_BUILD_CMD" win-build "$ROOT/$REPO" > "$wlog" 2>&1 || rc=$?
  else "$WS_TOOLS/build-qt-windows.sh" "$ROOT/$REPO" > "$wlog" 2>&1 || rc=$?; fi
  cat "$wlog" >> "$LOG"
  verdict="$(grep "RESULT :" "$wlog" | tail -1)"
  [[ $rc -eq 0 ]] || verdict="exit $rc"
  case "$verdict" in
    *"RESULT : OK"*) echo ">> windows: OK ($(( $(date +%s) - t0 ))s)" ;;
    *"RESULT : SKIP"*) grep '^!! ' "$wlog" | tail -2
                       echo ">> windows: NOT BUILT — ${verdict#*RESULT : } (does not block the merge)" ;;
    *) tail -12 "$wlog"; rm -f "$wlog"
       echo "!! Windows (MSVC/Wine) build failed (${verdict:-no RESULT line})"; return 1 ;;
  esac
  rm -f "$wlog"
}

winvm_gate() {  # native Windows build on the VM; 1 only on a real failure. Sets WINVM_BUILT=1 on OK
  local def=1 verdict t0 wlog rc=0
  WINVM_BUILT=0
  [[ -n "${MERGE_BUILD_CMD:-}" ]] && def=0
  if [[ "${WINVM:-$def}" != 1 ]]; then
    [[ "${WINVM:-}" == 0 ]] && echo ">> WINVM=0: native Windows VM build (and qt-windows e2e) skipped"
    return 0
  fi
  echo ">> windows vm: tools/build-qt-winvm.sh $REPO"
  t0=$(date +%s)
  echo "== windows vm build (tools/build-qt-winvm.sh) ==" >> "$LOG"
  wlog=$(mktemp "${TMPDIR:-/tmp}/merge-feature-winvm.XXXXXX")
  if [[ -n "${WINVM_BUILD_CMD:-}" ]]; then bash -c "$WINVM_BUILD_CMD" winvm-build "$ROOT/$REPO" > "$wlog" 2>&1 || rc=$?
  else "$WS_TOOLS/build-qt-winvm.sh" "$ROOT/$REPO" > "$wlog" 2>&1 || rc=$?; fi
  cat "$wlog" >> "$LOG"
  verdict="$(grep "RESULT :" "$wlog" | tail -1)"
  [[ $rc -eq 0 ]] || verdict="exit $rc"
  case "$verdict" in
    *"RESULT : OK"*) WINVM_BUILT=1; echo ">> windows vm: OK ($(( $(date +%s) - t0 ))s)" ;;
    *"RESULT : SKIP"*) echo ">> windows vm: NOT BUILT — ${verdict#*RESULT : } (does not block the merge)" ;;
    *) tail -15 "$wlog"; rm -f "$wlog"
       echo "!! native Windows build on the VM failed (${verdict:-no RESULT line})"; return 1 ;;
  esac
  rm -f "$wlog"
}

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
  # only the last verdict counts (a gate may run several steps, each printing RESULT)
  [[ "$(grep "RESULT :" "$LOG" | tail -1)" == *"RESULT : OK"* ]] || return 1
  WINVM_BUILT=0
  if [[ "$1" == qt ]]; then win_gate || return 1; winvm_gate || return 1; fi
  local e2e_default=1
  [[ -n "${MERGE_BUILD_CMD:-}" ]] && e2e_default=0
  [[ "${E2E:-$e2e_default}" == 1 ]] || { [[ "${E2E:-}" == 0 ]] && echo ">> E2E=0: end-to-end tests skipped"; return 0; }
  local cc and_env
  # android-headless tests an APK: on Android merges the one just built from the merged tree,
  # elsewhere none (an APK left over from another build says nothing about this merge)
  and_env=(E2E_ANDROID=0)
  # qt-windows runs the package the VM gate just built from the merged tree, else nothing
  [[ "$WINVM_BUILT" == 1 ]] || and_env+=(E2E_WINVM=0)
  case "$1" in
    common-c) cc="$REPO" ;;
    qt) cc="$REPO/moonlight-common-c/moonlight-common-c" ;;
    android) cc="$REPO/app/src/main/jni/moonlight-core/moonlight-common-c"
             and_env=(E2E_ANDROID=1 "E2E_ANDROID_APK=$ROOT/$REPO/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk" E2E_WINVM=0) ;;
    *) echo ">> e2e: no end-to-end tests for $1; skipped"; return 0 ;;
  esac
  echo ">> e2e: ${and_env[*]} tools/e2e/run.sh --commonc $cc"
  if ! env "${and_env[@]}" "$WS_TOOLS/e2e/run.sh" --commonc "$cc" >> "$LOG" 2>&1; then
    tail -8 "$LOG"; echo "!! end-to-end tests failed"; return 1
  fi
  tail -6 "$LOG"
}

try=1
while :; do
  if ! build "$KIND"; then
    echo "!! build failed; vibe NOT pushed (local merge commit kept: fix origin/$BR and drop it with 'git -C $REPO reset --hard origin/vibe', or fix the build env and just re-run — it resumes). log: $LOG"; exit 1
  fi
  if g push -q origin vibe; then break; fi
  # Rejected: did origin/vibe move (someone else merged), or is it something else?
  g fetch -q origin || exit 1
  if g merge-base --is-ancestor origin/vibe vibe; then
    echo "!! push of vibe failed and origin/vibe did not move (auth/network/protection?)"; exit 1
  fi
  if [[ $try -ge $MAX_TRIES ]]; then
    echo "!! origin/vibe keeps moving; gave up after $MAX_TRIES tries (local vibe is green but unpushed)"; exit 1
  fi
  try=$((try + 1))
  echo ">> origin/vibe moved (someone else pushed); merging it and rebuilding (try $try/$MAX_TRIES)"
  if ! g merge -q --no-ff origin/vibe -m "Merge origin/vibe into vibe (concurrent push)"; then
    echo "!! conflicts merging origin/vibe in $REPO — resolve manually (merge left in progress), rebuild, push"; exit 1
  fi
done

bookkeeping
echo "merged $BR into $REPO vibe: $(g log --oneline -1)"
