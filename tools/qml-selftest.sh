#!/usr/bin/env bash
# Run moonlight-qt's QML self-test (MOONLIGHT_QML_SELFTEST=1) against a built binary inside
# the qt-linux build container: compiles every qrc:/gui/*.qml page, instantiates SettingsView
# (standalone and inside main.qml), prints PASS/FAIL per check. Offscreen, no network.
# Usage: tools/qml-selftest.sh [build-dir | path-to-moonlight-binary]
#        (default: build/qt-moonlight-qt, i.e. tools/build-qt.sh's default output)
# Env:   CONTAINER_ENGINE (podman|docker), SELFTEST_TIMEOUT (seconds, default 120)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-$ROOT/build/qt-moonlight-qt}"
if [[ -d "$TARGET" ]]; then
    BIN="$(cd "$TARGET" && pwd)/app/moonlight"
else
    BIN="$(cd "$(dirname "$TARGET")" && pwd)/$(basename "$TARGET")"
fi
[[ -x "$BIN" ]] || { echo "error: no moonlight binary at $BIN" >&2; exit 2; }
BUILD_DIR="$(dirname "$(dirname "$BIN")")"

ENGINE="${CONTAINER_ENGINE:-$(command -v podman >/dev/null && echo podman || echo docker)}"
IMAGE="localhost/moonlight-qt-build:latest"
USERNS=(); [[ "$ENGINE" == podman ]] && USERNS=(--userns=keep-id)
[[ "$ENGINE" == docker ]] && USERNS=(--user "$(id -u):$(id -g)")

# The build dir also holds the in-tree libraries (pyrowave, common-c are static; Qt/FFmpeg
# come from the image). --mount instead of -v: podman mis-parses some "-v a:a:ro" paths.
set +e
timeout "${SELFTEST_TIMEOUT:-120}" "$ENGINE" run --rm "${USERNS[@]}" \
    --mount "type=bind,src=$BUILD_DIR,dst=$BUILD_DIR,ro=true" \
    -e QT_QPA_PLATFORM=offscreen -e HOME=/tmp -e MOONLIGHT_QML_SELFTEST=1 \
    "$IMAGE" "$BIN" 2>"$BUILD_DIR/qml-selftest.log"
RC=$?
set -e
if [[ $RC -ne 0 ]]; then
    echo "qml-selftest: FAILED (exit $RC); app log: $BUILD_DIR/qml-selftest.log" >&2
    grep -E "Qt (Warning|Critical|Fatal)" "$BUILD_DIR/qml-selftest.log" | grep -v "Only binding to one of multiple key bindings" | head -20 >&2 || true
fi
exit $RC
