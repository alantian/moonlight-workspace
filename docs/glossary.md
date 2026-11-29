# Settings and stats-overlay glossary

One name, key, default and range per fork-added setting and per fork-added stats-overlay line,
across `alantian/moonlight-qt` (Qt), `alantian/moonlight-android` (And) and
`alantian/moonlight-ios` (iOS, plus tvOS through `Moonlight TV/Settings.bundle`). Backlog row
`stats-overlay-glossary`; the matrix is in [PARITY.md](PARITY.md).

Read from code on: Qt vibe `f6c0cb1c`, Android vibe `c2cafa3e`, iOS vibe `e17793c` (2026-11-30).
Sources: Qt `app/gui/SettingsView.qml` (+ `VrrTimingSettings.qml`, `PyroWavePacketSpeedSettings.qml`,
`PcView.qml`) and `app/settings/streamingpreferences.{h,cpp}`; Android `res/xml/preferences.xml`,
`res/values/strings.xml` (+ `strings_rumble_intensity.xml`, `arrays.xml`) and
`PreferenceConfiguration.java`; iOS `SettingsViewController.m`, `TemporarySettings.{h,m}`,
`MainFrameViewController.m` and the tvOS `Settings.bundle/Root.plist`. Overlays: Qt
`ffmpeg.cpp` (`stringifyVideoStats*`) + `performancestats.h` + `hostruntimecontrol.cpp`; Android
`MediaCodecDecoderRenderer.java` + `Game.java` + `utils/HostRuntimeControl.java`; iOS
`StreamManager.m` (`getStatsOverlayText`) + `HostRuntimeControl.m` + `StreamFrameViewController.m`.

## Rules

- **Canonical wording is Qt's** (the desktop reference) unless it is unclear or a platform
  convention needs otherwise. Accepted platform style: iOS/tvOS **Title Case** labels, Android and
  Qt **sentence case** setting labels, Title Case menu items on all three. Short labels where an iOS
  segmented control has no room are noted per row.
- **Keys and defaults are never renamed or changed by this glossary.** Stored preferences would be
  lost. Where defaults or ranges differ, the row says so and the item is listed under
  [Owner decisions](#owner-decisions).
- Stock (upstream) settings and stock overlay lines are not covered. They stay as each upstream has
  them so upstream merges stay clean.
- When a fork-added setting or overlay line lands or changes in one client, update its row here
  together with PARITY.md.

Status legend: ✅ same everywhere (case style aside) · 🔧 drift, fixed on `feat/stats-overlay-glossary`
· ⚠️ drift left as is (reason given) · ❓ owner decision · n/a not on that client.

## Settings shared by two or more clients

| Canonical name | Keys (Qt / And / iOS) | Default | Range | Qt: label · location · default | Android: label · location · default | iOS/tvOS: label · location · default | Status |
|---|---|---|---|---|---|---|---|
| **Request VRR from host** | `requesthostvrr` / `checkbox_client_vrr` / `clientVrrRequested` | off | on/off | "Request VRR from host" · Host Settings · off | was "Request VRR capture" → "Request VRR from host" · Host Settings · off | was "Request VRR Capture" → "Request VRR from Host" · Vibeshine Host Options (iPhone/iPad) · off; tvOS n/a (no VRR output) | 🔧 |
| **Use a virtual display on the host** | `virtualdisplay` / `checkbox_use_virtual_display` / `virtualDisplayMode` | Automatic (send nothing, host decides) | Qt/iOS: Automatic / Always / Never. And: off (= Automatic) / on (= Always) | "Use a virtual display on the host": "Automatic (host decides)" / "Always" / "Never" · Host Settings · Automatic | was "Use Virtual Display" → "Use a virtual display on the host" (checkbox; summary now says off = host decides) · Basic Settings · off. App menu per launch: "Start in Virtual Display" / "Start in Primary Display" | was "Virtual Display" "Host Decides/Always/Never" → "Use a Virtual Display on the Host": "Automatic" / "Always" / "Never" (iPhone segmented control, no room for the parenthesis); tvOS "Automatic (Host Decides)" / "Always" / "Never" · Vibeshine Host Options · Automatic. App long-press: "Launch in Virtual Display" / "Launch on Primary Display" | 🔧 labels; ❓ Android has no "Never" setting, ❓ location |
| **Host display scale** | `virtualdisplayscale` / `seekbar_resolution_scale_factor` / `virtualDisplayScale` | 100% | Qt: 50–200% in 25% steps (list). And: 20–200% step 1 (slider). iOS: 50–200% step 5 (slider); tvOS 50–200% in 25% steps | "Host display scale" ("100% (Default)") · Host Settings · 100 | was "Resolution Scale Factor" → "Host display scale" · Basic Settings · 100 | "Host Display Scale" ("100% (Default)") · Vibeshine Host Options · 100 | 🔧 label; ❓ range |
| **Client name** | `clientname` / `edit_client_name` / `clientName` | empty (= hostname / device name) | free text | "Client name" · Host Settings | "Client name" · Host Settings | "Client Name" · Vibeshine Host Options; tvOS n/a (no text field) | ✅ |
| **Reconnect automatically if the connection drops** | `autoreconnect` / `checkbox_auto_reconnect` / `autoReconnect` | on | on/off | same · UI Settings · on | same · Host Settings · on | "Reconnect Automatically" · above Rumble (iPhone/iPad), Video Options (tvOS) · on | ⚠️ iOS short label kept: on iOS it also resumes after returning from the background, which the longer label would not cover. ❓ location |
| **Native DualSense haptics and speaker audio (Vibeshine hosts)** | `dualsensehaptics` / `checkbox_dualsense_haptics` / — | on | on/off | same · Gamepad Settings · on | same · Gamepad Settings · on (help: USB only) | n/a (ios-dualsense-haptics) | ✅; ❓ default on |
| **Rumble feel** | `rumblefeel` / `list_rumble_feel` / `list_rumble_feel` | Original (`ORIGINAL`) | Original / Haptic (`haptic`) | same · Gamepad Settings | same · Gamepad Settings | same · after Reconnect (iPhone/iPad), Rumble group (tvOS) | ✅ |
| **Controller rumble intensity** | `controllerrumbleintensity` / `controller_rumble_intensity` / `controller_rumble_intensity` | 100% | 0–200%, step 5 | "Controller rumble intensity: N%" · Gamepad Settings | "Controller rumble intensity" · Gamepad Settings | "Controller rumble intensity: N%" · after Rumble feel; tvOS list 0–200 step 5 | ✅ (help differs by platform: Qt "Does not change native DualSense haptics", And "Does not change device vibration", iOS no extra sentence) |
| **PyroWave codec option** | `videocfg`=`VCC_FORCE_PYROWAVE` / `video_format`=`forcepyrowave` / `preferPyroWave` (+ tvOS `preferredCodec`=4) | off | — | "PyroWave (wired LAN, experimental)" in "Video codec" · Basic Settings | was "PyroWave (Experimental, 200+ Mbps LAN)" → "PyroWave (wired LAN, experimental)" in "Change codec settings" · Advanced Settings | "PyroWave" segment / tvOS "Preferred Codec" item (no room for the note) · Video | 🔧 |
| **PyroWave bitrate** | — (shares `bitrate`) / `pyroWaveBitrate` / `pyroWaveBitrate` | 150 Mbps | And/iOS: 100, 150, 200, 300, 450, 600, 800 Mbps. Qt: the video bitrate slider widens to 5–3000 Mbps while PyroWave is chosen | n/a (single "Video bitrate" slider) | "PyroWave bitrate" · Advanced Settings | "PyroWave Bitrate: N Mbps" · under the codec; tvOS list | ❓ (existing PARITY drift) |
| **Hold Last Good PyroWave Frame** | `pyroWaveHoldLastFrame` (all) | off | on/off (holds ≤ 100 ms) | same · under the bitrate (PyroWave chosen) | same · Advanced Settings | same · under PyroWave Bitrate; tvOS Video Options | ✅ (Title Case on all three: it is the shared-core name) |
| **PyroWave link calibration** | `pyrowavepacembps` (Qt, global) / per host (And, iOS) | Automatic (0) | Qt 0–9999 Mbps step 50 | "Calibrate PyroWave…" button + "Packet speed (Mbps)" · Basic Settings | "Calibrate PyroWave Link" · PC menu | "Calibrate PyroWave Link" · PC long-press menu | ⚠️ Qt label kept: its wizard tests the link and the decoder. ❓ global vs per host (existing PARITY drift) |
| **Enable debug logging** | `debuglogging` (all) | off | on/off | same · Debug logging group | same · Debug logging category | same · Debug logging; tvOS Debug logging group | ✅ |
| **Export logs (ZIP)** | action | — | — | same (+ "Open log folder") | same | same; tvOS n/a | ✅ |
| **Sleep Host** (action) | — | — | — | "Sleep Host" · PC tile menu | was "Sleep host" → "Sleep Host" · PC menu (Title Case like the other PC menu items) | was "Sleep PC" → "Sleep Host" · PC long-press menu | 🔧 |
| **YUV 4:4:4** | stock `yuv444` / — / `enableYUV444` | off | on/off | stock "Enable YUV 4:4:4" (covers PyroWave too) | n/a (and-pyrowave-444) | "YUV 4:4:4 (PyroWave)" · PyroWave section | ⚠️ iOS's applies to PyroWave only, so the suffix is accurate |

Per-launch virtual-display menu verbs follow each client's stock app menu: Android "Start …"
(stock "Quit Current Game and Start"), iOS "Launch …". Qt has no per-launch menu. ⚠️ kept.

## Settings on one client only

Listed so the names are reserved. If another client adds one of these, reuse the name and key style.

| Client | Label · key · default |
|---|---|
| Qt | "VRR" `enablevrr` off · "Ultra Low Latency VRR" `ultralowlatencyvrr` off · "VRR timing" preset Low Latency / Balanced / Smooth / Custom (+ `vrrbufferpermille`, `vrrtargethundredths`, `vrrhistoryseconds`, `vrrtoleranceus`) · "Reduce judder" `smoothvrrframetiming` on · "High-performance GPU power while streaming" `highperformancegpupower` off · "Trace VRR frames for debugging" `tracevrrframes` off · "Hide VRR buffer limit warnings" `hidevrrbufferwarnings` off · "Show frametime graph while streaming" `showframetimegraph` off · "Video Super Resolution (GPU upscaling)" `videosuperresolution` off · "Spatial audio (surround on headphones and built-in speakers)" `spatialaudiocfg` Disabled · "Enable head-tracking" `headtracking` off · "Packet speed (Mbps)" `pyrowavepacembps` 0 = Automatic |
| Android | "Jitter buffer" `jitter_buffer` balanced · "Ultra Low Latency (experimental)" `checkbox_ultra_low_latency` off (vendor decoder options; not Qt's "Ultra Low Latency VRR") · "Audio output" `list_audio_renderer` audiotrack · "Dolby audio passthrough (AC-3/E-AC-3)" `checkbox_dolby_passthrough` off · Steam Controller (`checkbox_steam_controller_*`, `steam_controller_*`, BLE off) · "Back opens the stream menu" `checkbox_back_stream_menu` on · "PyroWave late frames" `pyrowave_late_frames` balanced · "PyroWave GPU boost" `checkbox_pyrowave_gpu_boost` off · "Video renderer" `video_renderer` auto · "Spatial Dithering" `spatial_dithering` off |
| iOS | "Treat Pencil as Pen" `pencilAsPen` on (iPad) |

## Stats overlay

Each client keeps its **stock block** exactly as its upstream has it (Qt: Video stream / Incoming /
Decoding / Rendering frame rate / Host processing latency / drops / network latency / decoding time /
queue delay / rendering time. Android: Video stream / Decoder / Incoming / Rendering frame rate /
drops / network latency / Host processing latency / decoding time. iOS: Video stream (Codec) / drops /
network latency / Host processing latency min/max/avg). Fork lines come after it, in this order:

| # | Canonical line | Shown when | Qt | Android | iOS/tvOS | Status |
|---|---|---|---|---|---|---|
| 1 | PyroWave stat (inside the stock block, after the network drops) | PyroWave stream | "Frames skipped before decoding: N%" | in line 2's details ("N skipped in last N s") | "PyroWave frames with missing packets: n/m" | ❓ three different numbers |
| 2 | Client pacing | client pacer active | VRR sessions: "Host pacing: N%", "Frame receive time", "Frame queue / render", "VRR buffer: N ms", "Pacing score: … \| Goal: …" | Vulkan renderer: "Frame pacing: N ms buffer" + "└ locked at N vsyncs/frame, N skipped in last N s" | — | ⚠️ different pacers, platform-specific |
| 3 | **Glass to Glass Latency (estimate): median / p95 / ±bound ms** | capture timing negotiated (Qt also with VRR pacing) | "… ms" (to the actual present); without capture timing "… N ms (to Present)" | "… ms (to display submit)" | "… ms (to display submit)" | ✅ label; suffix is the honest platform measuring point |
| 3a | …unavailable | no samples yet | "Glass to Glass Latency (estimate): N/A" | was ": unavailable" → ": N/A" | was ": unavailable" → ": N/A" | 🔧 |
| 4 | **Host CPU usage: N%** | `HardwareMetricsVersion=1`, overlay on | same | same | same | ✅ |
| 5 | **Host GPU (name): N% load, N% encoder, N °C, VRAM N MB (N%)** | same | "N C" kept: the overlay font ModeSeven has no ° glyph ⚠️ | "N °C" | was "N C" → "N °C" | 🔧 |
| 6 | **Host frame limiter: …** | host reports a frame limiter | same | same | same | ✅ |

The order (stock → 1 → 2 → 3 → 4 → 5 → 6) is the same on all three clients. Fork additions on one client only:

- iOS: "Bitrate: N Mbps" (2nd line) and "Average frame queue delay: N ms" (after host processing;
  Qt's stock label). ❓ Bitrate line on all clients or none.
- Android: the decoder line has the Vulkan renderer appended ("Decoder: … · Vulkan …").

## Owner decisions

Nothing below was changed. Each needs a key migration, a behaviour change or a layout move.

1. **Virtual display on Android is a checkbox.** On = Always, off = Automatic. Android has no "Never"
   setting; "Start in Primary Display" only appears per launch while the checkbox is on. Should it become a
   three-way list like Qt/iOS? That needs a new key, with the old boolean migrated.
2. **Host display scale range.** Qt 50–200 in 25% steps, Android 20–200 step 1, iOS 50–200 step 5
   (tvOS 25% steps). Suggest 50–200 in 25% steps everywhere (Qt's list). Android values below 50
   would then need clamping.
3. **PyroWave bitrate.** Android/iOS have a separate `pyroWaveBitrate` (100–800 Mbps, default 150).
   Qt widens the shared video bitrate slider to 5–3000 Mbps. This is already in PARITY.
4. **PyroWave pace / calibration.** Qt has a global editable "Packet speed" and a link + decoder wizard in
   Settings. Android/iOS calibrate per host from the PC menu. This is already in PARITY.
5. **Locations.** Virtual display + host display scale are in Android *Basic Settings* but in Qt
   *Host Settings* and iOS *Vibeshine Host Options*. Auto-reconnect is in Qt *UI Settings* but in Android
   *Host Settings*. Suggest Host Settings for all of them.
6. **PyroWave overlay stat.** Pick one number for all clients (suggest iOS's "PyroWave frames with
   missing packets: n/m", which needs no pacer).
7. **iOS-only "Bitrate" overlay line.** Add it to Qt (it is compiled out under `DISPLAY_BITRATE`) and
   Android, or drop it.
8. **DualSense haptics default on** (Qt + Android). It is capability-gated (Vibeshine PCM caps only), so stock
   hosts are unaffected, but it is an exception to "behaviour-changing features default off".
   Please confirm.
