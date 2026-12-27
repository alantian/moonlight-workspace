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
for f in "$TOOLS"/*.sh "$TOOLS"/lib/*.sh "$TOOLS"/tests/*.sh "$TOOLS"/e2e/*.sh "$TOOLS"/e2e/lib/*.sh "$TOOLS"/e2e/tests/*.sh; do
    if bash -n "$f"; then pass "syntax $(basename "$f")"; else fail "syntax $f"; fi
done

# GNU-only / bash>=4 constructs (common.sh may mention them in comments / guarded fallbacks).
PATTERN='(^|[^_[:alnum:]])(mapfile|readarray|declare -A|local -A|numfmt|nproc[^_[:alnum:]]|stat -c|date -I|grep -P|readlink -f|sed -i)|\$\{[[:alnum:]_]+(,,|\^\^)\}'
hits="$(grep -nE "$PATTERN" "$TOOLS"/*.sh "$TOOLS"/tests/*.sh "$TOOLS"/e2e/run.sh "$TOOLS"/e2e/lib/*.sh "$TOOLS"/e2e/tests/*.sh 2>/dev/null | grep -v 'tests/portability.sh' || true)"
if [[ -z "$hits" ]]; then pass "no GNU-only/bash4 constructs"; else fail "non-portable constructs:"; echo "$hits"; fi
# BSD sed writes a literal "r" for \r in a replacement: make CRs with awk (printf "%s\r\n")
hits="$(grep -nE 'sed[^|]*s/[^/]*/[^/]*\\r' "$TOOLS"/*.sh "$TOOLS"/lib/*.sh "$TOOLS"/tests/*.sh "$TOOLS"/e2e/run.sh "$TOOLS"/e2e/lib/*.sh "$TOOLS"/e2e/tests/*.sh 2>/dev/null | grep -v 'tests/portability.sh' || true)"
if [[ -z "$hits" ]]; then pass "no sed \\r replacements"; else fail "sed replacement with \\r (GNU-only):"; echo "$hits"; fi

eq() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi; }
# every e2e test declares whether it may be skipped as proven (tools/e2e/run.sh --skip-proven)
for f in "$TOOLS"/e2e/tests/*.sh; do
    if grep -E '^# (proven: (protocol|never)|client: [a-z]+)$' "$f" >/dev/null; then :; else fail "$(basename "$f"): no '# proven: protocol|never' / '# client:' header"; fi
done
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
empty=(); cnt() { echo $#; }; eq "empty array under set -u" "$(cnt ${empty[@]+"${empty[@]}"})" 0
printf 'old\n' > "$D/w"; printf 'new\n' | write_atomic "$D/w"; eq "write_atomic" "$(cat "$D/w")" new
set +e; printf 'x\n' | write_atomic "$D/nodir/w" 2>/dev/null; rc=$?; set -e
if [[ $rc -ne 0 ]]; then pass "write_atomic fails cleanly"; else fail "write_atomic into a missing dir"; fi
eq "write_atomic leaves no temp files" "$(find "$D" -name '.w.*' | wc -l | tr -d ' ')" 0
h1="$(rand_hex)"; h2="$(rand_hex 4)"
if [[ "$h1" =~ ^[0-9a-f]{32}$ && "$h2" =~ ^[0-9a-f]{8}$ && "$h1" != "$(rand_hex)" ]]; then pass "rand_hex"; else fail "rand_hex '$h1' '$h2'"; fi
if have git; then
    mkdir "$D/notrepo"; git init -q "$D/empty"
    if git_valid_clone "$D/notrepo" || git_valid_clone "$D/empty"; then fail "git_valid_clone accepts a half clone"; else pass "git_valid_clone rejects half clones"; fi
    git -C "$D/empty" -c user.name=t -c user.email=t@e.invalid -c commit.gpgsign=false commit -q --allow-empty -m x
    git -C "$D/empty" remote add origin "$D/notrepo"
    if git_valid_clone "$D/empty"; then pass "git_valid_clone accepts a clone"; else fail "git_valid_clone rejects a clone"; fi
    eq "git_inprogress none" "$(git_inprogress "$D/empty")" ""
    git -C "$D/empty" rev-parse HEAD > "$D/empty/.git/MERGE_HEAD"; eq "git_inprogress merge" "$(git_inprogress "$D/empty")" merge
    touch "$D/empty/.git/index.lock"; eq "git_stale_locks" "$(git_stale_locks "$D/empty")" "$(cd "$D/empty/.git" && pwd -P)/index.lock"
fi
# Windows dependency scripts used a single tag before the hashed asset map.
. "$TOOLS/lib/qt-deps.sh"
printf '%s\n' '$Tag = "v23"' > "$D/deps.ps1"
eq "legacy Qt dependency" "$(qt_windows_deps "$D/deps.ps1")" "v23 "
url=https://github.com/moonlight-stream/moonlight-qt-deps/releases/download/v27
digest=7ddf7857275f602fe342854a5ef458d0bddbca7a6dc409d266475149dff2ef59
printf '"%s/Windows-ARM64.zip" = "ignored"\n"%s/Windows-x64.zip" = "%s"\n' "$url" "$url" "$digest" > "$D/deps.ps1"
eq "hashed Qt x64 dependency" "$(qt_windows_deps "$D/deps.ps1")" "v27 $digest"
printf '"%s/Windows-x64.zip" = "bad"\n' "$url" > "$D/deps.ps1"
if qt_windows_deps "$D/deps.ps1" >/dev/null; then fail "invalid dependency hash"; fi
: > "$D/deps.ps1"
if qt_windows_deps "$D/deps.ps1" >/dev/null; then fail "missing dependency pin"; fi

rm -rf "$D"

echo
if [[ $FAIL -eq 0 ]]; then echo "portability: all checks passed"; else echo "portability: $FAIL failure(s)"; exit 1; fi
