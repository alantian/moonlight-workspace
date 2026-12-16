# Client parity matrix

Feature × client matrix for the owner's Moonlight clients: `alantian/moonlight-qt` (Qt),
`alantian/moonlight-android` (Android), `alantian/moonlight-ios` (iOS + tvOS), all built on
`alantian/moonlight-common-c` (CC). This is the matrix the AGENTS.md rule *"Coherence across
clients"* refers to. When a feature lands in one client, the other clients get a backlog row or an
`n/a` with a reason here.

**Update this file on every merge into a `vibe` branch**, in the same change that updates
`docs/backlog.md`. Cells were verified against the code on each fork's `origin/vibe`, not just
copied from the backlog.

Snapshot: 2026-11-29. Qt vibe `8b8b9dd9`, Android vibe `0d3ecf70`, iOS vibe `6bca286`, CC vibe
`dd0bf6d`. All three clients pin CC `dd0bf6d`, so `cc-capture-clock-bound` is done everywhere.

Legend:
- ✅ done: vibe merge sha and/or backlog id
- 🚧 in progress: the `feat/` branch. The branches claimed this round have **no commits yet**
  (each tip == `origin/vibe`).
- ❌ gap: backlog id if a row exists, otherwise "no row". Proposed rows are listed under
  [Gaps worth closing](#gaps-worth-closing).
- n/a: not applicable, with a one-line reason
- ? unverified
- tvOS column: `=` means the same as iOS.

Merge shas used below: Qt `0891ba55` launch-params, `e8d6c8fd` host-actions, `f0b81c2d`
dualsense-haptics, `8025f33a` haptics-lazy-audio, `29c07372` pyrowave, `5583cb39` vrr-pacer,
`43b083d9` reconnect-deeplinks, `3271dcde` remote-session-ux, `094a14be` vsr, `5c978bac`
canary-client-items, `c01602dd` pyrowave-host-resolution-cap, `13629125` macos-pyrowave,
`6bd65cf8` debug-mode. Android `a6d01ce5` launch-params, `725535d0` host-actions, `50ac62a4`
pyrowave, `f27a616a` pyrowave-robustness, `f9903186` dolby, `313abe06` steam-controller, `c1cc062d`
xbox-early-rumble, `55899a05` latency-audio, `110a1bca` remote-session-ux, `7804b0eb` hdr-routing,
`9acc0abc` canary-client-items, `9ca69f60` dualsense-haptics-pcm, `b0889346` rumble-dedupe,
`30124086` pyrowave-host-resolution-cap, `25587765` android-ci. iOS `60aee15` vibe-base, `252895d`
uiscene, `6f330a1` launch-params, `e1a471b` pyrowave, `20ec846` host-actions, `08eabe7`
canary-client-items, `03b502a` pyrowave-udp-probe, `066baca` release-install.

---

## Vibeshine host features (by VS§ in docs/vibeshine-client-features.md)

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| VS§4 `clientVrrRequested` (VRR capture request) | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | n/a (no VRR output) | Off by default everywhere. Labels unified as "Request VRR from host" (iOS "…from Host") on 🚧 `feat/stats-overlay-glossary` (see docs/glossary.md). |
| VS§5 `virtualDisplay` + `scaleFactor` (gated on `VirtualDisplayCapable`) | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | = (Settings.bundle) | Label unified as "Use a virtual display on the host" (Qt "Automatic (host decides)"/Always/Never, iOS Automatic/Always/Never) and Android "Host display scale" on 🚧 `feat/stats-overlay-glossary`. Android: Automatic / Always / Never list in Host Settings (migrated from the checkbox) + per-launch menu, host display scale 50–300% list, on 🚧 `feat/and-owner-settings`; iOS also has a long-press menu, Qt does not. Range and tri-state: owner decisions in docs/glossary.md. iOS/tvOS host display scale 50–300% in 25% steps on 🚧 `feat/ios-owner-settings`. |
| VS§5 `clientName` (+ user override) | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | ✅ (no override field) | tvOS override not done (noted in ios-launch-params). |
| VS§6 `clientWarning`(+Message) toast | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | = | |
| VS§7 Remote Monitor / Input tiles (UUID `9a1c5a25-…`) | ✅ `3271dcde` | ✅ `110a1bca` | ✅ `20ec846` (e4fd9c1) | = | Android has no label strip over host art. `appuuid` is sent only for host-control `/launch` in all three clients. Normal launches still use `appid` only (ok per VS§22). |
| VS§25.6 Multiple Remote Monitor screens | ✅ `5c978bac` | n/a (one stream per app) | n/a (one stream per app) | n/a | All three show the host's `/launch` 409/403 message as-is (iOS through the stock `launchFailed:`). |
| VS§8 Runtime bitrate (`/bitrate` after `/api/abr/capabilities`) | ✅ `e8d6c8fd` (hotkeys) | ✅ `725535d0` (Back menu + hotkeys) | ✅ `20ec846` (edge-swipe sheet + hotkeys) | ✅ (Play/Pause sheet) | Ctrl+Alt+Shift+Up/Down on all. No client ABR loop anywhere. |
| VS§25.3 Runtime bitrate above 500 Mbps | ✅ `5c978bac` | ✅ `9acc0abc` | ✅ `20ec846` | = | Same rule: `max_bitrate_kbps` > 500000 or a probe applied above 500 Mbps raises the cap to 2 Gbps (= the stock-codec bitrate maximum, owner decision 10). |
| VS§9 Frame-limiter info (read-only) | ✅ `e8d6c8fd` | ✅ `e50cc324` | ✅ `20ec846` (b024a2d) | = | Same wording everywhere ("Host frame limiter: …" overlay, "Host Frame Limiter" details). |
| VS§25.9 Host OS from serverinfo `HostPlatform` (canary only, informational) | 🚧 `feat/host-platform-serverinfo` `630204c6` ("Host OS" in View Details) | 🚧 `feat/host-platform-serverinfo` `505f9fdc` ("Host OS" in View Details) | 🚧 `feat/host-platform-serverinfo` `bebf754` (long-press menu status) | = (same menu) | Rule HP-1 in docs/capability-spec.md, vectors on CC 🚧 `feat/host-platform-serverinfo` `b0bebf6`. Same accessor (`hostPlatform`, lowercase or unknown) and wording on all three. Host-specific key sets (benjweaver/moonlight-ios 472d9891) not taken: separate triage. |
| VS§10 Sleep host (`/power-actions/v1`) | ✅ `e8d6c8fd` | ✅ `725535d0` | ✅ `20ec846` | = | "Sleep Host" on all three on 🚧 `feat/stats-overlay-glossary` (was "Sleep host" / "Sleep PC"). |
| VS§11 Hardware metrics overlay | ✅ `e8d6c8fd` | ✅ `725535d0` | ✅ `20ec846` | = | Same polling rule (≥max(2 s, interval_ms); stop on 403/409; back off on 503). |
| VS§12 DualSense waveform haptics (PCM `0x5601`) | ✅ `f0b81c2d`, lazy open `8025f33a`, default off on 🚧 `feat/qt-owner-settings`; macOS `f2615062` (CoreAudio USB, IOHID BT; hardware test pending) | ✅ `9ca69f60` (USB, 4-ch audio), default off on 🚧 `feat/and-owner-settings` | ❌ ios-dualsense-haptics (spike) | ❌ same | Lazy open + FIFO like Qt UsbPlayback on Android since `afcbeb87`. |
| VS§13 DualSense speaker PCM (`0x5602`) | ✅ `f0b81c2d` (Win/Linux), macOS `f2615062` | ✅ `afcbeb87` (USB ch 1-2, PS-typed haptics owner only; hardware test pending) | ❌ ios-dualsense-haptics | ❌ same | |
| VS§14 `psmap` PlayStation hint | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | = | |
| VS§15 Steam Controller 2026 (`LI_CTYPE_STEAM` caps, `0x5504/0x5505`) | 🚧 `feat/qt-steam-controller` `48c8a7ed` (Nonary e6cd0ce7; USB + puck + BLE via SDL hidapi, one opt-in switch, default off) | ✅ `313abe06` (USB + opt-in BLE) | ❌ ios-steam-controller (spike, BLE only) | ❌ same | CC API `LiStartConnectionWithSteamController` is on vibe. No host detect: caps ride the arrival event, stock hosts see a generic pad; attributes packet is Sunshine-only in CC. Same option wording on Qt and Android; Android-only: BLE rumble method, haptic self-test. |
| Steam Controller BLE trackpad pacing ("Even out Bluetooth trackpad motion", jlobue10) | ❌ qt-steam-pad-smoothing (SDL hidapi BLE: measure cadence first) | 🚧 `feat/and-steam-pad-smoothing` `5eec62f01` (BLE only, default off) | ❌ comes with ios-steam-controller (BLE only; reuse the planner) | ❌ same | Client-side timing only, no new wire messages; USB/puck untouched. Default off everywhere (the fork defaults on). |
| VS§16 AC-3 / E-AC-3 audio | n/a (SDL audio has no bitstream passthrough; decoding to PCM gains nothing over Opus) | ✅ `f9903186` (passthrough, opt-in, API 29+) | ❌ ios-dolby-audio (likely reject) | ❌ ios-dolby-audio | CC opt-in `supportedAudioCodecs` (`a52c49c`). Client-selected Dolby bitrate (canary `d6c7144b8`): 🚧 `feat/cc-dolby-audio-quality`, Android "High-quality Dolby audio" (off); Qt/iOS n/a (no Dolby path). |
| VS§17 Capture-timing metadata (CC negotiation) | ✅ (CC `dd0bf6d`) | ✅ (CC `dd0bf6d`) | ✅ (CC `dd0bf6d`) | = | Canary-only on the host. Opt-out `MOONLIGHT_CAPTURE_TIMING=0`. |
| VS§17 Capture→display latency stat | ✅ (`pacer/capturelatency`, plvk) | ✅ `805ed66b` (iOS label, "to display submit") | ✅ `08eabe7` | = | Matched / conservative latency: 🚧 qt-nonary-calib-latency, 🚧 ios-calib-latency-fixes. |
| VS§25.4 RTSP 400 "pacing limit" hint | ✅ `5c978bac` | ✅ `9acc0abc` | ✅ `08eabe7` | = | Heuristic: any RTSP 400 on a non-GFE host. A CC `LiGetLastRtspFailure()` to narrow it to ANNOUNCE is not done. |
| RTSP 503 launch error (Nonary/moonlight-qt@8e6638d7) | ✅ `da2c29f1` | ✅ `e35228ea` | ✅ `13605de` | = | Handshake 503 → "The host could not start the stream (RTSP 503). Check the host's streaming logs for the cause."; no port test. Passive; stock hosts never send 503. |
| VS§20 `ArtVersion` box-art cache key | ✅ `0891ba55` | ✅ `a6d01ce5` | ✅ `6f330a1` | = | |
| VS§18/19/21 FEC-status pacing, `gcpersist`, input geometry | ✅ stock | ✅ stock | ✅ stock | = | No client work. |
| Client mic / clipboard | n/a | n/a | n/a | n/a | Rejected: Vibeshine has neither (mic-passthrough, ios-mic-clipboard). |

## PyroWave

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| Decoder + renderer | ✅ `29c07372` (D3D11, plvk) + macOS MoltenVK/Metal `13629125` | ✅ `50ac62a4` (Vulkan, MLX) | ✅ `e1a471b` (MoltenVK, CPU readback, iPhone/iPad) | ✅ `e1a471b` (aixile origin) | All accept the v1 bitstream family (host 186f0393; common-c `LiIsPyroWaveBitstreamCompatible`, CC `b320648`; Qt `b0bf84af`, iOS `d2ef1b4`, And `76689377`). |
| Offered only on unambiguous advertisement (§0 collision rule) | ✅ | ✅ | ✅ (89f20b4) | = | CC `LiIsHostPyroWaveCapable`, `SCM_MASK_PYROWAVE_UNAMBIGUOUS`. |
| Native Metal decode (no MoltenVK / readback) | 🚧 qt-macos-andyg | n/a | 🚧 ios-metal-pyrowave | 🚧 ios-metal-pyrowave | Should share one design (AGENTS.md). |
| HDR10 (10-bit) | ✅ | ✅ (`VIDEO_FORMAT_PYROWAVE_10BIT`) | ✅ native Metal (A12+; MoltenVK fallback stays 8-bit 4:2:0) | = | |
| 10-bit PyroWave gated on device support | 🚧 `feat/pyrowave-10bit-fallback-parity` 4443b494e: launch-time test decoder (session.cpp `pyroWaveDecodable()`) on the front format (`_HDR10`/`_HDR10_444` with HDR on; D3D11 R16_UNORM interop / plvk / Metal `sixteenBit`); if 10-bit fails, retries 8-bit PyroWave with the same chroma, drops all 10-bit formats (SDR; lock-in PW|H264 or PW_444|H264_444; HDR / virtual-display HDR warnings skipped) + warning "This PC's GPU driver can't decode 10-bit PyroWave, so PyroWave streams will be SDR."; if 8-bit fails too, all PyroWave dropped ("This PC's GPU driver can't decode PyroWave…", stock codec + bitrate) | ✅ one probe (8-bit 4:2:0, 8-bit 4:4:4, 10-bit 4:2:0 decoders + R16_UNORM sampled & attachment/storage check); `_10BIT`/`_10BIT_444` offered only if it passes, else 8-bit PyroWave (SDR) + toast "This device can't decode 10-bit PyroWave, so PyroWave streams will be SDR." | 🚧 `feat/pyrowave-10bit-fallback-parity` 9135bdf: native Metal `PyroWaveMetalDecoder.mm` `outputFormatUsable(mtl, chroma444, tenBit)` sets `_HDR10`/`_HDR10_444` in `supportedVideoFormats`; MoltenVK fallback 8-bit 4:2:0 only. StreamManager.m falls back to 8-bit + launch warning (only when no 10-bit PyroWave format decodes) "This device can't decode 10-bit PyroWave, so PyroWave streams will be SDR." (not on reconnect) | = | Aligned once feat/pyrowave-10bit-fallback-parity merges (Qt says "This PC's GPU driver" like its other PyroWave warning). |
| 4:4:4 | ✅ | ✅ Vulkan renderer ("YUV 4:4:4 (PyroWave)", off by default; device probe, falls back to 4:2:0) | ✅ native Metal ("YUV 4:4:4 (PyroWave)") | = | |
| Partial / lost-packet frames | ✅ (Nonary) | ✅ `f27a616a` | ✅ (PyroWaveRenderer `BUFFER_TYPE_LOST`) | = | |
| Skip empty 4:4:4 detail bands (compute decode fast path; Nonary 0d3d22ea + 5ffc1f4a) | 🚧 pyrowave-skip-empty-detail-bands (moonlight-pyrowave codec patch 0021); arrives with the submodule bump (Vulkan compute: plvk, D3D11 interop, macOS MoltenVK) | 🚧 same, with the bump (Vulkan renderer) | 🚧 same, with the bump (MoltenVK fallback only) | = iOS | Decoder-internal, no setting, output bit-identical. Fragment path and the native Metal decoder (Qt macOS, iOS) don't have it: upstream's Metal port is untouched; revisit with ios-metal-pyrowave if 4:4:4 decode time matters there. |
| Late-frame reassembly deadline (`LiSetVideoReassemblyDeadlineCallback`) | ✅ (session.cpp, VRR pacer) | ✅ `f27a616a` | ❌ ios-pyrowave-deadline (todo) | ❌ ios-pyrowave-deadline (todo) | |
| Partial-frame grace (nearly complete frame gets 200 us more at its on-time deadline; common-c `LiSetPartialFrameGrace`, MLX 330e8031) | 🚧 automatic with the common-c bump (deadline callback already installed) | 🚧 same (active unless "PyroWave late frames" is Off, i.e. no callback) | ❌ needs ios-pyrowave-deadline first | ❌ same | 🚧 `feat/cc-pyrowave-partial-grace` (CC). No setting, no wire change; default 200 us / 97%, off with `LiSetPartialFrameGrace(0, …)`. |
| Vulkan 1.1 devices | n/a | ✅ `f27a616a` (Port 0268990f) | n/a (MoltenVK) | n/a | |
| UDP link calibration (VS§3) + `pyrowavePaceMbps` | ✅ `29c07372` | ✅ `4cc10fb2` | ✅ `03b502a` | = | Android follows iOS (per-host pace, same strings; "your PyroWave bitrate" (separate setting since `23625791`)). iOS/tvOS on 🚧 `feat/ios-owner-settings`: measures at the one bitrate setting while PyroWave is chosen, else at 200 Mbps (as Android). Qt drift: global editable pace + calibrate from Settings, link hint also for remote streams. |
| Bitrate = total wire budget; automatic default = image target converted to wire rate (Vibeshine canary `32a76865b`) | 🚧 `feat/pyrowave-auto-bitrate-clients` 5aaa44bbc: cherry-pick of Nonary 8a33aefd + Adapt; automatic bitrate (`autoAdjustBitrate`) = `defaultWireKbps()` ≥ 200 Mbps in Settings ("Use Default"), on reload and in the CLI; at launch recomputed for the host's `PyroWaveCriticalFecPercentage`/`PyroWaveMinParityShards` (0..255, else defaults), the routed packet size (1024 if unknown) and the host resolution cap; a bitrate set by hand / `--bitrate` / calibration is kept; calibration uses `wireKbps()`/`pyroWaveRecommendedImageKbps()`; PyroWave help text "Total stream bandwidth, including error correction, packet headers, audio and control…" | 🚧 same branch 78b7c4141: choosing PyroWave raises the Video bitrate to at least `defaultWireKbps()` (≥ 200 Mbps; resolution, FPS, YUV 4:4:4 (PyroWave), HDR; JNI into the shared core); no automatic flag / launch recompute (bitrate stays the user's); calibrator unchanged (link only, already wire budget) | 🚧 same branch a304e6b: iPhone/iPad codec change raises to at least `defaultWireKbps()` (≥ 200 Mbps) via `PyroWaveDefaultWireKbps()`; no launch recompute | 🚧 same branch: codec-change rule raises to the Bitrate list entry at or above the default (1080p60 300, 4K60 400 Mbps) | Client-side arithmetic only; nothing sent to the host. Vibeshine master and canary both advertise `PyroWaveWireBudgetVersion=1` and budget the bitrate as wire rate (canary reserves less parity for small frames; at these defaults master still gives the encoder ≥ the image target). Defaults 1080p60 285, 1440p60 360, 4K60 365 Mbps. Drift: only Qt has an automatic-bitrate flag and the launch-time host/route fine-tuning (And/iOS have no such flag). Choosing PyroWave raises a hand-set bitrate to at least the PyroWave default on every client (Qt aligned in review, 0fd0e8bfa; before: Qt only to 200 Mbps). |
| Host resolution cap (`max_stream_resolution`) | ✅ `c01602dd` | ✅ `30124086` | ❌ no row (`pyrowaveframing.cpp` still rejects "differs from the stream") | ❌ same | Black screen on capped hosts. |
| LZ4 compression (`pyrowaveCompression`) | ✅ (only if `PyroWaveCompressionVersion`) | ❌ no row | ❌ no row | ❌ | Watch item: no host advertises it (Vibeshine doesn't). |
| Robustness follow-ups (MLX 627ce0cf, 5dc2aaa4, 8a55d50d, 0268990f) | n/a | ✅ already in `f27a616a`; 🚧 and-pyrowave-followups duplicates it | n/a | n/a | See the report below. |
| "PyroWave GPU boost" (GPU keep-busy between decodes; off by default) | n/a (desktop GPUs; no clock-down measured) | 🚧 and-mlx-pyrowave-2 (MLX cb655787+9f9cb121; keep-busy device at low global priority) | n/a for now (MoltenVK/Metal; no clock-down measured on Apple GPUs; revisit with ios-metal-pyrowave if decode times swing) | n/a | Android-only setting `checkbox_pyrowave_gpu_boost`; `debug.moonlight.gpu_keep_busy` overrides it. |
| PyroWave late-frames levels | n/a (fixed deadline in session.cpp, no setting) | ✅ Off/Sharper/Balanced/Smoother (MLX 54b14194 3-level cut **skipped**, see backlog and-mlx-pyrowave-2) | ❌ no deadline (ios-pyrowave-deadline) | ❌ | Kept as is: MLX's simplification assumes its newer pacer and min-percent knobs, which this tree doesn't have. |

## Video / rendering

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| Launch warnings kept visible until connected (Nonary `296a8e14`) | 🚧 `feat/qt-launch-warnings-until-connected` `1e488977d`: StreamSegue warning card no longer cleared when the connection attempt begins; stays until `connectionStarted` or the segue is popped; later warnings (incl. ones added during `Session::start()`) appended (`app/gui/LaunchWarnings.js`) | n/a (launch warnings are timed `Toast.LENGTH_LONG` toasts in Game.java, never cleared at connect) | n/a (warnings shown as a 10 s toast after the connection is established, StreamFrameViewController `showLaunchWarnings`) | n/a (as iOS) | UI only; no setting. |
| Client VRR frame pacer (Nonary) | ✅ `5583cb39` (off by default); Ultra Low Latency VRR follow-up (custom FPS kept, 116-on-120 recommendation, macOS external-display Metal qualification, launch warnings) `917f131c` | n/a (no app-driven VRR swapchain; MLX pacer only for PyroWave) | n/a (OS-managed ProMotion) | n/a | |
| Video Super Resolution / upscaling | ✅ `094a14be` (RTX VSR / Intel VPE, Linux Lanczos) | n/a (MediaCodec → SurfaceView, no hook for an upscaler) | ❌ no row (MetalFX possible) | ❌ | Optional. |
| Frame rate / display refresh mismatch hint (judder) | ❌ qt-fps-refresh-mismatch-hint (custom FPS + 144/165 Hz monitors make it useful) | 🚧 `feat/and-fps-refresh-mismatch-hint` (MLX f02c70dd, FpsListPreference/UiHelper parts; title "Video frame rate (display is 90Hz)" only when no display mode the stream could switch to fits: current resolution up to 60 FPS, any resolution above, as Game.prepareDisplayForRendering) | n/a (only 30/60/120 offered, 120 only on >62 Hz screens; Apple screens run 60 or ProMotion 120, all fit) | n/a (Match Frame Rate is the system's) | Settings hint only, host-independent. Fit = one rate a whole multiple of the other within 1%. |
| Match the display's resolution / refresh rate at launch (idea qiin2333/moonlight-qt bea71e76) | 🚧 `feat/qt-follow-display-mode` 0dc4bdb99: "Match the display's resolution" `followdisplayres` / "Match the display's refresh rate" `followdisplayfps`, both off; read at launch from the screen the stream opens on (native res, below the notch on notched Macs unless exclusive Fullscreen; refresh rounded); saved mode is the fallback (unreadable, over decoder max); automatic default bitrate follows; `--resolution`/`--fps` win | n/a (one built-in display whose native mode is already in the resolution list; the display does not change between launches) | n/a (same; external-display streaming is not a supported mode) | n/a (the TV mode is the system's: Match Content) | Client-only; the host sees an ordinary resolution/fps request. |
| 120 Hz display output (switch the TV/display to a 120 Hz mode for 120 FPS) | n/a (the OS/desktop sets the monitor mode; Qt already streams at the monitor rate) | n/a (Android picks display modes through its own path, and-hdr-routing / Game.prepareDisplayForRendering) | n/a (iPhone/iPad screens: 60 Hz or ProMotion 120, no external mode switch needed) | 🚧 `feat/ios-tvos-120hz` ios-tvos-120hz (lajoerkk/moonlight-120hz `1f45b877`; "120 Hz HDMI Output", off by default; 1080p/1440p only; private CADisplay API isolated in TvHdmiModeSwitcher.m) | Client display-mode change only; the host just sees a 120 FPS request. Without a 120 Hz mode or the private class: stock clamp. |
| Separate bitrate on metered networks (idea qiin2333/moonlight-vplus@1d271029) | n/a (desktop; no portable metered-network signal in Qt, PCs stream on LAN) | ✅ (and-metered-bitrate; VPN over unmetered Wi-Fi/Ethernet counts as unmetered: 🚧 `feat/and-metered-vpn-wifi`): "Separate bitrate on metered networks" + "Metered network bitrate" (Basic Settings, below Video bitrate; 0.5–2000 Mbps stock notches, default 5 Mbps); chosen once at stream start from `isActiveNetworkMetered()`, kept for reconnects; toast "Your active network connection is metered: streaming at the Metered network bitrate (N)." | ❌ ios-metered-bitrate (cellular) | n/a (no cellular) | Off by default, client-side only (nothing new sent to the host). PyroWave keeps the Video bitrate; a PyroWave-chosen launch falling back to a stock codec uses the metered bitrate. |
| HDR-capable display-mode selection | n/a (OS setting) | ✅ `7804b0eb` (Android 14+) | n/a | n/a | |
| Vendor low-latency decoder keys / ULL | n/a | ✅ `55899a05` (opt-in) | n/a | n/a | MediaCodec-specific. |
| Decoder-stall recovery (silent drops → IDR; no output → IDR, flush, restart) | n/a (FFmpeg path already requests an IDR on decode failures, ffmpeg.cpp) | 🚧 and-mlx-pyrowave-2 (MLX 87baed52) | n/a (VideoDecoderRenderer.m already requests an IDR on decode errors) | n/a | MediaCodec-specific (c2.google.av1.decoder freeze). Not used for PyroWave (Vulkan decoder). |
| macOS EDR + Metal pacing (andygrundman) | 🚧 qt-macos-andyg | n/a | ❌ ios-metal-renderer | ❌ ios-metal-renderer | |
| Simplified latency / pacing HUD (Nonary) | 🚧 qt-nonary-ux | — | — | — | Follow-ups after it lands (see below). |
| Stats overlay: drops shown as % bug | n/a | n/a | 🚧 ios-stats-fix | = | iOS-only upstream bug (StreamManager.m). |
| Vulkan render-thread deadlock fix | ✅ `27964864` (upstream-fix/plvk-colorspace-hint-deadlock) | n/a | n/a | n/a | plvk is Qt-only. |
| VTMetalRenderer display-link leak fix | ✅ `6f425c8c` (upstream-fix/vt-metal-displaylink) | n/a | n/a | n/a | macOS Qt-only. |

## Audio

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| AC-3 / E-AC-3 | see VS§16 | | | | |
| AAudio low-latency output | n/a | ✅ `55899a05` (opt-in) | n/a | n/a | Android API. |
| Spatial / multichannel audio | 🚧 qt-macos-andyg (CoreAudio, macOS) | n/a (OS Spatializer handles multichannel AudioTrack) | ❌ ios-spatial-audio | ❌ ios-spatial-audio | |
| Adaptive audio jitter buffer (refill after Wi-Fi delivery gaps; PR alantian/moonlight-ios#1 by Aixile) | 🚧 `feat/qt-audio-jitter-buffer` (qt-audio-jitter-buffer): opt-in "Adaptive audio buffer" (Audio Settings, `adaptiveaudiobuffer`, off), SDL renderer on all platforms (not the macOS spatial CoreAudio renderer / Steam Link SLAudio); Qt had the same failure (30 ms pending rule in sdlaud.cpp drops 13 of 20 burst packets, unit-test simulation); e2e `qt-audio-burst` | 🚧 `feat/and-audio-jitter-buffer` (and-audio-jitter-buffer): opt-in "Adaptive audio buffer" (Audio Settings, `checkbox_adaptive_audio_buffer`, off), AudioTrack (Java queue + writer thread feeding the unchanged small track) and AAudio (native ring = queue, callback plays silence while paused); not Dolby passthrough. Android had the same failure (simulation of stock rules, 100 ms gap + burst: AudioTrack 40 ms pending rule drops ~12 of 20 burst packets, AAudio 30 ms ring overflow drops ~14) | 🚧 `feat/ios-ipad-audio-jitter-buffer` (iPad idiom only, incl. "Designed for iPad" on Mac; iPhone unchanged) | n/a for now (PR gates on iPad; Apple TV path unchanged) | Prime 20 ms; queue empty + packet >= 30 ms late → pause, refill to min(gap,120)+60 ms (max 180, grow-only per stream); 220 ms cap, excess packets dropped; stock 30 ms pending-audio cutoff and SDL backpressure bypassed. Same constants on all clients. |

## Input / controllers

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| DualSense haptics / speaker PCM | see VS§12/13 | | | | |
| Steam Controller 2026 | see VS§15 | | | | |
| Rumble intensity + "Haptic" feel | ✅ `2e2c6ab0` | ✅ `33e167b8` | ✅ `49dce4a` | ✅ `49dce4a` (Settings.bundle) | Default = stock. Qt help says "Does not change native DualSense haptics" (no device-vibration fallback). |
| Haptic feel: rumble on USB DualSense voice coils (80/160 Hz synthesis) | ❌ not planned yet (could reuse the PCM haptics UsbPlayback path; wired DualSense, Haptic feel) | ✅ ec364b80 (DELOS 7367a765 + 44b98b30, Port; same 4-ch track as VS§12) | ❌ (no USB audio route to the coils; see ios-dualsense-haptics) | n/a | Client-only, under the existing Haptic feel (default Original), one USB DualSense with 4-ch output; first DualSense to arrive owns the coils, others keep motors. Native 0x5601 PCM wins for the rest of the stream. Untested on hardware. |
| Rumble only on strength change | n/a (SDL; the bug is in Android's vibrator binder) | ✅ `b0889346` | n/a | n/a | |
| DualSense on Android 11 hid-generic with the hid-playstation key layout (buttons/sticks/triggers remapped) | n/a (SDL reads the HID reports itself, no Android key layout) | 🚧 `feat/and-dualsense-hidgeneric` `92ee3c3b` (MatteoGisondi 87c3f103) | n/a (GameController framework) | n/a | Automatic device quirk, Android < 12, 054c:0ce6 only; no setting. Upstream fix: `upstream-fix/dualsense-hid-generic`. |
| Xbox USB rumble before first input | n/a | ✅ `c1cc062d` | n/a | n/a | Android's own USB driver. |
| Joy-Con pair rumble (both halves get the stronger motor) | n/a (SDL combines Joy-Cons into one pad and maps its rumble itself) | ✅ e803b3bf (DELOS 2edc3f39 + ea6f8010; L+R halves sharing a controller number, joycond 057e:2008) | n/a (GameController combines Joy-Cons; system maps the haptics) | n/a | Client-side only, any host. Nintendo 057e:2006/2007/2008 only; other pads unchanged. Upstream fix for 2008: `upstream-fix/joycon-combined-rumble`. |
| Middle click on mice that report it only as an action button (ACTION_BUTTON_PRESS, no button-state bit) | n/a (SDL delivers button events directly) | 🚧 `feat/and-middle-click-action-button` (Axixi2233 d04d6a79, Port; upstream-ready on `upstream-fix/middle-click-action-button`) | n/a (GCMouse/UIKit report the middle button directly) | n/a | Client-local; standard middle-button packets. Held fallback is released on focus loss / input ungrab. |
| Gamepad dropout grace (a pad that goes stays on the host 5 s, neutral; same device back = no unplug) | 🚧 `feat/qt-gamepad-dropout-grace` 60362282d (bobbe3636 551811c6 + adapt: GUID+serial match, motion rates restored, Steam Controller slots, reconnect) | ❌ and-gamepad-dropout-grace | ❌ ios-gamepad-dropout-grace | ❌ same row | Automatic, no setting; multi-controller mode only (with "Force gamepad #1 always connected" / single-controller the host pad never unplugs anyway). Client-side timing of the stock removal packet; any host. |
| Gamepad axis batching keeps the order with buttons (a later report's sticks no longer go out before an earlier button) | 🚧 `feat/qt-gamepad-axis-fold-order` ea287b39d (anyosag/LuzLunar 94618de6 + 8c0a2db9 fold part; upstream-ready on `upstream-fix/gamepad-axis-fold-order` 57ec593e3) | n/a (each MotionEvent/KeyEvent is sent as it arrives, no queue peeking) | n/a (GameController handlers send the full state per change) | n/a | Automatic, client-local, any host; no setting. |
| Native touch passthrough | ✅ stock | ✅ stock | 🚧 ios-native-touch-pencil | n/a | iOS stock sends pen events only. |
| Apple Pencil | n/a | n/a | ✅ stock; improvements 🚧 ios-native-touch-pencil | n/a | |
| Native pen input with pressure/tilt/eraser/side buttons/hover ("Treat stylus as pen") | 🚧 `feat/qt-windows-pen-input` ad64480dc (bobbe3636 321ec79d + 027fa1c9 picks, Ports of c6ed6b52/e67c9526/7c728baf parts, Adapt: opt-in, Windows only; macOS/Linux n/a: SDL2 gives no pen data there, the stock touch path stays) | n/a (stock upstream stylus support: MotionEvent pen with pressure/tilt/buttons, always on) | ✅ stock Pencil pen events + "Treat Pencil as Pen" (ios-native-touch-pencil) | n/a (no pen) | Pen events only when the host advertises `LI_FF_PEN_TOUCH_EVENTS`; otherwise mouse as before (GFE, old Sunshine). Default differs: Qt off (new behaviour, opt-in), iOS on (stock iOS already sent Pencil as pen). |
| Touchscreen edge / three-finger swipes reach the host while streaming fullscreen (Nonary `c8a392e5`) | 🚧 `feat/qt-windows-touch-edge-gestures` (Windows only: `PKEY_EdgeGesture_DisableTouchWhenFullscreen` set on the stream window in `SdlInputHandler::setWindow`; Linux/macOS n/a: no shell edge gestures taken from a fullscreen SDL window) | n/a (stock immersive-sticky mode: an edge swipe only shows the system bars transiently and the touch still reaches the stream) | n/a (stock `preferredScreenEdgesDeferringSystemGestures` already defers the screen-edge gestures) | n/a (no touchscreen) | Automatic, no setting; client-only, any host. Per-window property, nothing persists; windowed streams keep the shell gestures. |
| Edit keys Undo/Cut/Copy/Paste | ❌ editing-keycodes-undo-cut-copy-paste | ❌ same | no row | no row | Blocked: needs a positive host signal. |
| Touch stream menu / two-finger click / momentum scroll | n/a | n/a | ❌ ios-stream-menu-touch | n/a | |
| Special-keys panel | n/a (physical keyboard) | ❌ and-special-keys-panel (optional) | ? | n/a | |

## Session / UX

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| Auto-reconnect after transport failure | ✅ `43b083d9` (default on; moved to Host Settings on 🚧 `feat/qt-owner-settings`) | ✅ `75146140` (default on) | ✅ ios-reconnect (moved into Vibeshine Host Options on 🚧 `feat/ios-owner-settings`) | ✅ (same group on 🚧 `feat/ios-owner-settings`) | Qt: fresh RI key per attempt, bitrate state reset `0593f902`. iOS/tvOS also resume after backgrounding, within 60 s (🚧 `feat/ios-text-fixes`); Android ends the stream when backgrounded (stock, PiP keeps it running); Qt n/a. |
| Cancel a running reconnect | 🚧 `feat/qt-reconnect-cancel-keys` d3d067169 (qiin2333 5ff5cd17 + adapt): Esc, controller B/Select (also the Start+Select+L1+R1 quit combo), window close, Ctrl+Alt+Shift+Q (disconnect) leave the stream without an error and without quitting the host app; Ctrl+Alt+Shift+E also exits Moonlight; pending /resume HTTP requests end within ~25 ms (`ReconnectBudget`) | ✅ already: Back / controller B in the reconnect dialog (`cancelReconnect()`) | ✅ already: Cancel button on the reconnect status | ✅ same code | n/a for mobile shortcuts (no Ctrl+Alt+Shift combos). Same outcome everywhere: cancel = leave the stream, no error dialog, host app kept running. Client-only. |
| Game exit on the host isn't an error (-1 → /serverinfo currentgame) | 🚧 `feat/vibeshine-game-exit-disconnect` 8042139e1 | 🚧 same branch 14495e800 | 🚧 same branch 2570672 | 🚧 same (shared code) | FoggyBytes/StreamLight@91fe370d. On -1 (control stream dropped without the termination message — Vibeshine's termination + ENet disconnect in one service round), before reconnecting or showing the error, ask /serverinfo: authenticated (PairStatus 1) and no running game (currentgame 0 or not busy) → normal game exit (no reconnect, no error); a running game is asked again 1 s later; no answer / unauthenticated / running game → unchanged. Any host, no setting. Qt e2e `qt-game-exit`. Same log lines ("Connection dropped (-1)…") on all three. |
| Controllers re-announced after a reconnect / in-stream settings change | 🚧 `feat/gamepad-rearrival-after-reconnect` bf7125f5d: `reannounceControllers()` in `tryReconnect` success path before the Steam slots (all slots reset first: buttons released + live sticks; then arrival, state, battery; rumble stopped, motion off until the host asks; old-session motion/LED/trigger requests dropped, new-session ones during the loop replayed) | 🚧 same branch d07b04444: `resendControllerArrivals()` existed (c9181682); state now held back from `connectionLost()` until the arrivals are re-sent, then current state (incl. a held on-screen controller) + battery (also driver-fed pads) | 🚧 same branch d80b94a: arrivals were already re-sent (`connectionLost`/`connectionEstablished`); now no arrival until the new session is up (`_arrivalsPending`, under `_controllerStreamLock`), then current-state replay; rumble stopped once the old stream has stopped | 🚧 same code | Same order on all clients: stop rumble, arrival before any state, then current state. Stock-compatible (arrival is a stock packet; Sunshine builds that retain pads across /resume just rebind). Not upstreamable: upstream clients have no reconnect. |
| `moonlight://stream?host=&app=` deep links | ✅ `43b083d9` | ✅ `ba48c7c6` | ✅ `661a43a` | ✅ `661a43a` | Mobile: confirmation shows resolved names, refused during a stream, host controls excluded, UUID→name→address, ambiguous matches refused. Qt follows the same rules since `5416bbb5` (cross-process stream lock). Host rule identical everywhere (no spaces; use UUID/address); widened to any paired PC name (1-64 chars, spaces/non-ASCII, no control/formatting chars or `/ \ ? # @`) on `feat/deeplink-host-names` (Qt `49077664`, And `0d189f66`, iOS `9f5f1e1`; also rejects control/formatting chars, NFC name match), not merged yet. One known difference (XCTest on 🚧 `feat/ios-xctest`): a host starting with U+FEFF (`%EF%BB%BF…`) is rejected by Qt/Android, while iOS Foundation drops the leading BOM while decoding and matches the plain name; a BOM inside the name is rejected everywhere. |
| In-stream menu (bitrate, disconnect) | ✅ `0fc616f4` (Select+L1+R1+A; also on stock hosts with stock items only, + Quit App and Exit) | ✅ `725535d0` + `2ae64a3d` (Back; same items/presets as iOS/Qt + Toggle keyboard) | ✅ `20ec846` (edge swipe) | ✅ (Play/Pause) | Qt/iOS: Increase/Decrease/Set Bitrate…, presets 5–1000 capped at host max (5–2000 on Qt/And/iOS on 🚧 `feat/bitrate-uncapped`), opens on Cancel (Qt). |
| Tip that the exit gesture opens the stream menu (once the host confirms runtime bitrate) | n/a (the menu has its own key combo; the exit combo in the start tip always disconnects) | n/a (no stream-start tip; Back behaviour is the *Back opens the stream menu* setting) | 🚧 `feat/ios-text-fixes` (edge swipe) | 🚧 `feat/ios-text-fixes` (Play/Pause) | One toast per stream view; the stock start tip stays, the gesture disconnects until the probe answers. |
| In-stream Resolution…/Frame Rate… (reconnect, this stream only) | ✅ `f98d5a52` | ✅ `e11ee201` | ✅ `5849ce7` | ✅ | Vibeshine runtime-bitrate hosts only; hidden on host-control sessions everywhere. |
| Readable stream warnings before connect; coarse bitrate editing | 🚧 qt-nonary-ux | — | — | — | Follow-ups after it lands. |
| Setting to turn off gamepad navigation of the app UI ("Navigate the UI with a gamepad", on = stock) | 🚧 `feat/qt-gamepad-ui-navigation` (MLX c42b1521 + adapt: triggers too, held keys released) | n/a (D-pad/gamepad focus navigation is Android's own view focus system, native on Android TV; the app adds no gamepad-to-key layer to turn off) | n/a (the app has no gamepad UI navigation) | n/a (tvOS focus engine is the system's) | In-stream gamepad menus are not affected. |
| "Pointer region lock" setting for absolute mouse mode (Automatic = stock / Off / Always) | 🚧 `feat/qt-pointer-region-lock-setting` (Port of qiin2333/moonlight-qt e59630a8) | n/a (no pointer confinement: Android's mouse is captured or not, the OS has no window-region lock) | n/a (no absolute-mouse region lock; iPad pointer is captured by the system) | n/a (no mouse pointer UI) | Stock rule kept as Automatic; Ctrl+Alt+Shift+L still toggles per stream. |
| Wake-on-LAN | ✅ stock | ✅ stock | ✅ stock; fixes 🚧 ios-small-prs (#668) | = | |
| PyroWave "Hold Last Good PyroWave Frame" (off, ≤100 ms) | ✅ `a1a2a360` | ✅ `4caa9b26` (not applied to late-frame cuts) | ✅ `9f404b5` | ✅ `9f404b5` | Shared core `core/pyrowaveholdlastframe.h` (pyrowave `48bbe10`); same key/label/help. |
| PyroWave severe packet-loss warning | ✅ (Nonary) `a1a2a360` | ✅ `4caa9b26` | ✅ `9f404b5` | ✅ `9f404b5` | Unified rule: shown whenever the stock poor-connection warning would be, same switch (Qt connectionWarnings, And !disableWarnings, iOS always), alongside the stock text. |
| Separate PyroWave bitrate | ✅ single Video bitrate slider widens to 5–3000 Mbps while PyroWave is chosen (owner decision 3); < 200 Mbps hint + launch warning on 🚧 `feat/qt-owner-settings` | ✅ `23625791` (`pyroWaveBitrate`, 100–800, default 150) → single Video bitrate slider 5–3000 Mbps, migrated, < 200 Mbps hint + launch toast on 🚧 `feat/and-owner-settings` | ✅ "PyroWave Bitrate" → single Bitrate slider widening to 5–3000 Mbps, `pyroWaveBitrate` migrated (old default 150 → 200), raise to ≥ 200 Mbps on choosing PyroWave / stock default on leaving, < 200 Mbps label/note + launch warning (not repeated on reconnect) on 🚧 `feat/ios-owner-settings` | ✅ → Bitrate list entries up to 3000 Mbps (PyroWave only), same migration/warnings; raise/reset applied when the settings are next read, on 🚧 `feat/ios-owner-settings` | Stock-codec fallback at the stock bitrate when the host omits the PyroWave DESCRIBE markers: 🚧 `feat/pyrowave-stock-fallback-bitrate` (CC `81e8a0d`, Qt `54429532`, And `2f6b13b0`, iOS `c23f6d60`; not merged). Qt's fallback bitrate is the stock default (single slider). |
| No client-side stock-codec bitrate cap (owner decision 10) | 🚧 `feat/bitrate-uncapped`: stock slider to 2000 Mbps (PyroWave 3000), `unlockbitrate` checkbox hidden (key kept), CLI warning range by codec | 🚧 `feat/bitrate-uncapped`: stock slider to 2000 Mbps (PyroWave 3000), D-pad/key 1 Mbps below 100 Mbps (PyroWave 5), 25 Mbps above | 🚧 `feat/bitrate-uncapped` `b13a4983`: `STOCK_BITRATE_MAX_KBPS` 2000000 (stock slider 0.5–2000 Mbps, PyroWave 5–3000; launch clamp follows), Set Bitrate… presets + 1500/2000 | 🚧 same branch: Bitrate list entries 600–2000 Mbps for every codec, 2500/3000 "(PyroWave)"-only (stock launch clamps them to 2000); footer updated | Stock 2000 Mbps max: Sunshine/Vibeshine int bps overflow above ~2147 Mbps; PyroWave host path safe. Defaults unchanged; host limits (runtime `max_bitrate_kbps`, host `max_bitrate`, GFE 100 Mbps via common-c) still apply. |
| Real client uniqueid for non-GFE hosts | ✅ upstream 170801ba | ✅ `d8eca6fc` (upstream-fix/true-uid; decided per serverinfo, cancel/applist keep the placeholder) | ✅ ios-small-prs (#715) | ✅ | GFE keeps `0123456789ABCDEF`. |
| Stepped bitrate slider (shared notch table) | 🚧 `feat/bitrate-slider-fine-control` `1898721a2`: slider over a notch index; ←/→ one notch, PgUp/PgDn·LB/RB nearest notch ≥ 10 Mbps away, Ctrl/Command+PgUp/PgDn·LT/RT ≥ 100 Mbps | 🚧 `feat/bitrate-slider-fine-control` `49b4d7402`: `SeekBarPreference.setValueTable`; touch/D-pad/keys/TalkBack one notch | 🚧 `feat/bitrate-slider-fine-control` `9295912`: existing notch tables + 25 Mbps | n/a (Bitrate list; already has 25 Mbps) | One table on all clients (glossary PyroWave bitrate row): 0.5–3 by 0.5, 4–10 by 1, 12/15/18/20/25/30, 40–80 by 10, 100/120/150, 200–500 by 50, 600–1000 by 100, 1250–2000 by 250 (PyroWave from 5, + 2500/3000). Stored kbps unchanged; Qt/And show a value between notches exactly and keep it until moved (iOS snaps to the notch at or above on open, stock iOS behaviour). |
| tvOS bitrate up to 500 Mbps, per-install client UID | n/a | n/a | 🚧 ios-small-prs (#715) | 🚧 ios-small-prs (#712) | |
| Debug mode + redacted log export | ✅ `6bd65cf8`, `57d01efb`; MAC rule `d262e3bb` | ✅ `fe1e57e9` (share sheet) | ✅ `a058359` (share sheet) | ◐ debug logging only, export n/a (no share sheet; Xcode container download) | Setting `debuglogging`, same redaction rules in all three (verified identical on 5000 generated cases). Frame-flow heartbeat while streaming (`[debug] heartbeat t=…`, every 5 s): Qt ✅, Android on `feat/e2e-android-hooks` (e2e-android-hooks), iOS todo (ios-debug-heartbeat). |
| Server-commands overlay | n/a | n/a | n/a | n/a | Rejected (qt-server-commands-overlay): Vibeshine has no support. |

## Build / distribution

| Feature | Qt | Android | iOS | tvOS | Notes |
|---|---|---|---|---|---|
| common-c submodule → alantian vibe | ✅ `dd0bf6d` | ✅ `dd0bf6d` | ✅ `dd0bf6d` (`60aee15`) | = | |
| CI on GitHub Actions | ✅ Win/macOS/AppImage/SteamLink | ✅ `25587765` (build + release) | ✅ IPA CI | ✅ | CC: ci.yml + codeql. AGENTS.md still says Android has no CI. |
| Release tags | ✅ `v6.2.0-vibe.3` | ✅ `v12.2-vibe.1` | ✅ `v9.0.2-vibe.2` | = | CC `vibe.1`. |
| Install path | ✅ macOS script without the Gatekeeper prompt (`5e1ea83a`) | ✅ APK | ✅ AltStore source / Sideloadly (`066baca`) | ✅ atvloadly | |
| iOS 27 SDK UIScene lifecycle | n/a | n/a | ✅ `252895d` | ✅ | Already open upstream as PRs. |
| README fork section | ✅ | ✅ | ✅ | = | Qt README doesn't list the capture-latency stat. Android README doesn't list Xbox early rumble. |

## Protocol library (moonlight-common-c, vibe `dd0bf6d`)

| Feature | Status | Notes |
|---|---|---|
| Nonary base + PyroWave renumber + DESCRIBE gating | ✅ cc-nonary-base `e8068da` | |
| AC-3/E-AC-3 negotiation | ✅ `a52c49c` | Opt-in. |
| Capture timing + canary hardening tests | ✅ `882dea7` | cc-capture-timing row is still `todo` but is superseded. |
| FEC shard size for host-capped `packetsize` | ✅ `71ae514` | |
| Fresher capture-clock bound | ✅ `dd0bf6d` (cc-capture-clock-bound) | Bumped in Qt, Android and iOS. |
| ENet packet throttle kept open (unreliable touch / pen / controller motion + touchpad packets no longer dropped at the sender on jittery links) | ✅ `1b495c2` (cc-enet-input-throttle, from jlobue10/moonlight-common-c@bad7f99) | Bumped in Qt `d408376a6`, Android `16543f532` and iOS `77b9d98` (2026-12-03), so = on all clients. Client-local, nothing negotiated; upstream-ready on `upstream-fix/enet-input-throttle`. |
| Input send latency (controller packet not held behind the 1 ms mouse/pen batching sleep; control thread wakes every 1 ms for 50 ms after an input send so a lost input packet's resend isn't up to 10 ms late; user-interactive QoS for the input send / control receive threads on Apple) | 🚧 `feat/cc-input-send-latency` (from anyosag/LuzLunar@94658dd0 + 8c0a2db9, patch 0006) | Client scheduling only, no wire change, all hosts; upstream-ready on `upstream-fix/input-send-latency`. No client code or setting: Qt, Android and iOS get it with their next CC submodule bump (QoS part only affects Qt macOS + iOS/tvOS). |
| Haptics / speaker PCM, Steam controller API, reassembly deadline | ✅ | |
| `LiGetLastRtspFailure()` (narrow the 400 hint) | ❌ no row | Noted in announce-400-pacing-hint. |

---

## Gaps worth closing

Each ❌ below is a feature another client already has. These are the coherence follow-ups. Rows
are in `docs/backlog.md` format. They are proposals and have not been added there.

| id | repos | source | status | branch | notes |
|---|---|---|---|---|---|
| and-pyrowave-calibration | And | Port: of iOS 03b502a (PyroWaveLinkCalibrator/PyroWaveUdpProbe) / Qt pyrowaveudpprobe + calibrator (Nonary 92ea3c29, 244779f9) | todo | | VS§3. Gate on `PyroWaveUdpProbeVersion=1` + unambiguous advertisement (same as iOS `pyroWaveCalibrationSupported`). Store the pace per host and send `pyrowavePaceMbps` only when PyroWave is chosen. PC menu entry "Calibrate PyroWave Link". Then apply the qt-nonary-calib-latency / ios-calib-latency-fixes rules. |
| and-frame-limiter-info | And | Port: of iOS b024a2d / Qt e8d6c8fd (qt-host-actions frame limiter) | todo | | VS§9. Read-only `FrameLimiterSupported`/state line in the perf overlay (and PC details). S. |
| and-capture-latency-stat | And | Port: of iOS 08eabe7 / Qt 2ae5875d (reduced Nonary 5c716ab4) | todo | | VS§17. Capture→display median/p95 line only when `LiIsCaptureTimingEnabled`. After qt-nonary-calib-latency lands, use its conservative-uncertainty rules. |
| and-dualsense-speaker-pcm | And | Qt f0b81c2d (Nonary speaker PCM) ; follow-up of and-dualsense-haptics-pcm 9ca69f60 | todo | | VS§13. `0x5602` PCM to channels 1-2 of the USB DualSense 4-ch output. `LI_CCAP_PS_SPEAKER_PCM` only for `LI_CTYPE_PS`, owner binding `0x55000009`. Same opt-in pref as haptics. |
| and-pyrowave-444 | And | Qt 29c07372 (session.cpp `VIDEO_FORMAT_PYROWAVE_444`/`_HDR10_444` handling) | done | feat/and-pyrowave-444 | Opt-in "YUV 4:4:4 (PyroWave)" (`checkbox_enable_yuv444`, off). Game.java advertises `_444` (+`_10BIT_444` with HDR) only when the setting is on and the 4:4:4 decoder probe passes; NvConnection drops them when the host lacks `SCM_PYROWAVE_444`/`_10BIT_444`. Follow-ups: and-pyrowave-probe, and-pyrowave-plane-alloc-failure. |
| ios-pyrowave-host-resolution-cap | iOS | Port: of Qt b8d83d6e + ca0bd829 / And b422fbb3d | todo | | `Limelight/Stream/pyrowaveframing.cpp` still rejects a smaller sequence header, so a host with `max_stream_resolution` gives a black screen. Follow the size after 3 agreeing frames, recreate decoder/surfaces, request IDR, show an error dialog if unsupported. Coordinate with ios-metal-pyrowave. |
| ios-pyrowave-deadline | iOS | Port: of And 9914dc98 (MLX 5dc2aaa4/8a55d50d) / Qt session.cpp | todo | | Late-frame cut via `LiSetVideoReassemblyDeadlineCallback`. Could fold into ios-metal-pyrowave. |
| qt-steam-controller | Qt | Nonary/moonlight-qt@e6cd0ce7 (skipped in qt-dualsense-haptics / qt-vrr-pacer); behaviour reference And 313abe06 (jlobue10) | in-progress | feat/qt-steam-controller `48c8a7ed` | VS§15. Caps `0x100..0x4000`, host haptic `0x5504` / settings `0x5505`, attributes `0x55000008`. Opt-in (default off), built green, awaiting review. Until merged Qt only types Steam pads as `LI_CTYPE_STEAM` (stock). |
| qt-macos-dualsense-haptics | Qt | Qt f0b81c2d/8025f33a (Win/Linux backends); And 9ca69f60 (USB 4-ch audio approach) | done (pushed `410e8f1c`, not merged) | feat/qt-macos-dualsense-haptics | VS§12/13 on macOS (owner's main platform): CoreAudio 4-ch USB output for wired, IOHID for BT. Today it is compiled out on Darwin. |
| and-reconnect | And | Port: of Qt 43b083d9 (qiin2333 4f4f8e41, 6792aeed, 747fdb67) + 0593f902; align with ios-reconnect | todo | | Same failure classes (transport only, after the first frame), 5 attempts / 60 s, fresh RI key, `/resume`, cancelable countdown, runtime-bitrate state reset. Same default and wording as Qt. |
| mobile-deeplinks | And+iOS | Port: of Qt 43b083d9 (MrOz59/Hestia@fbfe1dab) | todo | | `moonlight://stream?host=&app=` for paired hosts only, behind a confirm. Pair/quit links rejected. Android intent-filter → existing shortcut/Game path. iOS `CFBundleURLSchemes` + scene `openURLContexts`. |
| qt-in-stream-menu | Qt | design of And 725535d0 (8ade87d1) / iOS 20ec846 (bc544e8); Nonary console UI not ported | todo | | Gamepad-reachable overlay (bitrate ±/presets, disconnect) for couch/Steam Deck use. Only on hosts with `runtime_bitrate`; hotkeys stay. Default off or gamepad-chord only. |
| mobile-debug-log-export | And+iOS | Qt 6bd65cf8 (a9bee417, 56da22f6) + 57d01efb (db24eef4, 1260a08c) | todo | | Debug toggle + log export with uniqueid/token redaction, never logs forwarded keys. Same setting name as Qt. |
| ios-metalfx-upscale | iOS | design of Qt 094a14be (qt-vsr-hdr10plus) | todo | | Optional, low priority. Opt-in MetalFX spatial upscaler. Better done after ios-metal-renderer / ios-metal-pyrowave. |
| pyrowave-compression-mobile | And+iOS | Qt pyrowaveframing compression path (Nonary) | todo | | Watch only: no host advertises `PyroWaveCompressionVersion`. Port when one does. |

Already covered by existing rows (not new): iOS DualSense haptics/speaker (ios-dualsense-haptics),
iOS Steam Controller (ios-steam-controller), iOS Dolby (ios-dolby-audio, likely reject), iOS
spatial audio (ios-spatial-audio), iOS
auto-reconnect (🚧 ios-reconnect).

**Follow-ups to add once the in-progress branches merge:**
- and-rumble-intensity → rows for Qt and iOS (setting name, default = stock).
- qt-nonary-ux → And/iOS rows for readable pre-connect warnings, coarse bitrate editing and the
  simplified latency HUD.
- qt-nonary-calib-latency / ios-calib-latency-fixes → fold into and-pyrowave-calibration /
  and-capture-latency-stat.
- qt-macos-andyg ↔ ios-metal-pyrowave → keep one shared native-Metal PyroWave design. EDR → ios-metal-renderer.
- ios-reconnect → align with and-reconnect (one behaviour, one wording).

## Unification layers (beyond feature parity)

Where the three clients still implement the same thing differently. ✅ unified · ⚠️ partly · ❌ divergent.
Backlog ids in brackets.

| Layer | Status | Direction |
|---|---|---|
| Protocol library (common-c) | ✅ one fork, same pin in all clients | bump all three together (catch-up); drift check |
| Host capability rules (serverinfo keys → features) | ⚠️ same rules re-implemented in C++/Java/ObjC | one written spec + shared serverinfo test vectors every client passes [`capability-spec-vectors`] |
| Host HTTP APIs (sleep, /bitrate, ABR caps, hw metrics, session tiles) | ⚠️ three HostRuntimeControl classes | one constants table (poll/backoff/caps/status handling) in the spec [`capability-spec-vectors`] |
| PyroWave codec revision + patches | ✅ one shared tree (moonlight-pyrowave: a32b05e + Granite 53090429 + common patch set incl. Delos Adreno 0101) | done: `pyrowave-shared-repo`, `pyrowave-codec-v1-bump`, `pyrowave-adreno-patch-shared` |
| PyroWave framing | ❌ Qt (Nonary, latest), iOS (older Nonary copy), Android (Moonlight X re-impl) | Nonary everywhere [`ios-pyrowave-framing-update`, `and-pyrowave-nonary-framing`] |
| PyroWave calibration / policy | ✅ all clients (Qt: global pace, iOS/Android: per host) | done: `and-pyrowave-calibration` (incl. link hint) |
| PyroWave GPU backends | ⚠️ 4 paths | Vulkan (Linux/Windows/Android) + native Metal (macOS/iOS) [`qt-macos-andyg`, `ios-metal-pyrowave`] |
| PyroWave quality options | ✅ hold-last-good-frame on all clients from the shared core (`PyroWaveHoldLastFrame`) | done: `pyrowave-shared-features` |
| Capture-latency stat | ✅ all clients (all show "N/A" until mapped; mobile suffix "(to display submit)") | done: `and-capture-latency-stat` |
| Stats overlay content/order | ⚠️ fork lines in one order on all three (stock → PyroWave → pacing → Glass to Glass → host CPU/GPU → frame limiter); labels unified on 🚧 `feat/stats-overlay-glossary`; PyroWave stat and iOS-only Bitrate line differ (owner decisions 6/7: Qt → iOS stat + Bitrate line on 🚧 `feat/qt-owner-settings`, Android on 🚧 `feat/and-owner-settings`) | docs/glossary.md [`stats-overlay-glossary`] |
| Setting names / defaults / ranges | ⚠️ docs/glossary.md; names unified on 🚧 `feat/stats-overlay-glossary`; Android virtual-display tri-state + 50–300% scale + single bitrate on 🚧 `feat/and-owner-settings`; open: host display scale range (Qt 50–300% on 🚧 `feat/qt-owner-settings`, iOS/tvOS on 🚧 `feat/ios-owner-settings`), PyroWave bitrate/pace, setting locations | one name per setting, docs/glossary.md [`stats-overlay-glossary`] |
| Messages / translations | ⚠️ same English by copying; iOS English-only | shared message catalog reused by Qt .ts / Android strings.xml / iOS |
| In-stream menu | ✅ all clients, same bitrate items/presets | — |
| Auto-reconnect / deeplinks | ✅ all clients, same rules | — |
| Rendering / pacing | ❌ Qt Nonary VRR pacer; mobile own | share rules where platforms allow; Metal shared macOS/iOS |
| Local check scripts | ⚠️ build-qt (+QML self-test), build-android, check-ios (+sim launch) | uniform `check-<client>.sh` |
| CI / releases | ✅ all three build + release on tags (`v<upstream>-vibe.<n>`) | same release-notes format; Android update channel (Obtainium-friendly) like the AltStore source |
| User docs | ❌ only docs/pyrowave-tvos.md (iOS) | one shared user guide [`pyrowave-user-doc`] |
| Diagnostics / log export | ✅ all clients, identical redaction | — |
| Tests | ⚠️ ctest, Qt tests + QML self-test, Android JVM tests + connectedCheck, iOS XCTest (capability vectors, deep-link + bitrate vectors mirrored from Android) + XCUITest smoke in CI (🚧 `feat/ios-xctest`), iOS launch smoke | shared test vectors (capability rules, launch URLs, framing) run by each client |
