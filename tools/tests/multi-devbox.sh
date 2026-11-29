#!/usr/bin/env bash
# Simulates two devboxes on one machine against TEMPORARY bare remotes (never GitHub):
# claim conflicts / takeover / races, ws_commit_push races and real conflicts, feat-branch
# ownership, merge-feature.sh's "origin/vibe moved" retry, per-devbox sync reports.
# Uses the tools/ of this checkout (including uncommitted edits). Cleans up after itself.
#   tools/tests/multi-devbox.sh        Exit 0 = all good.
set -uo pipefail
TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TOOLS/lib/common.sh"
T="$(mktempdir multidevbox)"
trap 'rm -rf "$T"' EXIT
mkdir "$T/tmp"; export TMPDIR="$T/tmp"  # tools' temp files/logs stay inside $T
FAIL=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAIL=$((FAIL + 1)); }
chk() { local d="$1"; shift; if "$@"; then pass "$d"; else fail "$d"; fi; }
eq() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi; }
gitq() { git -c init.defaultBranch=master -c advice.detachedHead=false "$@"; }
cfg() { git -C "$1" config user.name test; git -C "$1" config user.email test@example.invalid; git -C "$1" config commit.gpgsign false; }
bare() { gitq init -q --bare "$1"; git -C "$1" symbolic-ref HEAD refs/heads/master; }

# --- workspace remote: this tools/ + a fake backlog ------------------------------------------
bare "$T/ws-remote.git"
gitq init -q "$T/seed"; cfg "$T/seed"
cp -R "$TOOLS" "$T/seed/tools"; mkdir -p "$T/seed/docs"; : > "$T/seed/repos.tsv"
printf '/build/\n/mine/\n/worktrees/\n/.sync-state/\n' > "$T/seed/.gitignore"
{
  echo '| id | repos | source | status | branch | notes |'
  echo '|---|---|---|---|---|---|'
  for i in a b d e; do echo "| item-$i | Qt | test | todo | | note $i |"; done
  echo '| item-c | Qt | test | in-progress @old-box 2026-01-01T00:00:00Z | | stale |'
  echo '| item-f | Qt | test | done | feat/item-f | finished |'
} > "$T/seed/docs/backlog.md"
echo base > "$T/seed/docs/shared.md"
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm seed && git -C "$T/seed" push -q "$T/ws-remote.git" HEAD:master
for b in A B; do gitq clone -q "$T/ws-remote.git" "$T/devbox$b"; cfg "$T/devbox$b"; done
A="$T/devboxA"; B="$T/devboxB"
inA() { (cd "$A" && MOONLIGHT_DEVBOX=devA "$@"); }
inB() { (cd "$B" && MOONLIGHT_DEVBOX=devB "$@"); }
remote_status() { git -C "$T/ws-remote.git" show master:docs/backlog.md | awk -F'|' -v id="$1" '{ f=$2; gsub(/^ +| +$/, "", f) } f == id { s=$5; gsub(/^ +| +$/, "", s); print s }'; }

# --- devbox identity ---------------------------------------------------------------------------
n="$(unset MOONLIGHT_DEVBOX; devbox_name)"
case "$n" in box-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) pass "devbox_name hashed ($n)" ;; *) fail "devbox_name '$n'" ;; esac
eq "devbox_name override" "$(MOONLIGHT_DEVBOX=mac-1 devbox_name)" mac-1
if (MOONLIGHT_DEVBOX='bad name' devbox_name) >/dev/null 2>&1; then fail "devbox_name accepts spaces"; else pass "devbox_name rejects bad names"; fi

# --- claims ------------------------------------------------------------------------------------
inA tools/claim.sh item-a >/dev/null 2>&1; eq "A claims item-a" "$(remote_status item-a | cut -d' ' -f1-2)" "in-progress @devA"
if inB tools/claim.sh item-a >/dev/null 2>&1; then fail "B stole fresh claim"; else pass "B refused on fresh claim of A"; fi
if inB tools/claim.sh --force-takeover item-a >/dev/null 2>&1; then fail "force-takeover of fresh claim"; else pass "force-takeover refused for fresh claim"; fi
if inB tools/claim.sh item-a release >/dev/null 2>&1; then fail "B released A's claim"; else pass "B cannot release A's claim"; fi
chk "A re-claims own item (refresh)" inA tools/claim.sh item-a >/dev/null 2>&1
if inB tools/claim.sh item-c >/dev/null 2>&1; then fail "stale claim taken without --force-takeover"; else pass "stale claim needs --force-takeover"; fi
inB tools/claim.sh --force-takeover item-c >/dev/null 2>&1; eq "B takes over stale item-c" "$(remote_status item-c | cut -d' ' -f1-2)" "in-progress @devB"
if inA tools/claim.sh item-f >/dev/null 2>&1; then fail "claimed a done item"; else pass "done item refused"; fi
inA tools/claim.sh item-a release >/dev/null 2>&1; eq "A releases item-a" "$(remote_status item-a)" todo
inB tools/claim.sh item-a >/dev/null 2>&1; eq "B claims released item-a" "$(remote_status item-a | cut -d' ' -f1-2)" "in-progress @devB"

# simultaneous claim of the same item: exactly one wins
( inA tools/claim.sh item-b > "$T/ra" 2>&1; echo $? > "$T/rca" ) &
( inB tools/claim.sh item-b > "$T/rb" 2>&1; echo $? > "$T/rcb" ) &
wait
wins=0; [[ "$(cat "$T/rca")" == 0 ]] && wins=$((wins + 1)); [[ "$(cat "$T/rcb")" == 0 ]] && wins=$((wins + 1))
eq "claim race: one winner" "$wins" 1
st="$(remote_status item-b)"; case "$st" in "in-progress @devA "*|"in-progress @devB "*) pass "claim race: remote row = '$st'" ;; *) fail "claim race row '$st'" ;; esac
for d in "$A" "$B"; do
  [[ -z "$(git -C "$d" status --porcelain)" ]] && [[ -z "$(git -C "$d" rev-list origin/master..HEAD)" ]] || fail "claim race left $d dirty/ahead"
done

# --- ws_commit_push races ----------------------------------------------------------------------
race() { local d="$1" tag="$2" k; for k in 1 2 3 4; do echo "$tag $k" >> "$d/docs/$tag.md"; (cd "$d" && tools/ws-commit.sh "race $tag $k" "docs/$tag.md") >/dev/null 2>&1 || echo "rc$? $tag $k" >> "$T/racefail"; done; }
: > "$T/racefail"
race "$A" a & race "$B" b & wait
eq "ws_commit_push race: no failures" "$(cat "$T/racefail")" ""
eq "ws_commit_push race: all 8 commits on remote" "$(git -C "$T/ws-remote.git" log --oneline master | grep -c '^[0-9a-f]* race ')" 8
eq "ws_commit_push: linear history (rebase, no merges)" "$(git -C "$T/ws-remote.git" rev-list --merges master | wc -l | tr -d ' ')" 0
# only the given paths are committed
echo "unrelated" > "$A/docs/local-only.md"; echo x >> "$A/docs/a.md"
(cd "$A" && tools/ws-commit.sh "only a" docs/a.md) >/dev/null 2>&1
eq "ws_commit_push commits only given paths" "$(git -C "$T/ws-remote.git" show --name-only --format= master)" "docs/a.md"
rm -f "$A/docs/local-only.md"
# real conflict: same line edited on both devboxes
(cd "$A" && git pull -q --rebase origin master); (cd "$B" && git pull -q --rebase origin master)
echo "from A" > "$A/docs/shared.md"; echo "from B" > "$B/docs/shared.md"
(cd "$A" && tools/ws-commit.sh "A edits shared" docs/shared.md) >/dev/null 2>&1
(cd "$B" && tools/ws-commit.sh "B edits shared" docs/shared.md) > "$T/conf" 2>&1; rc=$?
eq "ws_commit_push conflict exit code" "$rc" 3
chk "conflict message shown" grep -q 'conflict rebasing' "$T/conf"
chk "rebase aborted cleanly" [ ! -d "$B/.git/rebase-merge" ] && chk "no rebase-apply left" [ ! -d "$B/.git/rebase-apply" ]
eq "remote keeps A's line" "$(git -C "$T/ws-remote.git" show master:docs/shared.md)" "from A"
eq "B's commit kept locally" "$(git -C "$B" log -1 --format=%s)" "B edits shared"
git -C "$B" reset -q --hard origin/master; git -C "$B" pull -q --rebase origin master

# --- feat/<id> already pushed by another devbox -----------------------------------------------
bare "$T/qt.git"
gitq clone -q "$T/qt.git" "$T/qtseed" 2>/dev/null; cfg "$T/qtseed"; echo q > "$T/qtseed/f"; git -C "$T/qtseed" add f; git -C "$T/qtseed" commit -qm init; git -C "$T/qtseed" push -q origin HEAD:master
for d in "$A" "$B"; do gitq clone -q "$T/qt.git" "$d/mine/moonlight-qt"; cfg "$d/mine/moonlight-qt"; done
git -C "$A/mine/moonlight-qt" checkout -qb feat/item-d; echo d >> "$A/mine/moonlight-qt/f"; git -C "$A/mine/moonlight-qt" commit -qam d; git -C "$A/mine/moonlight-qt" push -q origin feat/item-d
if inB tools/claim.sh item-d > "$T/fd" 2>&1; then fail "B claimed item-d although A pushed feat/item-d"; else chk "B refused: feat/item-d on origin" grep -q 'pushed by another devbox' "$T/fd"; fi
inA tools/claim.sh item-d >/dev/null 2>&1; eq "A (owner of feat/item-d) claims it" "$(remote_status item-d | cut -d' ' -f1-2)" "in-progress @devA"

# --- merge-feature.sh: origin/vibe moves between build and push -------------------------------
bare "$T/cc.git"
gitq clone -q "$T/cc.git" "$T/ccseed" 2>/dev/null; cfg "$T/ccseed"
echo 1 > "$T/ccseed/base"; git -C "$T/ccseed" add base; git -C "$T/ccseed" commit -qm base
git -C "$T/ccseed" push -q origin HEAD:master HEAD:vibe
git -C "$T/ccseed" checkout -qb feat/item-e; echo e > "$T/ccseed/e"; git -C "$T/ccseed" add e; git -C "$T/ccseed" commit -qm "feature e"; git -C "$T/ccseed" push -q origin feat/item-e
for d in "$A" "$B"; do gitq clone -q -b vibe "$T/cc.git" "$d/mine/moonlight-common-c"; cfg "$d/mine/moonlight-common-c"; done
BCC="$B/mine/moonlight-common-c"
# A's "build": the first time, devbox B pushes to vibe meanwhile; always green.
export RACE_FLAG="$T/raced" BCC
# shellcheck disable=SC2016  # expanded later by bash -c in merge-feature.sh
BUILD_CMD='if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo b > "$BCC/b"; git -C "$BCC" add b; git -C "$BCC" commit -qm "B merged something"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
inA env MERGE_BUILD_CMD="$BUILD_CMD" tools/merge-feature.sh common-c feat/item-e item-e > "$T/mf" 2>&1; rc=$?
eq "merge-feature exit (retry path)" "$rc" 0
chk "merge-feature detected concurrent push" grep -q 'origin/vibe moved' "$T/mf" || cat "$T/mf"
V="$(git -C "$T/cc.git" rev-parse vibe)"
chk "B's vibe commit preserved (no force-push)" git -C "$T/cc.git" merge-base --is-ancestor "$(git -C "$BCC" rev-parse HEAD)" "$V"
chk "feat/item-e merged into origin/vibe" git -C "$T/cc.git" merge-base --is-ancestor "$(git -C "$T/cc.git" rev-parse feat/item-e)" "$V"
eq "vibe tip is a merge of origin/vibe" "$(git -C "$T/cc.git" log -1 --format=%s vibe)" "Merge origin/vibe into vibe (concurrent push)"
eq "backlog item-e done on remote" "$(remote_status item-e)" "done"
# conflicting concurrent change -> stops, no push
git -C "$T/ccseed" checkout -qb feat/item-g origin/vibe 2>/dev/null || { git -C "$T/ccseed" fetch -q; git -C "$T/ccseed" checkout -qb feat/item-g origin/vibe; }
echo g > "$T/ccseed/base"; git -C "$T/ccseed" commit -qam "feature g"; git -C "$T/ccseed" push -q origin feat/item-g
rm -f "$RACE_FLAG"; git -C "$BCC" pull -q --ff-only origin vibe
# shellcheck disable=SC2016
BUILD_CMD2='if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo other > "$BCC/base"; git -C "$BCC" commit -qam "B conflicting"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
before="$(git -C "$T/cc.git" rev-parse vibe)"
inA env MERGE_BUILD_CMD="$BUILD_CMD2" tools/merge-feature.sh common-c feat/item-g > "$T/mf2" 2>&1; rc=$?
chk "merge-feature stops on real conflict (rc=$rc)" grep -q 'conflicts merging origin/vibe' "$T/mf2" || cat "$T/mf2"
eq "origin/vibe untouched by A on conflict" "$(git -C "$T/cc.git" log -1 --format=%s vibe)" "B conflicting"
[[ "$before" != "$(git -C "$T/cc.git" rev-parse vibe)" ]] || fail "test setup: B did not push"

# --- per-devbox sync report ------------------------------------------------------------------
inA tools/sync-refs.sh --no-fetch >/dev/null 2>&1
chk "sync report is per devbox" [ -f "$A/docs/sync-log/$(date +%F)-devA.md" ]

echo
if [[ $FAIL -eq 0 ]]; then echo "multi-devbox: all checks passed"; else echo "multi-devbox: $FAIL failure(s)"; exit 1; fi
