#!/usr/bin/env bash
# tools/e2e/run.sh — local end-to-end stream tests (experimental).
#
# Starts stock Sunshine and/or Vibeshine headless in containers (Xvfb + x11 capture +
# libx264 + null audio sink, no GPU / uinput), pairs a headless client automatically
# (PIN submitted through the host's web API), runs the tests in tools/e2e/tests/
# against moonlight-common-c from a checkout (default mine/moonlight-common-c), tears down.
#
#   tools/e2e/run.sh [--host sunshine|vibeshine|all] [--test NAME]... [--slow]
#                    [--commonc PATH] [-j N] [--skip-proven] [--client qt|android]
#                    [--keep] [--rebuild] [--list]
#
# -j N (E2E_JOBS): tests at once (default: cores/4, at most 4; 1 = one shared host per kind,
# tests one after another); of them at most E2E_TIMING_JOBS (default 2) timing-sensitive ones.
# --skip-proven: skip "# proven: protocol" tests that already passed for this exact common-c
# commit + harness + host images (machine-local record, build/e2e/proven/; E2E_FULL=1 overrides).
# --client: skip the client tests of the other clients. docs/E2E.md "Speed".
# Exit 0 if every selected test passed or skipped, 1 if any failed, 2 on harness error.
# Re-run safe; several runs may execute in parallel (per-run network/container names).
# Artifacts (logs, JSON results): build/e2e/runs/<run-id>/.
set -euo pipefail
E2E_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$E2E_DIR/../lib/common.sh"

HOSTS="all"; TESTS=""; SLOW=0; KEEP=0; REBUILD=0; LIST=0; JOBS="${E2E_JOBS:-}"
SKIP_PROVEN="${E2E_SKIP_PROVEN:-0}"; CLIENT=""; PRINT_KEY=0
COMMONC="$WS_ROOT/mine/moonlight-common-c"
usage() { sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
while [ $# -gt 0 ]; do
    case "$1" in
        --host) HOSTS="$2"; shift 2 ;;
        --test) TESTS="$TESTS $2"; shift 2 ;;
        --slow) SLOW=1; shift ;;
        --commonc) COMMONC="$2"; shift 2 ;;
        -j|--jobs) JOBS="$2"; shift 2 ;;
        -j[0-9]*) JOBS="${1#-j}"; shift ;;
        --skip-proven) SKIP_PROVEN=1; shift ;;
        --client) CLIENT="$2"; shift 2 ;;
        --proven-key) PRINT_KEY=1; shift ;;   # print the proven-cache key inputs and exit (debugging)
        --keep) KEEP=1; shift ;;
        --rebuild) REBUILD=1; shift ;;
        --list) LIST=1; shift ;;
        -h|--help) usage 0 ;;
        *) echo "unknown argument: $1" >&2; usage 2 ;;
    esac
done
[ "$HOSTS" = all ] && HOSTS="sunshine vibeshine"
case "$CLIENT" in ''|qt|android) ;; *) die "--client: qt or android" ;; esac
[ "${E2E_FULL:-0}" = 1 ] && SKIP_PROVEN=0
if [ -z "$JOBS" ]; then JOBS=$(( $(ncpu) / 4 )); [ "$JOBS" -le 4 ] || JOBS=4; fi
case "$JOBS" in ''|*[!0-9]*) die "-j: a number" ;; esac
TIMING_JOBS="${E2E_TIMING_JOBS:-2}"
case "$TIMING_JOBS" in ''|*[!0-9]*|0) die "E2E_TIMING_JOBS: a number >= 1" ;; esac
[ "$JOBS" -ge 1 ] || JOBS=1

hdr() { sed -n "s/^# $2: *//p" "$1" | head -1; }

if [ $LIST -eq 1 ]; then
    for t in "$E2E_DIR"/tests/*.sh; do
        printf '%-24s hosts=%-20s tags=%-8s %s\n' "$(basename "$t" .sh)" "$(hdr "$t" hosts)" "$(hdr "$t" tags)" "$(hdr "$t" desc)"
    done
    exit 0
fi

# Snapshot of the E2E_* knobs the caller set (before run.sh exports its own): part of the proven key
E2E_ENV_KNOBS="$(env | grep '^E2E_' | grep -Ev '^E2E_(ANDROID|ANDROID_APK|ANDROID_IMAGE|QT_BUILD|QT_WINBUILD|QT_SDL_VIDEODRIVER|WINVM|WINVM_SESSION|WINVM_LOCK_WAIT|JOBS|TIMING_JOBS|SKIP_PROVEN|FULL)=' | LC_ALL=C sort || true)"

E2E_ENGINE="$(container_engine)"; [ -n "$E2E_ENGINE" ] || die "podman or docker required"
COMMONC="$(abspath "$COMMONC")"
refuse_ref_repo "$COMMONC"
[ -f "$COMMONC/src/Limelight.h" ] || die "$COMMONC is not a moonlight-common-c checkout"
[ -f "$COMMONC/enet/CMakeLists.txt" ] && [ -f "$COMMONC/nanors/rs.c" ] \
    || die "$COMMONC: submodules missing (git -C $COMMONC submodule update --init --recursive)"

E2E_RUN_ID="$(date +%m%d%H%M%S)-$(rand_hex 3)"
E2E_RUN_DIR="$WS_ROOT/build/e2e/runs/$E2E_RUN_ID"
E2E_NET="e2e-$E2E_RUN_ID"
E2E_CLIENT="e2e-$E2E_RUN_ID-client"
mkdir -p "$E2E_RUN_DIR"
export E2E_DIR E2E_ENGINE E2E_RUN_ID E2E_RUN_DIR E2E_NET E2E_CLIENT
. "$E2E_DIR/lib/e2e.sh"
T0=$(date +%s)
say() { echo "== $*" >&2; }

# every process started by this run (test jobs, their podman calls, timeouts), deepest first
descendants() {
    ps -A -o pid= -o ppid= 2>/dev/null | awk -v root="$1" '
        { kids[$2] = kids[$2] " " $1 }
        END { n = split(kids[root], q, " "); i = 1
              while (i <= n) { p = q[i++]; out = p " " out; m = split(kids[p], c, " "); for (j = 1; j <= m; j++) q[++n] = c[j] }
              print out }'
}
cleanup() {
    local ids pids
    trap - INT TERM
    # stop running test jobs first, so none of them starts a container after the sweep below
    pids="$(descendants $$)"
    if [ -n "$pids" ]; then
        # shellcheck disable=SC2086
        kill -TERM $pids 2>/dev/null || true
        sleep 1
        pids="$(descendants $$)"
        # shellcheck disable=SC2086
        [ -z "$pids" ] || kill -KILL $pids 2>/dev/null || true
    fi
    if [ $KEEP -eq 1 ]; then say "kept containers (label e2e.run=$E2E_RUN_ID) and network $E2E_NET"; return; fi
    ids="$("$E2E_ENGINE" ps -aq --filter "label=e2e.run=$E2E_RUN_ID" 2>/dev/null || true)"
    if [ -n "$ids" ]; then
        for id in $ids; do "$E2E_ENGINE" logs "$id" >"$E2E_RUN_DIR/container-$id.log" 2>&1 || true; done
        # shellcheck disable=SC2086
        "$E2E_ENGINE" rm -f $ids >/dev/null 2>&1 || true
    fi
    "$E2E_ENGINE" network rm "$E2E_NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- images (cached; tag = hash of the inputs) ---------------------------------------------
inputs_hash() { cat "$@" | cksum | cut -d' ' -f1; }
image_exists() { "$E2E_ENGINE" image inspect "$1" >/dev/null 2>&1; }
sha256_of() { if have sha256sum; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
sha256_in() { if have sha256sum; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi; }

ensure_host_image() {  # kind -> writes image ref to $E2E_RUN_DIR/image-<kind>
    local kind="$1" line repo tag asset sum img ctx pkgdir
    line="$(grep "^$kind|" "$E2E_DIR/hosts.conf")" || die "unknown host kind: $kind"
    repo="$(echo "$line" | cut -d'|' -f2)"; tag="$(echo "$line" | cut -d'|' -f3)"
    asset="$(echo "$line" | cut -d'|' -f4)"; sum="$(echo "$line" | cut -d'|' -f5)"
    img="localhost/e2e-host-$kind:$tag-$(inputs_hash "$E2E_DIR/host.Containerfile" "$E2E_DIR/entrypoint.sh" "$E2E_DIR"/host/*)"
    if [ $REBUILD -eq 1 ] || ! image_exists "$img"; then
        pkgdir="$WS_ROOT/build/e2e/pkgs"; mkdir -p "$pkgdir"
        if [ ! -f "$pkgdir/$asset" ] || [ "$(sha256_of "$pkgdir/$asset")" != "$sum" ]; then
            say "downloading $repo $tag ($asset)"
            curl -fsSL -o "$pkgdir/$asset.part" "https://github.com/$repo/releases/download/$tag/$asset"
            [ "$(sha256_of "$pkgdir/$asset.part")" = "$sum" ] || die "$asset: sha256 mismatch"
            mv "$pkgdir/$asset.part" "$pkgdir/$asset"
        fi
        ctx="$(mktempdir e2e-ctx)"
        cp "$pkgdir/$asset" "$E2E_DIR/entrypoint.sh" "$E2E_DIR"/host/* "$ctx/"
        say "building $img"
        local t; t=$(date +%s)
        "$E2E_ENGINE" build -q -t "$img" --build-arg "PKG=$asset" -f "$E2E_DIR/host.Containerfile" "$ctx" \
            >"$E2E_RUN_DIR/build-$kind.log" 2>&1 || { tail -30 "$E2E_RUN_DIR/build-$kind.log" >&2; rm -rf "$ctx"; die "host image build failed"; }
        rm -rf "$ctx"
        say "built $img in $(( $(date +%s) - t ))s"
    fi
    echo "$img" >"$E2E_RUN_DIR/image-$kind"
}

ensure_client_image() {
    local c="$E2E_DIR/client" img
    img="localhost/e2e-client:$(inputs_hash "$E2E_DIR/client.Containerfile" "$c"/*)"
    if [ $REBUILD -eq 1 ] || ! image_exists "$img"; then
        say "building $img"
        "$E2E_ENGINE" build -q -t "$img" -f "$E2E_DIR/client.Containerfile" "$c" \
            >"$E2E_RUN_DIR/build-client.log" 2>&1 || { tail -30 "$E2E_RUN_DIR/build-client.log" >&2; die "client image build failed"; }
    fi
    CLIENT_IMG="$img"
}

# --- select tests ----------------------------------------------------------------------------
SELECTED=""
for t in "$E2E_DIR"/tests/*.sh; do
    name="$(basename "$t" .sh)"
    if [ -n "$TESTS" ]; then
        case " $TESTS " in *" $name "*) ;; *) continue ;; esac
    elif [ "$(hdr "$t" tags)" = explicit ]; then
        continue  # external desktop sessions require an explicit --test
    elif [ $SLOW -eq 0 ]; then
        case " $(hdr "$t" tags) " in *" slow "*) continue ;; esac
    fi
    SELECTED="$SELECTED $name"
done
[ -n "$SELECTED" ] || die "no tests selected (see --list)"
tfile() { echo "$E2E_DIR/tests/$1.sh"; }
applies() { case " $(hdr "$(tfile "$2")" hosts) " in *" $1 "*|*" all "*) return 0 ;; esac; return 1; }
for name in $SELECTED; do
    case "$(hdr "$(tfile "$name")" proven)/$(hdr "$(tfile "$name")" client)" in
        protocol/|never/|*/?*) ;;
        *) die "tests/$name.sh: add a '# proven: protocol|never' or '# client: <name>' header (docs/E2E.md \"Writing a test\")" ;;
    esac
done

CC_SHA="$(git -C "$COMMONC" rev-parse HEAD 2>/dev/null || echo '?')"
say "run $E2E_RUN_ID: hosts=[$HOSTS] tests=[$SELECTED] commonc=$COMMONC (${CC_SHA:0:9}) jobs=$JOBS"
for kind in $HOSTS; do ensure_host_image "$kind"; done
ensure_client_image
T_IMAGES=$(( $(date +%s) - T0 ))

# --- proven cache (machine-local): protocol tests that already passed for exactly these inputs --
# Key = common-c commit (clean checkout only) + every file of tools/e2e and the tools/lib files the
# tests source + the host and client image ids + the container engine + the caller's E2E_* knobs.
# A test with a "# client:" header tests a client binary that is not part of the key: never
# recorded, never skipped as proven. Only a run with no FAIL records its PASSes; SKIPs never count.
PROVEN_DIR="$WS_ROOT/build/e2e/proven"; PROVEN_KEY=""; PROVEN_WHY=""
proven_inputs() {
    local kind f
    echo "engine $E2E_ENGINE"
    echo "commonc $CC_SHA"
    git -C "$COMMONC" submodule status --recursive 2>/dev/null | sed 's/^/commonc-submodule /'
    for kind in $HOSTS; do echo "host-image $kind $(cat "$E2E_RUN_DIR/image-$kind") $("$E2E_ENGINE" image inspect -f '{{.Id}}' "$(cat "$E2E_RUN_DIR/image-$kind")")"; done
    echo "client-image $CLIENT_IMG $("$E2E_ENGINE" image inspect -f '{{.Id}}' "$CLIENT_IMG")"
    echo "harness $( { find "$E2E_DIR" -type f; echo "$WS_TOOLS/lib/common.sh"; echo "$WS_TOOLS/lib/winvm.sh"; } | LC_ALL=C sort | while IFS= read -r f; do
        printf '== %s\n' "${f#"$WS_TOOLS"/}"; cat "$f"; done | sha256_in)"
    printf '%s\n' "$E2E_ENV_KNOBS" | sed '/^$/d; s/^/env /'
}
if [ "$CC_SHA" = '?' ]; then PROVEN_WHY="$COMMONC is not a git checkout"
elif [ -n "$(git -C "$COMMONC" status --porcelain --ignore-submodules=none --untracked-files=all 2>/dev/null)" ]; then
    PROVEN_WHY="$COMMONC has local changes (not a clean commit)"
else
    proven_inputs >"$E2E_RUN_DIR/proven-key.txt" && PROVEN_KEY="$(sha256_in <"$E2E_RUN_DIR/proven-key.txt")"
fi
if [ $PRINT_KEY -eq 1 ]; then
    if [ -n "$PROVEN_KEY" ]; then echo "key $PROVEN_KEY"; cat "$E2E_RUN_DIR/proven-key.txt"; else echo "no key: $PROVEN_WHY"; fi
    exit 0
fi
proven_run() {  # KIND NAME -> id of the run in which this test passed with the same key
    [ -n "$PROVEN_KEY" ] && cat "$PROVEN_DIR/$PROVEN_KEY/$1--$2" 2>/dev/null
}
# opt-in (fail-closed): only tests that declare "# proven: protocol" (and no "# client:") are ever
# recorded / skipped; every test must declare "# proven: protocol|never" or "# client: <name>"
skippable() { [ -z "$(hdr "$(tfile "$1")" client)" ] && [ "$(hdr "$(tfile "$1")" proven)" = protocol ]; }
if [ "$SKIP_PROVEN" = 1 ] && [ -z "$PROVEN_KEY" ]; then say "--skip-proven: off for this run ($PROVEN_WHY); nothing will be recorded"; fi

# --- client container + common-c build --------------------------------------------------------
if [ "${E2E_IPV6:-0}" = 1 ]; then
    "$E2E_ENGINE" network create --ipv6 "$E2E_NET" >/dev/null
else
    "$E2E_ENGINE" network create "$E2E_NET" >/dev/null
fi
# shellcheck disable=SC2086  # E2E_LOG_ARGS (lib/e2e.sh): a word list
"$E2E_ENGINE" run -d --name "$E2E_CLIENT" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" $E2E_LOG_ARGS \
    -v "$COMMONC:/src/commonc:ro,z" -v "$E2E_RUN_DIR:/out:z" "$CLIENT_IMG" sleep infinity >/dev/null
say "building moonlight-common-c + e2e-stream"
# shellcheck disable=SC2016  # expanded inside the container
"$E2E_ENGINE" exec "$E2E_CLIENT" sh -c 'cmake -S /opt/e2e-client -B /out/client-build -DCOMMONC_DIR=/src/commonc \
    -DCMAKE_BUILD_TYPE=Release >/out/client-build.log 2>&1 && cmake --build /out/client-build -j"$(getconf _NPROCESSORS_ONLN)" >>/out/client-build.log 2>&1' \
    || { tail -30 "$E2E_RUN_DIR/client-build.log" >&2; die "common-c / e2e-stream build failed"; }
# the client identity, created once (parallel tests would race creating it)
e2e_client localhost serverinfo >/dev/null 2>&1 || true

# --- plan: which (host, test) pairs run, which are skipped up front -----------------------------
NFAIL=0; JOBLIST=""
status_file() { echo "$E2E_RUN_DIR/$1/$2/.status"; }
set_status() {  # KIND NAME LINE
    mkdir -p "$E2E_RUN_DIR/$1/$2"; printf '%s\n' "$3" >"$(status_file "$1" "$2")"
}
for kind in $HOSTS; do
    for name in $SELECTED; do
        applies "$kind" "$name" || continue
        c="$(hdr "$(tfile "$name")" client)"
        if [ -n "$CLIENT" ] && [ -n "$c" ] && [ "$c" != "$CLIENT" ]; then
            set_status "$kind" "$name" "SKIP  $kind  $name  (0s) $c client test; this run tests the $CLIENT client (--client $CLIENT)"; continue
        fi
        if [ "$SKIP_PROVEN" = 1 ] && skippable "$name" && prun="$(proven_run "$kind" "$name")"; then
            set_status "$kind" "$name" "SKIP  $kind  $name  (0s) already passed for common-c ${CC_SHA:0:9} (run $prun)"
            say "skip $name @ $kind: already passed for common-c ${CC_SHA:0:9} (run $prun)"; continue
        fi
        JOBLIST="$JOBLIST $kind:$name"
    done
done

# one test, foreground; HNAME = the host it may use as E2E_HOST_NAME
run_test() {  # KIND NAME HNAME -> writes the status line
    local kind="$1" name="$2" hname="$3" art t rc=0 tmo dt note st
    art="$E2E_RUN_DIR/$kind/$name"; mkdir -p "$art"
    t=$(date +%s)
    tmo="${E2E_TEST_TIMEOUT:-$(hdr "$(tfile "$name")" timeout)}"
    # shellcheck disable=SC2016  # expanded by the inner bash
    E2E_HOST="$kind" E2E_HOST_NAME="$hname" E2E_ART="$art" \
        run_with_timeout "${tmo:-300}" bash -c \
        '. "$E2E_DIR/../lib/common.sh"; . "$E2E_DIR/lib/e2e.sh"; . "$1"; e2e_test' _ "$(tfile "$name")" || rc=$?
    dt=$(( $(date +%s) - t )); note=""
    case $rc in
        0) st=PASS ;;
        77) st=SKIP; note=" $(cat "$art/SKIPPED" 2>/dev/null)" ;;
        124) st=FAIL; note=" timeout" ;;
        *) st=FAIL ;;
    esac
    set_status "$kind" "$name" "$st  $kind  $name  (${dt}s)$note"
}

# --- run -------------------------------------------------------------------------------------
if [ "$JOBS" -le 1 ]; then
    # sequential: one shared, paired host per kind; tests one after another (stderr streamed)
    for kind in $HOSTS; do
        applicable=""
        for j in $JOBLIST; do [ "${j%%:*}" = "$kind" ] && applicable="$applicable ${j#*:}"; done
        [ -n "$applicable" ] || continue
        say "starting $kind"
        t=$(date +%s)
        if ! hname="$(e2e_host_start "$kind" "e2e-$E2E_RUN_ID-$kind")" || ! e2e_pair "$hname"; then
            for name in $applicable; do set_status "$kind" "$name" "FAIL  $kind  $name  (host start/pair failed)"; done
            continue
        fi
        say "$kind up + paired in $(( $(date +%s) - t ))s"
        for name in $applicable; do
            say "test $name @ $kind"
            run_test "$kind" "$name" "$hname"
        done
        "$E2E_ENGINE" logs "$hname" >"$E2E_RUN_DIR/$kind/host.log" 2>&1 || true
    done
else
    # parallel: up to $JOBS tests at once. A test that uses the shared host (no "# shared-host: no"
    # header) gets its own freshly started + paired host instead, so no two tests ever share a host
    # session. "# groups:" limit what overlaps: tests sharing a group never run at the same time
    # (single resources: the run's Android emulator, the Windows VM; lavapipe = CPU-heavy software
    # Vulkan), except group "timing" (frame-rate / gap / outage thresholds): E2E_TIMING_JOBS at once,
    # and group "solo": runs alone (first, before the fan-out; for zero-loss checks).
    # Each test's output goes to its artifact dir (test.log) and is printed as one block when it
    # ends. Longest tests (durations of earlier runs) start first.
    DUR="$WS_ROOT/build/e2e/durations.tsv"
    job_main() {  # KIND NAME (background)
        local kind="$1" name="$2" art hname="" log
        art="$E2E_RUN_DIR/$kind/$name"; mkdir -p "$art"; log="$art/test.log"
        if [ "$(hdr "$(tfile "$name")" shared-host)" != no ]; then
            if ! hname="$(e2e_host_start "$kind" "e2e-$E2E_RUN_ID-$kind-$name" 2>>"$log")" || ! e2e_pair "$hname" 2>>"$log"; then
                "$E2E_ENGINE" logs "e2e-$E2E_RUN_ID-$kind-$name" >"$art/host.log" 2>&1 || true
                set_status "$kind" "$name" "FAIL  $kind  $name  (host start/pair failed)"; return 0
            fi
        fi
        run_test "$kind" "$name" "$hname" >>"$log" 2>&1
        if [ -n "$hname" ]; then
            "$E2E_ENGINE" logs "$hname" >"$art/host.log" 2>&1 || true
            [ $KEEP -eq 1 ] || "$E2E_ENGINE" rm -f "$hname" >/dev/null 2>&1 || true
        fi
    }
    groups_of() { hdr "$(tfile "$1")" groups; }
    is_solo() { case " $(groups_of "$1") " in *" solo "*) return 0 ;; esac; return 1; }
    # solo tests first (they run alone, before the fan-out), then the longest first
    est() {
        if is_solo "$2"; then echo 999999; return; fi
        awk -v k="$1" -v n="$2" '$1 == k && $2 == n { v = $3 } END { print (v == "" ? 60 : v) }' "$DUR" 2>/dev/null || echo 60
    }
    PENDING=""
    for j in $(for x in $JOBLIST; do echo "$(est "${x%%:*}" "${x#*:}") $x"; done | sort -k1,1nr -k2 | cut -d' ' -f2); do PENDING="$PENDING $j"; done
    RUN_PIDS=""; NRUN=0; BUSY=" "
    cap_of() { if [ "$1" = timing ]; then echo "$TIMING_JOBS"; else echo 1; fi; }
    groups_free() {  # test $1 may start now: a solo test only on an idle run, nothing beside a solo
        local g n
        if is_solo "$1"; then [ "$NRUN" -eq 0 ]; return; fi
        case "$BUSY" in *" solo "*) return 1 ;; esac
        for g in $(groups_of "$1"); do
            n="$(printf '%s\n' $BUSY | grep -cx "$g" || true)"
            [ "$n" -lt "$(cap_of "$g")" ] || return 1
        done
        return 0
    }
    while [ -n "$PENDING" ] || [ -n "$RUN_PIDS" ]; do
        # reap finished jobs
        still=""
        for e in $RUN_PIDS; do
            pid="${e%%=*}"; j="${e#*=}"
            if kill -0 "$pid" 2>/dev/null; then still="$still $e"; continue; fi
            wait "$pid" 2>/dev/null || true
            kind="${j%%:*}"; name="${j#*:}"
            [ -s "$(status_file "$kind" "$name")" ] || set_status "$kind" "$name" "FAIL  $kind  $name  (job died)"
            say "test $name @ $kind: $(cut -c1-4 "$(status_file "$kind" "$name")")"
            sed 's/^/  /' "$E2E_RUN_DIR/$kind/$name/test.log" >&2 2>/dev/null || true
            for g in $(groups_of "$name"); do BUSY="${BUSY/ $g / }"; done   # (one slot)
        done
        RUN_PIDS="$still"; NRUN=$(set -- $still; echo $#)
        # start what fits
        started=1
        while [ $started -eq 1 ] && [ -n "$PENDING" ] && [ "$NRUN" -lt "$JOBS" ]; do
            started=0; rest=""
            for j in $PENDING; do
                if [ $started -eq 0 ] && groups_free "${j#*:}"; then
                    job_main "${j%%:*}" "${j#*:}" &
                    RUN_PIDS="$RUN_PIDS $!=$j"; NRUN=$((NRUN + 1)); started=1
                    for g in $(groups_of "${j#*:}"); do BUSY="$BUSY$g "; done
                    say "start ${j#*:} @ ${j%%:*}"
                else rest="$rest $j"; fi
            done
            PENDING="$rest"
        done
        [ -z "$RUN_PIDS" ] || sleep 0.5
    done
fi

# --- results ---------------------------------------------------------------------------------
RESULTS=""
for kind in $HOSTS; do
    for name in $SELECTED; do
        applies "$kind" "$name" || continue
        line="$(cat "$(status_file "$kind" "$name")" 2>/dev/null || echo "FAIL  $kind  $name  (no result)")"
        case "$line" in FAIL*) NFAIL=$((NFAIL + 1)) ;; esac
        RESULTS="$RESULTS
$line"
    done
done

# durations for the next run's ordering (machine-local)
{
    cat "$WS_ROOT/build/e2e/durations.tsv" 2>/dev/null || true
    printf '%s\n' "${RESULTS#?}" | awk '($1 == "PASS" || $1 == "FAIL") && $4 ~ /^\([0-9]+s\)$/ { gsub(/[()s]/, "", $4); print $2, $3, $4 }'
} | awk '{ v[$1 " " $2] = $3 } END { for (k in v) print k, v[k] }' | LC_ALL=C sort | write_atomic "$WS_ROOT/build/e2e/durations.tsv" || true

# record the proven protocol tests: only from a run without any FAIL
if [ -n "$PROVEN_KEY" ] && [ $NFAIL -eq 0 ]; then
    mkdir -p "$PROVEN_DIR/$PROVEN_KEY"
    cp "$E2E_RUN_DIR/proven-key.txt" "$PROVEN_DIR/$PROVEN_KEY/key.txt"
    printf '%s\n' "${RESULTS#?}" | while read -r st kind name _; do
        [ "$st" = PASS ] && skippable "$name" && echo "$E2E_RUN_ID" | write_atomic "$PROVEN_DIR/$PROVEN_KEY/$kind--$name"
    done || true
fi

echo
echo "e2e run $E2E_RUN_ID  (images ${T_IMAGES}s, total $(( $(date +%s) - T0 ))s, jobs $JOBS/$TIMING_JOBS, artifacts build/e2e/runs/$E2E_RUN_ID)"
echo "${RESULTS#?}"
[ $NFAIL -eq 0 ] || exit 1
