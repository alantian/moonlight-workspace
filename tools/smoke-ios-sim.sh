#!/usr/bin/env bash
# Launch smoke test for a moonlight-ios checkout in the iOS / tvOS Simulator (macOS + full Xcode).
# Builds the app for the simulator, installs it on an available iPhone / Apple TV simulator,
# launches it and checks it is still running after a few seconds (catches launch crashes such as
# the iOS 27 SDK's mandatory UIScene lifecycle). Prints the crashing frames if it died.
# Usage: tools/smoke-ios-sim.sh [path-to-moonlight-ios] [ios|tvos|all]   (default: mine/moonlight-ios, all)
# Env:   SMOKE_SECONDS (default 10), SIM_IOS / SIM_TVOS (simulator UDIDs; default: first available
#        iPhone / Apple TV), KEEP_SUBMODULES=1
# Prints "RESULT : OK|FAILED". Shuts down only simulators it booted itself.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
[[ "$(os_name)" == macos ]] || die "needs macOS with full Xcode"
SRC="${1:-$ROOT/mine/moonlight-ios}"; WHICH="${2:-all}"
SRC="$(cd "$SRC" && pwd)"
[[ -d "$SRC/Moonlight.xcodeproj" ]] || die "$SRC is not a moonlight-ios checkout"
SECS="${SMOKE_SECONDS:-10}"
case "$WHICH" in ios) T=(ios) ;; tvos) T=(tvos) ;; all) T=(ios tvos) ;; *) die "ios|tvos|all" ;; esac

sync_submodules "$SRC"
OUT="$ROOT/build/ios-sim-$(basename "$SRC")"; mkdir -p "$OUT"
RC=0

first_sim() { xcrun simctl list devices available | grep -E "^ +$1" | head -1 | grep -oE '[0-9A-F-]{36}'; }
alive() { xcrun simctl spawn "$1" launchctl list 2>/dev/null | grep -q "UIKitApplication:$2\["; }

for t in "${T[@]}"; do
    case "$t" in
      ios)  SCHEME="Moonlight";    SDK=iphonesimulator;   U="${SIM_IOS:-$(first_sim iPhone)}" ;;
      tvos) SCHEME="Moonlight TV"; SDK=appletvsimulator;  U="${SIM_TVOS:-$(first_sim 'Apple TV')}" ;;
    esac
    [[ -n "$U" ]] || { echo "!! no $t simulator available (Xcode > Settings > Components)"; RC=1; continue; }
    echo ">> $t: building $SCHEME for $SDK"
    if ! ( cd "$SRC" && xcodebuild build -project Moonlight.xcodeproj -scheme "$SCHEME" -configuration Debug \
            -sdk "$SDK" -destination "id=$U" -derivedDataPath "$OUT/DerivedData" ) > "$OUT/$t-build.log" 2>&1; then
        echo "!! $t build failed:"; grep -E "error:" "$OUT/$t-build.log" | tail -5; RC=1; continue
    fi
    APP="$(find "$OUT/DerivedData/Build/Products/Debug-$SDK" -maxdepth 1 -name '*.app' | head -1)"
    BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
    BOOTED=0
    if ! xcrun simctl list devices | grep "$U" | grep -q Booted; then xcrun simctl boot "$U"; BOOTED=1; fi
    xcrun simctl bootstatus "$U" -b >/dev/null 2>&1 || true
    # a freshly booted simulator's home screen (SpringBoard / PineBoard) may still be settling and can
    # close an app launched too early without any crash; give it a moment
    (( BOOTED )) && sleep 5
    xcrun simctl install "$U" "$APP"
    STAMP="$OUT/$t.stamp"; : > "$STAMP"
    crash_report() { find "$HOME/Library/Logs/DiagnosticReports" -name "$(basename "$APP" .app | tr ' ' '?')*.ips" -newer "$STAMP" 2>/dev/null | head -1; }
    for attempt in 1 2; do
        xcrun simctl launch --terminate-running-process "$U" "$BID" >/dev/null
        # wait the full period (the process may not be registered with launchd right after launch),
        # stopping early only once a crash report for this launch has appeared
        n=0; while (( n < SECS * 2 )); do
            sleep 0.5; n=$((n + 1))
            [[ -n "$(crash_report)" ]] && break
        done
        # gone without a crash report (not a crash, e.g. closed by the home screen): retry once
        alive "$U" "$BID" || [[ -n "$(crash_report)" ]] || { [[ $attempt == 1 ]] && echo "   $t: app gone without a crash report, relaunching once" && continue; }
        break
    done
    if alive "$U" "$BID"; then
        echo "ok  $t: $BID still running after ${SECS}s ($(basename "$APP"))"
    else
        echo "!! $t: $BID is not running after launch"
        CR=""; n=0   # the crash report is written a moment after the process dies
        while [[ -z "$CR" && $n -lt 20 ]]; do
            CR="$(crash_report)"
            [[ -n "$CR" ]] || { sleep 0.5; n=$((n + 1)); }
        done
        if [[ -n "$CR" ]]; then
            echo "   crash report: $CR"
            python3 - "$CR" <<'EOF' || true
import json, sys
body = open(sys.argv[1]).read().split('\n', 1)[1]; d = json.loads(body)
print("   exception:", (d.get('exception') or {}).get('type'), (d.get('exception') or {}).get('signal'))
th = [t for t in d['threads'] if t.get('triggered')][0]
for fr in th['frames'][:6]:
    print("     ", d['usedImages'][fr['imageIndex']].get('name'), fr.get('symbol', '?'))
EOF
        fi
        RC=1
    fi
    xcrun simctl terminate "$U" "$BID" >/dev/null 2>&1 || true
    (( BOOTED )) && xcrun simctl shutdown "$U" >/dev/null 2>&1 || true
done

echo "================ smoke-ios-sim summary ================"
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null) @ $(git -C "$SRC" rev-parse --short HEAD 2>/dev/null))"
if [[ $RC -ne 0 ]]; then echo "RESULT : FAILED"; exit 1; fi
echo "RESULT : OK"
