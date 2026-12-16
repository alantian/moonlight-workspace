#!/usr/bin/env bash
# Build a moonlight-ios checkout signed with your own (free) Apple ID and install it on a
# USB-connected iPhone / iPad. macOS + full Xcode only. Re-run to renew the 7-day free-account
# signature or to install a newer build (app data and paired hosts are kept).
# Usage: tools/install-ios-device.sh [path-to-moonlight-ios]          (default: mine/moonlight-ios)
# Env:   DEVICE    UDID of the target device (default: the first connected physical iPhone/iPad)
#        TEAM      signing team ID (default: OU of the "Apple Development" certificate in the keychain)
#        BUNDLE_ID app identifier (default io.github.<your GitHub login>.moonlight-vibe via `gh`, else
#                  moonlight-vibe.<team id>; app IDs are unique across Apple accounts, and it must differ
#                  from the App Store app's so both can be installed side by side)
#        CONFIG_NAME (default Release)
# One-time setup (needs a human): Xcode > Settings > Accounts > add your Apple ID; then Manage
# Certificates > + > Apple Development; connect the device, Trust This Computer, enable Settings >
# Privacy & Security > Developer Mode. After installing: Settings > General > VPN & Device
# Management > trust your Apple ID. Nothing personal (team ID, UDID) is written to the repo.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
ROOT="$WS_ROOT"
[[ "$(os_name)" == macos ]] || die "needs macOS with full Xcode"
SRC="${1:-$ROOT/mine/moonlight-ios}"; SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
[[ -d "$SRC/Moonlight.xcodeproj" ]] || die "$SRC is not a moonlight-ios checkout"
CONFIG="${CONFIG_NAME:-Release}"

TEAM="${TEAM:-$(security find-certificate -a -p -c "Apple Development" 2>/dev/null |
    openssl x509 -noout -subject 2>/dev/null | sed -nE 's/.*OU *= *([A-Z0-9]{10}).*/\1/p' | head -1)}"
[[ -n "$TEAM" ]] || die "no Apple Development certificate: Xcode > Settings > Accounts > (your Apple ID) > Manage Certificates > + > Apple Development"
if [[ -z "${BUNDLE_ID:-}" ]]; then
    login="$(gh api user -q .login 2>/dev/null | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9-' || true)"
    if [[ -n "$login" ]]; then BUNDLE_ID="io.github.$login.moonlight-vibe"
    else BUNDLE_ID="moonlight-vibe.$(tr 'A-Z' 'a-z' <<<"$TEAM")"; fi
fi

if [[ -z "${DEVICE:-}" ]]; then
    DEVICE="$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /iPhone|iPad/ && /connected/' |
        grep -oE '[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F-]{36}' | head -1)"
fi
[[ -n "$DEVICE" ]] || die "no connected iPhone/iPad (plug it in, unlock it, Trust This Computer, enable Developer Mode)"

sync_submodules "$SRC"
ios_fetch_deps "$SRC" || die "could not fetch the prebuilt iOS dependencies (setup-deps.py)"
OUT="$ROOT/build/ios-device-$(basename "$SRC")"; mkdir -p "$OUT"
echo ">> building $CONFIG for device $DEVICE (team $TEAM, bundle id $BUNDLE_ID)"
if ! ( cd "$SRC" && xcodebuild build -project Moonlight.xcodeproj -scheme Moonlight -configuration "$CONFIG" \
        -destination "id=$DEVICE" -derivedDataPath "$OUT/DerivedData" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" ) > "$OUT/build.log" 2>&1; then
    grep -E "error:" "$OUT/build.log" | tail -8
    echo "RESULT : FAILED (build; log: $OUT/build.log)"; exit 1
fi
APP="$OUT/DerivedData/Build/Products/$CONFIG-iphoneos/Moonlight.app"
echo ">> installing $APP"
if ! xcrun devicectl device install app --device "$DEVICE" "$APP" > "$OUT/install.log" 2>&1; then
    tail -8 "$OUT/install.log"; echo "RESULT : FAILED (install; log: $OUT/install.log)"; exit 1
fi
echo "source : $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD) @ $(git -C "$SRC" rev-parse --short HEAD))"
echo "RESULT : OK (installed $BUNDLE_ID; free Apple ID signatures expire after 7 days — re-run to renew)"
