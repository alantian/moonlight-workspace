#!/usr/bin/env bash
# Switch devboxes safely. State lives only in git on GitHub (see AGENTS.md "Multiple devboxes").
#
#   tools/devbox.sh status    # start of a session: pull everything, show where things stand
#   tools/devbox.sh handoff   # end of a session: verify nothing is left only on this machine
#
# status   — pulls the workspace repo, fetches every mine/* repo, fast-forwards clean local
#            vibe/master, then reports: vibe heads + CI result, latest vibe tag, open feat/* and
#            upstream-fix/* claims on origin (with age), in-progress backlog rows, and anything
#            local that is not on origin. Read-only apart from fast-forwards.
# handoff  — exits non-zero if anything would be lost by leaving this machine: dirty or unpushed
#            work in the workspace, mine/* repos or worktrees/, unpushed vibe tags, a held
#            workspace lock. Prints what to push. Does not push anything itself.
# Safe to re-run any time.
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

cmd="${1:-status}"
cd "$WS_ROOT"
problems=0
warn() { echo "  ! $*"; problems=$((problems + 1)); }

mine_repos() { awk -F'\t' '$3 == "mine" { print $1 }' repos.tsv; }

# Local branches we own (feat/*, upstream-fix/*, vibe, master) that are ahead of origin or missing there.
check_unpushed_branches() { # <repo dir>
    local r="$1" b ahead
    for b in $(git -C "$r" for-each-ref --format='%(refname:short)' refs/heads/vibe refs/heads/master \
               'refs/heads/feat/*' 'refs/heads/upstream-fix/*'); do
        if ! git -C "$r" rev-parse -q --verify "refs/remotes/origin/$b" >/dev/null; then
            # A merged feature branch whose origin copy was deleted is fine.
            if git -C "$r" merge-base --is-ancestor "$b" origin/vibe 2>/dev/null; then continue; fi
            warn "$r: branch $b exists only on this machine"
            continue
        fi
        ahead=$(git -C "$r" rev-list --count "origin/$b..$b")
        [ "$ahead" = 0 ] || warn "$r: $b is $ahead commit(s) ahead of origin (push it)"
    done
}

check_dirty() { # <dir> <label>
    local s
    s=$(git -C "$1" status --porcelain --ignore-submodules=dirty 2>/dev/null | head -5 || true)
    [ -z "$s" ] || warn "$2 has uncommitted changes:"$'\n'"$(echo "$s" | sed 's/^/      /')"
}

# Our release tags (v*-vibe.N, vibe.N) that origin does not have.
check_tags() { # <repo dir>
    local r="$1" t remote
    remote=$(git -C "$r" ls-remote --tags origin 2>/dev/null | awk '{print $2}' | sed 's#refs/tags/##; s#\^{}##' | sort -u)
    for t in $(git -C "$r" tag -l '*vibe.*'); do
        echo "$remote" | grep -Fx "$t" >/dev/null || warn "$r: tag $t not pushed (git -C $r push origin $t)"
    done
}

ci_line() { # <repo dir> <sha>
    have gh || { echo "gh missing"; return; }
    local slug
    slug=$(git -C "$1" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
    gh run list -R "$slug" --commit "$2" --json workflowName,status,conclusion \
        -q '.[] | "\(.workflowName)=\(if .status=="completed" then .conclusion else .status end)"' 2>/dev/null \
        | sort -u | tr '\n' ' ' || true
}

age() { # <commit-ish in repo> <repo>
    local t now
    t=$(git -C "$2" log -1 --format=%ct "$1"); now=$(date +%s)
    echo "$(( (now - t) / 3600 ))h"
}

# Only fixed labels go to the session report. Never echo guest settings or raw logs.
vm_results() {
    local latest suite result
    # shellcheck disable=SC2012  # newest run, including incomplete runs
    latest="$(ls -td build/e2e/regression.???????? 2>/dev/null | sed -n '1p' || true)"
    if [ -z "$latest" ]; then
        if [ -f .env.local ] && grep -E '^(DESKTOP|ANDROID)_VM_SSH=.' .env.local >/dev/null; then
            echo "== VM regression: no local results yet (tools/e2e/vm-regression.sh)"
        fi
        return 0
    fi
    echo "== latest local VM regression (tools/e2e/vm-regression.sh)"
    for suite in desktop android; do
        result=incomplete
        if [ -f "$latest/summary" ]; then
            if grep -Fx "FAIL $suite" "$latest/summary" >/dev/null; then result=FAIL
            elif grep -Fx "PASS $suite" "$latest/summary" >/dev/null; then result=PASS
            fi
        fi
        echo "  $suite $result"
    done
}

status() {
    echo "== workspace ($(os_name), $(hostname -s 2>/dev/null || echo ?))"
    if [ -z "$(git status --porcelain)" ]; then
        git pull -q --rebase origin master && echo "  pulled master @ $(git rev-parse --short HEAD)"
    else
        warn "workspace dirty — not pulling"; check_dirty . workspace
    fi
    local r head tag
    for r in $(mine_repos); do
        echo "== $r"
        if ! git_valid_clone "$r"; then
            warn "$r missing — run tools/bootstrap.sh"; continue
        fi
        git -C "$r" fetch -q --prune origin || warn "$r: fetch failed"
        # Fast-forward local vibe/master when clean and checked out (never rewrite).
        if [ -z "$(git -C "$r" status --porcelain --ignore-submodules=dirty)" ]; then
            case "$(git -C "$r" rev-parse --abbrev-ref HEAD)" in
                vibe|master) git -C "$r" merge -q --ff-only "origin/$(git -C "$r" rev-parse --abbrev-ref HEAD)" 2>/dev/null \
                    && git -C "$r" submodule -q update --init --recursive 2>/dev/null || true ;;
            esac
        fi
        head=$(git -C "$r" rev-parse --short origin/vibe)
        tag=$(git -C "$r" describe --tags --abbrev=0 --match '*vibe.*' origin/vibe 2>/dev/null || echo none)
        if [ "$tag" = none ]; then echo "  vibe $head  (no release tags)"
        else echo "  vibe $head  last tag $tag ($(git -C "$r" rev-list --count "$tag..origin/vibe") commits since)"; fi
        echo "  CI: $(ci_line "$r" "$(git -C "$r" rev-parse origin/vibe)")"
        local b
        for b in $(git -C "$r" for-each-ref --format='%(refname:short)' 'refs/remotes/origin/feat/*'); do
            git -C "$r" merge-base --is-ancestor "$b" origin/vibe && continue
            echo "  open claim ${b#origin/} (+$(git -C "$r" rev-list --count "origin/vibe..$b"), tip $(age "$b" "$r") old)"
        done
        check_unpushed_branches "$r"; check_dirty "$r" "$r"
    done
    vm_results
    echo "== backlog in-progress"
    grep -E '^\|.*\| *in-progress *\|' docs/backlog.md | cut -c1-160 || echo "  (none)"
    echo "== next: see docs/STATUS.md \"In flight / next\" and \"Needs the owner\""
    [ "$problems" = 0 ] || echo "($problems local item(s) need attention — see '!' lines)"
}

handoff() {
    echo "== workspace"; check_dirty . workspace
    git fetch -q origin
    [ "$(git rev-list --count origin/master..master)" = 0 ] || warn "workspace master not pushed"
    [ ! -d "$(git rev-parse --git-common-dir)/ws-tools.lock" ] || warn "workspace lock held (a tool is still running?)"
    local r w b ahead
    for r in $(mine_repos); do
        echo "== $r"
        git -C "$r" fetch -q origin || warn "$r: fetch failed"
        check_dirty "$r" "$r"; check_unpushed_branches "$r"; check_tags "$r"
    done
    echo "== worktrees/"
    for w in worktrees/*; do
        [ -e "$w/.git" ] || continue
        check_dirty "$w" "$w"
        b=$(git -C "$w" rev-parse --abbrev-ref HEAD)
        [ "$b" = HEAD ] && continue
        if git -C "$w" rev-parse -q --verify "refs/remotes/origin/$b" >/dev/null; then
            ahead=$(git -C "$w" rev-list --count "origin/$b..HEAD")
            [ "$ahead" = 0 ] || warn "$w: $b is $ahead commit(s) ahead of origin"
        elif ! git -C "$w" merge-base --is-ancestor HEAD origin/vibe 2>/dev/null; then
            warn "$w: branch $b exists only on this machine"
        fi
    done
    echo "== running agent builds"
    pgrep -fl 'gradlew|xcodebuild|merge-feature.sh|build-qt.sh' 2>/dev/null | sed 's/^/  /' || echo "  (none)"
    if [ "$problems" = 0 ]; then
        echo "OK: everything is on GitHub. On the other devbox: tools/devbox.sh status"
    else
        echo "NOT SAFE: $problems item(s) above exist only on this machine."; exit 1
    fi
}

case "$cmd" in
    status|resume) status ;;
    handoff|stop) handoff ;;
    -h|--help) sed -n '2,15p' "$0" ;;
    *) die "usage: tools/devbox.sh status|handoff" ;;
esac
