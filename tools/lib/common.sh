# shellcheck shell=bash
# Portable helpers shared by tools/*.sh. Source it, don't execute it:
#   . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
# Must work on Linux (GNU coreutils, bash 4/5) and macOS (BSD userland, bash 3.2):
# no mapfile/readarray, no associative arrays, no ${v,,}, no GNU-only flags; empty arrays
# are expanded as ${a[@]+"${a[@]}"} because bash 3.2 treats "${a[@]}" as unset under set -u.

# This file lives in <tools>/lib/; the workspace root is <tools>/.. (normally tools/).
WS_TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC2034  # used by the sourcing scripts
WS_ROOT="$(cd "$WS_TOOLS/.." && pwd)"

die() { echo "error: $*" >&2; exit 2; }
have() { command -v "$1" >/dev/null 2>&1; }

# linux | macos | <lowercase uname>
os_name() {
    case "$(uname -s)" in
        Linux) echo linux ;;
        Darwin) echo macos ;;
        *) uname -s | tr '[:upper:]' '[:lower:]' ;;
    esac
}

# Number of logical CPUs.
ncpu() {
    nproc 2>/dev/null && return
    sysctl -n hw.logicalcpu 2>/dev/null && return
    getconf _NPROCESSORS_ONLN 2>/dev/null && return
    echo 4
}

# File size in bytes / human readable (1024-based, like numfmt --to=iec).
file_size_bytes() { wc -c < "$1" | tr -d ' '; }
file_size_human() {
    file_size_bytes "$1" | awk '{ s=$1; split("B K M G T", u, " "); i=1;
        while (s >= 1024 && i < 5) { s /= 1024; i++ }
        if (i == 1) printf "%d%s\n", s, u[i]; else printf "%.1f%s\n", s, u[i] }'
}

# sed -i replacement: sed_inplace [sed args...] FILE  (keeps the file's inode/permissions).
sed_inplace() {
    [ $# -ge 2 ] || die "sed_inplace: need sed args and a file"
    local n=$(($# - 1)) file tmp
    eval "file=\${$#}"
    tmp="$(mktemp "${TMPDIR:-/tmp}/sedinplace.XXXXXX")" || return 1
    if sed "${@:1:$n}" "$file" > "$tmp"; then
        cat "$tmp" > "$file"; rm -f "$tmp"
    else
        rm -f "$tmp"; return 1
    fi
}

# ISO-8601 timestamp with seconds and a colon in the offset (like GNU date -Iseconds).
iso_now() { date +%Y-%m-%dT%H:%M:%S%z | sed -E 's/([+-][0-9]{2})([0-9]{2})$/\1:\2/'; }

# Absolute, symlink-free path of an existing file or directory (portable readlink -f
# for the last component's parent; good enough for our checkouts).
abspath() {
    if [ -d "$1" ]; then (cd "$1" && pwd -P)
    else printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"; fi
}

# Portable mktemp -d with a readable prefix.
mktempdir() { mktemp -d "${TMPDIR:-/tmp}/${1:-ws}.XXXXXX"; }

# run_with_timeout SECONDS CMD... -> exit status of CMD, 124 on timeout (like coreutils timeout).
run_with_timeout() {
    local secs="$1"; shift
    if have timeout; then timeout "$secs" "$@"; return; fi
    if have gtimeout; then gtimeout "$secs" "$@"; return; fi
    local pid wpid rc=0 flag
    flag="$(mktemp "${TMPDIR:-/tmp}/timeout.XXXXXX")"; rm -f "$flag"
    "$@" & pid=$!
    ( sleep "$secs"; touch "$flag"; kill -TERM "$pid" 2>/dev/null; sleep 5; kill -KILL "$pid" 2>/dev/null ) \
        >/dev/null 2>&1 </dev/null & wpid=$!
    wait "$pid" || rc=$?
    kill "$wpid" 2>/dev/null; wait "$wpid" 2>/dev/null || true
    if [ -e "$flag" ]; then rm -f "$flag"; return 124; fi
    return "$rc"
}

# Container engine: $CONTAINER_ENGINE, else podman, else docker (empty if none).
container_engine() {
    if [ -n "${CONTAINER_ENGINE:-}" ]; then echo "$CONTAINER_ENGINE"
    elif have podman; then echo podman
    elif have docker; then echo docker
    fi
}

# Print the git submodule sync block shared by the build scripts.
#   sync_submodules <checkout>   (honours KEEP_SUBMODULES=1)
sync_submodules() {
    local src="$1"
    if [ -z "${KEEP_SUBMODULES:-}" ]; then
        if git -C "$src" submodule status --recursive | grep -q '^[+-]'; then
            echo ">> syncing submodules in $src to recorded commits"
        fi
        git -C "$src" submodule update --init --recursive -q
    elif git -C "$src" submodule status --recursive | grep -q '^+'; then
        echo ">> WARNING: KEEP_SUBMODULES set and submodules differ from recorded commits:"
        git -C "$src" submodule status --recursive | grep '^+'
    fi
}

# ---------------------------------------------------------------------------------------------
# Multiple devboxes (see docs/SETUP.md "Multiple devboxes"): several machines share the same
# GitHub repos; shared state lives only on GitHub, everything else is machine-local.

# sha256 of stdin as lowercase hex.
sha256_hex() {
    if have sha256sum; then sha256sum | cut -d' ' -f1
    elif have shasum; then shasum -a 256 | cut -d' ' -f1
    else openssl dgst -sha256 | sed 's/^.* //'; fi
}

# Short, publishable name of this machine: $MOONLIGHT_DEVBOX if set (letters, digits, . _ -),
# else "box-" + first 6 hex of sha256(hostname) — never the raw hostname.
devbox_name() {
    if [ -n "${MOONLIGHT_DEVBOX:-}" ]; then
        case "$MOONLIGHT_DEVBOX" in
            *[!A-Za-z0-9._-]*) die "MOONLIGHT_DEVBOX='$MOONLIGHT_DEVBOX': use only letters, digits, . _ -" ;;
        esac
        printf '%s\n' "$MOONLIGHT_DEVBOX"; return
    fi
    local h
    h="$(hostname 2>/dev/null || uname -n)"
    printf 'box-%s\n' "$(printf '%s' "$h" | sha256_hex | cut -c1-6)"
}

# UTC timestamp "YYYY-MM-DDTHH:MM:SSZ" and its inverse (pure arithmetic: no GNU/BSD date
# parsing differences). iso_utc_to_epoch prints nothing and fails on malformed input.
iso_utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
iso_utc_to_epoch() {
    case "$1" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
        *) return 1 ;;
    esac
    local y=$((10#${1:0:4})) m=$((10#${1:5:2})) d=$((10#${1:8:2}))
    local H=$((10#${1:11:2})) M=$((10#${1:14:2})) S=$((10#${1:17:2})) era yoe doy doe
    # days_from_civil (H. Hinnant)
    [ "$m" -le 2 ] && y=$((y - 1))
    era=$((y / 400)); yoe=$((y - era * 400))
    if [ "$m" -gt 2 ]; then doy=$(((153 * (m - 3) + 2) / 5 + d - 1)); else doy=$(((153 * (m + 9) + 2) / 5 + d - 1)); fi
    doe=$((yoe * 365 + yoe / 4 - yoe / 100 + doy))
    echo $(((era * 146097 + doe - 719468) * 86400 + H * 3600 + M * 60 + S))
}

# ws_commit_push "<message>" <paths...>
# Commit only <paths> in the workspace repo ($WS_REPO, default $WS_ROOT) on the current branch,
# then `git pull --rebase --autostash` + push, retrying up to 5 times with backoff when another
# devbox pushed in between. Never force-pushes. Returns 0 on success (also when there was
# nothing to commit or push), 3 on a real rebase conflict (rebase aborted, the local commit is
# kept unpushed), 1 on other failures.
ws_commit_push() {
    [ $# -ge 2 ] || die "usage: ws_commit_push <message> <path>..."
    local msg="$1" repo="${WS_REPO:-$WS_ROOT}" br try=1 delay=1
    shift
    br="$(git -C "$repo" symbolic-ref -q --short HEAD)" || { echo "ws_commit_push: detached HEAD in $repo" >&2; return 1; }
    git -C "$repo" add -A -- "$@" || return 1
    if ! git -C "$repo" diff --cached --quiet -- "$@"; then
        git -C "$repo" commit -q -m "$msg" -- "$@" || return 1
    fi
    while :; do
        if ! git -C "$repo" pull -q --rebase --autostash origin "$br"; then
            if [ -d "$(git -C "$repo" rev-parse --absolute-git-dir)/rebase-merge" ] ||
               [ -d "$(git -C "$repo" rev-parse --absolute-git-dir)/rebase-apply" ]; then
                git -C "$repo" rebase --abort >/dev/null 2>&1
                echo "!! ws_commit_push: conflict rebasing onto origin/$br (another devbox changed the same lines)." >&2
                echo "!! Rebase aborted; your commit is kept locally, unpushed. Resolve with:" >&2
                echo "!!   git -C $repo pull --rebase origin $br   # fix conflicts, then: git push origin $br" >&2
                return 3
            fi
            echo "!! ws_commit_push: git pull failed (try $try/5)" >&2
        elif [ -z "$(git -C "$repo" rev-list "origin/$br..HEAD" 2>/dev/null)" ]; then
            return 0  # nothing (left) to push
        elif git -C "$repo" push -q origin "$br" 2>/dev/null; then
            return 0
        else
            echo ">> ws_commit_push: push rejected (origin/$br moved?), retry $try/5" >&2
        fi
        [ "$try" -ge 5 ] && { echo "!! ws_commit_push: giving up after 5 tries; commit kept locally" >&2; return 1; }
        try=$((try + 1))
        sleep $((delay + RANDOM % 2)); delay=$((delay * 2))
    done
}
