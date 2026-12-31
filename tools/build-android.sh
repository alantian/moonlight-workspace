#!/usr/bin/env bash
# Build a moonlight-android checkout (clone or git worktree) on the host (Linux or macOS).
# Usage: tools/build-android.sh [path-to-moonlight-android] [gradle task...]
#        default tasks: assembleNonRootDebug, plus testNonRootDebugUnitTest when the checkout
#        has JVM unit tests (app/src/test, e.g. the shared capability vectors)
# Env:   ANDROID_HOME (default: ~/Android/Sdk on Linux, ~/Library/Android/sdk on macOS, or the
#        Homebrew android-commandlinetools prefix), JAVA_HOME (auto: JDK >= 17), JDK_DOWNLOAD=1
#        (force a Temurin 21 download into tools/jdk/), CLEAN=1 (run 'clean' first), GRADLE_ARGS
# Re-run safe: Gradle resumes interrupted builds; the JDK download is extracted atomically.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
OS="$(os_name)"
SRC="${1:-$ROOT/mine/moonlight-android}"; shift || true
TASKS=("$@")
SRC="$(cd "$SRC" && pwd)"
if [[ ${#TASKS[@]} -eq 0 ]]; then
    TASKS=(assembleNonRootDebug)
    if [[ -d "$SRC/app/src/test" ]]; then TASKS+=(testNonRootDebugUnitTest); fi
fi
refuse_ref_repo "$SRC"
[[ -x "$SRC/gradlew" && -f "$SRC/app/build.gradle" ]] || die "$SRC is not a moonlight-android checkout"

default_android_home() {
    local c
    for c in "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk" \
             /opt/homebrew/share/android-commandlinetools /usr/local/share/android-commandlinetools; do
        [[ -n "$c" && -d "$c" ]] && { echo "$c"; return; }
    done
    if [[ "$OS" == macos ]]; then echo "$HOME/Library/Android/sdk"; else echo "$HOME/Android/Sdk"; fi
}
export ANDROID_HOME="${ANDROID_HOME:-$(default_android_home)}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"

# ---- JDK -------------------------------------------------------------------
java_major() { "$1/bin/java" -version 2>&1 | sed -nE '1s/.*version "([0-9]+).*/\1/p'; }
jdk_ok() { [[ -x "$1/bin/java" && "$(java_major "$1")" -ge 17 ]] 2>/dev/null; }
pick_jdk() {
    local d
    [[ -z "${JDK_DOWNLOAD:-}" && -n "${JAVA_HOME:-}" ]] && jdk_ok "$JAVA_HOME" && { echo "$JAVA_HOME"; return; }
    jdk_ok "$ROOT/tools/jdk/current" && { echo "$ROOT/tools/jdk/current"; return; }
    if [[ -z "${JDK_DOWNLOAD:-}" ]]; then
        if [[ "$OS" == macos ]]; then
            d="$(/usr/libexec/java_home -v 17+ 2>/dev/null || true)"
            [[ -n "$d" ]] && jdk_ok "$d" && { echo "$d"; return; }
            for d in "/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
                     /opt/homebrew/opt/openjdk@21 /opt/homebrew/opt/openjdk@17 /opt/homebrew/opt/openjdk; do
                jdk_ok "$d" && { echo "$d"; return; }
            done
        else
            for d in /usr/lib/jvm/java-21-openjdk* /usr/lib/jvm/java-17-openjdk* /usr/lib/jvm/temurin-21* \
                     /usr/lib/jvm/java-2[0-9]-openjdk* /usr/lib/jvm/default; do
                jdk_ok "$d" && { echo "$d"; return; }
            done
        fi
    fi
    local os arch tmp top
    case "$OS" in macos) os=mac ;; *) os=linux ;; esac
    case "$(uname -m)" in arm64|aarch64) arch=aarch64 ;; *) arch=x64 ;; esac
    echo ">> downloading Temurin JDK 21 ($os/$arch) into $ROOT/tools/jdk" >&2
    tmp="$(mktempdir jdk)"; mkdir -p "$ROOT/tools/jdk" "$tmp/x"
    curl -fsSL -o "$tmp/jdk.tar.gz" "https://api.adoptium.net/v3/binary/latest/21/ga/$os/$arch/jdk/hotspot/normal/eclipse"
    # extract to a temp dir, then move into place: an interrupted download/extract never leaves a
    # half JDK under tools/jdk (re-run just downloads again)
    tar -xzf "$tmp/jdk.tar.gz" -C "$tmp/x"
    # shellcheck disable=SC2012
    top="$(cd "$tmp/x" && ls -d jdk-21* | sort | tail -1)"
    [[ -n "$top" ]] || die "unexpected JDK archive layout"
    rm -rf "${ROOT:?}/tools/jdk/$top"; mv "$tmp/x/$top" "$ROOT/tools/jdk/$top"; rm -rf "$tmp"
    # macOS tarballs are bundles: jdk-21.x/Contents/Home
    [[ -d "$ROOT/tools/jdk/$top/Contents/Home" ]] && top="$top/Contents/Home"
    ln -sfn "$top" "$ROOT/tools/jdk/current"
    echo "$ROOT/tools/jdk/current"
}
JAVA_HOME="$(pick_jdk)"; export JAVA_HOME
jdk_ok "$JAVA_HOME" || die "JDK >= 17 required (got $JAVA_HOME)"
export PATH="$JAVA_HOME/bin:$PATH"

# ---- SDK components --------------------------------------------------------
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
if [[ ! -x "$SDKMANAGER" ]]; then
    for c in "$ANDROID_HOME"/cmdline-tools/*/bin/sdkmanager "$(command -v sdkmanager || true)"; do
        [[ -n "$c" && -x "$c" ]] && { SDKMANAGER="$c"; break; }
    done
fi
NDK_VER="$(sed -nE 's/^[[:space:]]*ndkVersion[[:space:]]+["'\'']([^"'\'']+)["'\''].*/\1/p' "$SRC/app/build.gradle" | head -1)"
SDK_VER="$(sed -nE 's/^[[:space:]]*compileSdk(Version)?[[:space:]]+([0-9]+).*/\2/p' "$SRC/app/build.gradle" | head -1)"
NEED=()
[[ -n "$NDK_VER" && ! -f "$ANDROID_HOME/ndk/$NDK_VER/source.properties" ]] && NEED+=("ndk;$NDK_VER")
if [[ -n "$SDK_VER" ]] && ! compgen -G "$ANDROID_HOME/platforms/android-$SDK_VER*" >/dev/null; then
    # Since API 36.1 the SDK names platforms with a minor version (platforms;android-37.0), so
    # "platforms;android-$SDK_VER" may not exist and sdkmanager then installs nothing at all.
    PLAT="platforms;android-$SDK_VER"
    if [[ -x "$SDKMANAGER" ]]; then
        AVAIL="$("$SDKMANAGER" --list 2>/dev/null | awk '{print $1}')"
        if ! grep -qxF "$PLAT" <<<"$AVAIL" && grep -qxF "$PLAT.0" <<<"$AVAIL"; then PLAT="$PLAT.0"; fi
    fi
    NEED+=("$PLAT")
fi
[[ -d "$ANDROID_HOME/platform-tools" ]] || NEED+=("platform-tools")
if [[ ${#NEED[@]} -gt 0 ]]; then
    [[ -x "$SDKMANAGER" ]] || die "sdkmanager not found under $ANDROID_HOME/cmdline-tools (install Android cmdline-tools; see tools/doctor.sh)"
    echo ">> installing SDK packages: ${NEED[*]}"
    # 'yes' gets SIGPIPE when sdkmanager exits; disable pipefail for these lines
    ( set +o pipefail; yes | "$SDKMANAGER" --licenses >/dev/null 2>&1; yes | "$SDKMANAGER" --install "${NEED[@]}" ) || true
    if [[ -n "$NDK_VER" && ! -f "$ANDROID_HOME/ndk/$NDK_VER/source.properties" ]]; then
        echo "error: NDK $NDK_VER still missing after sdkmanager" >&2; exit 2
    fi
fi
# AGP picks the build-tools it wants and downloads it itself if licenses are accepted.

# ---- Submodules ------------------------------------------------------------
# Sync submodules (recursively) to the commits recorded in the checkout, so we build what
# would be pushed. KEEP_SUBMODULES=1 skips this (e.g. testing an uncommitted submodule checkout).
sync_submodules "$SRC"

# local.properties tells AGP where the SDK is (gitignored upstream)
[[ -f "$SRC/local.properties" ]] || echo "sdk.dir=$ANDROID_HOME" > "$SRC/local.properties"

# ---- Build -----------------------------------------------------------------
LOG_DIR="$ROOT/build/android-$(basename "$SRC")"; mkdir -p "$LOG_DIR"
echo ">> building $SRC: ${TASKS[*]} (JAVA_HOME=$JAVA_HOME, NDK $NDK_VER)"
START=$(date +%s)
touch "$LOG_DIR/.build-start"
set +e
# GRADLE_ARGS is intentionally word-split (several flags)
# shellcheck disable=SC2086
( cd "$SRC" && ./gradlew --no-configuration-cache ${CLEAN:+clean} "${TASKS[@]}" ${GRADLE_ARGS:-} ) 2>&1 | tee "$LOG_DIR/build.log"
RC=${PIPESTATUS[0]}
set -e
ELAPSED=$(( $(date +%s) - START ))

echo "============== build-android summary =============="
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
echo "log    : $LOG_DIR/build.log"
echo "time   : ${ELAPSED}s"
if [[ $RC -ne 0 ]]; then echo "RESULT : FAILED (exit $RC)"; exit "$RC"; fi
echo "RESULT : OK"
# Standalone test and help tasks may finish without producing an APK directory.
[[ -d "$SRC/app/build/outputs/apk" ]] || exit 0
APKS="$(find "$SRC/app/build/outputs/apk" -name '*.apk' -newer "$LOG_DIR/.build-start" 2>/dev/null | sort)"
[[ -n "$APKS" ]] || APKS="$(find "$SRC/app/build/outputs/apk" -name '*.apk' 2>/dev/null | sort)"
while IFS= read -r a; do
    if [[ -n "$a" ]]; then echo "apk    : $a ($(file_size_human "$a"))"; fi
done <<< "$APKS"
