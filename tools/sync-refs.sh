#!/usr/bin/env bash
# Clone missing / fetch all repos listed in repos.tsv, then print what's new.
#   tools/sync-refs.sh            # fetch everything, report new commits since last sync
#   tools/sync-refs.sh --no-fetch # just report
# Reference clones (official/server/fork/lib) are fast-forwarded to their remote default
# branch (they must never carry local edits). mine/ clones are only fetched (origin+upstream).
# A report is written to docs/sync-log/<date>-<devbox>.md (per devbox, so several machines never
# write the same file; devbox_name in tools/lib/common.sh) and state to .sync-state/ (machine-
# local, gitignored: each devbox reports what is new since *its* last sync).
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
cd "$ROOT" || exit 1
FETCH=1; [[ "${1:-}" == "--no-fetch" ]] && FETCH=0
STATE="$ROOT/.sync-state"; mkdir -p "$STATE" "$ROOT/docs/sync-log"
DEVBOX="$(devbox_name)" || exit 2
REPORT="$ROOT/docs/sync-log/$(date +%F)-$DEVBOX.md"
{
echo "# Sync report $(iso_now) ($DEVBOX)"
echo
} > "$REPORT.tmp"

sync_one() {
  local path="$1" url="$2" role="$3"
  local key; key="$(echo "$path" | tr '/' '_')"
  if [[ ! -d "$path/.git" ]]; then
    echo "[clone] $path"
    if [[ "$role" == fork ]]; then git clone -q --filter=blob:none "$url" "$path"
    else git clone -q "$url" "$path"; fi || { echo "  !! clone failed"; return; }
  fi
  if [[ "$role" == mine ]]; then
    (( FETCH )) && git -C "$path" fetch -q --all --prune --no-recurse-submodules
    local up; up=$(git -C "$path" rev-parse -q --verify upstream/master || git -C "$path" rev-parse -q --verify upstream/main)
    local last; last=$(cat "$STATE/$key" 2>/dev/null || true)
    echo "$up" > "$STATE/$key"
    if [[ -n "$last" && "$last" != "$up" ]]; then
      echo "## $path (upstream moved)"; echo '```'
      git -C "$path" log --oneline --no-merges "$last..$up" | head -50; echo '```'; echo
    fi
    return
  fi
  # Ref clones always track the remote default branch (agents may have left another branch
  # checked out; switch back so reports compare like with like).
  local defb; defb=$(git -C "$path" symbolic-ref -q --short refs/remotes/origin/HEAD | sed 's|^origin/||')
  [[ -n "$defb" && "$(git -C "$path" branch --show-current)" != "$defb" ]] && git -C "$path" checkout -q "$defb" 2>/dev/null
  local before; before=$(git -C "$path" rev-parse HEAD)
  if (( FETCH )); then
    git -C "$path" fetch -q --prune --no-recurse-submodules origin
    local def; def=$(git -C "$path" symbolic-ref -q --short refs/remotes/origin/HEAD || echo origin/master)
    git -C "$path" merge -q --ff-only "$def" 2>/dev/null || git -C "$path" reset -q --hard "$def"
  fi
  local after; after=$(git -C "$path" rev-parse HEAD)
  local last; last=$(cat "$STATE/$key" 2>/dev/null || echo "$before")
  echo "$after" > "$STATE/$key"
  if [[ "$last" != "$after" ]]; then
    echo "## $path ($role) — $(git -C "$path" rev-list --count "$last..$after" 2>/dev/null || echo '?') new commits"
    echo '```'; git -C "$path" log --oneline --no-merges "$last..$after" 2>/dev/null | head -60; echo '```'; echo
  fi
}

while IFS=$'\t' read -r path url role _; do
  [[ -z "$path" || "$path" == \#* ]] && continue
  sync_one "$path" "$url" "$role" > "$STATE/out.$(echo "$path" | tr '/' '_')" 2>&1 &
  # limit parallelism
  while (( $(jobs -rp | wc -l) >= 8 )); do sleep 0.2; done
done < repos.tsv
wait
cat "$STATE"/out.* >> "$REPORT.tmp" 2>/dev/null; rm -f "$STATE"/out.*
cat "$REPORT.tmp" >> "$REPORT" 2>/dev/null || true; rm -f "$REPORT.tmp"
cat "$REPORT"
