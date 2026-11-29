#!/usr/bin/env bash
# Recreate the full workspace on a fresh machine after cloning alantian/moonlight-workspace:
#   git clone git@github.com:alantian/moonlight-workspace.git moonlight && cd moonlight && tools/bootstrap.sh
# Clones every repo in repos.tsv (mine/ + ref-repos/), adds `upstream` remotes to mine/ clones
# (from the notes column "upstream=owner/repo"), checks out `vibe`, inits submodules.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"; cd "$ROOT" || exit 1
mkdir -p mine ref-repos/official ref-repos/servers ref-repos/forks ref-repos/libs worktrees
tools/sync-refs.sh >/dev/null            # clones everything missing, fetches the rest
while IFS=$'\t' read -r path _ role notes; do
  [[ -z "$path" || "$path" == \#* || "$role" != mine ]] && continue
  up=$(grep -o 'upstream=[^;[:space:]]*' <<<"$notes" | cut -d= -f2)
  if [[ -n "$up" ]] && ! git -C "$path" remote | grep -qx upstream; then
    git -C "$path" remote add upstream "https://github.com/$up.git"
    git -C "$path" fetch -q upstream
  fi
  git -C "$path" checkout -q vibe 2>/dev/null || true
  git -C "$path" submodule update -q --init --recursive
  echo "ready: $path ($(git -C "$path" branch --show-current))"
done < repos.tsv
echo "Workspace ready. Next: tools/doctor.sh (prerequisites), then read AGENTS.md / docs/SETUP.md."
