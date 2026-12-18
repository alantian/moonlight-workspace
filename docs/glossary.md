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
| **Treat stylus as pen** | `stylusaspen` / — / `pencilAsPen` | Qt off, iOS on | on/off | "Treat stylus as pen" · Input Settings (Windows only, hidden elsewhere) · off; 🚧 `feat/qt-windows-pen-input` | n/a (stock stylus is always a pen) | "Treat Pencil as Pen" · iPad touch settings · on; tvOS n/a | ⚠️ Qt says "stylus" (any Windows pen/tablet), iOS keeps "Pencil"; default differs on purpose (Qt new opt-in, iOS stock behaviour) |
| **Request VRR from host** | `requesthostvrr` / `checkbox_client_vrr` / `clientVrrRequested` | off | on/off | "Request VRR from host" · Host Settings · off | was "Request VRR capture" → "Request VRR from host" · Host Settings · off | was "Request VRR Capture" → "Request VRR from Host" · Vibeshine Host Options (iPhone/iPad) · off; tvOS n/a (no VRR output) | 🔧 |
| **Use a virtual display on the host** | `virtualdisplay` / `list_virtual_display` (was `checkbox_use_virtual_display`, migrated on → Always, off → Automatic) / `virtualDisplayMode` | Automatic (send nothing, host decides) | Automatic / Always / Never (And: list on 🚧 `feat/and-owner-settings`, checkbox off = Automatic / on = Always before; Never sends `virtualDisplay=0` only to `VirtualDisplayCapable` hosts) | "Use a virtual display on the host": "Automatic (host decides)" / "Always" / "Never" · Host Settings · Automatic | "Use a virtual display on the host": "Automatic (host decides)" / "Always" / "Never" (list) · Host Settings · Automatic, on 🚧 `feat/and-owner-settings` (before: checkbox in Basic Settings). App menu per launch: "Start in Virtual Display" / "Start in Primary Display" | was "Virtual Display" "Host Decides/Always/Never" → "Use a Virtual Display on the Host": "Automatic" / "Always" / "Never" (iPhone segmented control, no room for the parenthesis); tvOS "Automatic (Host Decides)" / "Always" / "Never" · Vibeshine Host Options · Automatic. App long-press: "Launch in Virtual Display" / "Launch on Primary Display" | 🔧 labels; owner decisions 1+5: Android on 🚧 `feat/and-owner-settings` |
| **Host display scale** | `virtualdisplayscale` / `list_host_display_scale` (was `seekbar_resolution_scale_factor`, migrated: < 50 → 50, rounded to the nearest 25) / `virtualDisplayScale` | 100% | Qt: 50–200% in 25% steps (list); 50–300% on 🚧 `feat/qt-owner-settings`. And: 20–200% step 1 (slider); 50–300% in 25% steps (list) on 🚧 `feat/and-owner-settings`. iOS: 50–200% step 5 (slider); tvOS 50–200% in 25% steps. iOS/tvOS 50–300% in 25% steps (stored values rounded to 25 and clamped) on 🚧 `feat/ios-owner-settings` | "Host display scale" ("100% (Default)") · Host Settings · 100 | "Host display scale" ("100% (Default)") · Basic Settings → Host Settings on 🚧 `feat/and-owner-settings` · 100 | "Host Display Scale" ("100% (Default)") · Vibeshine Host Options · 100 | 🔧 label; ❓ range |
| **Client name** | `clientname` / `edit_client_name` / `clientName` | empty (= hostname / device name) | free text | "Client name" · Host Settings | "Client name" · Host Settings | "Client Name" · Vibeshine Host Options; tvOS n/a (no text field) | ✅ |
| **Reconnect automatically if the connection drops** | `autoreconnect` / `checkbox_auto_reconnect` / `autoReconnect` | on | on/off | same · UI Settings → Host Settings on 🚧 `feat/qt-owner-settings` · on | same · Host Settings · on | "Reconnect Automatically" · above Rumble (iPhone/iPad), Video Options (tvOS) → Vibeshine Host Options after Host Display Scale (both) on 🚧 `feat/ios-owner-settings` · on | ⚠️ iOS short label kept: on iOS it also resumes after returning from the background, which the longer label would not cover. ❓ location |
| **Adaptive audio buffer** | `adaptiveaudiobuffer` / `checkbox_adaptive_audio_buffer` / — | off | on/off | "Adaptive audio buffer" · Audio Settings (below "Mute audio stream when Moonlight is not the active window") · off; tooltip "For networks that deliver audio in bursts (e.g. Wi-Fi): after a network stall, waits to rebuild a larger audio buffer before playing again. Trades extra audio latency after a stall for fewer crackles."; CLI `--adaptive-audio-buffer`; SDL renderer only; 🚧 `feat/qt-audio-jitter-buffer` | "Adaptive audio buffer" · Audio Settings (after "Enable system equalizer support") · off; summary "Fewer audio crackles when the network delivers audio in bursts (common on Wi-Fi). After a network stall, audio pauses briefly to refill a larger buffer, so audio can lag up to about 0.2 s behind for the rest of the stream."; AudioTrack and AAudio output (not Dolby passthrough); 🚧 `feat/and-audio-jitter-buffer` | no setting yet: always on for the iPad idiom in PR #1 (🚧 `feat/ios-ipad-audio-jitter-buffer`) | ❓ iOS has no switch (PR #1 behaviour); Qt/Android opt-in |
| **Native DualSense haptics and speaker audio (Vibeshine hosts)** | `dualsensehaptics` / `checkbox_dualsense_haptics` / — | on | on/off | same · Gamepad Settings · on → off on 🚧 `feat/qt-owner-settings` (existing installs reset to off once, key `dualsensehapticsrevision`) | same · Gamepad Settings · on (help: USB only) → off on 🚧 `feat/and-owner-settings` (existing installs reset to off once, key `dualsense_haptics_revision`) | n/a (ios-dualsense-haptics) | ✅; ❓ default on |
| **Rumble feel** | `rumblefeel` / `list_rumble_feel` / `list_rumble_feel` | Original (`ORIGINAL`) | Original / Haptic (`haptic`) | same · Gamepad Settings | same · Gamepad Settings | same · after Reconnect (iPhone/iPad; just before Vibeshine Host Options on 🚧 `feat/ios-owner-settings`), Rumble group (tvOS) | ✅ |
| **Controller rumble intensity** | `controllerrumbleintensity` / `controller_rumble_intensity` / `controller_rumble_intensity` | 100% | 0–200%, step 5 | "Controller rumble intensity: N%" · Gamepad Settings | "Controller rumble intensity" · Gamepad Settings | "Controller rumble intensity: N%" · after Rumble feel; tvOS list 0–200 step 5 | ✅ (help differs by platform: Qt "Does not change native DualSense haptics", And "Does not change device vibration", iOS no extra sentence) |
| **PyroWave codec option** | `videocfg`=`VCC_FORCE_PYROWAVE` / `video_format`=`forcepyrowave` / `preferPyroWave` (+ tvOS `preferredCodec`=4) | off | — | "PyroWave (wired LAN, experimental)" in "Video codec" · Basic Settings | was "PyroWave (Experimental, 200+ Mbps LAN)" → "PyroWave (wired LAN, experimental)" in "Change codec settings" · Advanced Settings | "PyroWave" segment / tvOS "Preferred Codec" item (no room for the note) · Video | 🔧 |
| **PyroWave bitrate** | — (shares `bitrate`) / `pyroWaveBitrate` → shares `seekbar_bitrate_kbps` on 🚧 `feat/and-owner-settings` (migrated once when PyroWave is the codec: the old 150 Mbps default, unset or stored, becomes 200 Mbps — max(current Video bitrate, 200 Mbps) as iOS on 🚧 `feat/and-pyrowave-bitrate-migration-align` — any other value is kept; done key `pyroWaveBitrateMerged` as iOS) / `pyroWaveBitrate` | 150 Mbps | And/iOS: 100, 150, 200, 300, 450, 600, 800 Mbps. Qt: the video bitrate slider widens to 5–3000 Mbps while PyroWave is chosen. Owner decision 10 on 🚧 `feat/bitrate-uncapped` (Qt, And, iOS/tvOS): stock codecs 0.5–2000 Mbps, PyroWave 5–3000 Mbps; runtime-bitrate extended ceiling stays 2000 Mbps, Set Bitrate… presets + 1500/2000. Slider steps (🚧 `feat/bitrate-slider-fine-control`, all clients, iOS's notch table + 25 Mbps): 0.5–3 by 0.5, 4–10 by 1, 12, 15, 18, 20, 25, 30, 40–80 by 10, 100, 120, 150, 200–500 by 50, 600–1000 by 100, 1250–2000 by 250 (43 notches); PyroWave the same from 5 Mbps + 2500, 3000 (38); stored as plain kbps; Qt/Android show a value between notches exactly and keep it until the user moves the slider (handle on the nearest notch, ties to the lower one); iPhone/iPad the same on 🚧 `feat/ios-bitrate-keep-offnotch` (before: snapped up to the next notch when Settings opens) | n/a (single "Video bitrate" slider); below 200 Mbps with PyroWave: Settings hint "PyroWave needs at least 200 Mbps; below that the picture loses detail." + launch warning "PyroWave is set to N Mbps. It needs at least 200 Mbps; …" on 🚧 `feat/qt-owner-settings`; the automatic default is the recommendation but at least 200 Mbps; in Settings, choosing PyroWave raises the bitrate to at least 200 Mbps and switching back resets it to the stock default (as Android/iOS) | "PyroWave bitrate" · Advanced Settings → removed on 🚧 `feat/and-owner-settings`: the "Video bitrate" slider widens to 5–3000 Mbps while PyroWave is chosen (stock codecs up to 2000 Mbps; shared notch steps, one notch per D-pad/key press or TalkBack swipe on 🚧 `feat/bitrate-slider-fine-control`); same < 200 Mbps hint (slider summary) + launch warning (toast, PyroWave streams only) as Qt | "PyroWave Bitrate: N Mbps" · under the codec; tvOS list → removed on 🚧 `feat/ios-owner-settings`: the "Bitrate" slider widens to 5–3000 Mbps while PyroWave is chosen (tvOS: the Bitrate list gains 600–3000 Mbps "(PyroWave)" entries, other codecs capped at 500; on 🚧 `feat/bitrate-uncapped`: iPhone/iPad stock slider 0.5–2000 Mbps (+600–1000 by 100, 1250, 1500, 1750, 2000), tvOS entries up to 2000 Mbps for every codec, only 2500/3000 "(PyroWave)", stock launch clamp 2000 Mbps); `pyroWaveBitrate` migrated into `bitrate` when PyroWave is chosen (unset or exactly 150 Mbps = the old default → max(current bitrate, 200 Mbps); any other value replaces the bitrate); single rule: choosing PyroWave sets bitrate = max(current, 200 Mbps), leaving it sets the stock default for the mode — in Settings on iPhone/iPad, on tvOS the next time the settings are read (`pyroWaveLastChosen` flag; reset snaps to the list entry at or below the default; below 5 Mbps with PyroWave → 5 Mbps; on 🚧 `feat/ios-tvos-bitrate-flip-refine`: applied only if `bitrate` is unchanged since the last read (`pyroWaveLastBitrate`), so a Bitrate picked in the same Settings visit is kept, and the reset default is for the streamed mode — Apple TV HD streams a 4K setting at 1080p); below 200 Mbps: bitrate label "(PyroWave needs 200+)" + note "PyroWave needs at least 200 Mbps; below that the picture loses detail." (tvOS: Basic Configuration footer) + launch warning "PyroWave is set to N Mbps. It needs at least 200 Mbps; below that the picture loses detail." | ❓ (existing PARITY drift). On 🚧 `feat/pyrowave-auto-bitrate-clients`: the PyroWave bitrate is the total wire budget; the PyroWave default is `defaultWireKbps()` (author image recommendation + critical FEC, headers, audio, control; 1080p60 285, 1440p60 360, 4K60 365 Mbps), never below 200 Mbps — Qt automatic bitrate (also fine-tuned at launch for host FEC / packet size), And/iOS raise to at least it on choosing PyroWave (tvOS: list entry at or above); Qt raises a hand-set bitrate to at least it too (0fd0e8bfa). Help text "Total stream bandwidth, including error correction, packet headers, audio and control." |
| **Hold Last Good PyroWave Frame** | `pyroWaveHoldLastFrame` (all) | off | on/off (holds ≤ 100 ms) | same · under the bitrate (PyroWave chosen) | same · Advanced Settings | same · under PyroWave Bitrate; tvOS Video Options | ✅ (Title Case on all three: it is the shared-core name) |
| **PyroWave GPU boost** | `pyrowavegpuboost` / `checkbox_pyrowave_gpu_boost` / — | off | on/off | "PyroWave GPU boost" · under "Hold Last Good PyroWave Frame" (PyroWave chosen; hidden on macOS) · off; tooltip "Gives the GPU a little work whenever it has been idle for 5 ms, so it doesn't power down between frames and start decoding each one slowly. …"; 🚧 `feat/pyrowave-device-keep-warm` | same · Advanced Settings · off | n/a (Metal/MoltenVK; no clock-down measured on Apple GPUs) | ✅ (sentence case on Qt and Android) |
| **PyroWave link calibration** | `pyrowavepacembps` (Qt, global) / per host (And, iOS) | Automatic (0) | Qt 0–9999 Mbps step 50 | "Calibrate PyroWave…" button + "Packet speed (Mbps)" · Basic Settings | "Calibrate PyroWave Link" · PC menu | "Calibrate PyroWave Link" · PC long-press menu; measures at the bitrate setting while PyroWave is the chosen codec, else at 200 Mbps (as Android), on 🚧 `feat/ios-owner-settings` | ⚠️ Qt label kept: its wizard tests the link and the decoder. ❓ global vs per host (existing PARITY drift) |
| **Enable debug logging** | `debuglogging` (all) | off | on/off | same · Debug logging group | same · Debug logging category | same · Debug logging; tvOS Debug logging group | ✅ |
| **Export logs (ZIP)** | action | — | — | same (+ "Open log folder") | same | same; tvOS n/a | ✅ |
| **Sleep Host** (action) | — | — | — | "Sleep Host" · PC tile menu | was "Sleep host" → "Sleep Host" · PC menu (Title Case like the other PC menu items) | was "Sleep PC" → "Sleep Host" · PC long-press menu | 🔧 |
| **Quit App and Sleep Host** (action) | — | — | — | "Quit App and Sleep Host" · PC tile menu, replaces Sleep Host while the host reports a running app; confirmation dialog of the same title | same · PC menu (replaces Sleep Host while an app runs) | same · PC long-press menu; confirm button "Quit and Sleep" | ✅ on 🚧 `feat/host-sleep-quit-first` (Qt, And, iOS/tvOS): quit via /cancel (Quit App ownership check), stop on failure, then re-read /power-actions/v1 every 500 ms for ≤ 5 s while granted but SleepAvailable=0, then one POST |
| **Other Wake Addresses** (action) | Qt `wakemacs` (per host, hosts settings) / And prefs file `wake_addresses` (per UUID) / iOS `otherWakeAddresses` (NSUserDefaults, per UUID) | none | ≤ 8 MACs | "Other Wake Addresses" · PC tile menu; dialog OK/Cancel; details line "Other Wake Addresses: a, b" | same · PC menu; dialog OK/Cancel; same details line | same · PC long-press menu (iOS + tvOS); alert Cancel/Save; same line under the status | ✅ on 🚧 `feat/wol-extra-addresses` (from RamazanKara/nightjar "Other wake addresses") |
| **YUV 4:4:4** | stock `yuv444` / `checkbox_enable_yuv444` / `enableYUV444` | off | on/off | stock "Enable YUV 4:4:4" (covers PyroWave too) | "YUV 4:4:4 (PyroWave)" · Advanced Settings | "YUV 4:4:4 (PyroWave)" · PyroWave section | ⚠️ Android's and iOS's apply to PyroWave only, so the suffix is accurate; Qt keeps the stock label |

Per-launch virtual-display menu verbs follow each client's stock app menu: Android "Start …"
(stock "Quit Current Game and Start"), iOS "Launch …". Qt has no per-launch menu. ⚠️ kept.

## Settings on one client only

Listed so the names are reserved. If another client adds one of these, reuse the name and key style.

| Client | Label · key · default |
|---|---|
| Qt | "VRR" `enablevrr` off · "Ultra Low Latency VRR" `ultralowlatencyvrr` off · "VRR timing" preset Low Latency / Balanced / Smooth / Custom (+ `vrrbufferpermille`, `vrrtargethundredths`, `vrrhistoryseconds`, `vrrtoleranceus`) · "Reduce judder" `smoothvrrframetiming` on · "High-performance GPU power while streaming" `highperformancegpupower` off · "Trace VRR frames for debugging" `tracevrrframes` off · "Hide VRR buffer limit warnings" `hidevrrbufferwarnings` off · "Show frametime graph while streaming" `showframetimegraph` off · "Video Super Resolution (GPU upscaling)" `videosuperresolution` off · "Spatial audio (surround on headphones and built-in speakers)" `spatialaudiocfg` Disabled · "Enable head-tracking" `headtracking` off · "Packet speed (Mbps)" `pyrowavepacembps` 0 = Automatic · "Drive a Steam Controller (2026) directly (USB, wireless puck or Bluetooth LE)" `steamcontrollerdriver` off (🚧 `feat/qt-steam-controller`; options `steamcontroller*` prefixed "Steam Controller: …", same option wording and choices as Android: gyro and accelerometer, trackpads as DualShock touchpad halves, grip buttons (L4 L5 R4 R5), rumble hold limit, stretch sticks to a full circle, Bluetooth LE pad click boost / pad slide pulse length / haptic master gain (experimental)) · "Pointer region lock" `pointerregionlock` 0 = Automatic (1 Off, 2 Always; Input Settings, below "Optimize mouse for remote desktop instead of games"; applies only in absolute mouse mode; key/values as qiin2333/moonlight-qt; 🚧 `feat/qt-pointer-region-lock-setting`) · "Navigate the UI with a gamepad" `uigamepadnav` on (UI Settings; on = stock upstream behaviour, off stops gamepad buttons/left stick/triggers in Moonlight's windows; 🚧 `feat/qt-gamepad-ui-navigation`, from MoreOrLessSoftware/moonlight-qt) · "Match the display's resolution" `followdisplayres` off + "Match the display's refresh rate" `followdisplayfps` off (Basic Settings, under the Resolution and FPS lists; resolved at launch from the stream's display; 🚧 `feat/qt-follow-display-mode`, idea from qiin2333/moonlight-qt; Android/iOS n/a, see PARITY) · "Read controllers on their own thread" `gamepadpollthread` off (Gamepad Settings, after "Process gamepad input when Moonlight is in the background"; CLI `--gamepad-poll-thread`; 🚧 `feat/qt-gamepad-poll-thread`, from anyosag/LuzLunar; Android/iOS n/a, see PARITY) |
| Android | "Jitter buffer" `jitter_buffer` balanced · "Surround sound configuration" `list_audio_config` 2 (Stereo; choices Stereo / 5.1 Surround Sound / 7.1 Surround Sound / "Auto" = `auto`, shown as "Auto (7.1 · spatial audio)" / "Auto (5.1)" / "Auto (stereo)"; 🚧 `feat/and-surround-auto`, from Delos; Qt/iOS counterparts qt-surround-auto / ios-surround-auto should reuse the wording) · "Ultra Low Latency (experimental)" `checkbox_ultra_low_latency` off (vendor decoder options; not Qt's "Ultra Low Latency VRR") · "Audio output" `list_audio_renderer` audiotrack · "Dolby audio passthrough (AC-3/E-AC-3)" `checkbox_dolby_passthrough` off · "High-quality Dolby audio" `checkbox_dolby_high_quality` off (directly below, dependent on Dolby passthrough; requests the higher Vibeshine Dolby bitrate; 🚧 `feat/cc-dolby-audio-quality`) · Steam Controller (`checkbox_steam_controller_*`, `steam_controller_*`, BLE off; USB always on. Qt has one opt-in switch for all transports, see Qt row) · "Even out Bluetooth trackpad motion" `checkbox_steam_controller_pad_smoothing` off (BLE only; 🚧 `feat/and-steam-pad-smoothing`, jlobue10; Qt counterpart qt-steam-pad-smoothing should reuse the wording) · "Back opens the stream menu" `checkbox_back_stream_menu` on · "PyroWave late frames" `pyrowave_late_frames` balanced · "Video renderer" `video_renderer` auto · "Spatial Dithering" `spatial_dithering` off · "Separate bitrate on metered networks" `checkbox_metered_bitrate` off + "Metered network bitrate" `seekbar_metered_bitrate_kbps` 5000 kbps (0.5–2000 Mbps, stock notches; Basic Settings below "Video bitrate"; 🚧 `feat/and-metered-bitrate`, idea from Moonlight V+; iOS counterpart ios-metered-bitrate should reuse the wording in Title Case) · Not a setting: "Video frame rate" title becomes "Video frame rate (display is 90Hz)" when the frame rate fits no refresh rate the display can switch to for the stream (current resolution up to 60 FPS, any resolution above; 🚧 `feat/and-fps-refresh-mismatch-hint`, Moonlight X; Qt counterpart qt-fps-refresh-mismatch-hint should reuse the wording) |
| iOS | tvOS: "120 Hz HDMI Output" `tv120HzOutput` off (group "120 Hz Output (Experimental)" in the Settings app, after Video Options; 🚧 `feat/ios-tvos-120hz`); with it the Frame Rate list gains "120 FPS" |

## PC details lines

Fork-added lines in the host details (Qt PC tile "View Details", Android PC menu "View Details", iOS/tvOS
PC long-press menu, under the status). Each appears only when the host reports the value.

| Canonical line | Shown when | Accessor (Qt / And / iOS) | Qt | Android | iOS/tvOS | Status |
|---|---|---|---|---|---|---|
| **Host Frame Limiter: …** | `FrameLimiterSupported` (FL-1) | `NvComputer::frameLimiterDescription()` / `ComputerDetails.frameLimiterDescription()` / — | same | same | n/a (overlay only) | ✅ |
| **Host OS: Windows / Linux / macOS / FreeBSD** | `HostPlatform` recognised (HP-1, Vibeshine canary) | `NvComputer::hostPlatform` / `ComputerDetails.hostPlatform` / `TemporaryHost.hostPlatform` (lowercase id or unknown; display via `hostPlatformDisplayName`) | same | same | same (second line of the menu message) | 🚧 `feat/host-platform-serverinfo` |

## Stats overlay

Each client keeps its **stock block** exactly as its upstream has it (Qt: Video stream / Incoming /
Decoding / Rendering frame rate / Host processing latency / drops / network latency / decoding time /
queue delay / rendering time. Android: Video stream / Decoder / Incoming / Rendering frame rate /
drops / network latency / Host processing latency / decoding time. iOS: Video stream (Codec) / drops /
network latency / Host processing latency min/max/avg). Fork lines come after it, in this order:

| # | Canonical line | Shown when | Qt | Android | iOS/tvOS | Status |
|---|---|---|---|---|---|---|
| 1 | PyroWave stat (inside the stock block, after the network drops) | PyroWave stream | "Frames skipped before decoding: N%" → "PyroWave frames with missing packets: n/m" (iOS meaning) on 🚧 `feat/qt-owner-settings` | in line 2's details ("N skipped in last N s"); "PyroWave frames with missing packets: n/m" (iOS meaning) on 🚧 `feat/and-owner-settings` | "PyroWave frames with missing packets: n/m" (the reference wording, owner decision 6; unchanged) | ❓ three different numbers |
| 2 | Client pacing | client pacer active | VRR sessions: "Host pacing: N%", "Frame receive time", "Frame queue / render", "VRR buffer: N ms", "Pacing score: … \| Goal: …" | Vulkan renderer: "Frame pacing: N ms buffer" + "└ locked at N vsyncs/frame, N skipped in last N s" | — | ⚠️ different pacers, platform-specific |
| 3 | **Glass to Glass Latency (estimate): median / p95 / ±bound ms** | capture timing negotiated (Qt also with VRR pacing) | "… ms" (to the actual present); without capture timing "… N ms (to Present)" | "… ms (to display submit)" | "… ms (to display submit)" | ✅ label; suffix is the honest platform measuring point |
| 3a | …unavailable | no samples yet | "Glass to Glass Latency (estimate): N/A" | was ": unavailable" → ": N/A" | was ": unavailable" → ": N/A" | 🔧 |
| 4 | **Host CPU usage: N%** | `HardwareMetricsVersion=1`, overlay on | same | same | same | ✅ |
| 5 | **Host GPU (name): N% load, N% encoder, N °C, VRAM N MB (N%)** | same | "N C" kept: the overlay font ModeSeven has no ° glyph ⚠️ | "N °C" | was "N C" → "N °C" | 🔧 |
| 6 | **Host frame limiter: …** | host reports a frame limiter | same | same | same | ✅ |

The order (stock → 1 → 2 → 3 → 4 → 5 → 6) is the same on all three clients. Fork additions on one client only:

- iOS: "Bitrate: N Mbps" (2nd line; the reference wording for owner decision 7, unchanged) and "Average frame queue delay: N ms" (after host processing;
  Qt's stock label). Owner decision 7: Bitrate line on all clients — Qt "Bitrate: N Mbps" after the
  Video stream line on 🚧 `feat/qt-owner-settings`; Android the same ("Bitrate: N.N Mbps", 2 s window like
  its stock lines) on 🚧 `feat/and-owner-settings`.
- tvOS: "HDMI output: WxH @ N.NN Hz SDR|HDR10" after line 6 while "120 Hz HDMI Output" has switched the HDMI mode (🚧 `feat/ios-tvos-120hz`).
- Android: the decoder line has the Vulkan renderer appended ("Decoder: … · Vulkan …").

## Owner decisions

Decided by the owner on 2026-11-30 (being implemented on `feat/owner-settings-*` branches):

1. **Android virtual display** → three-way list like Qt/iOS (Automatic / Always / Never); new key,
   old boolean migrated (on → Always, off → Automatic).
2. **Host display scale range** → **50–300% in 25% steps on every client** (Android values below 50
   clamp to 50; values above 200 now allowed everywhere).
3. **PyroWave bitrate** → **one bitrate slider everywhere** (no separate `pyroWaveBitrate`): Android and
   iOS use the main video bitrate slider, which widens like Qt's (5–3000 Mbps) while PyroWave is
   chosen; existing `pyroWaveBitrate` values migrate into it. All clients **warn** when PyroWave is
   chosen with a bitrate below 200 Mbps.
4. **PyroWave pace / calibration** → keep as is (Qt global packet speed + wizard; per-host calibration
   on mobile).
5. **Locations** → virtual display, host display scale and auto-reconnect live under **Host Settings**
   on every client (iOS: its Vibeshine Host Options section is the Host Settings equivalent).
6. **PyroWave overlay stat** → one stat on all clients: iOS's "frames with missing packets: n/m".
7. **Bitrate overlay line** → add iOS's "Bitrate" overlay line to Qt and Android.
8. **DualSense haptics default** → **off** on Qt and Android (no exception to "default off").
9. **Metal renderer HDR (macOS)** → owner checked: not an issue; closed.
10. **No client-side bitrate cap for stock codecs** (owner, 2026-11-30): every codec's bitrate setting
    goes up to the same maximum as PyroWave (5–3000 Mbps) on every client, so a user can choose e.g.
    1000 Mbps for HEVC/AV1. Defaults are unchanged (stock default per resolution/fps; PyroWave ≥ 200);
    no launch-time clamp of a stock codec. Limits the host reports (e.g. runtime-bitrate `max_bitrate_kbps`)
    still apply — those are host limits, not client caps. Backlog `bitrate-uncapped`.
    Refinement (coordinator, 2026-11-30): stock codecs (H.264/HEVC/AV1) stop at **2000 Mbps**, PyroWave
    keeps 3000 Mbps — Sunshine/Vibeshine convert a stock encoder's bitrate to bps in an `int`
    (`video.cpp` `config.bitrate * 1000`, NVENC the same), which overflows above ~2147 Mbps; Vibeshine's
    PyroWave path uses double/uint64 and is safe. Runtime-bitrate extended ceiling and Set Bitrate…
    presets end at 2000 Mbps.
