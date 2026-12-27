#!/usr/bin/env bash
# Merge reviewed feat branches into vibe, build-verify, push, clean up.
#   tools/merge-feature.sh <qt|android|common-c|ios|pyrowave> <feat-branch> [backlog-id] [merge message]
#   tools/merge-feature.sh <qt|android|common-c|ios|pyrowave> --batch <feat-branch>[:<backlog-id>][@<sha>]...
# (<branch>@<sha>, also in the single form: refuse if origin/<branch> is not at the reviewed tip <sha>)
# Safe with several machines: starts from origin/vibe (fast-forward), pushes only after a green
# build, and if the push is rejected because origin/vibe moved (someone else merged), merges
# origin/vibe into the local vibe (no rebase), rebuilds and retries (max 3 tries). Never
# force-pushes. Aborts (leaving the merge in progress for manual resolution) on conflicts.
# Pushes vibe only if the build exits 0 and prints "RESULT : OK". The backlog row is set to done and shared
# via ws_commit_push. Safe to re-run: after success it is a no-op ("already merged", only redoes
# the idempotent backlog bookkeeping); after a failed build/push or an interruption it resumes
# from the existing local merge commit (if vibe is ahead only by that) — fix, then re-run.
# --batch (2026-12-03): merges every listed branch, in the given order, each with its own --no-ff
# merge commit (history stays per feature), runs the gates ONCE for all of them and pushes. If that
# fails, it drops the batch's merges (they were never pushed) and falls back to one branch at a
# time (merge, gates, push each), so the culprit is named and the others still land. A branch that
# conflicts with vibe or an earlier branch of the batch is left out (merge aborted, state clean) and
# reported: merge it alone afterwards. Already-merged branches only get their bookkeeping. Re-run
# with the same arguments after an interruption resumes (local vibe ahead of origin/vibe only by
# merges of the listed tips and "merge origin/vibe" retries). Exit 0 only if every branch landed.
# Before falling back, a failed e2e step is run once more on the same build (flake / machine, not a
# branch); the summary names the gate step that failed. A batch refuses to start with uncommitted
# changes in the clone (the fallback resets local vibe); the fallback merges the tips recorded at the start.
# Each landed item gets its backlog row set to done.
# MERGE_BUILD_CMD='<shell cmd>' replaces the build (repo path in $1; must
# exit 0 and print "RESULT : OK") — for tests / custom checks.
# E2E (default ON for common-c / qt / android, owner 2026-11-30): after a green build, also run the
# local end-to-end stream tests (tools/e2e/run.sh, docs/E2E.md) against the merged common-c (Qt
# merges also exercise the just-built client via qt-headless, Android merges the just-built debug
# APK via android-headless, which other merges skip); a failing E2E run blocks the push
# like a failed build. E2E=0 skips it (say why in the report). Off by default when
# MERGE_BUILD_CMD is set (tool tests / custom checks) unless E2E=1.
# The gate passes --skip-proven (protocol tests that already passed for this exact common-c commit,
# harness and host images are not run again; smoke-h264 always runs) and, for qt / android merges,
# --client <kind> (the other client's tests are skipped). E2E_FULL=1 runs everything.
# E2E_RUN_CMD='<shell cmd>' replaces tools/e2e/run.sh (its arguments in "$@"; tool tests).
# The e2e step holds a per-user machine-wide lock (${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/moonlight-locks-<uid>/e2e-gate,
# any checkout; tools/lib/common.sh machine_lock): a second gate waits for it ("waiting for another
# e2e-gate"), a dead holder's lock is taken over, Ctrl-C/TERM releases it; after E2E_GATE_LOCK_WAIT
# seconds (default 3600) or if the lock dir is unusable the gate warns and runs anyway; E2E_GATE_LOCK=0 skips it.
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
USAGE="usage: $0 <qt|android|common-c|ios|pyrowave> <branch> [backlog-id] [msg]
       $0 <qt|android|common-c|ios|pyrowave> --batch <branch>[:<backlog-id>][@<sha>]..."
IOS_CI=0
case "${1:-}" in
  qt) REPO=mine/moonlight-qt; BUILD=("$WS_TOOLS/build-qt.sh") ; BUILD_ARGS=() ;;
  android) REPO=mine/moonlight-android; BUILD=("$WS_TOOLS/build-android.sh") ; BUILD_ARGS=(build connectedCheck) ;;
  common-c) REPO=mine/moonlight-common-c; BUILD=() ; BUILD_ARGS=() ;;
  ios) REPO=mine/moonlight-ios
       # iOS builds need macOS + Xcode; elsewhere the gate is the fork's CI for each feat branch head.
       if [[ "$(uname -s)" == Darwin ]]; then BUILD=("$WS_TOOLS/check-ios.sh"); BUILD_ARGS=()
       else BUILD=("$WS_TOOLS/check-ios-ci.sh"); BUILD_ARGS=(); IOS_CI=1; fi ;;
  pyrowave) REPO=mine/moonlight-pyrowave; BUILD=("$WS_TOOLS/check-pyrowave.sh") ; BUILD_ARGS=() ;;
  *) echo "$USAGE"; exit 2 ;;
esac
[[ -n "${2:-}" ]] || { echo "$USAGE"; exit 2; }
KIND="$1"
MAX_TRIES=3
cd "$ROOT" || exit 1
g() { git -C "$REPO" "$@"; }
GATE_BRANCHES=""   # feat branches the iOS CI gate checks (their heads)

# Backlog row -> done + share it; idempotent (no-op when the row is already done and pushed).
bookkeeping() {  # BRANCH [ID]
  local br="$1" id="${2:-}" wt
  wt="$ROOT/worktrees/${br#feat/}"
  [[ -d "$wt" ]] && g worktree remove --force "$wt"
  [[ -n "$id" ]] || return 0
  git pull -q --rebase --autostash origin "$(git symbolic-ref -q --short HEAD)" || true
  sed_inplace -E "s/^\| $id \| (.*) \| (review|todo|in-progress[^|]*) \| /| $id | \1 | done | /" docs/backlog.md
  ws_commit_push "backlog: $id done (merged $br into $KIND vibe)" docs/backlog.md ||
    echo "!! vibe pushed, but sharing the backlog update failed — re-run this command (or tools/ws-commit.sh)"
}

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

build() {  # -> 0 if green; log path in $LOG; GATE_STEP = the step that failed (build|windows|winvm|e2e)
  local b blog brc build_rc
  GATE_STEP=build
  LOG=$(mktemp "${TMPDIR:-/tmp}/merge-feature.XXXXXX") || return 1
  if ! g submodule update -q --init --recursive > "$LOG" 2>&1; then
    tail -10 "$LOG"
    echo "!! submodule update failed, refusing to build"
    return 1
  fi
  if [[ -n "${MERGE_BUILD_CMD:-}" ]]; then
    bash -c "$MERGE_BUILD_CMD" merge-build "$REPO" > "$LOG" 2>&1
  elif [[ $IOS_CI -eq 1 ]]; then
    # the fork's CI for each merged feat branch head; every one must be green, each judged on its own
    # exit status and its own last RESULT line (IOS_CI_CMD replaces check-ios-ci.sh: tool tests)
    for b in $GATE_BRANCHES; do
      blog=$(mktemp "${TMPDIR:-/tmp}/merge-feature-ios.XXXXXX"); brc=0
      if [[ -n "${IOS_CI_CMD:-}" ]]; then bash -c "$IOS_CI_CMD" ios-ci "$REPO" "$b" > "$blog" 2>&1 || brc=$?
      else "${BUILD[@]}" "$REPO" "$b" > "$blog" 2>&1 || brc=$?; fi
      { echo "== iOS CI of $b (exit $brc) =="; cat "$blog"; } >> "$LOG"
      if [[ $brc -ne 0 || "$(grep "RESULT :" "$blog" | tail -1)" != *"RESULT : OK"* ]]; then
        rm -f "$blog"; echo "RESULT : FAILED (iOS CI of $b)" >> "$LOG"; break
      fi
      rm -f "$blog"
    done
  elif [[ ${#BUILD[@]} -gt 0 ]]; then
    "${BUILD[@]}" "$REPO" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} > "$LOG" 2>&1
  else
    local B; B=$(mktempdir merge-cc)
    { cmake -S "$REPO" -B "$B" -DBUILD_ABI_REGRESSION_TESTS=ON && cmake --build "$B" -j"$(ncpu)" && (cd "$B" && ctest) && echo "RESULT : OK"; } > "$LOG" 2>&1
  fi
  build_rc=$?
  tail -3 "$LOG"
  # A nested build can print OK before a later packaging or copy step fails.
  if [[ $build_rc -ne 0 ]]; then
    echo "!! build exited $build_rc"
    return 1
  fi
  # only the last verdict counts (a gate may run several steps, each printing RESULT)
  [[ "$(grep "RESULT :" "$LOG" | tail -1)" == *"RESULT : OK"* ]] || return 1
  WINVM_BUILT=0
  if [[ "$1" == qt ]]; then
    GATE_STEP=windows; win_gate || return 1
    GATE_STEP=winvm; winvm_gate || return 1
  fi
  GATE_STEP=e2e
  e2e_gate "$1"
}

e2e_gate() {  # KIND: the e2e step of the gate (also re-run on its own once by --batch)
  local e2e_default=1
  [[ -n "${MERGE_BUILD_CMD:-}" ]] && e2e_default=0
  [[ "${E2E:-$e2e_default}" == 1 ]] || { [[ "${E2E:-}" == 0 ]] && echo ">> E2E=0: end-to-end tests skipped"; return 0; }
  local cc and_env e2e_args
  # android-headless tests an APK: on Android merges the one just built from the merged tree,
  # elsewhere none (an APK left over from another build says nothing about this merge)
  and_env=(E2E_ANDROID=0)
  # qt-windows runs the package the VM gate just built from the merged tree, else nothing
  [[ "$WINVM_BUILT" == 1 ]] || and_env+=(E2E_WINVM=0)
  # protocol tests already passed for this exact common-c + harness + hosts are not run again
  e2e_args=(--skip-proven)
  case "$1" in
    common-c) cc="$REPO" ;;
    qt) cc="$REPO/moonlight-common-c/moonlight-common-c"; e2e_args+=(--client qt) ;;
    android) cc="$REPO/app/src/main/jni/moonlight-core/moonlight-common-c"; e2e_args+=(--client android)
             and_env=(E2E_ANDROID=1 "E2E_ANDROID_APK=$ROOT/$REPO/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk" E2E_WINVM=0) ;;
    *) echo ">> e2e: no end-to-end tests for $1; skipped"; return 0 ;;
  esac
  # one gate's e2e step at a time on this machine (E2E_GATE_LOCK=0: don't wait; docs/E2E.md "Concurrent runs")
  # The lock only makes e2e runs fairer, it doesn't make a merge correct: if it can't be had (held too
  # long, or the lock dir is unusable) the gate warns and runs anyway rather than blocking merges.
  local locked=0 lrc=0
  if [[ "${E2E_GATE_LOCK:-1}" != 0 ]]; then
    MACHINE_LOCK_WHAT="merge gate $KIND (${GATE_BRANCHES:-${BR:-?}})" machine_lock e2e-gate "${E2E_GATE_LOCK_WAIT:-3600}" || lrc=$?
    case $lrc in
      0) locked=1
         # Ctrl-C / kill while holding it: release our own lock (machine_unlock checks the holder)
         trap 'machine_unlock e2e-gate; exit 130' INT
         trap 'machine_unlock e2e-gate; exit 143' TERM ;;
      1) echo "!! e2e: running without the gate lock (another gate held it for ${E2E_GATE_LOCK_WAIT:-3600}s)" ;;
      *) echo "!! e2e: running without the gate lock (lock dir unusable, see above)" ;;
    esac
  fi
  echo ">> e2e: ${and_env[*]} tools/e2e/run.sh --commonc $cc ${e2e_args[*]}"
  local rc=0
  if [[ -n "${E2E_RUN_CMD:-}" ]]; then env "${and_env[@]}" bash -c "$E2E_RUN_CMD" e2e-run --commonc "$cc" "${e2e_args[@]}" >> "$LOG" 2>&1 || rc=$?
  else env "${and_env[@]}" "$WS_TOOLS/e2e/run.sh" --commonc "$cc" "${e2e_args[@]}" >> "$LOG" 2>&1 || rc=$?; fi
  if [[ $locked -eq 1 ]]; then machine_unlock e2e-gate; trap - INT TERM; fi
  local np; np="$(grep -c "^SKIP .*already passed for common-c" "$LOG" || true)"
  [[ "$np" == 0 ]] || echo ">> e2e: $np protocol test(s) skipped as already proven for this common-c (E2E_FULL=1 runs them)"
  if [[ $rc -ne 0 ]]; then
    tail -8 "$LOG"; echo "!! end-to-end tests failed"; return 1
  fi
  tail -6 "$LOG"
}

# build -> push; on a rejected push merge origin/vibe and retry. 0 pushed; 1 the gates failed
# (local merges kept); 2 the push failed otherwise / origin/vibe kept moving; 3 conflict merging
# origin/vibe (with ABORT_ON_CONFLICT=1 the merge is aborted, else left in progress)
push_cycle() {
  local try=1
  while :; do
    if ! build "$KIND"; then
      # RETRY_E2E=1 (--batch, before blaming a branch): an e2e failure may be a flake or the machine;
      # run only the e2e step once more on the same build
      [[ "$GATE_STEP" == e2e && "${RETRY_E2E:-0}" == 1 ]] || return 1
      echo ">> the e2e step failed; running it once more on the same build before falling back"
      e2e_gate "$KIND" || return 1
    fi
    if g push -q origin vibe; then return 0; fi
    # Rejected: did origin/vibe move (someone else merged), or is it something else?
    g fetch -q origin || return 2
    if g merge-base --is-ancestor origin/vibe vibe; then
      echo "!! push of vibe failed and origin/vibe did not move (auth/network/protection?)"; return 2
    fi
    if [[ $try -ge $MAX_TRIES ]]; then
      echo "!! origin/vibe keeps moving; gave up after $MAX_TRIES tries (local vibe is green but unpushed)"; return 2
    fi
    try=$((try + 1))
    echo ">> origin/vibe moved (someone else pushed); merging it and rebuilding (try $try/$MAX_TRIES)"
    if ! g merge -q --no-ff origin/vibe -m "Merge origin/vibe into vibe (concurrent push)"; then
      if [[ "${ABORT_ON_CONFLICT:-0}" == 1 ]]; then
        g merge --abort
        echo "!! conflicts merging origin/vibe in $REPO (someone else's push conflicts with this batch); merge aborted, local vibe keeps the batch's merges — re-run to retry, or merge the branches one at a time"
      else
        echo "!! conflicts merging origin/vibe in $REPO — resolve manually (merge left in progress), rebuild, push"
      fi
      return 3
    fi
  done
}

# local vibe is ahead of origin/vibe only by merges of these tips plus "merge origin/vibe" retries
resumable_tips() {  # TIP...
  local fp c p n found=0 t ok excl=()
  fp="$(g rev-list --first-parent origin/vibe..vibe)"
  for t in "$@"; do excl+=("^$t"); done
  # every commit vibe adds that is not from the feat branches must be one of the mainline merges
  [[ "$(g rev-list origin/vibe..vibe "${excl[@]}" | sort)" == "$(printf '%s\n' "$fp" | sort)" ]] || return 1
  for c in $fp; do
    p="$(g rev-list --parents -n1 "$c")"; n="$(echo "$p" | wc -w | tr -d ' ')"
    [[ "$n" -eq 3 ]] || return 1                    # a plain commit on vibe
    p="$(echo "$p" | cut -d' ' -f3)"; ok=0
    for t in "$@"; do [[ "$p" == "$t" ]] && { ok=1; found=1; }; done
    # else a retry merge of an earlier origin/vibe
    [[ $ok -eq 1 ]] || g merge-base --is-ancestor "$p" origin/vibe || return 1
  done
  [[ $found -eq 1 ]]
}

op="$(git_inprogress "$REPO")"
[[ -z "$op" ]] || { echo "!! a $op is in progress in $REPO (interrupted run / unresolved conflict): finish it (git -C $REPO commit, or $op --continue) or abort it ($op --abort), then re-run"; exit 1; }

# ============================================ batch ============================================
if [[ "$2" == --batch ]]; then
  shift 2
  [[ $# -ge 1 ]] || { echo "$USAGE"; exit 2; }
  BRS=(); IDS=(); TIPS=(); WANT=()
  for a in "$@"; do   # <branch>[:<id>][@<expected tip sha>]
    if [[ "$a" == *@* ]]; then WANT+=("${a##*@}"); a="${a%@*}"; else WANT+=(""); fi
    BRS+=("${a%%:*}"); if [[ "$a" == *:* ]]; then IDS+=("${a#*:}"); else IDS+=(""); fi
  done
  # the fallback may reset local vibe: never with uncommitted work in the clone
  if ! g diff --quiet --ignore-submodules=all HEAD -- || ! g diff --cached --quiet --ignore-submodules=all; then
    echo "!! $REPO has uncommitted changes; --batch may reset local vibe to origin/vibe. Commit/stash them (or use the single form), then re-run"; exit 1
  fi
  g fetch -q origin || exit 1
  for i in "${!BRS[@]}"; do
    t="$(g rev-parse -q --verify "refs/remotes/origin/${BRS[$i]}^{commit}")" || { echo "!! no origin/${BRS[$i]} in $REPO"; exit 1; }
    if [[ -n "${WANT[$i]}" && "$t" != "${WANT[$i]}"* ]]; then
      echo "!! origin/${BRS[$i]} is at ${t:0:12}, not the reviewed ${WANT[$i]}: it moved after review; review it again (or drop @sha)"; exit 1
    fi
    TIPS+=("$t")   # merged as recorded here, also in the fallback (never a re-fetched branch)
  done
  g checkout -q vibe || exit 1
  # classify: already merged (bookkeeping only), empty (nothing to merge), to merge
  ALREADY=(); EMPTY=(); TODO=(); CONFLICT=(); LANDED=(); FAILED=()
  for i in "${!BRS[@]}"; do
    if g merge-base --is-ancestor "${TIPS[$i]}" origin/vibe; then
      if g rev-list --first-parent origin/vibe | grep -x "${TIPS[$i]}" >/dev/null; then
        echo "!! origin/${BRS[$i]} has no commits beyond origin/vibe; nothing to merge"; EMPTY+=("$i")
      else
        echo "already merged: origin/${BRS[$i]} is in origin/vibe of $REPO"; ALREADY+=("$i")
      fi
    else TODO+=("$i"); fi
  done
  summary() {
    local i
    echo "== batch summary ($REPO vibe: $(g log --oneline -1 origin/vibe 2>/dev/null))"
    for i in ${LANDED[@]+"${LANDED[@]}"}; do echo "   landed:         ${BRS[$i]}"; done
    for i in ${ALREADY[@]+"${ALREADY[@]}"}; do echo "   already merged: ${BRS[$i]}"; done
    for i in ${FAILED[@]+"${FAILED[@]}"}; do echo "   NOT LANDED:     ${BRS[$i]} (gates or push failed, see above; fix, then merge it again)"; done
    for i in ${CONFLICT[@]+"${CONFLICT[@]}"}; do echo "   CONFLICT:       ${BRS[$i]} (merge aborted; merge it alone: tools/merge-feature.sh $KIND ${BRS[$i]}${IDS[$i]:+ ${IDS[$i]}})"; done
    for i in ${EMPTY[@]+"${EMPTY[@]}"}; do echo "   empty:          ${BRS[$i]} (no commits beyond origin/vibe)"; done
  }
  finish() {  # bookkeeping for what is in origin/vibe now, summary, exit status
    local i
    for i in ${LANDED[@]+"${LANDED[@]}"} ${ALREADY[@]+"${ALREADY[@]}"}; do bookkeeping "${BRS[$i]}" "${IDS[$i]}"; done
    summary
    [[ ${#FAILED[@]} -eq 0 && ${#CONFLICT[@]} -eq 0 && ${#EMPTY[@]} -eq 0 ]]; exit $?
  }
  if [[ ${#TODO[@]} -eq 0 ]]; then
    g merge -q --ff-only origin/vibe 2>/dev/null || echo ">> note: local vibe in $REPO differs from origin/vibe; left untouched"
    finish
  fi
  TODO_TIPS=(); for i in "${TODO[@]}"; do TODO_TIPS+=("${TIPS[$i]}"); done
  if [[ -z "$(g rev-list -1 origin/vibe..vibe)" ]]; then
    g merge -q --ff-only origin/vibe || { echo "!! cannot fast-forward local vibe in $REPO to origin/vibe"; exit 1; }
  elif resumable_tips "${TODO_TIPS[@]}"; then
    echo ">> resuming: local vibe already has merges of this batch ($(g log -1 --format=%h vibe)); keeping them"
  else
    echo "!! local vibe in $REPO has commits not on origin/vibe other than merges of this batch's branch tips:"
    g log --oneline --first-parent origin/vibe..vibe | sed 's/^/!!   /'
    echo "!! fix: push them first, or drop them with: git -C $REPO checkout vibe && git -C $REPO reset --hard origin/vibe"
    echo "!!   (if a listed branch moved since your earlier merge, dropping the stale merges and re-running is right)"
    exit 1
  fi
  # merge each branch (own merge commit, given order); a conflict leaves that branch out
  MERGED=()
  for i in "${TODO[@]}"; do
    if g merge-base --is-ancestor "${TIPS[$i]}" vibe; then MERGED+=("$i"); continue; fi   # resumed
    if g merge -q --no-ff "${TIPS[$i]}" -m "Merge ${BRS[$i]}"; then MERGED+=("$i")
    else
      g merge --abort
      echo "!! ${BRS[$i]} conflicts with vibe or an earlier branch of this batch; left out (merge aborted)"
      CONFLICT+=("$i")
    fi
  done
  [[ ${#MERGED[@]} -gt 0 ]] || finish
  GATE_BRANCHES=""; for i in "${MERGED[@]}"; do GATE_BRANCHES="$GATE_BRANCHES ${BRS[$i]}"; done
  echo ">> batch: gates once for ${#MERGED[@]} branch(es):$GATE_BRANCHES"
  RETRY_E2E=1 ABORT_ON_CONFLICT=1 push_cycle; rc=$?
  if [[ $rc -eq 0 ]]; then
    LANDED=("${MERGED[@]}")
    echo "merged$GATE_BRANCHES into $REPO vibe: $(g log --oneline -1)"
    finish
  fi
  if [[ $rc -ne 1 || ${#MERGED[@]} -eq 1 ]]; then
    # not a gate failure (push/conflict: nothing to learn from going one by one), or a batch of one:
    # like the single form, the local merges are kept and a re-run resumes
    [[ $rc -eq 1 ]] && echo "!! build failed; vibe NOT pushed (local merge kept: fix origin/${BRS[${MERGED[0]}]} and drop it with 'git -C $REPO reset --hard origin/vibe', or fix the build env and just re-run — it resumes). log: $LOG"
    [[ $rc -eq 1 ]] && echo "!! failed gate step: $GATE_STEP"
    FAILED=("${MERGED[@]}"); finish
  fi
  # the batch failed its gates: drop its (unpushed) merges, then one branch at a time
  echo ">> batch gates failed in step '$GATE_STEP' (log: $LOG); falling back to one branch at a time to find the culprit"
  for k in "${!MERGED[@]}"; do
    i="${MERGED[$k]}"
    if ! g fetch -q origin || ! g reset -q --hard origin/vibe; then
      echo "!! fetch / reset of $REPO failed; the remaining branches are not merged"
      FAILED+=("${MERGED[@]:$k}"); finish
    fi
    if ! g merge -q --no-ff "${TIPS[$i]}" -m "Merge ${BRS[$i]}"; then
      g merge --abort; echo "!! ${BRS[$i]} conflicts with origin/vibe now; left out (merge aborted)"; CONFLICT+=("$i"); continue
    fi
    GATE_BRANCHES="${BRS[$i]}"
    echo ">> one by one: ${BRS[$i]}"
    ABORT_ON_CONFLICT=1 push_cycle; rc=$?
    if [[ $rc -eq 0 ]]; then LANDED+=("$i"); echo "merged ${BRS[$i]} into $REPO vibe: $(g log --oneline -1)"
    else FAILED+=("$i"); echo "!! ${BRS[$i]}: $([[ $rc -eq 1 ]] && echo "gate step '$GATE_STEP' failed (log: $LOG)" || echo "push failed"); its merge dropped"; fi
  done
  g reset -q --hard origin/vibe
  finish
fi

# ============================================ single ===========================================
BR="$2"; WANT_TIP=""
if [[ "$BR" == *@* ]]; then WANT_TIP="${BR##*@}"; BR="${BR%@*}"; fi   # <branch>@<expected tip sha>
ID="${3:-}"; MSG="${4:-Merge $BR}"; GATE_BRANCHES="$BR"
g fetch -q origin || exit 1
FEAT_TIP="$(g rev-parse -q --verify "refs/remotes/origin/$BR^{commit}")" || { echo "!! no origin/$BR in $REPO"; exit 1; }
if [[ -n "$WANT_TIP" && "$FEAT_TIP" != "$WANT_TIP"* ]]; then
  echo "!! origin/$BR is at ${FEAT_TIP:0:12}, not the reviewed $WANT_TIP: it moved after review; review it again (or drop @sha)"; exit 1
fi
g checkout -q vibe || exit 1
# Already merged (re-run after success): the feat tip is in origin/vibe off its first-parent line
# (merges are --no-ff). A tip ON the first-parent line is an empty branch: nothing to merge.
if g merge-base --is-ancestor "$FEAT_TIP" origin/vibe; then
  if g rev-list --first-parent origin/vibe | grep -x "$FEAT_TIP" >/dev/null; then
    echo "!! origin/$BR has no commits beyond origin/vibe; nothing to merge"; exit 1
  fi
  g merge -q --ff-only origin/vibe 2>/dev/null || echo ">> note: local vibe in $REPO differs from origin/vibe; left untouched"
  echo "already merged: origin/$BR is in origin/vibe of $REPO; nothing to build or push"
  bookkeeping "$BR" "$ID"
  exit 0
fi
# Resume: local vibe ahead of origin/vibe only by our earlier merge of this same feat tip (plus
# "merge origin/vibe" retry merges) = an earlier run stopped after merging (build failed, push
# failed, interrupted). Then skip the merge and go on with build -> push. Anything else: refuse.
if [[ -z "$(g rev-list -1 origin/vibe..vibe)" ]]; then
  g merge -q --ff-only origin/vibe || { echo "!! cannot fast-forward local vibe in $REPO to origin/vibe"; exit 1; }
  if ! g merge -q --no-ff "$FEAT_TIP" -m "$MSG"; then
    echo "!! merge conflicts in $REPO — resolve manually (merge left in progress), commit, then re-run this command (it resumes)"; exit 1
  fi
elif resumable_tips "$FEAT_TIP"; then
  echo ">> resuming: local vibe already has the merge of origin/$BR ($(g log -1 --format=%h vibe)); skipping the merge"
else
  echo "!! local vibe in $REPO has commits not on origin/vibe other than a merge of origin/$BR@${FEAT_TIP:0:9}:"
  g log --oneline --first-parent origin/vibe..vibe | sed 's/^/!!   /'
  echo "!! fix: push them first, or drop them with: git -C $REPO checkout vibe && git -C $REPO reset --hard origin/vibe"
  echo "!!   (if origin/$BR moved since your earlier merge, dropping the stale merge and re-running is right)"
  exit 1
fi

push_cycle; rc=$?
case $rc in
  0) ;;
  1) echo "!! build failed; vibe NOT pushed (local merge commit kept: fix origin/$BR and drop it with 'git -C $REPO reset --hard origin/vibe', or fix the build env and just re-run — it resumes). log: $LOG"; exit 1 ;;
  *) exit 1 ;;
esac

bookkeeping "$BR" "$ID"
echo "merged $BR into $REPO vibe: $(g log --oneline -1)"
