#!/usr/bin/env bash
# Claim (or release) a docs/backlog.md item for this devbox, so several devboxes don't work on
# the same item. Shared via the workspace repo on GitHub (ws_commit_push).
#   tools/claim.sh [--force-takeover] <backlog-id>           # status -> "in-progress @<devbox> <UTC ISO>"
#   tools/claim.sh [--force-takeover] <backlog-id> release   # status -> "todo"
# Refuses (exit 1) when another devbox holds a claim younger than CLAIM_TTL_HOURS (72); stale
# claims and feat/<id> branches already on origin that this devbox didn't push need
# --force-takeover. Claiming your own item again refreshes the timestamp.
# Devbox name: $MOONLIGHT_DEVBOX, else a hash of the hostname (tools/lib/common.sh devbox_name).
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
usage() { echo "usage: $0 [--force-takeover] <backlog-id> [release]" >&2; exit 2; }
FORCE=0
[[ "${1:-}" == --force-takeover ]] && { FORCE=1; shift; }
ID="${1:-}"; ACTION="${2:-claim}"
[[ "$ID" =~ ^[a-z0-9][a-z0-9-]{1,48}$ ]] || usage
[[ "$ACTION" == claim || "$ACTION" == release ]] || usage
[[ "${3:-}" == --force-takeover ]] && FORCE=1
ME="$(devbox_name)" || exit 2
TTL=$(( ${CLAIM_TTL_HOURS:-72} * 3600 ))
BACKLOG=docs/backlog.md
cd "$WS_ROOT" || exit 1
BR="$(git symbolic-ref -q --short HEAD)" || die "workspace is on a detached HEAD"

# 1. Start from the latest shared state.
git pull -q --rebase --autostash origin "$BR" || die "could not update the workspace from origin/$BR"

# 2. Current status of the row (column 4 of "| id | repos | source | status | branch | notes |").
status_of() { awk -F'|' -v id="$1" '{ f=$2; gsub(/^ +| +$/, "", f) } f == id { s=$5; gsub(/^ +| +$/, "", s); print s; exit }' "$BACKLOG"; }
STATUS="$(status_of "$ID")"
grep -qE "^\| $ID \|" "$BACKLOG" || die "no row '$ID' in $BACKLOG"
HOLDER=""; AGE=-1
case "$STATUS" in
  in-progress\ @*)
    HOLDER="$(echo "$STATUS" | awk '{ sub(/^@/, "", $2); print $2 }')"
    WHEN="$(echo "$STATUS" | awk '{ print $3 }')"
    if E="$(iso_utc_to_epoch "$WHEN")"; then AGE=$(( $(date +%s) - E )); fi ;;
  in-progress*) HOLDER="(unknown)" ;;  # legacy claim without devbox/date: treat as stale
esac

if [[ -n "$HOLDER" && "$HOLDER" != "$ME" ]]; then
  if [[ $AGE -ge 0 && $AGE -lt $TTL ]]; then
    echo "refused: $ID is claimed by $HOLDER since $WHEN ($((AGE / 3600)) h ago, < $((TTL / 3600)) h)." >&2; exit 1
  fi
  if (( ! FORCE )); then
    echo "refused: $ID has a stale claim ('$STATUS'); re-run with --force-takeover to take it over." >&2; exit 1
  fi
  echo ">> taking over stale claim of $ID from $HOLDER"
fi

if [[ "$ACTION" == release ]]; then
  [[ -z "$HOLDER" ]] && { echo "$ID is not claimed (status: $STATUS); nothing to release."; exit 0; }
  NEW=todo; MSG="backlog: release $ID ($ME)"
else
  case "$STATUS" in
    done*|rejected*) echo "refused: $ID is already '$STATUS'." >&2; exit 1 ;;
  esac
  # 3. feat/<id> already on origin, not pushed from here (no local branch containing it)?
  if [[ "$HOLDER" != "$ME" ]]; then
    for r in mine/moonlight-common-c mine/moonlight-qt mine/moonlight-android; do
      [[ -d "$r/.git" ]] || continue
      sha="$(git -C "$r" ls-remote origin "refs/heads/feat/$ID" 2>/dev/null | cut -f1)"
      [[ -n "$sha" ]] || continue
      if git -C "$r" rev-parse -q --verify "refs/heads/feat/$ID" >/dev/null &&
         git -C "$r" merge-base --is-ancestor "$sha" "refs/heads/feat/$ID" 2>/dev/null; then continue; fi
      if (( FORCE )); then echo ">> $r: origin/feat/$ID exists (pushed elsewhere); taking over (fetch and build on it, never force-push)"
      else echo "refused: $r already has origin/feat/$ID ($sha) pushed by another devbox; use --force-takeover to continue that work." >&2; exit 1; fi
    done
  fi
  NEW="in-progress @$ME $(iso_utc_now)"; MSG="backlog: claim $ID ($ME)"
fi

# 4. Rewrite only the status column of that row, then share it.
sed_inplace -E "s/^\| $ID \| ([^|]*) \| ([^|]*) \| [^|]* \| /| $ID | \1 | \2 | $NEW | /" "$BACKLOG"
[[ "$(status_of "$ID")" == "$NEW" ]] || die "failed to update the $ID row"
ws_commit_push "$MSG" "$BACKLOG"; rc=$?
if [[ $rc -eq 3 ]]; then
  # Lost a race on the same row: drop our claim commit, take theirs, report.
  if [[ "$(git log -1 --format=%s)" == "$MSG" ]]; then git reset -q --keep HEAD~1; fi
  git pull -q --rebase --autostash origin "$BR"
  echo "refused: lost the race for $ID; it is now '$(status_of "$ID")'." >&2; exit 1
fi
[[ $rc -eq 0 ]] || exit 1
echo "$ID: $NEW"
