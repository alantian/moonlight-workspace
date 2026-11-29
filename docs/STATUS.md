# Status (updated 2026-11-30)

All `alantian/*` forks have a pushed `vibe` branch (GitHub default). Every merged feature was
reviewed by an independent agent and builds (`tools/build-qt.sh`, `tools/build-android.sh`, iOS CI,
common-c ctest). Owner-verified on real hardware so far: Qt macOS PyroWave and the Vulkan deadlock
fix. **Most other features have not been run against a live host or on a device yet.**

## On `vibe`
### moonlight-common-c (`b3206481`)
- Nonary/moonlight-common-c merged: PyroWave (local format bits off MPEG-2/H.263+, negotiated only
  with the host's DESCRIBE markers), DualSense haptics/speaker PCM, Steam Controller, capture timing.
- Opt-in AC-3/E-AC-3 audio negotiation; canary hardening (capture-timing tests, FEC fix for
  host-capped `packetsize`, `MOONLIGHT_CAPTURE_TIMING=0`).
- Since `vibe.1`: fresher capture-clock bound (Nonary f0de13c), PyroWave v1 bitstream family accepted.

### moonlight-pyrowave (`dbd6fb6a`)
- Shared PyroWave client stack used as a submodule by Qt, Android, iOS: codec pinned to upstream
  pyrowave a32b05e (bitstream v1, corpus-gated) + forward-ported patches (incl. Delos 0101 and the
  Metal 0012 hang fix), shared hold-last-frame policy core, tests, Android ndk-build and Xcode glue,
  shared user guide.

### moonlight-qt (`f2615062`)
- Vibeshine launch params (clientName, VRR request, virtual display/scale, psmap, clientWarning, ArtVersion cache).
- PyroWave (shared stack; Vulkan + native Metal on macOS), UDP link calibration, Hold Last Good Frame,
  packet-loss warning, host resolution cap.
- DualSense waveform haptics + speaker PCM (Windows/Linux; **macOS since `f2615062`**, hardware test
  pending); controller rumble intensity + Haptic rumble feel (Delos).
- Host actions: sleep, runtime bitrate (hotkeys, above 500 Mbps on canary), hardware metrics, frame
  limiter; gamepad in-stream menu (Select+L1+R1+A).
- Remote Monitor / Remote Input tiles; VRR frame pacer and Video Super Resolution (both off by default).
- Auto-reconnect; `moonlight://stream` deep links, hardened to the mobile rules (`5416bbb5`).
- Debug mode + redacted log export, QML self-test, `scripts/install-macos.sh`.

### moonlight-android (`23625791`)
- Same Vibeshine launch params; PyroWave via the shared stack + Moonlight X Vulkan renderer, link
  calibration + wired-link/pace hints, Hold Last Good Frame, packet-loss warning, resolution cap.
- **Separate PyroWave bitrate** (`pyroWaveBitrate`, 100–800, default 150; `23625791`).
- Host actions; in-stream Back menu with the same labels/presets as iOS/Qt (`2ae64a3d`).
- Auto-reconnect, `moonlight://stream` links, real client uniqueid for non-GFE hosts (upstream-fix).
- Dolby AC-3/E-AC-3 passthrough, Steam Controller 2026, vendor low-latency keys + AAudio (all opt-in);
  HDR-capable display mode on Android 14+; DualSense haptic PCM (USB), rumble de-duplication.
- Remote Monitor / Remote Input tiles; frame limiter + glass-to-glass latency in the stats overlay.

### moonlight-ios (`661a43a8`, iPhone/iPad/Apple TV)
- Vibeshine launch params, host actions (edge-swipe / Play-Pause menu), runtime bitrate, auto-reconnect.
- PyroWave via the shared stack (native Metal), separate PyroWave bitrate, Hold Last Good Frame,
  packet-loss warning; controller rumble intensity + Haptic rumble feel; `moonlight://stream` links;
  UIScene lifecycle fix (iOS/tvOS 27 SDK). See docs/ios-plan.md.

## Latest release
- moonlight-qt **`v6.2.0-vibe.5`**: shared PyroWave stack (a32b05e, v1 bitstream family), Hold Last
  Good Frame, packet-loss warning, rumble intensity + Haptic rumble feel, gamepad in-stream menu,
  shared PyroWave user guide. Merged since: deep-link hardening (`5416bbb5`), macOS DualSense
  haptics (`f2615062`).
- moonlight-android **`v12.2-vibe.3`**: PyroWave calibration + wired-link/pace hints, Hold Last Good
  Frame, packet-loss warning, v1 bitstream family, auto-reconnect, deep links, real client uniqueid,
  frame limiter + latency stats, user guide. Merged since: menu alignment (`2ae64a3d`), separate
  PyroWave bitrate (`23625791`).
- moonlight-ios **`v9.0.2-vibe.4`**: shared hold-last-frame core, packet-loss warning, v1 bitstream
  family, rumble intensity + Haptic rumble feel, deep links, user guide. Nothing merged since.
- moonlight-common-c `vibe.1` (3 merges since; next tag with the next client batch).

## In flight / next
- **In progress:** `pyrowave-stock-fallback-bitrate` (CC+Qt+And+iOS) — a host that advertises PyroWave
  but omits the DESCRIBE markers should fall back to a stock codec at the stock bitrate instead of
  failing the handshake; `mobile-debug-log-export` (And+iOS) — debug toggle + redacted log export
  like Qt (carries `upstream-fix/ios-log-secrets`).
- **Top todo:** `capability-spec-vectors` (shared host-capability rules + test vectors),
  `stats-overlay-glossary` (one setting/stat vocabulary across clients), `ios-inline-resolution-parity`,
  `and-dualsense-speaker-pcm`, `and-mlx-pyrowave-2`, `pyrowave-metal-backend` / `pyrowave-sync-process`,
  `pyrowave-adreno-patch-shared`, `qt-steam-controller`. Full list: docs/backlog.md; parity: docs/PARITY.md.

## Needs the owner
1. **Hardware test — macOS DualSense haptics** with a real DualSense, over USB and Bluetooth
   (checklist: `mine/moonlight-qt` `tests/haptics/README.md`, macOS section).
2. **Live-host tests** against Vibeshine: Android PyroWave calibration, auto-reconnect, deep links;
   the Qt in-stream menu with a gamepad. Still untested too: Qt Linux Vulkan PyroWave, virtual
   display, Android Dolby passthrough, capture timing on canary hosts.
3. **Upstream-fix branches ready to submit** (docs/upstreamable.md; agents never open PRs):
   qt `upstream-fix/plvk-colorspace-hint-deadlock` (owner-verified), qt `upstream-fix/vt-metal-displaylink`,
   ios `upstream-fix/stats-drop-percent`, android `upstream-fix/true-uid`, android
   `upstream-fix/shortcut-trampoline-browsable`, ios `upstream-fix/ios-log-secrets`, pyrowave patches
   0002/0003 + Metal 0012 (all but the plvk one after your own verification). Not to submit: ios
   `upstream-fix/uiscene` (already upstream PRs #729/#719); qt pacer watchdog is parked.
4. **Decision — Qt PyroWave bitrate drift:** iOS and Android have a separate PyroWave bitrate; Qt
   instead widens the Video bitrate slider to 5–3000 Mbps while PyroWave is chosen. Align Qt
   (separate setting) or keep it?
5. Metal renderer HDR: SDR-like colours reported; needs a debug-mode HDR log to check.
6. Mac signing: Apple Developer ID ($99/yr; removes prompts, keeps permissions across updates) — optional.
7. Small doc decisions: Android `docs/STEAM_CONTROLLER.md` names a wrong settings section; Qt
   "Reconnect automatically" lives under UI Settings (could move to Advanced).

## How to continue
See docs/WORKFLOW.md — run the `moonlight-catchup` workflow for routine catch-up, or with
`request "…"` for new functionality. docs/backlog.md is the source of truth.
