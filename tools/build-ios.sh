#!/usr/bin/env bash
# Build unsigned IPAs from a moonlight-ios checkout (clone or git worktree). macOS + full Xcode only.
# Usage: tools/build-ios.sh [path-to-moonlight-ios] [ios|tvos|all]   (default: mine/moonlight-ios, all)
#   ios  -> scheme "Moonlight"    (iPhone + iPad), sdk iphoneos  -> Moonlight-iOS.ipa
#   tvos -> scheme "Moonlight TV" (Apple TV),      sdk appletvos -> Moonlight-tvOS.ipa
# Env:   CONFIG_NAME (default Release), CLEAN=1 (wipe build dir first), KEEP_SUBMODULES=1
# The IPAs are unsigned (no Apple Developer account): sideload them with AltStore / Sideloadly,
# which re-sign with the user's Apple ID. CI (.github/workflows on alantian/moonlight-ios vibe)
# builds the same way — keep the xcodebuild flags here and there in sync.
# Re-run safe: each run archives into a fresh directory under build/ios-<name>/.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
[[ "$(os_name)" == macos ]] || die "iOS builds need macOS with full Xcode (Linux devboxes: rely on the fork's CI)"
SRC="${1:-$ROOT/mine/moonlight-ios}"; WHICH="${2:-all}"
SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
[[ -d "$SRC/Moonlight.xcodeproj" ]] || die "$SRC is not a moonlight-ios checkout"
have xcodebuild && xcodebuild -version >/dev/null 2>&1 ||
    die "xcodebuild unusable — install Xcode and run: sudo xcode-select -s /Applications/Xcode.app"
CONFIG="${CONFIG_NAME:-Release}"

case "$WHICH" in
  ios) TARGETS=(ios) ;; tvos) TARGETS=(tvos) ;; all) TARGETS=(ios tvos) ;;
  *) die "unknown target '$WHICH' (ios|tvos|all)" ;;
esac

sync_submodules "$SRC"
ios_fetch_deps "$SRC" || die "could not fetch the prebuilt iOS dependencies (setup-deps.py)"

OUT="$ROOT/build/ios-$(basename "$SRC")"
[[ -n "${CLEAN:-}" ]] && rm -rf "$OUT"
mkdir -p "$OUT"
LOG="$OUT/build.log"; : > "$LOG"
START=$(date +%s)
RC=0; IPAS=()

for t in "${TARGETS[@]}"; do
    case "$t" in
      ios)  SCHEME="Moonlight";    SDK=iphoneos;  PLAT=iOS;  DEST="generic/platform=iOS";  IPA="Moonlight-iOS.ipa" ;;
      tvos) SCHEME="Moonlight TV"; SDK=appletvos; PLAT=tvOS; DEST="generic/platform=tvOS"; IPA="Moonlight-tvOS.ipa" ;;
    esac
    xcodebuild -showsdks 2>/dev/null | grep -- "-sdk $SDK" >/dev/null ||
        { echo "!! $SDK SDK missing — Xcode > Settings > Components, or: xcodebuild -downloadPlatform $PLAT" | tee -a "$LOG"; RC=1; continue; }
    ARCHIVE="$OUT/$t.xcarchive"; rm -rf "$ARCHIVE" "$OUT/$t-payload"
    echo ">> archiving $SCHEME ($SDK, $CONFIG)" | tee -a "$LOG"
    set +e
    ( cd "$SRC" && xcodebuild archive -project Moonlight.xcodeproj -scheme "$SCHEME" \
        -configuration "$CONFIG" -sdk "$SDK" -destination "$DEST" -archivePath "$ARCHIVE" \
        -derivedDataPath "$OUT/DerivedData" \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" ) >> "$LOG" 2>&1
    r=$?
    set -e
    if [[ $r -ne 0 ]]; then
        echo "!! $SCHEME failed (exit $r):" ; grep -E "error:|\*\* ARCHIVE FAILED" "$LOG" | tail -10
        RC=$r; continue
    fi
    APP="$(find "$ARCHIVE/Products/Applications" -maxdepth 1 -name '*.app' | head -1)"
    [[ -n "$APP" ]] || { echo "!! no .app in $ARCHIVE"; RC=1; continue; }
    mkdir -p "$OUT/$t-payload/Payload"
    cp -R "$APP" "$OUT/$t-payload/Payload/"
    rm -f "$OUT/$IPA"
    ( cd "$OUT/$t-payload" && zip -qry "$OUT/$IPA" Payload )
    rm -rf "$OUT/$t-payload"
    IPAS+=("$OUT/$IPA")
done
ELAPSED=$(( $(date +%s) - START ))

echo "================ build-ios summary ================"
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
echo "config : $CONFIG, targets: ${TARGETS[*]}"
echo "log    : $LOG"
echo "time   : ${ELAPSED}s"
if [[ $RC -ne 0 ]]; then echo "RESULT : FAILED (exit $RC)"; exit "$RC"; fi
echo "RESULT : OK"
for i in "${IPAS[@]}"; do echo "ipa    : $i ($(file_size_human "$i"))"; done
