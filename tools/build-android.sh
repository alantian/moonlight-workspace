#!/usr/bin/env bash
# Build a moonlight-android checkout (clone or git worktree) on the host.
# Usage: tools/build-android.sh [path-to-moonlight-android] [gradle task...]
#        default task: assembleNonRootDebug
# Env:   ANDROID_HOME (default ~/Android/Sdk), JAVA_HOME (auto), JDK_DOWNLOAD=1 (force
#        Temurin 21 download into tools/jdk/), CLEAN=1 (run 'clean' first), GRADLE_ARGS
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-$ROOT/mine/moonlight-android}"; shift || true
TASKS=("$@"); [[ ${#TASKS[@]} -eq 0 ]] && TASKS=(assembleNonRootDebug)
SRC="$(cd "$SRC" && pwd)"
[[ -x "$SRC/gradlew" && -f "$SRC/app/build.gradle" ]] || { echo "error: $SRC is not a moonlight-android checkout" >&2; exit 2; }

export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"

# ---- JDK -------------------------------------------------------------------
java_major() { "$1/bin/java" -version 2>&1 | sed -nE '1s/.*version "([0-9]+).*/\1/p'; }
pick_jdk() {
    [[ -z "${JDK_DOWNLOAD:-}" && -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]] && { echo "$JAVA_HOME"; return; }
    [[ -x "$ROOT/tools/jdk/current/bin/java" ]] && { echo "$ROOT/tools/jdk/current"; return; }
    if [[ -z "${JDK_DOWNLOAD:-}" ]]; then
        for d in /usr/lib/jvm/java-21-openjdk /usr/lib/jvm/java-17-openjdk; do
            [[ -x "$d/bin/java" ]] && { echo "$d"; return; }
        done
    fi
    echo ">> downloading Temurin JDK 21 into $ROOT/tools/jdk" >&2
    local tmp; tmp="$(mktemp -d)"; mkdir -p "$ROOT/tools/jdk"
    curl -fsSL -o "$tmp/jdk.tar.gz" "https://api.adoptium.net/v3/binary/latest/21/ga/linux/x64/jdk/hotspot/normal/eclipse"
    tar -xzf "$tmp/jdk.tar.gz" -C "$ROOT/tools/jdk"; rm -rf "$tmp"
    ln -sfn "$(cd "$ROOT/tools/jdk" && ls -d jdk-21* | sort | tail -1)" "$ROOT/tools/jdk/current"
    echo "$ROOT/tools/jdk/current"
}
export JAVA_HOME="$(pick_jdk)"
[[ "$(java_major "$JAVA_HOME")" -ge 17 ]] || { echo "error: JDK >= 17 required (got $JAVA_HOME)" >&2; exit 2; }
export PATH="$JAVA_HOME/bin:$PATH"

# ---- SDK components --------------------------------------------------------
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
NDK_VER="$(sed -nE 's/^\s*ndkVersion\s+["'\'']([^"'\'']+)["'\''].*/\1/p' "$SRC/app/build.gradle" | head -1)"
SDK_VER="$(sed -nE 's/^\s*compileSdk(Version)?\s+([0-9]+).*/\2/p' "$SRC/app/build.gradle" | head -1)"
NEED=()
[[ -n "$NDK_VER" && ! -f "$ANDROID_HOME/ndk/$NDK_VER/source.properties" ]] && NEED+=("ndk;$NDK_VER")
[[ -n "$SDK_VER" ]] && ! compgen -G "$ANDROID_HOME/platforms/android-$SDK_VER*" >/dev/null && NEED+=("platforms;android-$SDK_VER")
[[ -d "$ANDROID_HOME/platform-tools" ]] || NEED+=("platform-tools")
if [[ ${#NEED[@]} -gt 0 ]]; then
    [[ -x "$SDKMANAGER" ]] || { echo "error: sdkmanager not found at $SDKMANAGER" >&2; exit 2; }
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
if [[ -z "${KEEP_SUBMODULES:-}" ]]; then
    if git -C "$SRC" submodule status --recursive | grep -q '^[+-]'; then
        echo ">> syncing submodules in $SRC to recorded commits"
    fi
    git -C "$SRC" submodule update --init --recursive -q
elif git -C "$SRC" submodule status --recursive | grep -q '^+'; then
    echo ">> WARNING: KEEP_SUBMODULES set and submodules differ from recorded commits:"
    git -C "$SRC" submodule status --recursive | grep '^+'
fi
if false; then
    echo ">> initializing submodules in $SRC"
    git -C "$SRC" submodule update --init --recursive
fi

# local.properties tells AGP where the SDK is (gitignored upstream)
[[ -f "$SRC/local.properties" ]] || echo "sdk.dir=$ANDROID_HOME" > "$SRC/local.properties"

# ---- Build -----------------------------------------------------------------
LOG_DIR="$ROOT/build/android-$(basename "$SRC")"; mkdir -p "$LOG_DIR"
echo ">> building $SRC: ${TASKS[*]} (JAVA_HOME=$JAVA_HOME, NDK $NDK_VER)"
START=$(date +%s)
set +e
( cd "$SRC" && ./gradlew --no-configuration-cache ${CLEAN:+clean} "${TASKS[@]}" ${GRADLE_ARGS:-} ) 2>&1 | tee "$LOG_DIR/build.log"
RC=${PIPESTATUS[0]}
set -e
ELAPSED=$(( $(date +%s) - START ))

echo "============== build-android summary =============="
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
echo "log    : $LOG_DIR/build.log"
echo "time   : ${ELAPSED}s"
if [[ $RC -ne 0 ]]; then echo "RESULT : FAILED (exit $RC)"; exit $RC; fi
mapfile -t APKS < <(find "$SRC/app/build/outputs/apk" -name '*.apk' -newermt "@$START" 2>/dev/null | sort)
[[ ${#APKS[@]} -gt 0 ]] || mapfile -t APKS < <(find "$SRC/app/build/outputs/apk" -name '*.apk' 2>/dev/null | sort)
echo "RESULT : OK"
for a in "${APKS[@]}"; do echo "apk    : $a ($(numfmt --to=iec "$(stat -c %s "$a")"))"; done
