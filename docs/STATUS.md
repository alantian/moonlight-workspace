# Status (updated 2026-11-30)

All `alantian/*` forks have a pushed `vibe` branch (GitHub default). Every merged feature was
reviewed by an independent agent and builds (`tools/build-qt.sh`, `tools/build-android.sh`, iOS CI,
common-c ctest). Owner-verified on real hardware so far: Qt macOS PyroWave and the Vulkan deadlock
fix. **Most other features have not been run against a live host or on a device yet.**

## On `vibe`
### moonlight-common-c (`285ee2b1`)
- Nonary/moonlight-common-c merged: PyroWave (local format bits off MPEG-2/H.263+, negotiated only
  with the host's DESCRIBE markers), DualSense haptics/speaker PCM, Steam Controller, capture timing.
- Opt-in AC-3/E-AC-3 audio negotiation; canary hardening (capture-timing tests, FEC fix for
  host-capped `packetsize`, `MOONLIGHT_CAPTURE_TIMING=0`).
- Since `vibe.1`: fresher capture-clock bound (Nonary f0de13c), PyroWave v1 bitstream family accepted,
  shared host-capability test vectors, stock-codec bitrate when PyroWave isn't negotiated, one shared
  DESCRIBE decision used by all clients.

### moonlight-pyrowave (`805795f4`)
- Shared PyroWave client stack used as a submodule by Qt, Android, iOS: codec pinned to upstream
  pyrowave a32b05e (bitstream v1, corpus-gated) + forward-ported patches (incl. Delos 0101 and the
  Metal 0012 hang fix), shared hold-last-frame policy core, tests, Android ndk-build and Xcode glue,
  shared user guide (aligned codec labels).

### moonlight-qt (`f98d5a52` = `v6.2.0-vibe.6`)
- Vibeshine launch params (clientName, VRR request, virtual display/scale, psmap, clientWarning, ArtVersion cache).
- PyroWave (shared stack; Vulkan + native Metal on macOS), UDP link calibration, Hold Last Good Frame,
  packet-loss warning, host resolution cap, stock-codec fallback at the stock bitrate.
- DualSense waveform haptics + speaker PCM (Windows/Linux/macOS; macOS hardware test pending);
  controller rumble intensity + Haptic rumble feel (Delos).
- Host actions: sleep, runtime bitrate, hardware metrics, frame limiter, in-stream Resolution…/Frame
  Rate… (Vibeshine hosts); gamepad in-stream menu (Select+L1+R1+A).
- Remote Monitor / Remote Input tiles; VRR frame pacer and Video Super Resolution (both off by default).
- Auto-reconnect; `moonlight://stream` deep links (mobile rules); aligned setting/overlay labels
  (docs/glossary.md); capability self-test from the shared common-c vectors.
- Debug mode + redacted log export (MAC addresses too), QML self-test, `scripts/install-macos.sh`.

### moonlight-android (`e11ee201` = `v12.2-vibe.4`)
- Same Vibeshine launch params; PyroWave via the shared stack + Moonlight X Vulkan renderer, link
  calibration + wired-link/pace hints, Hold Last Good Frame, packet-loss warning, resolution cap,
  separate PyroWave bitrate, stock-codec fallback; Moonlight X GPU boost (opt-in) + decoder-stall recovery.
- Host actions; in-stream Back menu aligned with iOS/Qt, incl. Resolution…/Frame Rate….
- Qt/iOS host-capability rules (PyroWave detection, sleep, virtual display only when the driver is
  ready, launch warnings) with capability unit tests; aligned labels.
- Auto-reconnect, `moonlight://stream` links, real client uniqueid for non-GFE hosts (upstream-fix).
- Dolby AC-3/E-AC-3 passthrough, Steam Controller 2026, vendor low-latency keys + AAudio (all opt-in);
  HDR-capable display mode on Android 14+; DualSense haptic PCM + speaker audio (USB), rumble de-duplication.
- Remote Monitor / Remote Input tiles; frame limiter + glass-to-glass latency in the stats overlay;
  debug logging + redacted log export.

### moonlight-ios (`7dbd01c4` = `v9.0.2-vibe.5`, iPhone/iPad/Apple TV)
- Vibeshine launch params, host actions (edge-swipe / Play-Pause menu; Resolution…/Frame Rate… hidden
  on host-control sessions), runtime bitrate, auto-reconnect.
- PyroWave via the shared stack (native Metal), separate PyroWave bitrate, stock-codec fallback, Hold
  Last Good Frame, packet-loss warning; controller rumble intensity + Haptic rumble feel;
  `moonlight://stream` links; aligned labels; UIScene lifecycle fix (iOS/tvOS 27 SDK).
- Debug logging + redacted log export (share sheet); pairing PIN / launch secrets no longer logged
  (upstream-fix). See docs/ios-plan.md.

## Latest release
All three clients were tagged on 2026-11-30 at their current `vibe` tip (nothing merged since):
- moonlight-qt **`v6.2.0-vibe.6`** (`f98d5a52`): macOS DualSense haptics + speaker, hardened deep links,
  PyroWave stock-codec fallback, in-stream Resolution…/Frame Rate…, MAC redaction in log export,
  aligned labels, capability self-test.
- moonlight-android **`v12.2-vibe.4`** (`e11ee201`): aligned in-stream menu + Resolution…/Frame Rate…,
  separate PyroWave bitrate, stock-codec fallback, DualSense speaker (USB), GPU boost + decoder-stall
  recovery, debug log export, shared host-capability rules, aligned labels.
- moonlight-ios **`v9.0.2-vibe.5`** (`7dbd01c4`): debug log export, no secrets in logs, stock-codec
  fallback, aligned labels, Resolution…/Frame Rate… hidden on host-control sessions.
- moonlight-common-c `vibe.1` (5 merges since, all shipped inside the client tags above; a `vibe.2`
  tag is due).

## In flight / next
- **Resumed 2026-11-30 ~10:00 JST** on the Max subscription. State at 12:10 JST:
  - Released: Qt `v6.2.0-vibe.7`, Android `v12.2-vibe.5`, iOS `v9.0.2-vibe.6` (all of the morning's merges).
  - Merged since the tags (each reviewed, gates/CI green; not yet tagged): Qt `qt-cli-quit-hang`,
    `qt-plvk-novulkan-crash` (both upstream-fix), `qt-debug-heartbeat-received`, `qt-text-fixes`
    (+ upstream-fix/macos-key-names) → Qt vibe `eb0cf1004`; Android `and-pyrowave-probe`,
    `and-pyrowave-plane-alloc-failure` → `e50398768`; iOS `ios-text-fixes` → `4f3b204`.
  - e2e: full suite + nightly CI green (incl. qt-headless with hard checks).
  - In flight: `pyrowave-10bit-fallback-parity` (Qt+iOS keep 8-bit PyroWave with a message when the GPU
    can't decode 10-bit, as Android does).
  - `gamepad-rearrival-after-reconnect`: implemented, gates green (Qt build, Android build, iOS CI),
    pushed on `feat/gamepad-rearrival-after-reconnect` (Qt bf7125f5d, And d07b04444, iOS d80b94a);
    review round 1 (Qt/And merge, iOS fix-first) addressed; next: re-review iOS, then merge. Needs a live-host DualSense check after a reconnect.
  - Next todo (from reviews): `bitrate-slider-fine-control`, `qt-steam-controller-parity`,
    `ios-tvos-bitrate-flip-refine`, `deeplink-host-names`,
    `qt-ull-vrr-followup`; then the catch-up workflow (upstreams / Vibeshine / forks).
  - Next after that: e2e follow-up tests (capture-content, qt-headless, input-roundtrip, reconnect,
    real-use scenarios — backlog `e2e-*`), one agent each, on the harness in tools/e2e/ (docs/E2E.md).
- Top todo otherwise: `pyrowave-metal-backend` (Mac devbox), `ios-pyrowave-deadline`; full list docs/backlog.md.

## Needs the owner
0. **e2e on common-c pushes:** a token secret in alantian/moonlight-common-c with write access to the
   workspace repo enables the `repository_dispatch` trigger (docs/E2E.md "CI"); until then nightly only.
1. **Hardware tests:** macOS DualSense haptics + speaker with a real DualSense, over USB and Bluetooth
   (checklist: `mine/moonlight-qt` `tests/haptics/README.md`, macOS section); Android DualSense
   speaker audio over USB.
2. **Live-host tests** against Vibeshine: Android PyroWave calibration, auto-reconnect, deep links;
   the Qt in-stream menu with a gamepad; in-stream resolution/FPS change (Qt, Android, iOS). Still
   untested too: Qt Linux Vulkan PyroWave, virtual display, Android Dolby passthrough, capture timing
   on canary hosts.
3. **Upstream-fix branches ready to submit** (docs/upstreamable.md; agents never open PRs; all now
   merged into `vibe`): qt `upstream-fix/plvk-colorspace-hint-deadlock` (owner-verified), qt
   `upstream-fix/vt-metal-displaylink`, ios `upstream-fix/stats-drop-percent`, ios
   `upstream-fix/ios-log-secrets`, android `upstream-fix/true-uid`, android
   `upstream-fix/shortcut-trampoline-browsable`, pyrowave patches 0002/0003 + Metal 0012 (all but the
   plvk one after your own verification). Not to submit: ios `upstream-fix/uiscene` (already upstream
   PRs #729/#719); qt pacer watchdog is parked.
4. **Setting decisions** (docs/glossary.md, "Owner decisions"; nothing changed yet):
   1. Android virtual display: checkbox → three-way list like Qt/iOS (key migration)?
   2. Host display scale range: 50–200 in 25% steps everywhere (Android would clamp below 50)?
   3. PyroWave bitrate: Qt widens the video slider (5–3000 Mbps) instead of a separate
      `pyroWaveBitrate` like Android/iOS. Align Qt or keep it?
   4. PyroWave pace / calibration: Qt global "Packet speed" + wizard vs per-host calibration on mobile.
   5. Locations: virtual display, display scale and auto-reconnect all under Host Settings?
   6. One PyroWave overlay stat for all clients (suggest iOS's "frames with missing packets: n/m")?
   7. iOS-only "Bitrate" overlay line: add to Qt and Android, or drop?
   8. DualSense haptics default on (Qt + Android; capability-gated) — confirm the exception to
      "default off".
5. Metal renderer HDR: SDR-like colours reported; needs a debug-mode HDR log to check.
6. Mac signing: Apple Developer ID ($99/yr; removes prompts, keeps permissions across updates) — optional.
7. Small doc decision: Android `docs/STEAM_CONTROLLER.md` names a wrong settings section.

## How to continue
Agents run `tools/devbox.sh status` at session start and `tools/devbox.sh handoff` before stopping (AGENTS.md, "Devbox continuity"), so any devbox can pick up from here.
See docs/WORKFLOW.md — run the `moonlight-catchup` workflow for routine catch-up, or with
`request "…"` for new functionality. docs/backlog.md is the source of truth.
