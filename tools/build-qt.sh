#!/usr/bin/env bash
# Build a moonlight-qt checkout (clone or git worktree), then run its QML self-test.
# Usage: tools/build-qt.sh [path-to-moonlight-qt] [-- extra qmake args]
# Modes (BUILD_MODE):
#   container  (default on Linux) inside the qt-linux podman/docker image (Arch, Qt 6)
#   native     (default on macOS) host toolchain. macOS mirrors the fork's CI
#              (.github/workflows/build-win-mac.yml + scripts/generate-dmg.sh): Qt from
#              aqtinstall (version read from that workflow) into tools/qt/<ver>, prebuilt deps
#              via setup-deps.py into <checkout>/libs/mac, qmake + make. Linux native uses the
#              system qmake6/qmake + pkg-config deps (you install them).
# Env:   JOBS (default: CPU count), CONFIG_NAME (release|debug, default release),
#        CLEAN=1 (wipe build dir first), BUILD_DIR (override output dir),
#        SKIP_QML_SELFTEST=1, KEEP_SUBMODULES=1 (don't sync submodules)
#        container: REBUILD_IMAGE=1, CONTAINER_ENGINE (podman|docker)
#        native:    QT_DIR (Qt prefix containing bin/qmake; skips aqtinstall), QT_VERSION
#                   (override CI's version), UNIVERSAL=1 (macOS x86_64+arm64 like CI; default
#                   host arch only), DEPLOY=1 (macOS: run macdeployqt on the bundle)
# Output: build/qt-<checkout-name>/app/moonlight (Linux) or .../app/Moonlight.app (macOS).
# Re-run safe: make/qmake resume an interrupted build (CLEAN=1 for a from-scratch one); the
# aqtinstall Qt and the macOS prebuilt deps count as installed only via a success stamp.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
SRC="${1:-$ROOT/mine/moonlight-qt}"; shift || true
[[ "${1:-}" == "--" ]] && shift
EXTRA_QMAKE_ARGS=("$@")
SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
[[ -f "$SRC/moonlight-qt.pro" ]] || die "$SRC is not a moonlight-qt checkout"

OS="$(os_name)"
if [[ -z "${BUILD_MODE:-}" ]]; then
    if [[ "$OS" == macos ]]; then BUILD_MODE=native; else BUILD_MODE=container; fi
fi
[[ "$BUILD_MODE" == container && "$OS" == macos ]] && die "container mode is Linux-only (the image builds a Linux binary); use BUILD_MODE=native"
JOBS="${JOBS:-$(ncpu)}"
CONFIG_NAME="${CONFIG_NAME:-release}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build/qt-$(basename "$SRC")}"

# Submodules: build what would be pushed (recorded commits), unless KEEP_SUBMODULES=1.
sync_submodules "$SRC"

[[ -n "${CLEAN:-}" ]] && rm -rf "$BUILD_DIR"
# A build dir belongs to one source checkout: qmake keeps existing sub-Makefiles ("test -e Makefile"),
# so reusing it for another checkout would silently rebuild the old source. Start over if it changed.
# The same goes for the configuration: qmake re-runs only the top-level Makefile, sub-projects keep
# theirs, so a changed CONFIG+=… (e.g. disable-pyrowave) or config name would silently not apply.
BUILD_KEY="$SRC | $CONFIG_NAME | ${UNIVERSAL:-} | ${EXTRA_QMAKE_ARGS[*]-}"
if [[ -f "$BUILD_DIR/.source" && "$(cat "$BUILD_DIR/.source")" != "$BUILD_KEY" ]]; then
    echo ">> $BUILD_DIR was configured for [$(cat "$BUILD_DIR/.source")]; wiping it for [$BUILD_KEY]"
    rm -rf "$BUILD_DIR"
fi
mkdir -p "$BUILD_DIR" && printf '%s\n' "$BUILD_KEY" > "$BUILD_DIR/.source"
mkdir -p "$BUILD_DIR"
echo "$BUILD_MODE" > "$BUILD_DIR/.build-mode"   # read by tools/qml-selftest.sh

# ---------------------------------------------------------------------------------------
build_container() {
    local engine image gitcommon
    engine="$(container_engine)"; [[ -n "$engine" ]] || die "no podman/docker found (or use BUILD_MODE=native)"
    image="localhost/moonlight-qt-build:latest"
    if [[ -n "${REBUILD_IMAGE:-}" ]] || ! "$engine" image inspect "$image" >/dev/null 2>&1; then
        echo ">> building image $image"
        "$engine" build ${REBUILD_IMAGE:+--pull --no-cache} -t "$image" \
            -f "$WS_TOOLS/containers/qt-linux/Containerfile" "$WS_TOOLS/containers/qt-linux"
    fi
    # Source + build dir at identical paths; for worktrees also the git common dir.
    local mounts=(-v "$SRC:$SRC:ro,z" -v "$BUILD_DIR:$BUILD_DIR:z")
    if gitcommon="$(git -C "$SRC" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
        case "$gitcommon" in "$SRC"/*) ;; *) mounts+=(-v "$gitcommon:$gitcommon:ro,z");; esac
    fi
    local userns=()
    [[ "$engine" == podman ]] && userns=(--userns=keep-id)
    [[ "$engine" == docker ]] && userns=(--user "$(id -u):$(id -g)")
    echo ">> building $SRC -> $BUILD_DIR ($CONFIG_NAME, -j$JOBS, $engine container)"
    # shellcheck disable=SC2016  # the bash -c script is expanded by the container shell
    "$engine" run --rm ${userns[@]+"${userns[@]}"} "${mounts[@]}" -w "$BUILD_DIR" -e HOME=/tmp "$image" \
        bash -c 'set -e; qmake6 "$1" CONFIG+="$2" "${@:4}" && make -j"$3"' _ \
        "$SRC/moonlight-qt.pro" "$CONFIG_NAME" "$JOBS" ${EXTRA_QMAKE_ARGS[@]+"${EXTRA_QMAKE_ARGS[@]}"}
}

# Qt version / aqtinstall source the fork's macOS CI uses (falls back to known-good values).
ci_qt_version() {
    local wf="$SRC/.github/workflows/build-win-mac.yml" v=""
    [[ -f "$wf" ]] && v="$(awk '/os: macos/ {m=1; next} m && /qt_version:/ {print $2; exit}' "$wf" | tr -d "\"'")"
    echo "${v:-6.11.3}"
}
ci_aqt_source() {
    local wf="$SRC/.github/workflows/build-win-mac.yml" s=""
    [[ -f "$wf" ]] && s="$(sed -nE "s/^[[:space:]]*aqtsource:[[:space:]]*['\"]?([^'\"]+)['\"]?.*/\1/p" "$wf" | head -1)"
    echo "${s:-aqtinstall}"
}

# Echo the Qt prefix (dir with bin/qmake), installing Qt via aqtinstall on macOS if needed.
find_qt_macos() {
    if [[ -n "${QT_DIR:-}" ]]; then
        [[ -x "$QT_DIR/bin/qmake" ]] || die "QT_DIR=$QT_DIR has no bin/qmake"
        echo "$QT_DIR"; return
    fi
    local ver prefix venv
    ver="${QT_VERSION:-$(ci_qt_version)}"
    prefix="$WS_TOOLS/qt/$ver/macos"
    # .workspace-complete is written only after a successful install: an interrupted aqt run can
    # leave bin/qmake without the rest of Qt, so qmake alone does not prove a complete install.
    if [[ ! -x "$prefix/bin/qmake" || ! -f "$prefix/.workspace-complete" ]]; then
        have python3 || die "python3 is required to install Qt via aqtinstall"
        venv="$WS_TOOLS/qt/.venv"
        if [[ ! -x "$venv/bin/aqt" ]]; then
            echo ">> installing aqtinstall ($(ci_aqt_source)) into $venv" >&2
            python3 -m venv "$venv" >&2
            "$venv/bin/python" -m pip install -q --upgrade pip >&2
            "$venv/bin/python" -m pip install -q "$(ci_aqt_source)" >&2
        fi
        echo ">> installing Qt $ver (mac desktop clang_64) into $WS_TOOLS/qt" >&2
        "$venv/bin/aqt" install-qt mac desktop "$ver" clang_64 -O "$WS_TOOLS/qt" >&2
        [[ -x "$prefix/bin/qmake" ]] || die "Qt install finished but $prefix/bin/qmake is missing"
        touch "$prefix/.workspace-complete"
    fi
    echo "$prefix"
}

# Prebuilt FFmpeg/SDL/openssl/MoltenVK/... for macOS (setup-deps.py, re-run when its TAG changes).
ensure_mac_deps() {
    local tag stamp="$SRC/libs/mac/.workspace-deps-tag"
    tag="$(sed -nE 's/^TAG[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$SRC/setup-deps.py" | head -1)"
    if [[ -d "$SRC/libs/mac" && -f "$stamp" && "$(cat "$stamp")" == "$tag" ]]; then return; fi
    echo ">> fetching prebuilt macOS dependencies ($tag) into $SRC/libs/mac"
    rm -f "$stamp"   # written back only on success, so an interrupted fetch is redone
    ( cd "$SRC" && python3 setup-deps.py )
    echo "$tag" > "$stamp"
}

build_native() {
    local qmake qtprefix archs=() cfg
    if [[ "$OS" == macos ]]; then
        have xcrun || die "Xcode command line tools missing: xcode-select --install"
        qtprefix="$(find_qt_macos)"; qmake="$qtprefix/bin/qmake"
        if [[ " ${EXTRA_QMAKE_ARGS[*]-} " != *disable-prebuilts* ]]; then ensure_mac_deps; fi
        if [[ -n "${UNIVERSAL:-}" ]]; then archs=("QMAKE_APPLE_DEVICE_ARCHS=x86_64 arm64")
        else archs=("QMAKE_APPLE_DEVICE_ARCHS=$(uname -m)"); fi
        export PATH="$qtprefix/bin:$PATH"
    else
        if [[ -n "${QT_DIR:-}" ]]; then qmake="$QT_DIR/bin/qmake"
        elif have qmake6; then qmake=qmake6
        elif have qmake; then qmake=qmake
        else die "no qmake6/qmake on PATH (install Qt 6 dev packages or set QT_DIR)"; fi
    fi
    echo ">> building $SRC -> $BUILD_DIR ($CONFIG_NAME, -j$JOBS, native $OS, $("$qmake" -query QT_VERSION 2>/dev/null || echo '?'))"
    cd "$BUILD_DIR"
    "$qmake" "$SRC/moonlight-qt.pro" CONFIG+="$CONFIG_NAME" ${archs[@]+"${archs[@]}"} \
        ${EXTRA_QMAKE_ARGS[@]+"${EXTRA_QMAKE_ARGS[@]}"}
    # Qt's macOS mkspec defaults to debug_and_release; then build only the requested config
    # (like CI's "make release").
    cfg=""; grep -qE '^release:' Makefile && cfg="$CONFIG_NAME"
    make -j"$JOBS" ${cfg:+"$cfg"}
    if [[ "$OS" == macos && -n "${DEPLOY:-}" ]]; then
        "$qtprefix/bin/macdeployqt" "$BUILD_DIR/app/Moonlight.app" -qmldir="$SRC/app/gui" -appstore-compliant
    fi
}

# ---------------------------------------------------------------------------------------
START=$(date +%s)
# set -e inside the subshells: a failed qmake/make must fail the build even if an older binary
# from a previous run is still in the build dir (it would otherwise pass the RESULT check below)
set +e
if [[ "$BUILD_MODE" == native ]]; then
    ( set -e; build_native ) 2>&1 | tee "$BUILD_DIR/build.log"
else
    ( set -e; build_container ) 2>&1 | tee "$BUILD_DIR/build.log"
fi
RC=${PIPESTATUS[0]}
set -e
ELAPSED=$(( $(date +%s) - START ))

if [[ "$OS" == macos ]]; then BIN="$BUILD_DIR/app/Moonlight.app/Contents/MacOS/Moonlight"
else BIN="$BUILD_DIR/app/moonlight"; fi
echo "================ build-qt summary ================"
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
echo "mode   : $BUILD_MODE ($OS)"
echo "log    : $BUILD_DIR/build.log"
echo "time   : ${ELAPSED}s"
grep -E "^Project MESSAGE:" "$BUILD_DIR/build.log" | sort -u | sed 's/^/feature: /' || true
if [[ $RC -ne 0 || ! -x "$BIN" ]]; then
    echo "RESULT : FAILED (exit $RC)"; if [[ $RC -ne 0 ]]; then exit "$RC"; fi; exit 1
fi
# QML pages are only compiled at runtime, so a broken page still builds. Run the
# app's QML self-test (tools/qml-selftest.sh) before declaring success.
if [[ -n "${SKIP_QML_SELFTEST:-}" ]]; then
    echo "qmltest: SKIPPED (SKIP_QML_SELFTEST set)"
elif ! grep -q MOONLIGHT_QML_SELFTEST "$SRC/app/main.cpp"; then
    echo "qmltest: SKIPPED (checkout predates the QML self-test)"
else
    if BUILD_MODE="$BUILD_MODE" "$WS_TOOLS/qml-selftest.sh" "$BUILD_DIR" > "$BUILD_DIR/qml-selftest.txt"; then
        echo "qmltest: PASSED ($(grep -c '^PASS' "$BUILD_DIR/qml-selftest.txt") checks)"
    else
        echo "qmltest: FAILED"
        grep -E '^(FAIL|QML self-test)' "$BUILD_DIR/qml-selftest.txt" | sed 's/^/qmltest: /' || true
        echo "qmltest: details in $BUILD_DIR/qml-selftest.txt and $BUILD_DIR/qml-selftest.log"
        echo "RESULT : FAILED (QML self-test)"
        exit 1
    fi
fi
echo "RESULT : OK"
if [[ "$OS" == macos ]]; then echo "app    : $BUILD_DIR/app/Moonlight.app"; fi
echo "binary : $BIN"
