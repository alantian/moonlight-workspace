#!/usr/bin/env bash
# Build a moonlight-qt checkout (clone or git worktree) inside the qt-linux container.
# Usage: tools/build-qt.sh [path-to-moonlight-qt] [-- extra qmake args]
# Env:   JOBS (default nproc), CONFIG_NAME (release|debug, default release),
#        CLEAN=1 (wipe build dir first), REBUILD_IMAGE=1, CONTAINER_ENGINE (podman|docker),
#        BUILD_DIR (override output dir), SKIP_QML_SELFTEST=1 (skip the QML self-test)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/mine/moonlight-qt}"; shift || true
[[ "${1:-}" == "--" ]] && shift
EXTRA_QMAKE_ARGS=("$@")
SRC="$(cd "$SRC" && pwd)"
[[ -f "$SRC/moonlight-qt.pro" ]] || { echo "error: $SRC is not a moonlight-qt checkout" >&2; exit 2; }

ENGINE="${CONTAINER_ENGINE:-$(command -v podman >/dev/null && echo podman || echo docker)}"
IMAGE="localhost/moonlight-qt-build:latest"
JOBS="${JOBS:-$(nproc)}"
CONFIG_NAME="${CONFIG_NAME:-release}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build/qt-$(basename "$SRC")}"

# 1. Image
if [[ -n "${REBUILD_IMAGE:-}" ]] || ! "$ENGINE" image inspect "$IMAGE" >/dev/null 2>&1; then
    echo ">> building image $IMAGE"
    "$ENGINE" build ${REBUILD_IMAGE:+--pull --no-cache} -t "$IMAGE" -f "$ROOT/tools/containers/qt-linux/Containerfile" "$ROOT/tools/containers/qt-linux"
fi

# 2. Submodules (required; harmless if already present)
# Sync submodules (recursively) to the commits recorded in the checkout, so we build what
# would be pushed. KEEP_SUBMODULES=1 skips this (e.g. testing an uncommitted submodule checkout).
if [[ -z "${KEEP_SUBMODULES:-}" ]]; then
    if git -C "$SRC" submodule status --recursive | grep -q '^[+-]'; then
        echo ">> syncing submodules in $SRC to recorded commits"
    fi
    git -C "$SRC" submodule update --init --recursive -q
elif git -C "$SRC" submodule status --recursive | grep -q '^+'; then
    echo ">> WARNING: KEEP_SUBMODULES set and submodules differ from recorded commits:"
    git -C "$SRC" submodule status --recursive | grep '^+'
fi

# 3. Mounts: source + build dir at identical paths; for worktrees also the git common dir.
[[ -n "${CLEAN:-}" ]] && rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
MOUNTS=(-v "$SRC:$SRC:ro,z" -v "$BUILD_DIR:$BUILD_DIR:z")
if GITCOMMON="$(git -C "$SRC" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    case "$GITCOMMON" in "$SRC"/*) ;; *) MOUNTS+=(-v "$GITCOMMON:$GITCOMMON:ro,z");; esac
fi
USERNS=(); [[ "$ENGINE" == podman ]] && USERNS=(--userns=keep-id)
[[ "$ENGINE" == docker ]] && USERNS=(--user "$(id -u):$(id -g)")

echo ">> building $SRC -> $BUILD_DIR ($CONFIG_NAME, -j$JOBS, $ENGINE)"
START=$(date +%s)
set +e
"$ENGINE" run --rm "${USERNS[@]}" "${MOUNTS[@]}" -w "$BUILD_DIR" -e HOME=/tmp "$IMAGE" \
    bash -c 'set -e; qmake6 "$1" CONFIG+="$2" "${@:4}" && make -j"$3"' _ \
    "$SRC/moonlight-qt.pro" "$CONFIG_NAME" "$JOBS" "${EXTRA_QMAKE_ARGS[@]}" 2>&1 | tee "$BUILD_DIR/build.log"
RC=${PIPESTATUS[0]}
set -e
ELAPSED=$(( $(date +%s) - START ))

BIN="$BUILD_DIR/app/moonlight"
echo "================ build-qt summary ================"
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
echo "log    : $BUILD_DIR/build.log"
echo "time   : ${ELAPSED}s"
grep -E "^Project MESSAGE:" "$BUILD_DIR/build.log" | sort -u | sed 's/^/feature: /' || true
if [[ $RC -ne 0 || ! -x "$BIN" ]]; then
    echo "RESULT : FAILED (exit $RC)"; [[ $RC -ne 0 ]] && exit $RC || exit 1
fi
# QML pages are only compiled at runtime, so a broken page still builds. Run the
# app's QML self-test (tools/qml-selftest.sh) before declaring success.
if [[ -n "${SKIP_QML_SELFTEST:-}" ]]; then
    echo "qmltest: SKIPPED (SKIP_QML_SELFTEST set)"
elif ! grep -q MOONLIGHT_QML_SELFTEST "$SRC/app/main.cpp"; then
    echo "qmltest: SKIPPED (checkout predates the QML self-test)"
else
    if CONTAINER_ENGINE="$ENGINE" "$ROOT/tools/qml-selftest.sh" "$BUILD_DIR" > "$BUILD_DIR/qml-selftest.txt"; then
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
echo "binary : $BIN"
