#!/usr/bin/env bash
# tools/e2e/run.sh — local end-to-end stream tests (experimental).
#
# Starts stock Sunshine and/or Vibeshine headless in containers (Xvfb + x11 capture +
# libx264 + null audio sink, no GPU / uinput), pairs a headless client automatically
# (PIN submitted through the host's web API), runs the tests in tools/e2e/tests/
# against moonlight-common-c from a checkout (default mine/moonlight-common-c), tears down.
#
#   tools/e2e/run.sh [--host sunshine|vibeshine|all] [--test NAME]... [--slow]
#                    [--commonc PATH] [--keep] [--rebuild] [--list]
#
# Exit 0 if every selected test passed or skipped, 1 if any failed, 2 on harness error.
# Re-run safe; several runs may execute in parallel (per-run network/container names).
# Artifacts (logs, JSON results): build/e2e/runs/<run-id>/.  Docs: docs/E2E.md.
set -euo pipefail
E2E_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$E2E_DIR/../lib/common.sh"

HOSTS="all"; TESTS=""; SLOW=0; KEEP=0; REBUILD=0; LIST=0
COMMONC="$WS_ROOT/mine/moonlight-common-c"
usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
while [ $# -gt 0 ]; do
    case "$1" in
        --host) HOSTS="$2"; shift 2 ;;
        --test) TESTS="$TESTS $2"; shift 2 ;;
        --slow) SLOW=1; shift ;;
        --commonc) COMMONC="$2"; shift 2 ;;
        --keep) KEEP=1; shift ;;
        --rebuild) REBUILD=1; shift ;;
        --list) LIST=1; shift ;;
        -h|--help) usage 0 ;;
        *) echo "unknown argument: $1" >&2; usage 2 ;;
    esac
done
[ "$HOSTS" = all ] && HOSTS="sunshine vibeshine"

hdr() { sed -n "s/^# $2: *//p" "$1" | head -1; }

if [ $LIST -eq 1 ]; then
    for t in "$E2E_DIR"/tests/*.sh; do
        printf '%-24s hosts=%-20s tags=%-8s %s\n' "$(basename "$t" .sh)" "$(hdr "$t" hosts)" "$(hdr "$t" tags)" "$(hdr "$t" desc)"
    done
    exit 0
fi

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

cleanup() {
    local ids
    if [ $KEEP -eq 1 ]; then say "kept containers (label e2e.run=$E2E_RUN_ID) and network $E2E_NET"; return; fi
    ids="$("$E2E_ENGINE" ps -aq --filter "label=e2e.run=$E2E_RUN_ID" 2>/dev/null || true)"
    if [ -n "$ids" ]; then
        for id in $ids; do "$E2E_ENGINE" logs "$id" >"$E2E_RUN_DIR/container-$id.log" 2>&1 || true; done
        # shellcheck disable=SC2086
        "$E2E_ENGINE" rm -f -t 3 $ids >/dev/null 2>&1 || true
    fi
    "$E2E_ENGINE" network rm "$E2E_NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# --- images (cached; tag = hash of the inputs) ---------------------------------------------
inputs_hash() { cat "$@" | cksum | cut -d' ' -f1; }
image_exists() { "$E2E_ENGINE" image inspect "$1" >/dev/null 2>&1; }
sha256_of() { if have sha256sum; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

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
    elif [ $SLOW -eq 0 ]; then
        case " $(hdr "$t" tags) " in *" slow "*) continue ;; esac
    fi
    SELECTED="$SELECTED $name"
done
[ -n "$SELECTED" ] || die "no tests selected (see --list)"

say "run $E2E_RUN_ID: hosts=[$HOSTS] tests=[$SELECTED] commonc=$COMMONC ($(git -C "$COMMONC" rev-parse --short HEAD 2>/dev/null || echo '?'))"
for kind in $HOSTS; do ensure_host_image "$kind"; done
ensure_client_image
T_IMAGES=$(( $(date +%s) - T0 ))

"$E2E_ENGINE" network create "$E2E_NET" >/dev/null
"$E2E_ENGINE" run -d --name "$E2E_CLIENT" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" \
    -v "$COMMONC:/src/commonc:ro,z" -v "$E2E_RUN_DIR:/out:z" "$CLIENT_IMG" sleep infinity >/dev/null
say "building moonlight-common-c + e2e-stream"
# shellcheck disable=SC2016  # expanded inside the container
"$E2E_ENGINE" exec "$E2E_CLIENT" sh -c 'cmake -S /opt/e2e-client -B /out/client-build -DCOMMONC_DIR=/src/commonc \
    -DCMAKE_BUILD_TYPE=Release >/out/client-build.log 2>&1 && cmake --build /out/client-build -j"$(getconf _NPROCESSORS_ONLN)" >>/out/client-build.log 2>&1' \
    || { tail -30 "$E2E_RUN_DIR/client-build.log" >&2; die "common-c / e2e-stream build failed"; }

# --- run -------------------------------------------------------------------------------------
RESULTS=""; NFAIL=0
for kind in $HOSTS; do
    applicable=""
    for name in $SELECTED; do
        case " $(hdr "$E2E_DIR/tests/$name.sh" hosts) " in *" $kind "*|*" all "*) applicable="$applicable $name" ;; esac
    done
    [ -n "$applicable" ] || continue
    say "starting $kind"
    t=$(date +%s)
    if ! hname="$(e2e_host_start "$kind" "e2e-$E2E_RUN_ID-$kind")" || ! e2e_pair "$hname"; then
        for name in $applicable; do RESULTS="$RESULTS
FAIL  $kind  $name  (host start/pair failed)"; NFAIL=$((NFAIL + 1)); done
        continue
    fi
    say "$kind up + paired in $(( $(date +%s) - t ))s"
    for name in $applicable; do
        art="$E2E_RUN_DIR/$kind/$name"; mkdir -p "$art"
        say "test $name @ $kind"
        t=$(date +%s); rc=0
        tmo="${E2E_TEST_TIMEOUT:-$(hdr "$E2E_DIR/tests/$name.sh" timeout)}"
        # shellcheck disable=SC2016  # expanded by the inner bash
        E2E_HOST="$kind" E2E_HOST_NAME="$hname" E2E_ART="$art" \
            run_with_timeout "${tmo:-300}" bash -c \
            '. "$E2E_DIR/../lib/common.sh"; . "$E2E_DIR/lib/e2e.sh"; . "$1"; e2e_test' _ "$E2E_DIR/tests/$name.sh" || rc=$?
        dt=$(( $(date +%s) - t )); note=""
        case $rc in
            0) st=PASS ;;
            77) st=SKIP; note=" $(cat "$art/SKIPPED" 2>/dev/null)" ;;
            124) st=FAIL; note=" timeout"; NFAIL=$((NFAIL + 1)) ;;
            *) st=FAIL; NFAIL=$((NFAIL + 1)) ;;
        esac
        RESULTS="$RESULTS
$st  $kind  $name  (${dt}s)$note"
    done
    "$E2E_ENGINE" logs "$hname" >"$E2E_RUN_DIR/$kind/host.log" 2>&1 || true
done

echo
echo "e2e run $E2E_RUN_ID  (images ${T_IMAGES}s, total $(( $(date +%s) - T0 ))s, artifacts build/e2e/runs/$E2E_RUN_ID)"
echo "${RESULTS#?}"
[ $NFAIL -eq 0 ] || exit 1
