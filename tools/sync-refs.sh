#!/usr/bin/env bash
# Clone missing / fetch all repos listed in repos.tsv, then report what's new. Stateless: nothing
# is remembered between runs and nothing is committed; "new" is derived from git state only:
#   - every repo: what the fetch in *this run* brought in (tracked ref before -> after);
#   - mine/ repos: upstream/master commits not yet in origin/vibe (merge-base based);
#   - server/fork/lib/research repos: commits since the last-reviewed sha recorded in the shared docs
#     (docs/vibeshine-client-features.md "Last reviewed: master <sha>", the "## Last-reviewed"
#     section of docs/forks-<repo>.md, docs/nonary-rust.md), when one is recorded. Triage updates those shas after
#     reviewing — they are the only persisted "what was reviewed" state.
# The report goes to stdout and to build/sync-report.md (gitignored, overwritten every run).
#   tools/sync-refs.sh            # fetch everything, then report
#   tools/sync-refs.sh --no-fetch # report only (no fetch, so nothing "new in this run")
# Reference clones (official/server/fork/lib/research) are fast-forwarded to their remote default branch
# (they must never carry local edits); mine/ clones are only fetched (origin + upstream).
# Re-run safe: fetches are idempotent, clones are atomic (temp dir + rename), an invalid clone dir
# left by an older interrupted run is re-cloned (ref repos) or moved aside (mine/), and repos with
# stale git lock files are reported and skipped instead of failing obscurely. A fork's
# tracked ref is origin/<branch> from its repos.tsv notes ("branch=<name>"), else origin/HEAD.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
cd "$ROOT" || exit 1
FETCH=1; [[ "${1:-}" == "--no-fetch" ]] && FETCH=0
OUT="$(mktempdir sync-refs)" || exit 1
trap 'rm -rf "$OUT"' EXIT
mkdir -p "$ROOT/build"
REPORT="$ROOT/build/sync-report.md"

# Last-reviewed sha of a reference repo from the shared docs (prints nothing if none recorded).
last_reviewed() {
  local path="$1" base doc owner
  base="$(basename "$path")"
  case "$path" in
    ref-repos/servers/vibeshine)
      doc=docs/vibeshine-client-features.md; [[ -f "$doc" ]] || return 0
      awk '/^Last reviewed:/ { if (match($0, /master [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]+/)) print substr($0, RSTART + 7, RLENGTH - 7); exit }' "$doc" ;;
    ref-repos/research/*)
      doc=docs/nonary-rust.md; [[ -f "$doc" ]] || return 0
      awk -v repo="$base" '$2 == repo && $3 == "|" && $4 ~ /^[0-9a-f]+$/ && length($4) >= 7 { print $4; exit }' "$doc" ;;
    ref-repos/forks/*__*)
      owner="${base%%__*}"; doc="docs/forks-${base#*__}.md"; [[ -f "$doc" ]] || return 0
      # first `sha` after the owner's name inside the "## Last-reviewed ..." section
      awk -v o="$owner" '/^## / { sec = ($0 ~ /^## Last-reviewed/); next }
        sec && (i = index($0, o)) { r = substr($0, i + length(o))
          if (match(r, /`[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]+`/)) { print substr(r, RSTART + 1, RLENGTH - 2); exit } }' "$doc" ;;
  esac
}

# log_section <repo> <title> <range> <max lines>
log_section() {
  echo "## $1 — $2"; echo '```'
  git -C "$1" log --oneline --no-merges "$3" 2>/dev/null | head -"$4"; echo '```'; echo
}

sync_one() {
  local path="$1" url="$2" role="$3" notes="$4" pre="" post br ref n lr
  # Re-run safety: clones go to a temp dir next to the target and are renamed into place only when
  # complete, so an interrupted run leaves no half clone at $path (just a temp dir, removed here).
  rm -rf "$path".clone-tmp.* 2>/dev/null
  if [[ -e "$path" ]] && ! git_valid_clone "$path"; then
    if [[ "$role" == mine ]]; then  # may hold work: keep it aside instead of deleting
      local aside; aside="$path.broken-$(date +%Y%m%d%H%M%S)"
      mv "$path" "$aside" && echo "!! $path was not a valid clone (interrupted clone?); moved it to $aside, re-cloning"
    else
      rm -rf "$path" && echo "!! $path was not a valid clone (interrupted clone?); removed it, re-cloning"
    fi
    echo
  fi
  if [[ ! -e "$path" ]]; then
    echo "[clone] $path"; echo
    local tmpc="$path.clone-tmp.$$"
    mkdir -p "$(dirname "$path")"
    local cargs=(); [[ "$role" == fork ]] && cargs=(--filter=blob:none)
    local ok=0
    if [[ "$url" == git@github.com:* ]]; then
      # BatchMode: fail fast instead of prompting (no SSH key / unknown host key on a friend's machine)
      GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes" git clone -q ${cargs[@]+"${cargs[@]}"} "$url" "$tmpc" && ok=1
      if (( ! ok )); then
        # the forks are public: fall back to a read-only https clone (pushing then needs your own setup)
        rm -rf "$tmpc"; echo "   $path: SSH clone failed (no GitHub SSH key?) — cloning read-only over https"
        git clone -q ${cargs[@]+"${cargs[@]}"} "https://github.com/${url#git@github.com:}" "$tmpc" && ok=1
      fi
    else
      git clone -q ${cargs[@]+"${cargs[@]}"} "$url" "$tmpc" && ok=1
    fi
    if ! { (( ok )) && mv "$tmpc" "$path"; }; then
      rm -rf "$tmpc"; echo "!! clone of $path failed"; echo; return
    fi
  fi
  local locks; locks="$(git_stale_locks "$path")"
  if [[ -n "$locks" ]]; then
    echo "!! $path has git lock files (left by a killed git, or a git command running right now):"
    printf '%s\n' "$locks" | sed 's/^/!!   /'
    echo "!! if no git process is using $path, delete them and re-run; skipping this repo"; echo; return
  fi
  if [[ "$role" == mine ]]; then
    up() { git -C "$path" rev-parse -q --verify refs/remotes/upstream/master || git -C "$path" rev-parse -q --verify refs/remotes/upstream/main; }
    pre="$(up)"
    if (( FETCH )); then git -C "$path" fetch -q --all --prune --no-recurse-submodules || echo "!! fetch failed in $path"; fi
    post="$(up)"
    if [[ -n "$pre" && -n "$post" && "$pre" != "$post" ]]; then
      n="$(git -C "$path" rev-list --count "$pre..$post" 2>/dev/null || echo '?')"
      log_section "$path" "upstream moved this run: $n new commit(s) (${pre:0:9}..${post:0:9})" "$pre..$post" 50
    fi
    if [[ -n "$post" ]] && git -C "$path" rev-parse -q --verify refs/remotes/origin/vibe >/dev/null; then
      n="$(git -C "$path" rev-list --count --no-merges "refs/remotes/origin/vibe..$post")"
      [[ "$n" -gt 0 ]] && log_section "$path" "$n upstream commit(s) not yet merged into origin/vibe" "refs/remotes/origin/vibe..$post" 50
    fi
    return
  fi
  # Ref clones always track the remote default branch (agents may have left another branch
  # checked out; switch back so reports compare like with like).
  local defb; defb=$(git -C "$path" symbolic-ref -q --short refs/remotes/origin/HEAD | sed 's|^origin/||')
  [[ -n "$defb" && "$(git -C "$path" branch --show-current)" != "$defb" ]] && git -C "$path" checkout -q "$defb" 2>/dev/null
  br="$(printf '%s\n' "$notes" | sed -n 's/.*branch=\([^ ;,(+]*\).*/\1/p')"
  tracked() {
    if [[ -n "$br" ]] && git -C "$path" rev-parse -q --verify "refs/remotes/origin/$br" >/dev/null; then echo "refs/remotes/origin/$br"
    else echo "refs/remotes/origin/HEAD"; fi
  }
  ref="$(tracked)"; pre="$(git -C "$path" rev-parse -q --verify "$ref")"
  if (( FETCH )); then
    git -C "$path" fetch -q --prune --no-recurse-submodules origin || echo "!! fetch failed in $path"
    local def; def=$(git -C "$path" symbolic-ref -q --short refs/remotes/origin/HEAD || echo origin/master)
    git -C "$path" merge -q --ff-only "$def" 2>/dev/null || git -C "$path" reset -q --hard "$def"
  fi
  ref="$(tracked)"; post="$(git -C "$path" rev-parse -q --verify "$ref")" || { echo "!! $path: no $ref"; echo; return; }
  if [[ -n "$pre" && "$pre" != "$post" ]]; then
    n="$(git -C "$path" rev-list --count "$pre..$post" 2>/dev/null || echo '?')"
    log_section "$path" "($role, ${ref#refs/remotes/}) $n new commit(s) this run (${pre:0:9}..${post:0:9})" "$pre..$post" 60
  fi
  case "$role" in server|fork|lib|research) ;; *) return ;; esac
  lr="$(last_reviewed "$path")"; [[ -n "$lr" ]] || return
  if ! git -C "$path" cat-file -e "$lr^{commit}" 2>/dev/null; then
    echo "## $path — last-reviewed sha $lr (docs) not found in the clone"; echo; return
  fi
  n="$(git -C "$path" rev-list --count "$lr..$post")"
  [[ "$n" -gt 0 ]] && log_section "$path" "($role, ${ref#refs/remotes/}) $n commit(s) since last reviewed $lr" "$lr..$post" 60
}

i=0
while IFS=$'\t' read -r path url role notes; do
  [[ -z "$path" || "$path" == \#* ]] && continue
  i=$((i + 1))
  sync_one "$path" "$url" "$role" "${notes:-}" > "$OUT/$(printf '%04d' "$i")" 2>&1 &
  while (( $(jobs -rp | wc -l) >= 8 )); do sleep 0.2; done  # limit parallelism
done < repos.tsv
wait
{
  echo "# Sync report $(iso_now)$( (( FETCH )) || echo ' (--no-fetch)')"
  echo
  cat "$OUT"/[0-9]* 2>/dev/null
  [[ -n "$(cat "$OUT"/[0-9]* 2>/dev/null)" ]] || echo "Nothing new."
} | write_atomic "$REPORT"
cat "$REPORT"
