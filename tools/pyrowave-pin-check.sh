#!/usr/bin/env bash
# PyroWave pin / drift check (backlog pyrowave-sync-process; policy in docs/WORKFLOW.md "PyroWave sync").
# Read-only, offline (uses the local clones; --fetch updates them first). Checks:
#   1. Vibeshine is self-consistent: third-party/pyrowave/VENDOR.txt pin == src/pyrowave_protocol.h BITSTREAM_ID,
#      or the id is one the common-c v1 allowlist accepts (since canary 2026-12 the advertised id is a
#      compatibility id for frozen v1, 186f0393, not the vendored commit).
#   2. Vibeshine has not moved: its pin == the host pin recorded in moonlight-pyrowave codec/VENDOR.txt
#      ("(Vibeshine) pins <id>"). A move means re-triage: new host encoder -> new corpus, allowlist, VENDOR.txt.
#      Vibeshine's origin/canary branch is read too (both host pins are reported): its pin must equal the
#      recorded "canary pins <id>" (informational while VENDOR.txt records none), and the encoder sources it
#      vendors must be the ones the canary corpus set was encoded from
#      (tests/corpus/tools/host-vibeshine-canary/encoder-sources.txt) -- else a new corpus set is due. When
#      canary lands on master, master's pin equals the recorded canary pin: reported as ok with a reminder.
#   3. The shared codec pin (moonlight-pyrowave codec/VENDOR.txt) is Vibeshine's pin or an upstream descendant
#      of it (ahead within bitstream v1, corpus-gated). --strict: it must equal Vibeshine's pin.
#   4. common-c vibe's v1 allowlist (src/VideoFormats.c) accepts Vibeshine's id and the shared pin's id.
#   5. Each client's vibe points its moonlight-pyrowave submodule at a commit reachable from moonlight-pyrowave
#      vibe (never a per-client copy / unmerged feat commit); lagging behind PW vibe is reported, not a failure.
# Usage: tools/pyrowave-pin-check.sh [--fetch] [--strict] [--ref <client branch, default vibe>] [--pw-ref <shared-repo branch, default vibe>]
#        (common-c: always vibe; --pw-ref only changes which codec/VENDOR.txt + corpus record are read, e.g. an
#        unmerged feat branch; check 5 always uses moonlight-pyrowave vibe)
# Output: "ok ..." / "! ..." (drift) / "? ..." (could not check) / "i ..." (informational, never drift) lines,
#         then RESULT : OK|DRIFT.
# Exit: 0 ok, 1 drift (or a check could not run), 2 usage.
set -uo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
FETCH=0; STRICT=0; REF=vibe; PWREF=vibe; want_ref=0
for a in "$@"; do
  if (( want_ref == 1 )); then REF="$a"; want_ref=0; continue; fi
  if (( want_ref == 2 )); then PWREF="$a"; want_ref=0; continue; fi
  case "$a" in
    --fetch) FETCH=1 ;;
    --strict) STRICT=1 ;;
    --ref) want_ref=1 ;;
    --ref=*) REF="${a#--ref=}" ;;
    --pw-ref) want_ref=2 ;;
    --pw-ref=*) PWREF="${a#--pw-ref=}" ;;
    *) echo "usage: $0 [--fetch] [--strict] [--ref <branch>] [--pw-ref <branch>]" >&2; exit 2 ;;
  esac
done
(( want_ref )) && { echo "usage: --ref / --pw-ref need a branch" >&2; exit 2; }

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
info() { echo "i   $*"; }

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

allow="$(show "$CC" "origin/vibe:src/VideoFormats.c")"
allowed() { [[ -n "$1" ]] && printf '%s\n' "$allow" | grep -E "^[[:space:]]*\"$1\"," >/dev/null; }
host_pin() { show "$VS" "$1:third-party/pyrowave/VENDOR.txt" | sed -nE 's/^pyrowave:[[:space:]]+([0-9a-f]{40}).*/\1/p' | head -1; }
host_id() { show "$VS" "$1:src/pyrowave_protocol.h" | sed -nE 's/.*BITSTREAM_ID = "([0-9a-f]{8})".*/\1/p' | head -1; }

# 1. Vibeshine pin and advertised id: master (the checked-out HEAD), then origin/canary
# self_consistent <label> <pin> <id>
self_consistent() {
  if [[ -z "$2" || -z "$3" ]]; then
    unk "$1 pin/id not found (third-party/pyrowave/VENDOR.txt, src/pyrowave_protocol.h moved?)"
  elif [[ "${2:0:8}" == "$3" ]]; then
    ok "$1 vendors pyrowave ${2:0:8} and advertises bitstream id $3"
  elif allowed "$3"; then
    ok "$1 vendors pyrowave ${2:0:8} and advertises bitstream id $3 (v1 compatibility id, in the common-c allowlist)"
  else
    bad "$1 vendors pyrowave ${2:0:8} but advertises bitstream id $3, which the common-c v1 allowlist does not accept"
  fi
}
vs_pin="$(host_pin HEAD)"
vs_id="$(host_id HEAD)"
self_consistent "Vibeshine $(git -C "$VS" rev-parse --short HEAD)" "$vs_pin" "$vs_id"
cn_pin=""; cn_id=""
if git -C "$VS" rev-parse -q --verify "origin/canary^{commit}" >/dev/null 2>&1; then
  cn_pin="$(host_pin origin/canary)"
  cn_id="$(host_id origin/canary)"
  self_consistent "Vibeshine canary $(git -C "$VS" rev-parse --short origin/canary)" "$cn_pin" "$cn_id"
else
  info "Vibeshine has no origin/canary branch: only master's pin is checked"
fi

# 2./3. shared codec pin vs Vibeshine
pw_vendor="$(show "$PW" "origin/$PWREF:codec/VENDOR.txt")"
pw_pin="$(printf '%s\n' "$pw_vendor" | sed -nE 's/^[[:space:]]+pyrowave[[:space:]]+([0-9a-f]{40}).*/\1/p' | head -1)"
pw_host="$(printf '%s\n' "$pw_vendor" | tr '\n' ' ' | sed -nE 's/.*\(Vibeshine\)[[:space:]]+pins[[:space:]]+([0-9a-f]{8}).*/\1/p')"
pw_canary="$(printf '%s\n' "$pw_vendor" | tr '\n' ' ' | sed -nE 's/.*[[:space:]]canary[[:space:]]+pins[[:space:]]+([0-9a-f]{8}).*/\1/p')"
if [[ -z "$pw_pin" ]]; then
  unk "moonlight-pyrowave origin/$PWREF codec/VENDOR.txt has no pyrowave pin line"
else
  if [[ -z "$pw_host" ]]; then
    unk "moonlight-pyrowave codec/VENDOR.txt no longer records the host pin ('(Vibeshine) pins <id>')"
  elif [[ -n "$vs_pin" && "$pw_host" != "${vs_pin:0:8}" && "$pw_canary" == "${vs_pin:0:8}" ]]; then
    ok "Vibeshine master now vendors ${vs_pin:0:8}, the pin recorded for canary (its corpus set exists): update the master pin in moonlight-pyrowave codec/VENDOR.txt ($pw_host -> ${vs_pin:0:8})"
  elif [[ -n "$vs_pin" && "$pw_host" != "${vs_pin:0:8}" ]]; then
    bad "Vibeshine moved its pyrowave pin $pw_host -> ${vs_pin:0:8}: triage it into moonlight-pyrowave (regenerate the v1 corpus from the new host encoder, check the bitstream is still v1, common-c allowlist, codec/VENDOR.txt)"
  elif [[ -n "$vs_pin" ]]; then
    ok "Vibeshine pin ${vs_pin:0:8} matches the host pin recorded in moonlight-pyrowave codec/VENDOR.txt"
  fi
  if [[ -n "$cn_pin" ]]; then
    if [[ -z "$pw_canary" && "$cn_pin" == "$vs_pin" ]]; then
      info "Vibeshine canary pin ${cn_pin:0:8} == master's (moonlight-pyrowave origin/$PWREF codec/VENDOR.txt records no canary pin)"
    elif [[ -z "$pw_canary" ]]; then
      info "Vibeshine canary vendors pyrowave ${cn_pin:0:8} (master ${vs_pin:0:8}); moonlight-pyrowave origin/$PWREF codec/VENDOR.txt records no 'canary pins <id>' yet (backlog pyrowave-vibeshine-canary-pin)"
    elif [[ "$pw_canary" != "${cn_pin:0:8}" ]]; then
      bad "Vibeshine canary moved its pyrowave pin $pw_canary -> ${cn_pin:0:8}: triage it into moonlight-pyrowave (new corpus set from the canary encoder, still v1?, common-c allowlist, codec/VENDOR.txt)"
    else
      ok "Vibeshine canary pin ${cn_pin:0:8} matches the canary pin recorded in moonlight-pyrowave codec/VENDOR.txt"
    fi
    # the encoder the canary corpus set was encoded from vs the encoder canary vendors now
    enc="$(show "$PW" "origin/$PWREF:tests/corpus/tools/host-vibeshine-canary/encoder-sources.txt" | grep -v '^#')"
    if [[ -z "$enc" ]]; then
      info "moonlight-pyrowave origin/$PWREF has no canary corpus encoder record (tests/corpus/tools/host-vibeshine-canary/encoder-sources.txt): canary's encoder sources not compared"
    else
      changed=""; n=0
      while read -r blob f; do
        [[ -n "$blob" ]] || continue
        n=$((n + 1))
        [[ "$(git -C "$VS" rev-parse -q --verify "origin/canary:third-party/pyrowave/pyrowave/$f" 2>/dev/null)" == "$blob" ]] || changed="$changed $f"
      done <<ENC
$enc
ENC
      if [[ -z "$changed" ]]; then
        ok "Vibeshine canary's $n encoder sources are the ones the v1-a32b05e0-vibeshine corpus set was encoded from"
      else
        bad "Vibeshine canary's encoder changed since the v1-a32b05e0-vibeshine corpus set was encoded ($changed ): re-apply the host patch in moonlight-pyrowave tests/corpus/tools/host-vibeshine-canary and add a corpus set"
      fi
    fi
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
  if [[ -n "$cn_pin" && "$cn_pin" != "$vs_pin" ]]; then
    if [[ "$pw_pin" == "$cn_pin" ]]; then
      ok "shared codec pin ${pw_pin:0:8} == Vibeshine canary's"
    elif ! git -C "$UP" cat-file -e "$pw_pin^{commit}" 2>/dev/null || ! git -C "$UP" cat-file -e "$cn_pin^{commit}" 2>/dev/null; then
      unk "pyrowave ${pw_pin:0:8} or ${cn_pin:0:8} not in ref-repos/libs/pyrowave (run with --fetch / tools/sync-refs.sh)"
    elif git -C "$UP" merge-base --is-ancestor "$cn_pin" "$pw_pin"; then
      ok "shared codec pin ${pw_pin:0:8} is $(git -C "$UP" rev-list --count "$cn_pin..$pw_pin") upstream commits ahead of Vibeshine canary's ${cn_pin:0:8}"
    else
      info "shared codec pin ${pw_pin:0:8} is behind or diverged from Vibeshine canary's ${cn_pin:0:8} (fine while that is bitstream v1 and its corpus set passes)"
    fi
  fi
fi

# 4. common-c v1 allowlist
pairs="Vibeshine:${vs_id:-} shared-pin:${pw_pin:0:8}"
[[ -n "$cn_id" && "$cn_id" != "$vs_id" ]] && pairs="$pairs Vibeshine-canary:$cn_id"
for pair in $pairs; do
  who="${pair%%:*}" id="${pair#*:}"
  [[ -n "$id" ]] || continue
  if [[ -z "$allow" ]]; then unk "moonlight-common-c origin/vibe:src/VideoFormats.c not found"; break; fi
  if allowed "$id"; then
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
  if [[ "$REF" != vibe ]] && ! git -C "$c" rev-parse -q --verify "origin/$REF^{commit}" >/dev/null; then
    info "$repo has no origin/$REF (item doesn't touch it)"; continue
  fi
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
