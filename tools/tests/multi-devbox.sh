#!/usr/bin/env bash
# Simulates two machines (clones A and B) on one box against TEMPORARY bare remotes (never
# GitHub): branch-based claims (race, multi-repo rollback, stale takeover, release refusal),
# ws_commit_push races and real conflicts, merge-feature.sh's "origin/vibe moved" retry, and the
# stateless sync report. Uses the tools/ of this checkout (including uncommitted edits).
# Cleans up after itself.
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
not() { ! "$@"; }
eq() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi; }
gitq() { git -c init.defaultBranch=master -c advice.detachedHead=false "$@"; }
cfg() { git -C "$1" config user.name test; git -C "$1" config user.email test@example.invalid; git -C "$1" config commit.gpgsign false; }
bare() { gitq init -q --bare "$1"; git -C "$1" symbolic-ref HEAD refs/heads/master; }
OLD='2026-01-01T00:00:00Z'

# --- remotes: workspace (this tools/ + a fake backlog), qt + common-c forks (master + vibe) ----
bare "$T/ws-remote.git"
gitq init -q "$T/seed"; cfg "$T/seed"
cp -R "$TOOLS" "$T/seed/tools"; mkdir -p "$T/seed/docs"; : > "$T/seed/repos.tsv"
printf '/build/\n/mine/\n/ref-repos/\n/worktrees/\n' > "$T/seed/.gitignore"
{
  echo '| id | repos | source | status | branch | notes |'
  echo '|---|---|---|---|---|---|'
  for i in a b c d e g h; do echo "| item-$i | Qt | test | todo | | note $i |"; done
  echo '| item-m | CC+Qt | test | todo | | multi-repo |'
  for i in r s t; do echo "| item-$i | CC | test | review | | resume $i |"; done
  for i in b1 b2 b3 x1 x2 x3 c1 c2 c3 p1 p2 k1 k2 q1 e1 e2 r1 r2 n1 n2 w1 w2 z1 z2 z3 f1 f2 f3 u1 i1 i2 l1; do echo "| item-$i | CC | test | review | | batch $i |"; done
  echo '| item-f | Qt | test | done | feat/item-f | finished |'
} > "$T/seed/docs/backlog.md"
echo base > "$T/seed/docs/shared.md"
git -C "$T/seed" add -A && git -C "$T/seed" commit -qm seed && git -C "$T/seed" push -q "$T/ws-remote.git" HEAD:master
for repo in qt cc ios; do
  bare "$T/$repo.git"
  gitq clone -q "$T/$repo.git" "$T/${repo}seed" 2>/dev/null; cfg "$T/${repo}seed"
  echo 1 > "$T/${repo}seed/base"; git -C "$T/${repo}seed" add base; git -C "$T/${repo}seed" commit -qm base
  git -C "$T/${repo}seed" push -q origin HEAD:master HEAD:vibe
done
QS="$T/qtseed"; CS="$T/ccseed"
for b in A B; do
  d="$T/devbox$b"; gitq clone -q "$T/ws-remote.git" "$d"; cfg "$d"
  gitq clone -q -b vibe "$T/qt.git" "$d/mine/moonlight-qt"; cfg "$d/mine/moonlight-qt"
  gitq clone -q -b vibe "$T/cc.git" "$d/mine/moonlight-common-c"; cfg "$d/mine/moonlight-common-c"
  gitq clone -q -b vibe "$T/ios.git" "$d/mine/moonlight-ios"; cfg "$d/mine/moonlight-ios"
done
A="$T/devboxA"; B="$T/devboxB"
inA() { (cd "$A" && "$@"); }
inB() { (cd "$B" && "$@"); }
remote_field() { git -C "$T/ws-remote.git" show master:docs/backlog.md | awk -F'|' -v id="$1" -v n="$2" '{ f=$2; gsub(/^ +| +$/, "", f) } f == id { s=$n; gsub(/^ +| +$/, "", s); print s }'; }
rsha() { git -C "$T/$1.git" rev-parse -q --verify "refs/heads/$2"; }
# push_feat <repo> <branch> <date|now>: a commit on top of vibe, pushed as <branch>
push_feat() {
  local s="$T/${1}seed" dt="$3"
  git -C "$s" fetch -q origin; git -C "$s" checkout -q -B "$2" origin/vibe
  echo "$2" > "$s/${2//\//-}.txt"; git -C "$s" add -A
  if [[ "$dt" == now ]]; then git -C "$s" commit -qm "work $2"
  else GIT_AUTHOR_DATE="$dt" GIT_COMMITTER_DATE="$dt" git -C "$s" commit -qm "work $2"; fi
  git -C "$s" push -q -f origin "HEAD:refs/heads/$2"
}

# --- claims ------------------------------------------------------------------------------------
chk "A claims item-a" inA tools/claim.sh item-a >/dev/null 2>&1
eq "claim creates feat/item-a at vibe" "$(rsha qt feat/item-a)" "$(rsha qt vibe)"
eq "row status is plain in-progress" "$(remote_field item-a 5)" in-progress
eq "row branch column set" "$(remote_field item-a 6)" feat/item-a
if inB tools/claim.sh item-a > "$T/o" 2>&1; then fail "B claimed A's item"; else chk "B refused: already claimed" grep -q 'already claimed' "$T/o"; fi
if inB tools/claim.sh item-a --force-takeover >/dev/null 2>&1; then fail "force-takeover of a fresh claim"; else pass "force-takeover refused for a fresh claim"; fi
if inA tools/claim.sh item-f >/dev/null 2>&1; then fail "claimed a done item"; else pass "done item refused"; fi

# simultaneous claim of the same item: exactly one wins
( inA tools/claim.sh item-b > "$T/ra" 2>&1; echo $? > "$T/rca" ) &
( inB tools/claim.sh item-b > "$T/rb" 2>&1; echo $? > "$T/rcb" ) &
wait
wins=0; [[ "$(cat "$T/rca")" == 0 ]] && wins=$((wins + 1)); [[ "$(cat "$T/rcb")" == 0 ]] && wins=$((wins + 1))
eq "claim race: exactly one winner" "$wins" 1
eq "claim race: remote row" "$(remote_field item-b 5) $(remote_field item-b 6)" "in-progress feat/item-b"
for d in "$A" "$B"; do
  [[ -z "$(git -C "$d" status --porcelain)" && -z "$(git -C "$d" rev-list origin/master..HEAD)" ]] || fail "claim race left $d dirty/ahead"
done

# multi-repo item: second repo refuses -> branch created in the first one is rolled back
push_feat qt feat/item-m now
if inA tools/claim.sh item-m > "$T/o" 2>&1; then fail "claimed item-m although Qt feat/item-m exists"; else pass "multi-repo claim refused"; fi
eq "multi-repo: CC branch rolled back" "$(rsha cc feat/item-m)" ""
eq "multi-repo: row untouched" "$(remote_field item-m 5)" todo

# stale claim: feat/item-c with an old commit, never merged
push_feat qt feat/item-c "$OLD"; stale_tip="$(rsha qt feat/item-c)"
if inB tools/claim.sh item-c > "$T/o" 2>&1; then fail "stale claim taken without --force-takeover"; else chk "stale claim needs --force-takeover" grep -q 'stale claim' "$T/o"; fi
chk "B takes over stale item-c" inB tools/claim.sh item-c --force-takeover >/dev/null 2>&1
eq "takeover resets feat/item-c to vibe" "$(rsha qt feat/item-c)" "$(rsha qt vibe)"
eq "takeover keeps the stale work" "$(rsha qt "stale/item-c-$(printf '%.8s' "$stale_tip")")" "$stale_tip"
eq "takeover row" "$(remote_field item-c 5)" in-progress
if inA tools/claim.sh item-c --force-takeover >/dev/null 2>&1; then fail "re-takeover right after a takeover"; else pass "fresh takeover cannot be taken over again"; fi

# merged branch: refused even with --force-takeover
push_feat qt feat/item-h "$OLD"
git -C "$QS" checkout -q -B vibe origin/vibe; git -C "$QS" merge -q --no-ff feat/item-h -m "merge h"; git -C "$QS" push -q origin vibe
if inA tools/claim.sh item-h --force-takeover > "$T/o" 2>&1; then fail "claimed an item whose branch is merged"; else chk "merged branch refused" grep -q "already merged" "$T/o" || cat "$T/o"; fi

# release: refused while the branch has commits beyond origin/vibe; allowed when empty
git -C "$A/mine/moonlight-qt" fetch -q origin; git -C "$A/mine/moonlight-qt" checkout -q -b feat/item-a origin/feat/item-a
echo a > "$A/mine/moonlight-qt/a"; git -C "$A/mine/moonlight-qt" add a; git -C "$A/mine/moonlight-qt" commit -qm a; git -C "$A/mine/moonlight-qt" push -q origin feat/item-a
if inB tools/claim.sh item-a release > "$T/o" 2>&1; then fail "released a branch with commits"; else chk "release refused (commits beyond vibe)" grep -q 'beyond origin/vibe' "$T/o"; fi
chk "feat/item-a still there" [ -n "$(rsha qt feat/item-a)" ]
eq "item-a still in-progress" "$(remote_field item-a 5)" in-progress
chk "release of an empty claim" inA tools/claim.sh item-b release >/dev/null 2>&1
eq "release deletes feat/item-b" "$(rsha qt feat/item-b)" ""
eq "release row" "$(remote_field item-b 5)|$(remote_field item-b 6)" "todo|"
chk "released item can be claimed again" inB tools/claim.sh item-b >/dev/null 2>&1

# claim tokens: same token -> idempotent no-op; no/wrong token -> refused as before
inA tools/claim.sh item-d > "$T/o" 2>&1; rc=$?
eq "token: claim item-d" "$rc" 0
tok="$(sed -n 's/^CLAIM_TOKEN=//p' "$T/o")"
ishex32() { [[ "$1" =~ ^[0-9a-f]{32}$ ]]; }
chk "token: CLAIM_TOKEN=<32 hex> printed" ishex32 "$tok"
eq "token: recorded in the claim commit" "$(git -C "$T/ws-remote.git" log -1 --format=%s master)" "backlog: claim item-d token=$tok"
ws_before="$(git -C "$T/ws-remote.git" rev-parse master)"; feat_before="$(rsha qt feat/item-d)"
inA tools/claim.sh item-d --token "$tok" > "$T/o" 2>&1; rc=$?
eq "token: re-run with the same token succeeds" "$rc" 0
chk "token: re-run says nothing to do" grep -q 'already claimed with this token' "$T/o"
eq "token: re-run prints the same token" "$(sed -n 's/^CLAIM_TOKEN=//p' "$T/o")" "$tok"
eq "token: re-run made no workspace commit" "$(git -C "$T/ws-remote.git" rev-parse master)" "$ws_before"
eq "token: re-run left feat/item-d alone" "$(rsha qt feat/item-d)" "$feat_before"
chk "token: same token works from another clone too (no identity)" inB tools/claim.sh item-d --token="$tok" >/dev/null
if inB tools/claim.sh item-d > "$T/o" 2>&1; then fail "token: claimed without token"; else chk "token: other clone without token refused" grep -q 'already claimed' "$T/o"; fi
if inB tools/claim.sh item-d --token 0123456789abcdef > "$T/o" 2>&1; then fail "token: wrong token accepted"; else chk "token: wrong token refused" grep -q 'already claimed' "$T/o"; fi
if inB tools/claim.sh item-d release --token 0123456789abcdef > "$T/o" 2>&1; then fail "token: release with wrong token"; else chk "token: release with wrong token refused" grep -q 'does not match' "$T/o"; fi
chk "token: feat/item-d survives" [ -n "$(rsha qt feat/item-d)" ]
chk "token: release with the right token" inB tools/claim.sh item-d release --token "$tok" >/dev/null
eq "token: release deleted feat/item-d" "$(rsha qt feat/item-d)" ""
if inA tools/claim.sh item-d --token "$tok" > "$T/o" 2>&1; then
  chk "token: stale token after release = a normal fresh claim" [ "$(sed -n 's/^CLAIM_TOKEN=//p' "$T/o")" != "$tok" ]
else fail "token: re-claim after release"; cat "$T/o"; fi
if inA tools/claim.sh item-d --token zz > /dev/null 2>&1; then fail "token: non-hex token accepted"; else pass "token: non-hex token is a usage error"; fi

# --- ws_commit_push races ----------------------------------------------------------------------
race() { local d="$1" tag="$2" k; for k in 1 2 3 4; do echo "$tag $k" >> "$d/docs/$tag.md"; (cd "$d" && tools/ws-commit.sh "race $tag $k" "docs/$tag.md") >/dev/null 2>&1 || echo "rc$? $tag $k" >> "$T/racefail"; done; }
: > "$T/racefail"
race "$A" a & race "$B" b & wait
eq "ws_commit_push race: no failures" "$(cat "$T/racefail")" ""
eq "ws_commit_push race: all 8 commits on remote" "$(git -C "$T/ws-remote.git" log --oneline master | grep -c '^[0-9a-f]* race ')" 8
eq "ws_commit_push: linear history (rebase, no merges)" "$(git -C "$T/ws-remote.git" rev-list --merges master | wc -l | tr -d ' ')" 0
echo "unrelated" > "$A/docs/local-only.md"; echo x >> "$A/docs/a.md"
(cd "$A" && tools/ws-commit.sh "only a" docs/a.md) >/dev/null 2>&1
eq "ws_commit_push commits only given paths" "$(git -C "$T/ws-remote.git" show --name-only --format= master)" "docs/a.md"
rm -f "$A/docs/local-only.md"
# real conflict: same line edited in both clones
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

# --- merge-feature.sh: origin/vibe moves between build and push -------------------------------
push_feat cc feat/item-e now
BCC="$B/mine/moonlight-common-c"; git -C "$BCC" checkout -q vibe; git -C "$BCC" pull -q --ff-only origin vibe
export RACE_FLAG="$T/raced" BCC
# A's "build": the first time, B pushes to vibe meanwhile; always green.
# shellcheck disable=SC2016  # expanded later by bash -c in merge-feature.sh
BUILD_CMD='if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo b > "$BCC/b"; git -C "$BCC" add b; git -C "$BCC" commit -qm "B merged something"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
inA env MERGE_BUILD_CMD="$BUILD_CMD" tools/merge-feature.sh common-c feat/item-e item-e > "$T/mf" 2>&1; rc=$?
eq "merge-feature exit (retry path)" "$rc" 0
chk "merge-feature detected concurrent push" grep -q 'origin/vibe moved' "$T/mf" || cat "$T/mf"
V="$(rsha cc vibe)"
chk "B's vibe commit preserved (no force-push)" git -C "$T/cc.git" merge-base --is-ancestor "$(git -C "$BCC" rev-parse HEAD)" "$V"
chk "feat/item-e merged into origin/vibe" git -C "$T/cc.git" merge-base --is-ancestor "$(rsha cc feat/item-e)" "$V"
eq "vibe tip is a merge of origin/vibe" "$(git -C "$T/cc.git" log -1 --format=%s vibe)" "Merge origin/vibe into vibe (concurrent push)"
eq "backlog item-e done on remote" "$(remote_field item-e 5)" "done"
# conflicting concurrent change -> stops, no push
push_feat cc feat/item-g now
echo g > "$CS/base"; git -C "$CS" commit -qam "feature g"; git -C "$CS" push -q origin feat/item-g
rm -f "$RACE_FLAG"; git -C "$BCC" pull -q --ff-only origin vibe
# shellcheck disable=SC2016
BUILD_CMD2='if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo other > "$BCC/base"; git -C "$BCC" commit -qam "B conflicting"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
before="$(rsha cc vibe)"
inA env MERGE_BUILD_CMD="$BUILD_CMD2" tools/merge-feature.sh common-c feat/item-g > "$T/mf2" 2>&1; rc=$?
chk "merge-feature stops on real conflict (rc=$rc)" grep -q 'conflicts merging origin/vibe' "$T/mf2" || cat "$T/mf2"
eq "origin/vibe untouched by A on conflict" "$(git -C "$T/cc.git" log -1 --format=%s vibe)" "B conflicting"
[[ "$before" != "$(rsha cc vibe)" ]] || fail "test setup: B did not push"

# --- merge-feature.sh re-run safety: interrupted merge, failed build -> resume, no-op re-run -----
ACC="$A/mine/moonlight-common-c"
push_feat cc feat/item-r now; tip_r="$(rsha cc feat/item-r)"
# A still has the conflicted merge from the test above in progress
inA env MERGE_BUILD_CMD='echo "RESULT : OK"' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "merge-feature refuses while a merge is in progress" "$rc" 1
chk "in-progress refusal has a fix hint" grep -q 'merge is in progress.*then re-run' "$T/mf"
git -C "$ACC" merge --abort; git -C "$ACC" reset -q --hard origin/vibe
v0="$(rsha cc vibe)"
inA env MERGE_BUILD_CMD='echo "RESULT : FAILED"; exit 1' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "resume: failing build exits 1" "$rc" 1
eq "resume: failing build pushed nothing" "$(rsha cc vibe)" "$v0"
eq "resume: local vibe holds the merge" "$(git -C "$ACC" rev-parse vibe^2)" "$tip_r"
inA env MERGE_BUILD_CMD='echo "RESULT : OK"; exit 7' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "resume: non-zero exit after OK blocks the push" "$rc" 1
chk "resume: build exit code reported" grep -q 'build exited 7' "$T/mf"
eq "resume: failed packaging pushed nothing" "$(rsha cc vibe)" "$v0"
# Inject a checkout failure without changing the merge that the next run resumes.
mkdir "$T/no-submodules"
cat > "$T/no-submodules/git" <<'EOF'
#!/bin/sh
case " $* " in *" submodule update "*) exit 8 ;; esac
exec "$REAL_GIT" "$@"
EOF
chmod +x "$T/no-submodules/git"
inA env REAL_GIT="$(command -v git)" PATH="$T/no-submodules:$PATH" BUILT="$T/built" \
  MERGE_BUILD_CMD='touch "$BUILT"; echo "RESULT : OK"' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "resume: submodule checkout failure blocks the push" "$rc" 1
chk "resume: checkout failure reported" grep -q 'submodule update failed' "$T/mf"
chk "resume: build never ran with stale submodules" not test -e "$T/built"
eq "resume: missing submodule pushed nothing" "$(rsha cc vibe)" "$v0"
inA env MERGE_BUILD_CMD='echo "RESULT : OK"' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "resume: re-run after fixing the build exits 0" "$rc" 0
chk "resume: skipped the merge" grep -q 'resuming: local vibe already has the merge' "$T/mf" || cat "$T/mf"
eq "resume: exactly one merge of feat/item-r on vibe" "$(git -C "$T/cc.git" log --first-parent --format='%P' "$v0..vibe" | grep -c " $tip_r\$")" 1
eq "resume: origin/vibe = merge on top of the old vibe" "$(git -C "$T/cc.git" rev-parse vibe^1)" "$v0"
eq "resume: backlog item-r done" "$(remote_field item-r 5)" "done"
v1="$(rsha cc vibe)"; ws1="$(git -C "$T/ws-remote.git" rev-parse master)"
inA env MERGE_BUILD_CMD='echo "BUILD MUST NOT RUN"; exit 1' tools/merge-feature.sh common-c feat/item-r item-r > "$T/mf" 2>&1; rc=$?
eq "no-op re-run after success exits 0" "$rc" 0
chk "no-op re-run says already merged" grep -q 'already merged' "$T/mf"
eq "no-op re-run pushed nothing" "$(rsha cc vibe)" "$v1"
eq "no-op re-run made no workspace commit" "$(git -C "$T/ws-remote.git" rev-parse master)" "$ws1"
# killed (SIGKILL) during the build -> re-run resumes
push_feat cc feat/item-s now; tip_s="$(rsha cc feat/item-s)"
export KPID="$T/kpid" KSTART="$T/kstart"
# shellcheck disable=SC2016  # expanded by bash -c in merge-feature.sh
inA env MERGE_BUILD_CMD='echo $PPID > "$KPID"; touch "$KSTART"; exec sleep 60' tools/merge-feature.sh common-c feat/item-s item-s > "$T/mf" 2>&1 &
bg=$!
for _ in $(seq 1 100); do [[ -e "$KSTART" ]] && break; sleep 0.1; done
chk "kill: build started" [ -e "$KSTART" ]
pkill -KILL -P "$(cat "$KPID")" 2>/dev/null; kill -KILL "$(cat "$KPID")" 2>/dev/null  # children first (no orphans)
wait "$bg" 2>/dev/null
eq "kill: nothing pushed" "$(rsha cc vibe)" "$v1"
inA env MERGE_BUILD_CMD='echo "RESULT : OK"' tools/merge-feature.sh common-c feat/item-s item-s > "$T/mf" 2>&1; rc=$?
eq "kill: re-run resumes and exits 0" "$rc" 0
chk "kill: re-run skipped the merge" grep -q 'resuming' "$T/mf"
chk "kill: feat/item-s merged" git -C "$T/cc.git" merge-base --is-ancestor "$tip_s" vibe
# local vibe ahead by something else -> refused with a fix hint
push_feat cc feat/item-t now
git -C "$ACC" checkout -q vibe; git -C "$ACC" reset -q --hard origin/vibe
echo stray > "$ACC/stray"; git -C "$ACC" add stray; git -C "$ACC" commit -qm "stray local commit"
inA env MERGE_BUILD_CMD='echo "RESULT : OK"' tools/merge-feature.sh common-c feat/item-t item-t > "$T/mf" 2>&1; rc=$?
eq "foreign local commit: refused" "$rc" 1
chk "foreign local commit: fix hint" grep -q 'reset --hard origin/vibe' "$T/mf"
git -C "$ACC" reset -q --hard origin/vibe

# --- merge-feature.sh --batch: one gate for several branches, fallback, conflicts, retry, resume --
export GATES="$T/gates"
# shellcheck disable=SC2016  # expanded by bash -c in merge-feature.sh
OKB='echo x >> "$GATES"; echo "RESULT : OK"'
fp_merges() { git -C "$T/cc.git" log --first-parent --format='%s' "$1..vibe"; }
git -C "$ACC" checkout -q vibe; git -C "$ACC" reset -q --hard origin/vibe
for b in b1 b2 b3; do push_feat cc "feat/item-$b" now; done
v0="$(rsha cc vibe)"; : > "$GATES"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-b1:item-b1 feat/item-b2:item-b2 feat/item-b3:item-b3 > "$T/mf" 2>&1; rc=$?
eq "batch: exit 0" "$rc" 0
eq "batch: gates ran once" "$(wc -l < "$GATES" | tr -d ' ')" 1
eq "batch: one merge commit per branch, in order" "$(fp_merges "$v0" | tr '\n' ' ')" "Merge feat/item-b3 Merge feat/item-b2 Merge feat/item-b1 "
for b in b1 b2 b3; do eq "batch: backlog item-$b done" "$(remote_field "item-$b" 5)" "done"; done
eq "batch: local vibe = origin/vibe" "$(git -C "$ACC" rev-parse vibe)" "$(rsha cc vibe)"
v1="$(rsha cc vibe)"; : > "$GATES"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-b1:item-b1 feat/item-b2:item-b2 > "$T/mf" 2>&1; rc=$?
eq "batch: re-run after success exits 0" "$rc" 0
chk "batch: re-run says already merged" grep -q 'already merged: origin/feat/item-b2' "$T/mf"
eq "batch: re-run ran no gate" "$(wc -l < "$GATES" | tr -d ' ')" 0
eq "batch: re-run pushed nothing" "$(rsha cc vibe)" "$v1"
# fallback: the batch fails because of x2 only -> one by one: x1 and x3 land, x2 does not
for b in x1 x2 x3; do push_feat cc "feat/item-$b" now; done
: > "$GATES"
# shellcheck disable=SC2016
FAILX2='echo x >> "$GATES"; if [ -e "$1/feat-item-x2.txt" ]; then echo "RESULT : FAILED"; exit 1; fi; echo "RESULT : OK"'
inA env MERGE_BUILD_CMD="$FAILX2" tools/merge-feature.sh common-c --batch feat/item-x1:item-x1 feat/item-x2:item-x2 feat/item-x3:item-x3 > "$T/mf" 2>&1; rc=$?
eq "batch fallback: exit 1 (one branch failed)" "$rc" 1
chk "batch fallback: announced" grep -q 'falling back to one branch at a time' "$T/mf"
eq "batch fallback: gates ran 1 + 3 times" "$(wc -l < "$GATES" | tr -d ' ')" 4
eq "batch fallback: x1 and x3 landed, each its own merge" "$(fp_merges "$v1" | tr '\n' ' ')" "Merge feat/item-x3 Merge feat/item-x1 "
chk "batch fallback: x2 not on origin/vibe" not git -C "$T/cc.git" merge-base --is-ancestor "$(rsha cc feat/item-x2)" vibe
eq "batch fallback: rows x1/x2/x3" "$(remote_field item-x1 5) $(remote_field item-x2 5) $(remote_field item-x3 5)" "done review done"
chk "batch fallback: summary names the culprit" grep -q 'NOT LANDED: *feat/item-x2' "$T/mf"
eq "batch fallback: local vibe clean = origin/vibe" "$(git -C "$ACC" rev-parse vibe)" "$(rsha cc vibe)"
eq "batch fallback: no merge in progress" "$(git_inprogress "$ACC")" ""
# conflict: c2 changes the same file as c1 -> c2 left out (aborted), c1 + c3 land with one gate
cfeat() {  # BRANCH CONTENT: a commit writing CONTENT to the file "conflict"
  git -C "$CS" fetch -q origin; git -C "$CS" checkout -q -B "$1" origin/vibe
  echo "$2" > "$CS/conflict"; git -C "$CS" add conflict; git -C "$CS" commit -qm "$1"; git -C "$CS" push -q -f origin "HEAD:refs/heads/$1"
}
cfeat feat/item-c1 one; cfeat feat/item-c2 two; push_feat cc feat/item-c3 now
v2="$(rsha cc vibe)"; : > "$GATES"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-c1:item-c1 feat/item-c2:item-c2 feat/item-c3:item-c3 > "$T/mf" 2>&1; rc=$?
eq "batch conflict: exit 1" "$rc" 1
chk "batch conflict: reported" grep -q 'feat/item-c2 conflicts with vibe or an earlier branch' "$T/mf"
eq "batch conflict: no merge left in progress" "$(git_inprogress "$ACC")" ""
eq "batch conflict: gates ran once" "$(wc -l < "$GATES" | tr -d ' ')" 1
eq "batch conflict: c1 and c3 landed" "$(fp_merges "$v2" | tr '\n' ' ')" "Merge feat/item-c3 Merge feat/item-c1 "
eq "batch conflict: rows c1/c2/c3" "$(remote_field item-c1 5) $(remote_field item-c2 5) $(remote_field item-c3 5)" "done review done"
chk "batch conflict: hint to merge it alone" grep -q 'merge it alone: tools/merge-feature.sh common-c feat/item-c2 item-c2' "$T/mf"
# rejected push: B pushes to vibe during A's batch gate -> merge origin/vibe, gate again, push
for b in p1 p2; do push_feat cc "feat/item-$b" now; done
rm -f "$RACE_FLAG"; git -C "$BCC" checkout -q vibe; git -C "$BCC" pull -q --ff-only origin vibe; : > "$GATES"
# shellcheck disable=SC2016
RACEB='echo x >> "$GATES"; if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo p > "$BCC/bp"; git -C "$BCC" add bp; git -C "$BCC" commit -qm "B pushed during the batch"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
inA env MERGE_BUILD_CMD="$RACEB" tools/merge-feature.sh common-c --batch feat/item-p1:item-p1 feat/item-p2:item-p2 > "$T/mf" 2>&1; rc=$?
eq "batch retry: exit 0" "$rc" 0
chk "batch retry: origin/vibe moved detected" grep -q 'origin/vibe moved' "$T/mf"
eq "batch retry: gates ran twice (no fallback)" "$(wc -l < "$GATES" | tr -d ' ')" 2
chk "batch retry: B's commit kept" git -C "$T/cc.git" merge-base --is-ancestor "$(git -C "$BCC" rev-parse HEAD)" vibe
for b in p1 p2; do chk "batch retry: item-$b merged" git -C "$T/cc.git" merge-base --is-ancestor "$(rsha cc "feat/item-$b")" vibe; done
eq "batch retry: rows" "$(remote_field item-p1 5) $(remote_field item-p2 5)" "done done"
# interrupted (SIGKILL during the batch gate) -> re-run resumes with the batch's merges, gate once
for b in k1 k2; do push_feat cc "feat/item-$b" now; done
v3="$(rsha cc vibe)"; rm -f "$KSTART" "$KPID"
# shellcheck disable=SC2016
inA env MERGE_BUILD_CMD='echo $PPID > "$KPID"; touch "$KSTART"; exec sleep 60' tools/merge-feature.sh common-c --batch feat/item-k1:item-k1 feat/item-k2:item-k2 > "$T/mf" 2>&1 &
bg=$!
for _ in $(seq 1 100); do [[ -e "$KSTART" ]] && break; sleep 0.1; done
chk "batch kill: gate started" [ -e "$KSTART" ]
pkill -KILL -P "$(cat "$KPID")" 2>/dev/null; kill -KILL "$(cat "$KPID")" 2>/dev/null
wait "$bg" 2>/dev/null
eq "batch kill: nothing pushed" "$(rsha cc vibe)" "$v3"
: > "$GATES"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-k1:item-k1 feat/item-k2:item-k2 > "$T/mf" 2>&1; rc=$?
eq "batch kill: re-run exits 0" "$rc" 0
chk "batch kill: re-run resumed" grep -q 'resuming: local vibe already has merges of this batch' "$T/mf"
eq "batch kill: gates ran once" "$(wc -l < "$GATES" | tr -d ' ')" 1
eq "batch kill: exactly one merge per branch" "$(fp_merges "$v3" | tr '\n' ' ')" "Merge feat/item-k2 Merge feat/item-k1 "
# a moved branch after an interrupted batch: refused with the fix hint (stale merge)
push_feat cc feat/item-q1 now
inA env MERGE_BUILD_CMD='echo "RESULT : FAILED"; exit 1' tools/merge-feature.sh common-c --batch feat/item-q1:item-q1 > "$T/mf" 2>&1; rc=$?
eq "batch of one, failing gate: exit 1, local merge kept" "$rc $(git -C "$ACC" rev-parse vibe^2)" "1 $(rsha cc feat/item-q1)"
echo more >> "$CS/feat-item-q1.txt"; git -C "$CS" commit -qam "q1 more"; git -C "$CS" push -q origin feat/item-q1
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-q1:item-q1 > "$T/mf" 2>&1; rc=$?
eq "batch: moved branch after a kept merge is refused" "$rc" 1
chk "batch: refusal has the reset hint" grep -q 'reset --hard origin/vibe' "$T/mf"
git -C "$ACC" reset -q --hard origin/vibe
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-q1:item-q1 > "$T/mf" 2>&1; rc=$?
eq "batch: after the reset it lands" "$rc $(remote_field item-q1 5)" "0 done"
if inA tools/merge-feature.sh common-c --batch feat/nope > "$T/mf" 2>&1; then fail "batch: missing branch accepted"; else chk "batch: missing branch refused" grep -q 'no origin/feat/nope' "$T/mf"; fi
# the e2e step of the gate: --skip-proven always, --client for client merges, E2E=0 still skips
push_feat qt feat/e2e-args now
# shellcheck disable=SC2016
inA env E2E=1 E2EARGS="$T/e2eargs" MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD='echo "$*" > "$E2EARGS"; echo "== skip reconnect @ sunshine: already passed for common-c abc"; echo "SKIP  sunshine  reconnect  (0s) already passed for common-c abc"' tools/merge-feature.sh qt --batch feat/e2e-args > "$T/mf" 2>&1; rc=$?
eq "e2e step: qt batch merges" "$rc" 0
chk "e2e step: count each cached result once" grep -Fq '>> e2e: 1 protocol test(s) skipped' "$T/mf"
chk "e2e step: --skip-proven --client qt" grep -q -- '--skip-proven --client qt' "$T/e2eargs"
chk "e2e step: merge-feature prints the gate's step" grep -q '>> e2e: E2E_ANDROID=0 E2E_WINVM=0 tools/e2e/run.sh' "$T/mf"
# E2E=0 in a batch: the e2e step is not run
push_feat cc feat/item-e1 now; rm -f "$T/e2eargs"
inA env E2E=0 E2EARGS="$T/e2eargs" MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD='echo "$*" > "$E2EARGS"' tools/merge-feature.sh common-c --batch feat/item-e1:item-e1 > "$T/mf" 2>&1; rc=$?
eq "E2E=0 batch: lands" "$rc" 0
chk "E2E=0 batch: says skipped" grep -q '>> E2E=0: end-to-end tests skipped' "$T/mf"
chk "E2E=0 batch: run.sh not called" not test -e "$T/e2eargs"
# an e2e failure in a batch is re-run once on the same build before any fallback
for b in e2 r1; do push_feat cc "feat/item-$b" now; done
export E2EFLAG="$T/e2eflag"; rm -f "$E2EFLAG"; : > "$GATES"
# shellcheck disable=SC2016
FLAKY='if [ -e "$E2EFLAG" ]; then echo "PASS"; else touch "$E2EFLAG"; echo "FAIL flake"; exit 1; fi'
inA env E2E=1 MERGE_BUILD_CMD="$OKB" E2E_RUN_CMD="$FLAKY" tools/merge-feature.sh common-c --batch feat/item-e2:item-e2 feat/item-r1:item-r1 > "$T/mf" 2>&1; rc=$?
eq "e2e flake: batch lands after one e2e re-run" "$rc" 0
chk "e2e flake: re-run announced" grep -q 'running it once more on the same build' "$T/mf"
eq "e2e flake: one build, no fallback" "$(wc -l < "$GATES" | tr -d ' ')" 1
# e2e fails twice -> fallback, summary names the step
for b in r2 n1; do push_feat cc "feat/item-$b" now; done; : > "$GATES"
inA env E2E=1 MERGE_BUILD_CMD="$OKB" E2E_RUN_CMD='exit 1' tools/merge-feature.sh common-c --batch feat/item-r2:item-r2 feat/item-n1:item-n1 > "$T/mf" 2>&1; rc=$?
eq "e2e broken: exit 1" "$rc" 1
chk "e2e broken: fallback names the step" grep -q "batch gates failed in step 'e2e'" "$T/mf"
eq "e2e broken: nothing landed" "$(remote_field item-r2 5) $(remote_field item-n1 5)" "review review"
eq "e2e broken: local vibe = origin/vibe" "$(git -C "$ACC" rev-parse vibe)" "$(rsha cc vibe)"
# two gates on one machine (shared lock dir): their e2e steps never overlap, the second one waits
push_feat cc feat/item-z1 now; push_feat qt feat/item-u1 now
export WS_LOCK_DIR="$T/locks" E2ESPANS="$T/e2espans"; : > "$E2ESPANS"
# shellcheck disable=SC2016
SPAN='echo "$(date +%s) start" >> "$E2ESPANS"; sleep 3; echo "$(date +%s) end" >> "$E2ESPANS"'
inA env E2E=1 MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD="$SPAN" tools/merge-feature.sh common-c feat/item-z1 item-z1 > "$T/mfA" 2>&1 &
pidA=$!; sleep 1
inB env E2E=1 MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD="$SPAN" tools/merge-feature.sh qt feat/item-u1 item-u1 > "$T/mfB" 2>&1; rcB=$?
wait "$pidA"; rcA=$?
eq "gate lock: both gates land" "$rcA $rcB" "0 0"
eq "gate lock: e2e steps one after the other" "$(awk '{print $2}' "$E2ESPANS" | tr '\n' ' ')" "start end start end "
chk "gate lock: the second gate says it waits" grep -q 'waiting for another e2e-gate on this machine: pid [0-9]*, merge gate common-c (feat/item-z1)' "$T/mfB"
chk "gate lock: released" not test -L "$T/locks/e2e-gate"
# a dead holder's lock is taken over (the pid of a process that has ended)
ln -s "$(sh -c 'echo $$')|Thu Jan  1 00:00:00 2026" "$T/locks/e2e-gate"
push_feat cc feat/item-f3 now
inA env E2E=1 MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD='true' tools/merge-feature.sh common-c feat/item-f3 item-f3 > "$T/mf" 2>&1; rc=$?
eq "gate lock: stale lock taken over, gate lands" "$rc" 0
chk "gate lock: takeover announced" grep -q 'e2e-gate lock: holder pid [0-9]* is gone; taking it over' "$T/mf"
# a live holder (another process) is waited for, then given up on; the same process re-enters
sleep 30 & hp=$!
ln -s "$hp|$(ps -o lstart= -p "$hp" | tr -s ' ')" "$T/locks/xlock"
( . "$TOOLS/lib/common.sh"; machine_lock xlock 2 ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: live holder -> gives up after max wait" "$rc" 1
chk "machine_lock: live holder -> says who holds it" grep -q "waiting for another xlock on this machine: pid $hp" "$T/ml"
kill "$hp" 2>/dev/null; wait "$hp" 2>/dev/null; rm -f "$T/locks/xlock"
( . "$TOOLS/lib/common.sh"; machine_lock xlock 2 && machine_lock xlock 2 && machine_unlock xlock ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: re-entrant for its holder, released" "$rc $(test -L "$T/locks/xlock" && echo held || echo free)" "0 free"
# an unusable lock dir fails at once (no spinning, no endless takeover)
mkdir -p "$T/rolocks"; chmod 555 "$T/rolocks"
t0=$(date +%s); ( WS_LOCK_DIR="$T/rolocks"; . "$TOOLS/lib/common.sh"; machine_lock xlock 30 ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: unwritable dir -> rc 2" "$rc" 2
chk "machine_lock: unwritable dir fails fast" test $(( $(date +%s) - t0 )) -le 2
chk "machine_lock: unwritable dir says so" grep -q 'cannot create' "$T/ml"
# the lock dir: created mode 700; refused if it is a symlink (or not ours); nothing written beside the link
( WS_LOCK_DIR="$T/newlocks"; . "$TOOLS/lib/common.sh"; machine_lock xlock 2 && ls -A "$T/newlocks" > "$T/mlls" && machine_unlock xlock ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: new dir -> held, only the link in it" "$rc $(cat "$T/mlls")" "0 xlock"
eq "machine_lock: new dir is mode 700" "$(ls -ld "$T/newlocks" | cut -c1-10)" "drwx------"
ln -s "$T/newlocks" "$T/linklocks"
( WS_LOCK_DIR="$T/linklocks"; . "$TOOLS/lib/common.sh"; machine_lock xlock 2 ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: symlinked lock dir -> rc 2" "$rc" 2
chk "machine_lock: symlinked lock dir says so" grep -q 'not a directory owned by' "$T/ml"
# a real directory at the lock path is not a lock anyone holds
mkdir "$T/newlocks/xlock"
( WS_LOCK_DIR="$T/newlocks"; . "$TOOLS/lib/common.sh"; machine_lock xlock 2 ) > "$T/ml" 2>&1; rc=$?
eq "machine_lock: directory at the lock path -> rc 2" "$rc $(ls -A "$T/newlocks/xlock" | wc -l | tr -d ' ')" "2 0"
chk "machine_lock: directory at the lock path says so" grep -q 'is not a lock symlink' "$T/ml"
push_feat cc feat/item-l1 now
WS_LOCK_DIR="$T/rolocks" inA env E2E=1 MERGE_BUILD_CMD='echo "RESULT : OK"' E2E_RUN_CMD='true' tools/merge-feature.sh common-c feat/item-l1 item-l1 > "$T/mf" 2>&1; rc=$?
eq "gate lock: unusable lock dir -> the gate still lands" "$rc" 0
chk "gate lock: unusable lock dir -> warning" grep -q 'running without the gate lock (lock dir unusable' "$T/mf"
chmod 755 "$T/rolocks"
unset WS_LOCK_DIR
# push rejected without origin/vibe moving (rc 2): no fallback, merges kept, re-run resumes
printf '#!/bin/sh\n[ -e "%s" ] && { echo "denied by test hook" >&2; exit 1; }\nexit 0\n' "$T/deny" > "$T/cc.git/hooks/pre-receive"; chmod +x "$T/cc.git/hooks/pre-receive"
touch "$T/deny"; : > "$GATES"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-r2:item-r2 feat/item-n1:item-n1 > "$T/mf" 2>&1; rc=$?
eq "rc2 batch: exit 1" "$rc" 1
chk "rc2 batch: says the push failed" grep -q 'push of vibe failed and origin/vibe did not move' "$T/mf"
eq "rc2 batch: no fallback (one gate)" "$(wc -l < "$GATES" | tr -d ' ')" 1
chk "rc2 batch: merges kept locally" git -C "$ACC" merge-base --is-ancestor "$(rsha cc feat/item-n1)" vibe
rm -f "$T/deny"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-r2:item-r2 feat/item-n1:item-n1 > "$T/mf" 2>&1; rc=$?
eq "rc2 batch: re-run resumes and lands" "$rc $(remote_field item-r2 5) $(remote_field item-n1 5)" "0 done done"
chk "rc2 batch: re-run said resuming" grep -q 'resuming: local vibe already has merges of this batch' "$T/mf"
# conflict merging origin/vibe (rc 3) in a batch: aborted, nothing in progress, nothing pushed
cfeat feat/item-n2 n2; rm -f "$RACE_FLAG"; git -C "$BCC" pull -q --ff-only origin vibe
# shellcheck disable=SC2016
RACEC='if [ ! -e "$RACE_FLAG" ]; then touch "$RACE_FLAG"; echo other > "$BCC/conflict"; git -C "$BCC" add conflict; git -C "$BCC" commit -qm "B conflicting batch"; git -C "$BCC" push -q origin vibe; fi; echo "RESULT : OK"'
inA env MERGE_BUILD_CMD="$RACEC" tools/merge-feature.sh common-c --batch feat/item-n2:item-n2 > "$T/mf" 2>&1; rc=$?
eq "rc3 batch: exit 1" "$rc" 1
chk "rc3 batch: conflict reported, merge aborted" grep -q 'merge aborted, local vibe keeps the batch' "$T/mf"
eq "rc3 batch: no merge in progress" "$(git_inprogress "$ACC")" ""
eq "rc3 batch: origin/vibe is B's" "$(git -C "$T/cc.git" log -1 --format=%s vibe)" "B conflicting batch"
git -C "$ACC" reset -q --hard origin/vibe
# interrupted during the fallback: the re-run lands the rest (landed ones count as already merged)
for b in w1 w2; do push_feat cc "feat/item-$b" now; done
rm -f "$KSTART" "$KPID"; export KW1="$T/kw1"; rm -f "$KW1"
# shellcheck disable=SC2016
FB='echo x >> "$GATES"; n=$(wc -l < "$GATES")
if [ "$n" -eq 1 ]; then echo "RESULT : FAILED"; exit 1; fi
if [ "$n" -eq 3 ] && [ ! -e "$KW1" ]; then touch "$KW1"; echo $PPID > "$KPID"; touch "$KSTART"; exec sleep 60; fi; echo "RESULT : OK"'
: > "$GATES"
inA env MERGE_BUILD_CMD="$FB" tools/merge-feature.sh common-c --batch feat/item-w1:item-w1 feat/item-w2:item-w2 > "$T/mf" 2>&1 &
bg=$!
for _ in $(seq 1 150); do [[ -e "$KSTART" ]] && break; sleep 0.1; done
chk "fallback kill: killed in the 2nd one-by-one gate" [ -e "$KSTART" ]
pkill -KILL -P "$(cat "$KPID")" 2>/dev/null; kill -KILL "$(cat "$KPID")" 2>/dev/null; wait "$bg" 2>/dev/null
chk "fallback kill: w1 already landed" git -C "$T/cc.git" merge-base --is-ancestor "$(rsha cc feat/item-w1)" vibe
inA env MERGE_BUILD_CMD="$FB" tools/merge-feature.sh common-c --batch feat/item-w1:item-w1 feat/item-w2:item-w2 > "$T/mf" 2>&1; rc=$?
eq "fallback kill: re-run exits 0" "$rc" 0
chk "fallback kill: re-run sees w1 merged" grep -q 'already merged: origin/feat/item-w1' "$T/mf"
eq "fallback kill: rows" "$(remote_field item-w1 5) $(remote_field item-w2 5)" "done done"
# mixes: already merged + the same branch twice + a new one
push_feat cc feat/item-z2 now
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-w1:item-w1 feat/item-z2:item-z2 feat/item-z2:item-z2 > "$T/mf" 2>&1; rc=$?
eq "mix: exit 0" "$rc" 0
eq "mix: z2 merged exactly once" "$(git -C "$T/cc.git" log --first-parent --format=%s vibe | grep -c '^Merge feat/item-z2$')" 1
eq "mix: z2 row done" "$(remote_field item-z2 5)" "done"
# uncommitted changes in the clone: a batch refuses to start
push_feat cc feat/item-z3 now; echo dirty >> "$ACC/base"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch feat/item-z3:item-z3 > "$T/mf" 2>&1; rc=$?
eq "dirty clone: batch refused" "$rc" 1
chk "dirty clone: message" grep -q 'has uncommitted changes' "$T/mf"
git -C "$ACC" checkout -q -- base
# expected tip (@sha): mismatch refused (batch + single), match merges that tip
push_feat cc feat/item-f1 now; f1="$(rsha cc feat/item-f1)"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch "feat/item-f1:item-f1@0000000" > "$T/mf" 2>&1; rc=$?
eq "@sha batch: mismatch refused" "$rc" 1
chk "@sha batch: message" grep -q 'moved after review' "$T/mf"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c "feat/item-f1@0000000" item-f1 > "$T/mf" 2>&1; rc=$?
eq "@sha single: mismatch refused" "$rc" 1
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c --batch "feat/item-f1:item-f1@${f1:0:10}" > "$T/mf" 2>&1; rc=$?
eq "@sha batch: match lands" "$rc $(remote_field item-f1 5)" "0 done"
push_feat cc feat/item-f2 now; f2="$(rsha cc feat/item-f2)"
inA env MERGE_BUILD_CMD="$OKB" tools/merge-feature.sh common-c "feat/item-f2@$f2" item-f2 > "$T/mf" 2>&1; rc=$?
eq "@sha single: match lands" "$rc $(remote_field item-f2 5)" "0 done"
# iOS (Linux: CI gate per branch): branch 2's check dies without a RESULT line -> the gate fails
if [[ "$(uname -s)" != Darwin ]]; then
  push_ios() { local s="$T/iosseed"; git -C "$s" fetch -q origin; git -C "$s" checkout -q -B "$1" origin/vibe; echo "$1" > "$s/${1//\//-}.txt"; git -C "$s" add -A; git -C "$s" commit -qm "$1"; git -C "$s" push -q -f origin "HEAD:refs/heads/$1"; }
  push_ios feat/item-i1; push_ios feat/item-i2; vi="$(rsha ios vibe)"
  # shellcheck disable=SC2016
  IOSCI='if [ "$2" = feat/item-i1 ]; then echo "RESULT : OK"; else echo "crashed before any verdict"; exit 3; fi'
  inA env IOS_CI_CMD="$IOSCI" tools/merge-feature.sh ios --batch feat/item-i1:item-i1 feat/item-i2:item-i2 > "$T/mf" 2>&1; rc=$?
  eq "ios CI: a dying 2nd check fails the gate" "$rc" 1
  chk "ios CI: i1 lands alone in the fallback" git -C "$T/ios.git" merge-base --is-ancestor "$(rsha ios feat/item-i1)" vibe
  chk "ios CI: i2 not landed" not git -C "$T/ios.git" merge-base --is-ancestor "$(rsha ios feat/item-i2)" vibe
  chk "ios CI: i2 named" grep -q 'NOT LANDED: *feat/item-i2' "$T/mf"
  [[ "$vi" != "$(rsha ios vibe)" ]] || fail "ios CI: setup"
fi

# --- merge-feature.sh qt Windows gate: judged on its own output + exit, not the Linux RESULT ----
push_feat qt feat/win-w now; tip_w="$(rsha qt feat/win-w)"; vq="$(rsha qt vibe)"
wmerge() { inA env WIN=1 MERGE_BUILD_CMD='echo "RESULT : OK"' WIN_BUILD_CMD="$1" tools/merge-feature.sh qt "${2:-feat/win-w}" > "$T/mf" 2>&1; }
wmerge 'echo "starting"; exit 3'; rc=$?
eq "win gate: Windows build dying early (no RESULT) fails" "$rc" 1
eq "win gate: early death pushed nothing" "$(rsha qt vibe)" "$vq"
wmerge 'echo "half done"'; rc=$?
eq "win gate: exit 0 without its own RESULT line fails" "$rc" 1
wmerge 'echo "RESULT : OK"; exit 2'; rc=$?
eq "win gate: RESULT : OK with non-zero exit fails" "$rc" 1
wmerge 'echo "RESULT : FAILED (exit 2)"; exit 2'; rc=$?
eq "win gate: FAILED fails" "$rc" 1
chk "win gate: failure message" grep -q 'Windows (MSVC/Wine) build failed' "$T/mf"
eq "win gate: failures pushed nothing" "$(rsha qt vibe)" "$vq"
wmerge 'echo "!! no podman"; echo "RESULT : SKIP (no podman)"'; rc=$?
eq "win gate: SKIP does not block" "$rc" 0
chk "win gate: SKIP reported as not built" grep -q 'windows: NOT BUILT' "$T/mf"
chk "win gate: SKIP merged feat/win-w" git -C "$T/qt.git" merge-base --is-ancestor "$tip_w" vibe
push_feat qt feat/win-x now; tip_x="$(rsha qt feat/win-x)"
wmerge 'echo "RESULT : OK"' feat/win-x; rc=$?
eq "win gate: own RESULT : OK passes" "$rc" 0
chk "win gate: OK reported" grep -q '>> windows: OK' "$T/mf"
chk "win gate: OK merged feat/win-x" git -C "$T/qt.git" merge-base --is-ancestor "$tip_x" vibe

# --- ws_commit_push never auto-aborts an unfinished rebase -------------------------------------
(cd "$A" && git pull -q --rebase origin master); (cd "$B" && git pull -q --rebase origin master)
echo "A2" > "$A/docs/shared.md"; (cd "$A" && tools/ws-commit.sh "A2" docs/shared.md) >/dev/null 2>&1
echo "B2" > "$B/docs/shared.md"; git -C "$B" commit -qam "B2"; git -C "$B" fetch -q origin
git -C "$B" rebase -q origin/master >/dev/null 2>&1
chk "setup: rebase stopped on conflict" [ -d "$B/.git/rebase-merge" -o -d "$B/.git/rebase-apply" ]
(cd "$B" && tools/ws-commit.sh "more" docs/shared.md) > "$T/o" 2>&1; rc=$?
eq "ws_commit_push with a rebase in progress exits 1" "$rc" 1
chk "ws_commit_push explains the unfinished rebase" grep -q 'rebase is in progress' "$T/o"
chk "unfinished rebase left untouched" [ -d "$B/.git/rebase-merge" -o -d "$B/.git/rebase-apply" ]
git -C "$B" rebase --abort; git -C "$B" reset -q --hard origin/master

# --- stateless sync report ---------------------------------------------------------------------
bare "$T/vs.git"; bare "$T/fork.git"; bare "$T/up.git"
for r in vs fork up; do
  gitq clone -q "$T/$r.git" "$T/${r}seed" 2>/dev/null; cfg "$T/${r}seed"
  for k in 1 2 3; do echo "$k" > "$T/${r}seed/f"; git -C "$T/${r}seed" add f; git -C "$T/${r}seed" commit -qm "$r $k"; done
  git -C "$T/${r}seed" push -q origin HEAD:master
done
git -C "$A/mine/moonlight-qt" remote add upstream "$T/up.git"
printf 'mine/moonlight-qt\t%s\tmine\t\nref-repos/servers/vibeshine\t%s\tserver\t\nref-repos/forks/Foo__moonlight-qt\t%s\tfork\tbranch=master; test fork\n' \
  "$T/qt.git" "$T/vs.git" "$T/fork.git" > "$A/repos.tsv"
printf '# spec\n\nLast reviewed: master %s (test)\n' "$(git -C "$T/vsseed" rev-parse --short=9 HEAD~2)" > "$A/docs/vibeshine-client-features.md"
bt='`'
printf '# forks\n\n## Last-reviewed shas\n\n| Fork | Branch | Last-reviewed | New |\n|---|---|---|---|\n| Foo | master | %s%s%s | none |\n' \
  "$bt" "$(git -C "$T/forkseed" rev-parse --short=8 HEAD)" "$bt" > "$A/docs/forks-moonlight-qt.md"
printf 'ref-repos/research/Nonary__Tsuki\t%s\tresearch\tfeature discovery\n' "$T/fork.git" >> "$A/repos.tsv"
printf '| Nonary__Tsuki | %s | survey |\n' "$(git -C "$T/forkseed" rev-parse --short=12 HEAD~1)" > "$A/docs/nonary-rust.md"
inA tools/sync-refs.sh > "$T/s1" 2>&1
chk "sync: research checkpoint uses its own survey" grep -q 'Nonary__Tsuki — (research, origin/HEAD) 1 commit(s) since last reviewed' "$T/s1"
chk "sync: first run clones" grep -q '^\[clone\] ref-repos/servers/vibeshine' "$T/s1"
chk "sync: commits since last-reviewed (server)" grep -q 'vibeshine — (server, origin/HEAD) 2 commit(s) since last reviewed' "$T/s1"
chk "sync: upstream not in vibe (mine)" grep -q 'moonlight-qt — 3 upstream commit(s) not yet merged into origin/vibe' "$T/s1"
chk "sync: fork up to date with last-reviewed (no section)" not grep -q "Foo__moonlight-qt — " "$T/s1"
for k in 4 5; do echo "$k" > "$T/forkseed/f"; git -C "$T/forkseed" commit -qam "fork $k"; done; git -C "$T/forkseed" push -q origin HEAD:master
inA tools/sync-refs.sh > "$T/s2" 2>&1
chk "sync: new this run (fork)" grep -q 'Foo__moonlight-qt — (fork, origin/master) 2 new commit(s) this run' "$T/s2"
chk "sync: since last-reviewed (fork, from docs/forks-*.md)" grep -q 'Foo__moonlight-qt — (fork, origin/master) 2 commit(s) since last reviewed' "$T/s2"
chk "sync: report written to build/" cmp -s "$T/s2" "$A/build/sync-report.md"
inA tools/sync-refs.sh --no-fetch > "$T/s3" 2>&1
chk "sync --no-fetch: nothing new this run" not grep -q "this run" "$T/s3"
chk "sync: no .sync-state" not test -e "$A/.sync-state"
chk "sync: no docs/sync-log" not test -e "$A/docs/sync-log"
eq "sync: report is not tracked/untracked in git (build/ ignored)" "$(git -C "$A" status --porcelain -- build)" ""

# --- sync-refs re-run safety: killed mid-clone, broken clone dir, stale git locks -------------
FK="$A/ref-repos/forks/Foo__moonlight-qt"
printf '#!/bin/sh\ntouch "%s"\nsleep 60\nshift\nexec sh -c "$*"\n' "$T/slowmark" > "$T/fakessh"; chmod +x "$T/fakessh"
printf 'ref-repos/libs/slow\tssh://localhost%s\tlib\t\n' "$T/vs.git" >> "$A/repos.tsv"
set -m  # own process group, so the whole run (git clone, ssh) can be killed at once
(cd "$A" && GIT_SSH_VARIANT=simple GIT_SSH_COMMAND="$T/fakessh" exec tools/sync-refs.sh) > "$T/s4" 2>&1 &
bg=$!; set +m
for _ in $(seq 1 100); do [[ -e "$T/slowmark" ]] && break; sleep 0.1; done
chk "sync kill: clone was in flight" [ -e "$T/slowmark" ]
kill -KILL -- "-$bg" 2>/dev/null; wait "$bg" 2>/dev/null
chk "sync kill: no half clone at the target path" not test -e "$A/ref-repos/libs/slow"
inA env GIT_SSH_VARIANT=simple GIT_SSH_COMMAND="sh -c 'shift; exec sh -c \"\$*\"' ssh" tools/sync-refs.sh > "$T/s5" 2>&1
chk "sync kill: re-run clones it" git_valid_clone "$A/ref-repos/libs/slow"
eq "sync kill: temp clone dirs cleaned up" "$(find "$A/ref-repos/libs" -name 'slow.clone-tmp.*' | wc -l | tr -d ' ')" 0
# drop the ssh://localhost repo again: later syncs run without the fake ssh, and real ssh to
# localhost only works on hosts with a reachable sshd + key (fails on a stock Mac)
grep -v '^ref-repos/libs/slow' "$A/repos.tsv" > "$T/repos.tsv" && cp "$T/repos.tsv" "$A/repos.tsv"; rm -rf "$A/ref-repos/libs/slow"
rm -rf "$FK"; mkdir -p "$FK"; git -C "$FK" init -q   # half clone left by an older tool version
inA tools/sync-refs.sh > "$T/s6" 2>&1
chk "sync: invalid clone dir detected" grep -q 'Foo__moonlight-qt was not a valid clone' "$T/s6"
chk "sync: invalid clone dir re-cloned" git_valid_clone "$FK"
touch "$FK/.git/index.lock"
inA tools/sync-refs.sh > "$T/s7" 2>&1
chk "sync: stale git lock reported" grep -q 'has git lock files' "$T/s7"
rm -f "$FK/.git/index.lock"
inA tools/sync-refs.sh > "$T/s8" 2>&1
chk "sync: clean after removing the lock" not grep -q '^!!' "$T/s8"

echo
if [[ $FAIL -eq 0 ]]; then echo "multi-devbox: all checks passed"; else echo "multi-devbox: $FAIL failure(s)"; exit 1; fi
