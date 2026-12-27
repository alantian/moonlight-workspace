#!/usr/bin/env bash
# Build moonlight-qt for Windows x64 locally with the real MSVC toolchain under Wine, inside a
# podman image (optional, Linux; docs/building.md "Windows build under Wine").
# Usage: tools/build-qt-windows.sh [path-to-moonlight-qt] [-- extra qmake args]
#        e.g. tools/build-qt-windows.sh worktrees/foo -- CONFIG+=disable-pyrowave
# Building the image downloads Microsoft's Visual Studio Build Tools + Windows SDK (msvc-wine,
# --accept-license): running this tool means accepting Microsoft's Build Tools licence.
# Image: tools/winbuild/Containerfile, inputs pinned in tools/winbuild/versions.env; tagged
#   localhost/moonlight-qt-winbuild:<hash of Containerfile+versions.env+aqt-requirements.txt>
#   and reused as-is when that tag exists (no podman build at all); REBUILD_IMAGE=1 forces one.
# Env:   JOBS (default: CPU count), CONFIG_NAME (release|debug, default release), CLEAN=1,
#        BUILD_DIR (default build/qt-win-<checkout-name>), KEEP_SUBMODULES=1, LTCG=1 (CI's
#        /GL + /LTCG; off by default: slow and not needed for a compile check)
# Output: <BUILD_DIR>/app/<config>/Moonlight.exe (not deployed: no windeployqt/MSI/zip).
# Prints "RESULT : OK" only if qmake+jom exited 0 and Moonlight.exe was linked by this run;
# "RESULT : SKIP (<why>)" (exit 0) without podman, off Linux x86_64, or when the checkout's CI Qt
# version / setup-deps.ps1 tag no longer match versions.env. Part of the qt merge gate
# (tools/merge-feature.sh, WIN=0 opts out).
# Re-run safe: the build dir is persistent per checkout+config, so re-runs are incremental.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
SRC="${1:-$ROOT/mine/moonlight-qt}"; shift || true
[[ "${1:-}" == "--" ]] && shift
EXTRA_QMAKE_ARGS=("$@")
SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
[[ -f "$SRC/moonlight-qt.pro" ]] || die "$SRC is not a moonlight-qt checkout"

if ! have podman; then
    echo "podman not found: the Windows build runs only in a local podman image"
    echo "RESULT : SKIP (no podman)"; exit 0
fi
[[ "$(os_name)" == linux ]] || { echo "RESULT : SKIP (Linux only)"; exit 0; }
[[ "$(uname -m)" == x86_64 ]] || { echo "RESULT : SKIP (x86_64 hosts only)"; exit 0; }

WB="$WS_TOOLS/winbuild"
JOBS="${JOBS:-$(ncpu)}"
CONFIG_NAME="${CONFIG_NAME:-release}"
BUILD_DIR="${BUILD_DIR:-$ROOT/build/qt-win-$(basename "$SRC")}"

# --- pinned inputs must match what this checkout's own Windows build uses -----------------
pin() { sed -nE "s/^$1=(.*)$/\1/p" "$WB/versions.env" | head -1; }
ci_qt="$(awk '/os: windows/ {m=1; next} m && /qt_version:/ {print $2; exit}' \
    "$SRC/.github/workflows/build-win-mac.yml" 2>/dev/null | tr -d "\"'")"
. "$WS_TOOLS/lib/qt-deps.sh"
deps="$(qt_windows_deps "$SRC/setup-deps.ps1")" || die "cannot determine Windows x64 dependency pin in setup-deps.ps1"
read -r deps_tag deps_digest <<< "$deps"
if [[ -n "$ci_qt" && "$ci_qt" != "$(pin QT_VERSION)" ]]; then
    echo "!! the checkout's Windows CI uses Qt $ci_qt but the image pins $(pin QT_VERSION): update QT_VERSION in tools/winbuild/versions.env"
    echo "RESULT : SKIP (pins mismatch: Qt $ci_qt vs $(pin QT_VERSION); update tools/winbuild/versions.env)"; exit 0
fi
ci_aqt="$(sed -nE "s/^[[:space:]]*aqtsource:[[:space:]]*['\"]?([^'\"]+)['\"]?.*/\1/p" \
    "$SRC/.github/workflows/build-win-mac.yml" 2>/dev/null | head -1)"
if [[ -n "$ci_aqt" && "$ci_aqt" != "$(pin AQT_SOURCE)" ]]; then
    echo ">> note: the checkout's CI installs aqtinstall from $ci_aqt; the image uses $(pin AQT_SOURCE)"
fi
if [[ "$deps_tag" != "$(pin DEPS_TAG)" || ( -n "$deps_digest" && "$deps_digest" != "$(pin DEPS_SHA256)" ) ]]; then
    echo "!! setup-deps.ps1 uses deps $deps_tag but the image pins $(pin DEPS_TAG): update DEPS_TAG and DEPS_SHA256 in tools/winbuild/versions.env (sha256 of moonlight-stream/moonlight-qt-deps/releases/download/$deps_tag/Windows-x64.zip)"
    echo "RESULT : SKIP (dependency tag or SHA-256 mismatch: $deps_tag vs $(pin DEPS_TAG); update tools/winbuild/versions.env)"; exit 0
fi

# --- image: build once per set of inputs, otherwise reuse ---------------------------------
sha256_stdin() { if have sha256sum; then sha256sum; else shasum -a 256; fi | cut -c1-16; }
TAG="$(cat "$WB/Containerfile" "$WB/versions.env" "$WB/aqt-requirements.txt" | sha256_stdin)"
IMAGE="localhost/moonlight-qt-winbuild:$TAG"
if [[ -n "${REBUILD_IMAGE:-}" ]] || ! podman image exists "$IMAGE"; then
    echo ">> building image $IMAGE (downloads MSVC Build Tools + Windows SDK, Qt, deps; accepts Microsoft's licence)"
    build_args=()
    while IFS= read -r line; do
        case "$line" in ''|'#'*) continue ;; esac
        build_args+=(--build-arg "$line")
    done < "$WB/versions.env"
    t0=$(date +%s)
    podman build ${REBUILD_IMAGE:+--no-cache} "${build_args[@]}" -t "$IMAGE" -f "$WB/Containerfile" "$WB"
    echo ">> image built in $(( $(date +%s) - t0 ))s"
    # Drop images of older input sets (several GB each); layers still shared stay cached.
    podman images --format '{{.Repository}}:{{.Tag}}' | grep '^localhost/moonlight-qt-winbuild:' \
        | grep -v ":$TAG\$" | while IFS= read -r old; do podman rmi "$old" >/dev/null 2>&1 || true; done
fi

# --- build ---------------------------------------------------------------------------------
sync_submodules "$SRC"
[[ -n "${CLEAN:-}" ]] && rm -rf "$BUILD_DIR"
# One build dir per checkout + config + image (see tools/build-qt.sh for why it must not be reused).
BUILD_KEY="$SRC | $CONFIG_NAME | $TAG | ${LTCG:-} | ${EXTRA_QMAKE_ARGS[*]-}"
if [[ -f "$BUILD_DIR/.source" && "$(cat "$BUILD_DIR/.source")" != "$BUILD_KEY" ]]; then
    echo ">> $BUILD_DIR was configured for [$(cat "$BUILD_DIR/.source")]; wiping it for [$BUILD_KEY]"
    rm -rf "$BUILD_DIR"
fi
mkdir -p "$BUILD_DIR" && printf '%s\n' "$BUILD_KEY" > "$BUILD_DIR/.source"
# Mount point for the image's prebuilt deps (a tmpfs over <src>/libs/windows; libs/ is ignored).
mkdir -p "$SRC/libs/windows"

mounts=(-v "$SRC:$SRC:ro,z" -v "$BUILD_DIR:$BUILD_DIR:z" -v "$WB:/winbuild:ro,z"
        --tmpfs "$SRC/libs/windows:rw,size=1g")
if gitcommon="$(git -C "$SRC" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    case "$gitcommon" in "$SRC"/*) ;; *) mounts+=(-v "$gitcommon:$gitcommon:ro,z");; esac
fi
envs=()
if [[ -n "${LTCG:-}" ]]; then envs+=(-e CFLAGS=/GL -e CXXFLAGS=/GL -e LDFLAGS=/LTCG); fi

EXE="$BUILD_DIR/app/$CONFIG_NAME/Moonlight.exe"
rm -f "$EXE"   # (the container script removes it too, after qmake) - must be relinked by this run
echo ">> building $SRC -> $BUILD_DIR (Windows x64 $CONFIG_NAME, -j$JOBS, image $TAG)"
t0=$(date +%s)
set +e
# Rootless podman: container root is the invoking user, so the Wine prefix (root's, from the
# image) is usable and build outputs are owned by the user. No --userns=keep-id on purpose.
podman run --rm "${mounts[@]}" ${envs[@]+"${envs[@]}"} -w "$BUILD_DIR" "$IMAGE" \
    bash /winbuild/build-in-container.sh "$SRC" "$BUILD_DIR" "$CONFIG_NAME" "$JOBS" \
    ${EXTRA_QMAKE_ARGS[@]+"${EXTRA_QMAKE_ARGS[@]}"}
RC=$?
set -e
echo ">> build took $(( $(date +%s) - t0 ))s"
if [[ $RC -ne 0 || ! -f "$EXE" ]]; then
    echo "RESULT : FAILED (exit $RC)"; if [[ $RC -ne 0 ]]; then exit "$RC"; fi; exit 1
fi
echo ">> $EXE ($(file_size_human "$EXE"))"
echo "RESULT : OK"
