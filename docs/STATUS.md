# Status (updated 2026-11-29 ~04:40 JST)

All three `alantian/*` forks have a pushed `integration` branch. Every merged feature was
reviewed by an independent agent and builds on Linux (`tools/build-qt.sh`,
`tools/build-android.sh`; common-c builds standalone and its ctest suite passes).
**Nothing has been run against a live host or on a device yet.**

## On `integration`
### moonlight-common-c (`ed4e0d9`)
- Real merge of Nonary/moonlight-common-c (PyroWave, DualSense haptics/speaker PCM, Steam
  Controller, capture timing). PyroWave's local format bits moved off upstream's new MPEG-2/H.263+
  values, and PyroWave is negotiated only when the host's RTSP DESCRIBE carries the PyroWave
  markers (see docs/forks-moonlight-common-c.md §6).
- Opt-in AC-3/E-AC-3 audio negotiation (`supportedAudioCodecs`, `LiGetNegotiatedAudioCodec`).
- Canary hardening: capture-timing tests built from Vibeshine canary's packetizer; FEC recovery
  fixed for hosts that cap packet size (`packetsize`); `MOONLIGHT_CAPTURE_TIMING=0` opt-out.

### moonlight-qt
- Vibeshine launch params: clientName, VRR request, virtual display/scale (gated), psmap,
  clientWarning toast, ArtVersion box-art cache.
- PyroWave decoder/renderer + UDP link calibration (Nonary), only offered when the host advertises it.
- DualSense waveform haptics + speaker PCM (Nonary); audio endpoint opened lazily.
- Host actions: sleep host, runtime bitrate hotkeys (Ctrl+Alt+Shift+Up/Down), host hardware
  metrics in the perf overlay, frame-limiter info.
- Remote Monitor / Remote Input tile UX.
- Nonary VRR frame pacer (off by default) and Video Super Resolution (qiin2333; D3D11 RTX/VPE,
  Linux Lanczos; off by default).
- Canary: runtime bitrate above 500 Mbps when the host allows, RTSP-400 pacing hint, extra-monitor tile.
- Auto-reconnect (qiin2333) with fresh input-encryption keys per attempt; `moonlight://stream`
  deep links (paired hosts only, with confirmation; no pair/quit links).

### moonlight-android
- Same Vibeshine launch params (virtual display/scale from Artemis, adapted).
- PyroWave via Moonlight X's Vulkan renderer + robustness follow-ups (partial decode, deadline,
  Vulkan 1.1, timestamp guard).
- Host actions (sleep, bitrate + stream menu on Back — can be disabled, hardware metrics).
- Dolby AC-3/E-AC-3 passthrough (off by default; probe before offering).
- Steam Controller 2026 USB/BLE (jlobue10; BLE driver off by default).
- Remote Monitor / Remote Input tile UX.
- Vendor low-latency decoder keys + AAudio output (both opt-in).
- HDR-capable display mode selection on Android 14+ (V+).
- Canary: runtime bitrate above 500 Mbps, RTSP-400 pacing hint, host-control messages.
- DualSense haptic PCM on the voice coils (USB; port of Delos), rumble de-duplication (Moonlight X).
- PyroWave follows a host-side resolution cap (Sunshine `max_stream_resolution`) — also on Qt.

## In flight / next
- The `moonlight-catchup` workflow was exercised end to end (dry run + implement run: 3 items
  triaged from new fork/upstream commits, implemented, reviewed, merged).
- Queue empty. Open (low priority): capture-timing client-side use (stats/pacing) once
  Vibeshine ships it on master; exposing which RTSP request failed (common-c) for a precise
  pacing-limit message. See docs/backlog.md.
- Vibeshine canary reviewed up to 55001b69a: nothing breaks our clients (docs §25). Note: our
  common-c auto-enables capture timing on canary hosts — covered by tests, untested live.

## Needs the owner
1. **Enable GitHub Actions on `alantian/moonlight-qt`** (Actions tab → "I understand my workflows,
   go ahead and enable them"). The API can't do this for forks. Once enabled, every push builds
   Windows/macOS/AppImage/Steam Link in CI — the only way we currently verify the Windows (D3D11)
   and macOS (Metal) code paths, which were never compiled here.
2. Live testing against your Vibeshine host: PyroWave (Qt Linux Vulkan path; Android Vulkan
   renderer), virtual display, haptics, Dolby passthrough (Android).
3. Decide whether `integration` should become the default branch on the GitHub forks.
4. Small doc decisions from the integration audit: Android `jni/pyrowave/VENDOR.txt` mentions
   scripts not in the repo; `docs/STEAM_CONTROLLER.md` names a wrong settings section; Qt
   "Reconnect automatically" lives under UI Settings (could move to Advanced).

## How to continue
See docs/WORKFLOW.md — run the `moonlight-catchup` workflow for routine catch-up, or with
`request "…"` for new functionality. docs/backlog.md is the source of truth.
