#!/usr/bin/env bash
# Run moonlight-qt's QML self-test (MOONLIGHT_QML_SELFTEST=1) against a built binary:
# compiles every qrc:/gui/*.qml page, instantiates SettingsView (standalone and inside
# main.qml), prints PASS/FAIL per check. Offscreen (QT_QPA_PLATFORM=offscreen), no network.
# Usage: tools/qml-selftest.sh [build-dir | path-to-moonlight-binary]
#        (default: build/qt-moonlight-qt, i.e. tools/build-qt.sh's default output)
# Mode:  BUILD_MODE=container|native; default: the mode recorded by tools/build-qt.sh in
#        <build-dir>/.build-mode, else native on macOS / container on Linux.
#        container runs the binary in the qt-linux image (it links the image's Qt/FFmpeg).
# Env:   CONTAINER_ENGINE (podman|docker), SELFTEST_TIMEOUT (seconds, default 120)
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
OS="$(os_name)"
TARGET="${1:-$WS_ROOT/build/qt-moonlight-qt}"
if [[ -d "$TARGET" ]]; then
    TARGET="$(cd "$TARGET" && pwd)"
    if [[ -x "$TARGET/app/Moonlight.app/Contents/MacOS/Moonlight" ]]; then
        BIN="$TARGET/app/Moonlight.app/Contents/MacOS/Moonlight"
    else
        BIN="$TARGET/app/moonlight"
    fi
    BUILD_DIR="$TARGET"
else
    BIN="$(abspath "$TARGET")"
    case "$BIN" in
        */app/Moonlight.app/Contents/MacOS/*) BUILD_DIR="${BIN%/app/Moonlight.app/*}" ;;
        *) BUILD_DIR="$(dirname "$(dirname "$BIN")")" ;;
    esac
fi
[[ -x "$BIN" ]] || die "no moonlight binary at $BIN"

MODE="${BUILD_MODE:-}"
[[ -z "$MODE" && -f "$BUILD_DIR/.build-mode" ]] && MODE="$(cat "$BUILD_DIR/.build-mode")"
if [[ -z "$MODE" ]]; then
    if [[ "$OS" == macos ]]; then MODE=native; else MODE=container; fi
fi
LOG="$BUILD_DIR/qml-selftest.log"
TIMEOUT="${SELFTEST_TIMEOUT:-120}"

set +e
if [[ "$MODE" == native ]]; then
    # Fresh HOME so the test never reads/writes the user's real Moonlight settings.
    FAKEHOME="$(mktempdir qmltest)"
    trap 'rm -rf "$FAKEHOME"' EXIT   # also when interrupted
    HOME="$FAKEHOME" QT_QPA_PLATFORM=offscreen MOONLIGHT_QML_SELFTEST=1 \
        run_with_timeout "$TIMEOUT" "$BIN" 2>"$LOG"
    RC=$?
    rm -rf "$FAKEHOME"
else
    ENGINE="$(container_engine)"; [[ -n "$ENGINE" ]] || die "no podman/docker found"
    IMAGE="localhost/moonlight-qt-build:latest"
    USERNS=()
    [[ "$ENGINE" == podman ]] && USERNS=(--userns=keep-id)
    [[ "$ENGINE" == docker ]] && USERNS=(--user "$(id -u):$(id -g)")
    # The build dir also holds the in-tree libraries (pyrowave, common-c are static; Qt/FFmpeg
    # come from the image). --mount instead of -v: podman mis-parses some "-v a:a:ro" paths.
    run_with_timeout "$TIMEOUT" "$ENGINE" run --rm ${USERNS[@]+"${USERNS[@]}"} \
        --mount "type=bind,src=$BUILD_DIR,dst=$BUILD_DIR,ro=true" \
        -e QT_QPA_PLATFORM=offscreen -e HOME=/tmp -e MOONLIGHT_QML_SELFTEST=1 \
        "$IMAGE" "$BIN" 2>"$LOG"
    RC=$?
fi
set -e
if [[ $RC -ne 0 ]]; then
    echo "qml-selftest: FAILED (exit $RC, $MODE); app log: $LOG" >&2
    grep -E "Qt (Warning|Critical|Fatal)" "$LOG" | grep -v "Only binding to one of multiple key bindings" | head -20 >&2 || true
fi
exit $RC
