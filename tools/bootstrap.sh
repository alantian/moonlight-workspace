#!/usr/bin/env bash
# Recreate the full workspace on a fresh machine after cloning alantian/moonlight-workspace:
#   git clone git@github.com:alantian/moonlight-workspace.git moonlight && cd moonlight && tools/bootstrap.sh
# Clones every repo in repos.tsv (mine/ + ref-repos/), adds `upstream` remotes to mine/ clones
# (from the notes column "upstream=owner/repo"), checks out `integration`, inits submodules.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
mkdir -p mine ref-repos/official ref-repos/servers ref-repos/forks ref-repos/libs worktrees
tools/sync-refs.sh >/dev/null            # clones everything missing, fetches the rest
while IFS=$'\t' read -r path url role notes; do
  [[ -z "$path" || "$path" == \#* || "$role" != mine ]] && continue
  up=$(grep -o 'upstream=[^;[:space:]]*' <<<"$notes" | cut -d= -f2)
  if [[ -n "$up" ]] && ! git -C "$path" remote | grep -qx upstream; then
    git -C "$path" remote add upstream "https://github.com/$up.git"
    git -C "$path" fetch -q upstream
  fi
  git -C "$path" checkout -q integration 2>/dev/null || true
  git -C "$path" submodule update -q --init --recursive
  echo "ready: $path ($(git -C "$path" branch --show-current))"
done < repos.tsv
echo "Workspace ready. Read AGENTS.md; build with tools/build-qt.sh / tools/build-android.sh."
