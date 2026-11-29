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
