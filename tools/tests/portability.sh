#!/usr/bin/env bash
# Portability smoke test for tools/*.sh: syntax under the running bash (run it with macOS
# /bin/bash 3.2 or `podman run --rm -v "$PWD/tools:/w/tools:ro" docker.io/library/bash:3.2
# bash /w/tools/tests/portability.sh`), a grep for GNU/bash-4-only constructs, and unit
# checks of tools/lib/common.sh. Exit 0 = all good.
set -euo pipefail
TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$TOOLS/lib/common.sh"
FAIL=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAIL=$((FAIL + 1)); }

echo "bash $BASH_VERSION on $(uname -s) $(uname -m)"
for f in "$TOOLS"/*.sh "$TOOLS"/lib/*.sh "$TOOLS"/tests/*.sh; do
    if bash -n "$f"; then pass "syntax $(basename "$f")"; else fail "syntax $f"; fi
done

# GNU-only / bash>=4 constructs (common.sh may mention them in comments / guarded fallbacks).
PATTERN='(^|[^_[:alnum:]])(mapfile|readarray|declare -A|local -A|numfmt|nproc[^_[:alnum:]]|stat -c|date -I|grep -P|readlink -f|sed -i)|\$\{[[:alnum:]_]+(,,|\^\^)\}'
hits="$(grep -nE "$PATTERN" "$TOOLS"/*.sh "$TOOLS"/tests/*.sh 2>/dev/null | grep -v 'tests/portability.sh' || true)"
if [[ -z "$hits" ]]; then pass "no GNU-only/bash4 constructs"; else fail "non-portable constructs:"; echo "$hits"; fi

eq() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi; }
case "$(uname -s)" in Darwin) eq os_name "$(os_name)" macos ;; Linux) eq os_name "$(os_name)" linux ;; esac
n="$(ncpu)"; if [[ "$n" =~ ^[0-9]+$ && "$n" -ge 1 ]]; then pass "ncpu=$n"; else fail "ncpu '$n'"; fi
t="$(iso_now)"; if [[ "$t" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[+-][0-9]{2}:[0-9]{2}$ ]]; then pass "iso_now=$t"; else fail "iso_now '$t'"; fi
D="$(mktempdir portability)"
printf 'abc' > "$D/small"; eq "file_size_human small" "$(file_size_human "$D/small")" 3B
dd if=/dev/zero of="$D/big" bs=1024 count=1536 2>/dev/null; eq "file_size_human 1.5M" "$(file_size_human "$D/big")" 1.5M
printf '| item-1 | Qt | src | todo | | note |\n' > "$D/backlog"; chmod 640 "$D/backlog"
sed_inplace -E "s/^\| item-1 \| (.*) \| (review|todo|in-progress[^|]*) \| /| item-1 | \1 | done | /" "$D/backlog"
eq "sed_inplace" "$(cat "$D/backlog")" "| item-1 | Qt | src | done | | note |"
# shellcheck disable=SC2012
perm="$(ls -l "$D/backlog" | cut -c1-10)"; eq "sed_inplace keeps mode" "$perm" "-rw-r-----"
mkdir -p "$D/a/b"; eq "abspath dir" "$(abspath "$D/a/b/../b")" "$(cd "$D/a/b" && pwd -P)"
set +e
run_with_timeout 1 sleep 10; rc=$?
set -e
if [[ $rc -eq 124 || $rc -eq 143 ]]; then pass "run_with_timeout expires ($rc)"; else fail "run_with_timeout rc=$rc"; fi
set +e; run_with_timeout 10 sh -c 'exit 7'; rc=$?; set -e
eq "run_with_timeout passes status" "$rc" 7
n="$(MOONLIGHT_DEVBOX='' devbox_name)"; if [[ "$n" =~ ^box-[0-9a-f]{6}$ ]]; then pass "devbox_name hashed ($n)"; else fail "devbox_name '$n'"; fi
eq "devbox_name override" "$(MOONLIGHT_DEVBOX=mac-1 devbox_name)" mac-1
eq "iso_utc_to_epoch" "$(iso_utc_to_epoch 2000-02-29T23:59:59Z)" 951868799
eq "iso_utc_to_epoch roundtrip" "$(iso_utc_to_epoch "$(iso_utc_now)")" "$(date +%s)"
if iso_utc_to_epoch 2026-11-29 >/dev/null; then fail "iso_utc_to_epoch accepts junk"; else pass "iso_utc_to_epoch rejects junk"; fi
empty=(); cnt() { echo $#; }; eq "empty array under set -u" "$(cnt ${empty[@]+"${empty[@]}"})" 0
rm -rf "$D"

echo
if [[ $FAIL -eq 0 ]]; then echo "portability: all checks passed"; else echo "portability: $FAIL failure(s)"; exit 1; fi
