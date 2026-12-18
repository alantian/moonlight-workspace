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

# write_atomic FILE: copy stdin to FILE via a temp file in the same directory + rename, so an
# interrupted writer never leaves a truncated FILE (the old content stays until the rename).
write_atomic() {
    local tmp
    tmp="$(mktemp "$(dirname "$1")/.$(basename "$1").XXXXXX")" || return 1
    if cat > "$tmp"; then mv -f "$tmp" "$1"; else rm -f "$tmp"; return 1; fi
}

# Random hex string (default 16 bytes = 32 hex chars) from /dev/urandom; no identity in it.
rand_hex() { od -An -N"${1:-16}" -tx1 /dev/urandom | tr -d ' \n'; }

# git_valid_clone DIR: DIR is a usable git checkout (a .git, an origin remote, a HEAD commit).
# A clone killed midway (or a stray non-repo directory) fails this.
git_valid_clone() {
    [ -e "$1/.git" ] && git -C "$1" rev-parse -q --verify 'HEAD^{commit}' >/dev/null 2>&1 &&
        git -C "$1" remote get-url origin >/dev/null 2>&1
}

# git_stale_locks REPO: print git lock files a killed git process may have left behind (they make
# every later git command in REPO fail with "Unable to create '...lock': File exists").
git_stale_locks() {
    local gd; gd="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    # only the repo's own locks (not other worktrees' index.lock under .git/worktrees/)
    { find "$gd" -maxdepth 1 -name '*.lock' -type f; find "$gd/refs" -name '*.lock' -type f; } 2>/dev/null
}

# git_inprogress REPO: name of an unfinished merge/rebase/cherry-pick in REPO (empty if none).
git_inprogress() {
    local gd; gd="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ]; then echo rebase
    elif [ -f "$gd/MERGE_HEAD" ]; then echo merge
    elif [ -f "$gd/CHERRY_PICK_HEAD" ]; then echo cherry-pick
    fi
}

# refuse_ref_repo PATH: die if PATH is inside ref-repos/ — third-party code there is data, never built or run.
refuse_ref_repo() {
    case "$(cd "$1" 2>/dev/null && pwd -P)/" in
        "$(cd "$WS_ROOT" && pwd -P)/ref-repos/"*) die "$1 is under ref-repos/ (untrusted third-party code): never build or run it; port changes into mine/ instead" ;;
    esac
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

# ios_fetch_deps <moonlight-ios checkout>
# Upstream moonlight-ios (18f5040) no longer commits libs/: its setup-deps.py downloads the prebuilt
# SDL3/opus/FFmpeg/OpenSSL/expat release asset of moonlight-stream/moonlight-mobile-deps into libs/.
# Runs it (our own fork's copy, never a ref-repos one) when libs/ is missing or setup-deps.py changed
# since the last run (stamp in libs/). No-op for older checkouts without setup-deps.py.
ios_fetch_deps() {
    local src="$1" want have=""
    [ -f "$src/setup-deps.py" ] || return 0
    want="$(git -C "$src" hash-object setup-deps.py)" || return 1
    [ -f "$src/libs/.ws-deps-stamp" ] && have="$(cat "$src/libs/.ws-deps-stamp")"
    if [ -d "$src/libs" ] && [ "$have" = "$want" ]; then
        return 0
    fi
    echo ">> fetching prebuilt dependencies (setup-deps.py) in $src"
    ( cd "$src" && python3 setup-deps.py ) || { echo "!! setup-deps.py failed"; return 1; }
    echo "$want" > "$src/libs/.ws-deps-stamp"
}

# ---------------------------------------------------------------------------------------------
# Multiple devboxes (see docs/SETUP.md "Multiple devboxes"): several machines share the same
# GitHub repos. Stateless: no machine identity anywhere; shared state lives only in git on GitHub
# (workspace repo, feat/<id> claim branches), everything else is machine-local.

# ws_lock <repo> / ws_unlock <repo>
# Machine-local mutex for git operations in one checkout: parallel agents sharing the same
# workspace checkout otherwise race on FETCH_HEAD/index ("Cannot rebase onto multiple branches",
# autostash conflicts). mkdir is atomic; a lock whose owner pid is gone is taken over.
ws_lock() {
    local d; d="$(git -C "$1" rev-parse --absolute-git-dir)/ws-tools.lock" || return 1
    local waited=0 pid
    until mkdir "$d" 2>/dev/null; do
        pid="$(cat "$d/pid" 2>/dev/null || true)"
        if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
            rm -rf "$d"; continue
        fi
        [ "$waited" -ge 300 ] && { echo "!! ws_lock: $d held for 300 s (pid ${pid:-?}); giving up" >&2; return 1; }
        sleep 1; waited=$((waited + 1))
    done
    echo "$$" > "$d/pid"
}
ws_unlock() {
    local d; d="$(git -C "$1" rev-parse --absolute-git-dir)/ws-tools.lock" || return 0
    [ "$(cat "$d/pid" 2>/dev/null)" = "$$" ] && rm -rf "$d"
    return 0
}

# machine_lock <name> [<wait-s>] / machine_unlock <name>
# Machine-wide, per-user mutex between whole tool runs, from any checkout or worktree (e.g.
# tools/merge-feature.sh's e2e step: two gates' e2e runs at once share the CPU, so per-run scheduling
# such as the "solo" / "timing" groups means nothing). The lock is a symlink in $WS_LOCK_DIR (default
# ${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/moonlight-locks-<uid>, created mode 700; refused unless it is a
# real directory owned by us) whose target is "<pid>|<start time>|<what>" (MACHINE_LOCK_WHAT), so
# taking it (ln -s) is atomic with its content and nothing is ever written through a path. A holder
# that is gone (pid dead, or reused: other start time) is removed under a second lock
# (<name>.takeover, same kind) after re-reading the link, so two waiters can't remove a fresh lock.
# Says who holds it while waiting. Returns 0 when held (also if this process holds it); 1 after
# <wait-s> (default 3600); 2 if the lock can't be used (dir not ours / not writable, or the lock path
# is something other than a symlink).
_ml_dir() { echo "${WS_LOCK_DIR:-${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/moonlight-locks-$(id -u)}"; }
_ml_start() { ps -o lstart= -p "$1" 2>/dev/null | tr -s ' '; }
_ml_me() { echo "$$|$(_ml_start "$$")"; }          # holder id: "<pid>|<start>"
_ml_id() { local a="${1#*|}"; echo "${1%%|*}|${a%%|*}"; }   # link target -> holder id
_ml_stale() {  # HOLDER-ID: 0 if that holder is gone
    local pid="${1%%|*}"
    [ -n "$pid" ] || return 0
    ! kill -0 "$pid" 2>/dev/null || [ "$(_ml_start "$pid")" != "${1#*|}" ]
}
_ml_take() { ln -s "$2" "$1" 2>/dev/null; }   # PATH TARGET: atomic create-if-absent
machine_lock() {
    local dir d max="${2:-3600}" waited=0 me what cur g said=0
    dir="$(_ml_dir)"; d="$dir/$1"; me="$(_ml_me)"
    [ -e "$dir" ] || [ -L "$dir" ] || mkdir -m 700 "$dir" 2>/dev/null   # (its parent exists: runtime / tmp dir)
    if ! { [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ]; }; then
        echo "!! $1 lock: $dir is not a directory owned by $(id -un) (or is a symlink); not using it" >&2
        return 2
    fi
    what="$(echo "${MACHINE_LOCK_WHAT:-$(basename "$0")} since $(date '+%H:%M:%S')" | tr '|' '/')"
    while :; do
        if [ -e "$d" ] && [ ! -L "$d" ]; then
            echo "!! $1 lock: $d exists and is not a lock symlink; not using it" >&2
            return 2
        fi
        if _ml_take "$d" "$me|$what"; then
            [ "$said" -eq 0 ] || echo ">> $1 lock taken after ${waited}s" >&2
            return 0
        fi
        cur="$(readlink "$d" 2>/dev/null)" || cur=""
        if [ -z "$cur" ] && [ ! -L "$d" ]; then
            if [ ! -w "$dir" ]; then
                echo "!! $1 lock: cannot create $d (directory not writable)" >&2
                return 2
            fi
            # else: released between our ln and readlink; try again after the wait below
        fi
        [ -n "$cur" ] && [ "$(_ml_id "$cur")" = "$me" ] && return 0
        if [ -z "$cur" ]; then
            :
        elif _ml_stale "$(_ml_id "$cur")"; then
            # remove it under the takeover lock, and only if it still names the same dead holder
            g="$(readlink "$d.takeover" 2>/dev/null)" || g=""
            if [ -n "$g" ] && _ml_stale "$(_ml_id "$g")"; then rm -f "$d.takeover"; fi
            if _ml_take "$d.takeover" "$me|takeover"; then
                if [ "$(readlink "$d" 2>/dev/null)" = "$cur" ]; then
                    echo ">> $1 lock: holder pid ${cur%%|*} is gone; taking it over" >&2
                    rm -f "$d"
                fi
                rm -f "$d.takeover"
            fi
        elif [ $((waited % 60)) -eq 0 ]; then
            echo ">> waiting for another $1 on this machine: pid ${cur%%|*}, ${cur##*|} (${waited}s so far, max ${max}s)" >&2
            said=1
        fi
        [ "$waited" -ge "$max" ] && { echo "!! $1 lock: still held by pid ${cur%%|*} after ${max}s" >&2; return 1; }
        sleep 1; waited=$((waited + 1))
    done
}
machine_unlock() {
    local d cur; d="$(_ml_dir)/$1"
    cur="$(readlink "$d" 2>/dev/null)" || return 0
    [ "$(_ml_id "$cur")" = "$(_ml_me)" ] && rm -f "$d"
    return 0
}

# ws_commit_push "<message>" <paths...>
# Commit only <paths> in the workspace repo ($WS_REPO, default $WS_ROOT) on the current branch,
# then `git pull --rebase --autostash` + push, retrying up to 5 times with backoff when someone
# else pushed in between. Never force-pushes. Returns 0 on success (also when there was
# nothing to commit or push), 3 on a real rebase conflict (rebase aborted, the local commit is
# kept unpushed), 1 on other failures.
ws_commit_push() {
    [ $# -ge 2 ] || die "usage: ws_commit_push <message> <path>..."
    local _repo="${WS_REPO:-$WS_ROOT}" _rc
    ws_lock "$_repo" || return 1
    _ws_commit_push_locked "$@"; _rc=$?
    ws_unlock "$_repo"
    return $_rc
}
_ws_commit_push_locked() {
    local msg="$1" repo="${WS_REPO:-$WS_ROOT}" br try=1 delay=1
    shift
    local op; op="$(git_inprogress "$repo")"
    if [ -n "$op" ]; then
        # Left by an interrupted earlier run, or a manual conflict resolution: never abort it
        # automatically (that could throw away someone's resolution).
        echo "!! ws_commit_push: a $op is in progress in $repo (interrupted run or manual conflict resolution)." >&2
        echo "!! Finish it (git -C $repo $op --continue) or drop it (git -C $repo $op --abort), then re-run." >&2
        return 1
    fi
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
                echo "!! ws_commit_push: conflict rebasing onto origin/$br (someone else changed the same lines)." >&2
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
