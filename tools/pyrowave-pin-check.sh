#!/usr/bin/env bash
# PyroWave pin / drift check (backlog pyrowave-sync-process; policy in docs/WORKFLOW.md "PyroWave sync").
# Read-only, offline (uses the local clones; --fetch updates them first). Checks:
#   1. Vibeshine is self-consistent: third-party/pyrowave/VENDOR.txt pin == src/pyrowave_protocol.h BITSTREAM_ID.
#   2. Vibeshine has not moved: its pin == the host pin recorded in moonlight-pyrowave codec/VENDOR.txt
#      ("(Vibeshine) pins <id>"). A move means re-triage: new host encoder -> new corpus, allowlist, VENDOR.txt.
#   3. The shared codec pin (moonlight-pyrowave codec/VENDOR.txt) is Vibeshine's pin or an upstream descendant
#      of it (ahead within bitstream v1, corpus-gated). --strict: it must equal Vibeshine's pin.
#   4. common-c vibe's v1 allowlist (src/VideoFormats.c) accepts Vibeshine's id and the shared pin's id.
#   5. Each client's vibe points its moonlight-pyrowave submodule at a commit reachable from moonlight-pyrowave
#      vibe (never a per-client copy / unmerged feat commit); lagging behind PW vibe is reported, not a failure.
# Usage: tools/pyrowave-pin-check.sh [--fetch] [--strict] [--ref <client branch, default vibe>]   (shared repo + common-c: always vibe)
# Output: "ok ..." / "! ..." (drift) / "? ..." (could not check) lines, then RESULT : OK|DRIFT.
# Exit: 0 ok, 1 drift (or a check could not run), 2 usage.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
FETCH=0; STRICT=0; REF=vibe; want_ref=0
for a in "$@"; do
  if (( want_ref )); then REF="$a"; want_ref=0; continue; fi
  case "$a" in
    --fetch) FETCH=1 ;;
    --strict) STRICT=1 ;;
    --ref) want_ref=1 ;;
    --ref=*) REF="${a#--ref=}" ;;
    *) echo "usage: $0 [--fetch] [--strict] [--ref <branch>]" >&2; exit 2 ;;
  esac
done
(( want_ref )) && { echo "usage: --ref needs a branch" >&2; exit 2; }

PW="$WS_ROOT/mine/moonlight-pyrowave"
CC="$WS_ROOT/mine/moonlight-common-c"
VS="$WS_ROOT/ref-repos/servers/vibeshine"
UP="$WS_ROOT/ref-repos/libs/pyrowave"
# client repo <TAB> submodule path
CLIENTS="moonlight-qt	moonlight-pyrowave
moonlight-android	app/src/main/jni/moonlight-pyrowave
moonlight-ios	ThirdParty/moonlight-pyrowave"
BAD=0
ok() { echo "ok  $*"; }
bad() { echo "!   $*"; BAD=$((BAD + 1)); }
unk() { echo "?   $*"; BAD=$((BAD + 1)); }

for r in "$PW" "$CC" "$VS" "$UP"; do git_valid_clone "$r" || die "missing clone $r (run tools/bootstrap.sh)"; done
if (( FETCH )); then
  for r in "$PW" "$CC" "$VS" "$UP"; do git -C "$r" fetch -q origin || echo "warning: fetch failed in $r" >&2; done
  while IFS='	' read -r repo _; do
    git -C "$WS_ROOT/mine/$repo" fetch -q origin 2>/dev/null || echo "warning: fetch failed in mine/$repo" >&2
  done <<EOF
$CLIENTS
EOF
fi
# Vibeshine is a ref repo (hard-reset to its remote by sync-refs): read its checked-out HEAD.
# The upstream pyrowave clone is only used for ancestry; mine/* are read at origin/vibe (clients: origin/$REF).
show() { git -C "$1" show "$2" 2>/dev/null; }

# 1. Vibeshine pin and advertised id
vs_pin="$(show "$VS" HEAD:third-party/pyrowave/VENDOR.txt | sed -nE 's/^pyrowave:[[:space:]]+([0-9a-f]{40}).*/\1/p' | head -1)"
vs_id="$(show "$VS" HEAD:src/pyrowave_protocol.h | sed -nE 's/.*BITSTREAM_ID = "([0-9a-f]{8})".*/\1/p' | head -1)"
if [[ -z "$vs_pin" || -z "$vs_id" ]]; then
  unk "Vibeshine pin/id not found (third-party/pyrowave/VENDOR.txt, src/pyrowave_protocol.h moved?)"
elif [[ "${vs_pin:0:8}" == "$vs_id" ]]; then
  ok "Vibeshine $(git -C "$VS" rev-parse --short HEAD) vendors pyrowave ${vs_pin:0:8} and advertises bitstream id $vs_id"
else
  bad "Vibeshine vendors pyrowave ${vs_pin:0:8} but advertises bitstream id $vs_id"
fi

# 2./3. shared codec pin vs Vibeshine
pw_vendor="$(show "$PW" "origin/vibe:codec/VENDOR.txt")"
pw_pin="$(printf '%s\n' "$pw_vendor" | sed -nE 's/^[[:space:]]+pyrowave[[:space:]]+([0-9a-f]{40}).*/\1/p' | head -1)"
pw_host="$(printf '%s\n' "$pw_vendor" | tr '\n' ' ' | sed -nE 's/.*\(Vibeshine\)[[:space:]]+pins[[:space:]]+([0-9a-f]{8}).*/\1/p')"
if [[ -z "$pw_pin" ]]; then
  unk "moonlight-pyrowave origin/vibe codec/VENDOR.txt has no pyrowave pin line"
else
  if [[ -z "$pw_host" ]]; then
    unk "moonlight-pyrowave codec/VENDOR.txt no longer records the host pin ('(Vibeshine) pins <id>')"
  elif [[ -n "$vs_pin" && "$pw_host" != "${vs_pin:0:8}" ]]; then
    bad "Vibeshine moved its pyrowave pin $pw_host -> ${vs_pin:0:8}: triage it into moonlight-pyrowave (regenerate the v1 corpus from the new host encoder, check the bitstream is still v1, common-c allowlist, codec/VENDOR.txt)"
  elif [[ -n "$vs_pin" ]]; then
    ok "Vibeshine pin ${vs_pin:0:8} matches the host pin recorded in moonlight-pyrowave codec/VENDOR.txt"
  fi
  if [[ -n "$vs_pin" ]]; then
    if [[ "$pw_pin" == "$vs_pin" ]]; then
      ok "shared codec pin ${pw_pin:0:8} == Vibeshine's"
    elif ! git -C "$UP" cat-file -e "$pw_pin^{commit}" 2>/dev/null || ! git -C "$UP" cat-file -e "$vs_pin^{commit}" 2>/dev/null; then
      unk "pyrowave ${pw_pin:0:8} or ${vs_pin:0:8} not in ref-repos/libs/pyrowave (run with --fetch / tools/sync-refs.sh)"
    elif git -C "$UP" merge-base --is-ancestor "$vs_pin" "$pw_pin"; then
      n="$(git -C "$UP" rev-list --count "$vs_pin..$pw_pin")"
      if (( STRICT )); then bad "shared codec pin ${pw_pin:0:8} is $n commits ahead of Vibeshine's ${vs_pin:0:8} (--strict)"
      else ok "shared codec pin ${pw_pin:0:8} is $n upstream commits ahead of Vibeshine's ${vs_pin:0:8} (allowed within v1 when the corpus passes)"; fi
    else
      bad "shared codec pin ${pw_pin:0:8} is not Vibeshine's ${vs_pin:0:8} or a descendant of it (behind or diverged)"
    fi
  fi
fi

# 4. common-c v1 allowlist
allow="$(show "$CC" "origin/vibe:src/VideoFormats.c")"
for pair in "Vibeshine:${vs_id:-}" "shared-pin:${pw_pin:0:8}"; do
  who="${pair%%:*}" id="${pair#*:}"
  [[ -n "$id" ]] || continue
  if [[ -z "$allow" ]]; then unk "moonlight-common-c origin/vibe:src/VideoFormats.c not found"; break; fi
  if printf '%s\n' "$allow" | grep -E "^[[:space:]]*\"$id\"," >/dev/null; then
    ok "common-c vibe v1 allowlist accepts $who id $id"
  else
    bad "common-c vibe v1 allowlist (src/VideoFormats.c) lacks $who id $id"
  fi
done

# 5. client submodule pointers
pw_tip="$(git -C "$PW" rev-parse -q --verify "origin/vibe^{commit}")" || { unk "moonlight-pyrowave has no origin/vibe"; pw_tip=""; }
while IFS='	' read -r repo path; do
  c="$WS_ROOT/mine/$repo"
  if ! git_valid_clone "$c"; then unk "mine/$repo missing"; continue; fi
  sha="$(git -C "$c" ls-tree "origin/$REF" -- "$path" 2>/dev/null | awk '$2 == "commit" { print $3 }')"
  if [[ -z "$sha" ]]; then unk "$repo origin/$REF has no submodule at $path"; continue; fi
  [[ -n "$pw_tip" ]] || continue
  if ! git -C "$PW" cat-file -e "$sha^{commit}" 2>/dev/null; then
    bad "$repo $REF -> moonlight-pyrowave ${sha:0:8}, unknown to alantian/moonlight-pyrowave (unpushed or per-client commit)"
  elif git -C "$PW" merge-base --is-ancestor "$sha" "$pw_tip"; then
    n="$(git -C "$PW" rev-list --count "$sha..$pw_tip")"
    if [[ "$n" == 0 ]]; then ok "$repo $REF -> moonlight-pyrowave ${sha:0:8} (= PW vibe)"
    else ok "$repo $REF -> moonlight-pyrowave ${sha:0:8} (on PW vibe, $n commits behind its tip)"; fi
  else
    bad "$repo $REF -> moonlight-pyrowave ${sha:0:8}, not reachable from moonlight-pyrowave vibe (merge that branch into PW vibe first)"
  fi
done <<EOF
$CLIENTS
EOF

if (( BAD )); then echo "RESULT : DRIFT ($BAD)"; exit 1; fi
echo "RESULT : OK"
