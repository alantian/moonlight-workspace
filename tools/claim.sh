#!/usr/bin/env bash
# Claim (or release) a docs/backlog.md item so several machines don't work on the same item.
# Stateless, no machine identity: the claim IS the branch feat/<id> on origin of every fork the
# row's "repos" column names (CC = mine/moonlight-common-c, Qt = mine/moonlight-qt,
# And = mine/moonlight-android, iOS = mine/moonlight-ios, PW = mine/moonlight-pyrowave).
#   tools/claim.sh <backlog-id> [--force-takeover]   # claim
#   tools/claim.sh <backlog-id> release              # give it back
# Claim: per repo `git push --force-with-lease=refs/heads/feat/<id>: origin <origin/vibe sha>:
# refs/heads/feat/<id>` = create-only (never overwrites; an empty lease means "must not exist";
# a plain push would fast-forward an existing branch), so of several machines racing exactly
# one wins. Multi-repo
# items roll back the branches created here when a later repo refuses. Then the row becomes
# "in-progress" with branch feat/<id>, shared via ws_commit_push as commit "backlog: claim <id>".
# Stale claim = newest of (feat/<id> tip commit date, last "backlog: claim <id>" workspace commit)
# older than CLAIM_TTL_HOURS (72) and the tip not merged into vibe. Only a stale claim can be
# taken over, and only with --force-takeover: the old tip is kept as stale/<id>-<sha8> (if it has
# own commits) and feat/<id> is reset to origin/vibe with --force-with-lease=<observed tip>.
# Release: deletes feat/<id> (with lease) only where it has no commits beyond origin/vibe
# (otherwise refuses, deleting nothing); row -> todo, branch column cleared.
# Tokens (idempotent re-runs without machine identity): a successful claim prints
# CLAIM_TOKEN=<random hex> on stdout and records it in its workspace commit
# ("backlog: claim <id> token=<tok>"). `claim.sh <id> --token <tok>` is then a no-op success
# while that is still the current claim (latest claim/release commit for <id>, feat/<id> present
# and unmerged everywhere); otherwise it behaves exactly like a claim without a token.
# `release --token <tok>` refuses if the current claim carries a different token; without a
# token release behaves as before. Interrupted claim (branch created, row/commit not pushed):
# `claim.sh <id> release` deletes the empty branch, then claim again.
# Exit: 0 ok, 1 refused/failed, 2 usage.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
usage() { echo "usage: $0 <backlog-id> [release] [--force-takeover] [--token <tok>]" >&2; exit 2; }
ID=""; ACTION=claim; FORCE=0; TOKEN=""; want_tok=0
for a in "$@"; do
  if (( want_tok )); then TOKEN="$a"; want_tok=0; continue; fi
  case "$a" in
    --force-takeover) FORCE=1 ;;
    --token) want_tok=1 ;;
    --token=*) TOKEN="${a#--token=}" ;;
    -*) usage ;;
    *) if [[ -z "$ID" ]]; then ID="$a"; elif [[ "$a" == release && "$ACTION" == claim ]]; then ACTION=release; else usage; fi ;;
  esac
done
(( want_tok )) && usage
[[ "$ID" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]] || usage
[[ -z "$TOKEN" || "$TOKEN" =~ ^[0-9a-f]{8,64}$ ]] || { echo "error: bad --token (expected hex)" >&2; usage; }
TTL=$(( ${CLAIM_TTL_HOURS:-72} * 3600 ))
BACKLOG=docs/backlog.md
FEAT="feat/$ID"
cd "$WS_ROOT" || exit 1
BR="$(git symbolic-ref -q --short HEAD)" || die "workspace is on a detached HEAD"

# 1. Start from the latest shared state.
ws_lock "$WS_ROOT" || die "could not lock the workspace checkout"
git pull -q --rebase --autostash origin "$BR" || { ws_unlock "$WS_ROOT"; die "could not update the workspace from origin/$BR"; }
ws_unlock "$WS_ROOT"
grep -qE "^\| $ID \|" "$BACKLOG" || die "no row '$ID' in $BACKLOG"
# field N of "| id | repos | source | status | branch | notes |" (awk -F'|' numbering: id = 2)
field() { awk -F'|' -v id="$ID" -v n="$1" '{ f=$2; gsub(/^ +| +$/, "", f) } f == id { s=$n; gsub(/^ +| +$/, "", s); print s; exit }' "$BACKLOG"; }
STATUS="$(field 5)"
REPOS=()
for tok in $(field 3 | grep -oE 'CC|Qt|And|iOS|PW'); do
  case "$tok" in CC) r=mine/moonlight-common-c ;; Qt) r=mine/moonlight-qt ;; And) r=mine/moonlight-android ;; iOS) r=mine/moonlight-ios ;; PW) r=mine/moonlight-pyrowave ;; esac
  case " ${REPOS[*]+${REPOS[*]}} " in *" $r "*) ;; *) REPOS+=("$r") ;; esac
done
[[ ${#REPOS[@]} -gt 0 ]] || die "row '$ID' names no repo (CC/Qt/And/iOS/PW) in its repos column"
for r in "${REPOS[@]}"; do
  git -C "$r" remote get-url origin >/dev/null 2>&1 || die "$r: no clone with an origin remote (run tools/bootstrap.sh)"
done
case "$STATUS" in
  done*|rejected*) echo "refused: $ID is already '$STATUS'." >&2; exit 1 ;;
esac

remote_sha() { git -C "$1" ls-remote origin "refs/heads/$2" | cut -f1; }
fetch_vibe() { git -C "$1" fetch -q origin "+refs/heads/vibe:refs/remotes/origin/vibe" && git -C "$1" rev-parse -q --verify refs/remotes/origin/vibe; }
fetch_feat() { git -C "$1" fetch -q origin "+refs/heads/$FEAT:refs/remotes/origin/$FEAT"; }
# Merged = reachable from origin/vibe but not on its first-parent line (merge-feature merges
# with --no-ff, so a merged tip is a second parent; a fresh, empty claim sits on the mainline).
merged() { git -C "$1" merge-base --is-ancestor "$2" refs/remotes/origin/vibe &&
           ! git -C "$1" rev-list --first-parent refs/remotes/origin/vibe | grep -x "$2" >/dev/null; }
claim_epoch() { git log -1 --format=%ct -E --grep="^backlog: claim $ID( |\$)" 2>/dev/null; }
# Token of the current claim: from the latest "backlog: claim|release <id>" workspace commit,
# empty if that is a release or carries no token (pre-token claims).
current_token() {
  git log -1 --format=%s -E --grep="^backlog: (claim|release) $ID( |\$)" 2>/dev/null |
    sed -n "s/^backlog: claim $ID .*token=\([0-9a-f]*\).*/\1/p"
}
# token_holds: --token given, it is the current claim's token, and feat/<id> exists unmerged in
# every repo of the row (the claim is still live).
token_holds() {
  local r tip
  [[ -n "$TOKEN" && "$(current_token)" == "$TOKEN" ]] || return 1
  for r in "${REPOS[@]}"; do
    fetch_vibe "$r" >/dev/null || return 1
    tip="$(remote_sha "$r" "$FEAT")"; [[ -n "$tip" ]] || return 1
    fetch_feat "$r" || return 1
    merged "$r" "$tip" && return 1
  done
  return 0
}

# set_row <status> <branch>: rewrite the status + branch cells of the row (inode kept).
set_row() {
  local tmp; tmp="$(mktemp "${TMPDIR:-/tmp}/claim.XXXXXX")" || return 1
  awk -F'|' -v OFS='|' -v id="$ID" -v st="$1" -v b="$2" \
    '{ f=$2; gsub(/^ +| +$/, "", f) } f == id && NF >= 7 { $5 = " " st " "; $6 = (b == "" ? " " : " " b " ") } { print }' \
    "$BACKLOG" > "$tmp" && cat "$tmp" > "$BACKLOG"; rm -f "$tmp"
  [[ "$(field 5)" == "$1" && "$(field 6)" == "$2" ]]
}
# share <message>: commit the row (an empty commit when unchanged, so a takeover still records
# its time) and push it with ws_commit_push.
share() {
  if git diff --quiet -- "$BACKLOG" && git diff --cached --quiet -- "$BACKLOG"; then
    local c; c="$(git commit-tree "HEAD^{tree}" -p HEAD -m "$1")" && git update-ref "refs/heads/$BR" "$c" || return 1
  fi
  ws_commit_push "$1" "$BACKLOG"; local rc=$?
  if [[ $rc -ne 0 && "$(git log -1 --format=%s)" == "$1" ]]; then git reset -q --keep HEAD~1; fi
  return $rc
}

if [[ "$ACTION" == release ]]; then
  if [[ -n "$TOKEN" ]]; then
    cur="$(current_token)"
    if [[ -n "$cur" && "$cur" != "$TOKEN" ]]; then
      echo "refused: --token does not match the current claim of $ID (someone else holds it now)." >&2; exit 1
    fi
  fi
  DEL=(); REFUSE=0
  for r in "${REPOS[@]}"; do
    fetch_vibe "$r" >/dev/null || die "$r: cannot fetch origin/vibe"
    tip="$(remote_sha "$r" "$FEAT")"; [[ -n "$tip" ]] || continue
    fetch_feat "$r" || die "$r: cannot fetch $FEAT"
    n="$(git -C "$r" rev-list --count "refs/remotes/origin/vibe..$tip")"
    if [[ "$n" -gt 0 ]]; then
      echo "refused: $r origin/$FEAT has $n commit(s) beyond origin/vibe; merge it (tools/merge-feature.sh) or delete it by hand." >&2; REFUSE=1
    else DEL+=("$r $tip"); fi
  done
  (( REFUSE )) && exit 1
  for e in ${DEL[@]+"${DEL[@]}"}; do
    r="${e%% *}"; tip="${e#* }"
    git -C "$r" push -q --force-with-lease="refs/heads/$FEAT:$tip" origin ":refs/heads/$FEAT" ||
      { echo "refused: $r origin/$FEAT moved while releasing; re-run." >&2; exit 1; }
    git -C "$r" update-ref -d "refs/remotes/origin/$FEAT" 2>/dev/null
    echo ">> $r: deleted origin/$FEAT"
  done
  case "$STATUS" in in-progress*) ;; *) [[ ${#DEL[@]} -eq 0 ]] && { echo "$ID is not claimed (status: $STATUS); nothing to release."; exit 0; } ;; esac
  set_row todo "" || die "failed to update the $ID row"
  share "backlog: release $ID" || { echo "!! branches deleted, but sharing the backlog row failed; run tools/ws-commit.sh by hand" >&2; exit 1; }
  echo "$ID: todo"; exit 0
fi

# Idempotent re-run: our own live claim (same token) -> success without changing anything.
if token_holds; then
  echo "$ID: already claimed with this token on $FEAT (${REPOS[*]}); nothing to do"
  echo "CLAIM_TOKEN=$TOKEN"; exit 0
fi

# 2. Claim: create feat/<id> in every repo (atomic per repo), roll back on partial failure.
DONE=()  # "<repo> <old sha or -> <new sha>"
rollback() {
  local e r old new
  for e in ${DONE[@]+"${DONE[@]}"}; do
    r="${e%% *}"; old="${e#* }"; new="${old#* }"; old="${old%% *}"
    if [[ "$old" == - ]]; then git -C "$r" push -q --force-with-lease="refs/heads/$FEAT:$new" origin ":refs/heads/$FEAT"
    else git -C "$r" push -q --force-with-lease="refs/heads/$FEAT:$new" origin "$old:refs/heads/$FEAT"; fi ||
      echo "!! rollback of $r origin/$FEAT failed; check it by hand" >&2
  done
}
refuse() { echo "refused: $*" >&2; rollback; exit 1; }
TAKEOVER=0; NOW="$(date +%s)"
for r in "${REPOS[@]}"; do
  base="$(fetch_vibe "$r")" || refuse "$r: cannot fetch origin/vibe"
  # Create-only: a plain push would also "succeed" onto an existing branch (same sha = up to
  # date, or a fast-forward); a lease with an empty expected value makes the server refuse unless
  # the ref does not exist yet. Count it only if the ref was created ("*" in --porcelain).
  if git -C "$r" push --porcelain --force-with-lease="refs/heads/$FEAT:" origin "$base:refs/heads/$FEAT" 2>/dev/null |
       grep -q "^\*	"; then
    DONE+=("$r - $base"); continue
  fi
  tip="$(remote_sha "$r" "$FEAT")"
  [[ -n "$tip" ]] || refuse "$r: could not push $FEAT (auth/network?)"
  fetch_feat "$r" || refuse "$r: cannot fetch $FEAT"
  merged "$r" "$tip" && refuse "$r: $FEAT ($tip) is already merged into vibe; mark the row done (or delete the branch)."
  last="$(git -C "$r" log -1 --format=%ct "$tip")"; c="$(claim_epoch)"
  [[ -n "$c" && "$c" -gt "$last" ]] && last="$c"
  age=$(( NOW - last ))
  if [[ $age -lt $TTL ]]; then
    refuse "$ID is already claimed: $r has origin/$FEAT (last activity $((age / 3600)) h ago, < $((TTL / 3600)) h)."
  fi
  (( FORCE )) || refuse "$ID has a stale claim ($r origin/$FEAT, last activity $((age / 3600)) h ago); re-run with --force-takeover to take it over."
  if [[ -n "$(git -C "$r" rev-list -1 "$base..$tip")" ]]; then
    git -C "$r" push -q origin "$tip:refs/heads/stale/$ID-$(printf '%.8s' "$tip")" 2>/dev/null &&
      echo ">> $r: kept the stale work as origin/stale/$ID-$(printf '%.8s' "$tip")"
  fi
  git -C "$r" push -q --force-with-lease="refs/heads/$FEAT:$tip" origin "$base:refs/heads/$FEAT" ||
    refuse "$r: lost the race taking over $FEAT."
  echo ">> $r: took over stale origin/$FEAT (was $tip, now origin/vibe)"
  DONE+=("$r $tip $base"); TAKEOVER=1
done

# 3. Record it in the backlog row and share it.
NEWTOK="$(rand_hex 16)"; [[ "$NEWTOK" =~ ^[0-9a-f]{32}$ ]] || refuse "could not generate a claim token"
MSG="backlog: claim $ID token=$NEWTOK"; (( TAKEOVER )) && MSG="$MSG (takeover)"
set_row in-progress "$FEAT" || refuse "failed to update the $ID row"
share "$MSG" || { git checkout -q -- "$BACKLOG" 2>/dev/null; refuse "could not share the claim of $ID (workspace push failed); branches rolled back."; }
echo "$ID: in-progress on $FEAT (${REPOS[*]})"
echo "CLAIM_TOKEN=$NEWTOK"
