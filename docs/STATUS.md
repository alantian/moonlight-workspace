# Status (updated 2026-11-29 ~03:30 JST)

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

### moonlight-qt
- Vibeshine launch params: clientName, VRR request, virtual display/scale (gated), psmap,
  clientWarning toast, ArtVersion box-art cache.
- PyroWave decoder/renderer + UDP link calibration (Nonary), only offered when the host advertises it.
- DualSense waveform haptics + speaker PCM (Nonary); audio endpoint opened lazily.
- Host actions: sleep host, runtime bitrate hotkeys (Ctrl+Alt+Shift+Up/Down), host hardware
  metrics in the perf overlay, frame-limiter info.
- Remote Monitor / Remote Input tile UX.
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

## In flight / next
- Qt VRR pacer (Nonary, 249 picks) — MERGED (off by default; Windows/macOS paths reviewed by reading only).
- Qt Video Super Resolution (qiin2333) — MERGED, default off. HDR10+ skipped (needs Foundation Sunshine dynamic metadata).
- Capture timing — waits for Vibeshine to ship it on master (currently canary only).

## Needs the owner
1. **Enable GitHub Actions on `alantian/moonlight-qt`** (Actions tab → "I understand my workflows,
   go ahead and enable them"). The API can't do this for forks. Once enabled, every push builds
   Windows/macOS/AppImage/Steam Link in CI — the only way we currently verify the Windows (D3D11)
   and macOS (Metal) code paths, which were never compiled here.
2. Live testing against your Vibeshine host: PyroWave (Qt Linux Vulkan path; Android Vulkan
   renderer), virtual display, haptics, Dolby passthrough (Android).
3. Decide whether `integration` should become the default branch on the GitHub forks.

## How to continue
See docs/WORKFLOW.md — run the `moonlight-catchup` workflow for routine catch-up, or with
`request "…"` for new functionality. docs/backlog.md is the source of truth.
