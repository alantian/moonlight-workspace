#!/usr/bin/env bash
# Runs INSIDE the tools/winbuild image (started by tools/build-qt-windows.sh): qmake.exe + jom.exe
# under Wine with the msvc-wine MSVC environment, mirroring scripts/build-arch.bat's qmake/jom
# steps (no windeployqt / MSI / zip packaging).
# Usage: build-in-container.sh <src> <build-dir> <config> <jobs> [extra qmake args...]
set -euo pipefail
SRC="$1" BUILD_DIR="$2" CONFIG_NAME="$3" JOBS="$4"; shift 4

winpath() { printf 'Z:%s' "${1//\//\\}"; }

# Prebuilt deps (setup-deps.ps1's libs/windows): baked into the image, copied (timestamps kept,
# so incremental builds stay incremental) into the tmpfs mounted over <src>/libs/windows.
cp -a /opt/moonlight-deps/windows/. "$SRC/libs/windows/"

# MSVC environment (INCLUDE, LIB, WINEPATH) for x64 from msvc-wine, then Qt + jom on the PATH.
# shellcheck disable=SC1091
. /opt/msvc/bin/x64/msvcenv.sh
QT_BIN="/opt/Qt/$QT_VERSION/msvc2022_64/bin"
WINEPATH="$(winpath "$QT_BIN");$(winpath /opt/jom);$WINEPATH"
export WINEPATH
export WINEDEBUG=-all
# Prefer the native MSVC C++ runtime (copied next to the Qt tools) over Wine's older builtin.
export WINEDLLOVERRIDES="$WINEDLLOVERRIDES;msvcp140,msvcp140_1,msvcp140_2,concrt140=n,b"
# Equivalent of vcvarsall's VSCMD/Platform hints qmake and jom look at.
export VSCMD_ARG_TGT_ARCH=x64 Platform=x64

# One persistent wineserver for the whole build (much faster than one per process).
wineserver -p
trap 'wineserver -k 2>/dev/null || true' EXIT
wine64 wineboot >/dev/null 2>&1 || true

# Wine quirks, worked around on the qmake command line (no source changes):
# - qmake's system() reports success under Wine even when the command fails, so every
#   qtCompileTest() would "pass" (config_SL would select the Steam Link build). On Windows
#   all of moonlight-qt.pro's config tests fail (SL needs the Steam Link SDK, EGL needs
#   pkg-config), so mark them done = negative, which is what Windows CI ends up with.
# - jom never runs MSVC batch-mode inference rules (the "{src}.c{obj}::" rules) under Wine and
#   goes straight to the link step; CONFIG+=no_batch makes qmake emit one rule per source.
qmake_args=("CONFIG+=no_batch")
for t in $(sed -nE 's/^[[:space:]]*qtCompileTest\(([A-Za-z0-9_]+)\).*/\1/p' "$SRC/moonlight-qt.pro"); do
    qmake_args+=("CONFIG+=done_config_$t")
done

cd "$BUILD_DIR"
echo ">> qmake.exe ${qmake_args[*]} $* ($CONFIG_NAME)"
wine64 "$QT_BIN/qmake.exe" "$(winpath "$SRC/moonlight-qt.pro")" "${qmake_args[@]}" "$@"
grep -E 'CONFIG \+= config_' .qmake.cache && { echo "error: a config test passed under Wine (see above)"; exit 1; }

# The success check needs an exe produced by THIS run: remove the old one so jom relinks it.
rm -f "$BUILD_DIR/app/$CONFIG_NAME/Moonlight.exe"
echo ">> jom.exe -j$JOBS $CONFIG_NAME"
wine64 /opt/jom/jom.exe -j "$JOBS" "$CONFIG_NAME"
