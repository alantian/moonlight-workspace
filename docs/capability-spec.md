# Host-capability rules (client spec)

What each of our clients (Qt, Android, iOS/tvOS) reads from a host to turn a fork feature on, and
what it does on a host that does not advertise it. It covers serverinfo keys, SCM bits, RTSP
DESCRIBE/ANNOUNCE attributes, HTTP endpoints and launch parameters. The goal is the AGENTS.md rule
"feature-detect, never assume": a stock Sunshine or GFE host must see exactly the stock request.

- Wire details of each Vibeshine feature: `docs/vibeshine-client-features.md` (VS§n below).
- PyroWave design: `docs/pyrowave-unified.md`.
- **Test vectors:** `tests/vectors/capability/` in `alantian/moonlight-common-c` (format in its
  `README.md`). Each client's own test reads them, see [Vectors and tests](#vectors-and-tests).

Snapshot: 2026-11-30, read from the code on each fork's `vibe` (Qt `f2615062`, Android
`afcbeb87`, iOS `661a43a`, common-c `b320648`) and from Vibeshine `master 95254e272` /
Sunshine `738edb64` for what hosts send. Rule ids (PW-1, ...) are referenced from the vectors.

## How hosts serialize serverinfo

- Vibeshine writes `bool` values as `true`/`false` (Boost property tree): `VirtualDisplay*`.
  Everything else is an integer: `FrameLimiter*` and `Sleep*` are `1`/`0`, versions are `1`.
- Paired HTTPS only: `PowerActionVersion`, `SleepSupported`, `SleepAllowed`, the PyroWave* keys
  (also only while PyroWave is enabled), and a non-zero `HardwareMetricsVersion`. Unpaired HTTP
  serverinfo still carries the SCM bits, `VirtualDisplay*` and `FrameLimiter*`.
- Stock Sunshine sends none of the fork keys. With `mpeg2_mode`/`h263p_mode` enabled it sets
  `SCM_MPEG2 0x00800000` and `SCM_H263P 0x02000000`, which are the same bits as
  `SCM_PYROWAVE` / `SCM_PYROWAVE_HDR10` (VS§0).
- GFE is recognised by `state` containing `MJOLNIR`. No other host uses that codename.

**Parsing rules (all clients):**
- A *flag* is true if the trimmed value is `true` in any case, or `1`.
- A *version* key counts only when it equals `1`. A later version (`2`) is not v1.
- A missing key means "not supported". A missing key never means "unknown, assume yes".

## Rules

### ID-1: client identity and GFE

| | |
|---|---|
| Rule | `gfe = state contains "MJOLNIR"`. Non-GFE hosts get the real client `uniqueid`; GFE keeps the placeholder `0123456789ABCDEF`. |
| Stock behaviour | GFE: placeholder uid. No fork endpoint is probed (runtime bitrate, metrics). The RTSP 400 "pacing limit" hint is not shown. |
| Clients | Qt `nvcomputer.cpp` `isNvidiaServerSoftware`, `NvHTTP(..., !isNvidiaServerSoftware)`. Android `NvHTTP.updateUniqueId()` / `getComputerDetails()` `nvidiaServer`. iOS `ServerInfoResponse.populateHost` `isNvidiaServerSoftware`, `HttpManager setUseTrueUid:`. |

### PW-1: PyroWave advertised (pre-launch hint)

| | |
|---|---|
| Rule | `(SCM & SCM_PYROWAVE 0x00800000) && (any of PyroWaveWireBudgetVersion / PyroWaveHostLinkMbps / PyroWaveUdpProbeVersion / PyroWaveBandwidthProbeBytes present || SCM & SCM_MASK_PYROWAVE_UNAMBIGUOUS (0x01000000 \| 0x04000000))` |
| Used for | Showing the PyroWave codec as usable for this host, keeping it in the launch format mask, PyroWave SCM bits in the HDR/4:4:4 masks, and calibration (PW-3). |
| Stock behaviour | PyroWave is removed from the client's formats with a warning ("Your host PC doesn't support PyroWave …"). The stock codec choice is unchanged. `SCM_MPEG2`/`SCM_H263P` alone never count. |
| Clients | Qt `NvComputer::isPyroWaveAdvertised()` (`nvcomputer.h`), `Session::validateLaunch`. iOS `ServerInfoResponse isPyroWaveAdvertised`. **Android differs** (finding F1): `(SCM & SCM_MASK_PYROWAVE_UNAMBIGUOUS) != 0` in `NvHTTP.getComputerDetails()` and `NvConnection.startApp()`. |
| Vectors | `sunshine-mpeg2-h263p` (collision), `vibeshine-pyrowave-*`, `edge-pyrowave-*` |

### PW-2: PyroWave offered for this launch (RTSP DESCRIBE, common-c)

| | |
|---|---|
| Rule | `hostPyroWaveCapable = (SCM & SCM_PYROWAVE) && (DESCRIBE contains " PYROWAVE/90000" \|\| "a=x-ss-pyrowave.bitstream:")` (`VideoFormats.c isPyroWaveOfferedBySdp`). For launch-scoped hosts (`s=Amaterasu`), the bitstream id must also be in the v1 family (`LiIsPyroWaveBitstreamCompatible`), otherwise common-c falls back to a stock codec. |
| ANNOUNCE (only after PW-2) | `x-nv-vqos[0].bitStreamFormat=3`, `x-ss-video[0].pyrowaveAdaptiveFec=0`, `…pyrowaveAdaptiveBitrate=0`, `…pyrowaveFeatures=1` (record framing; `\|2` only with compression), `…pyrowaveCompression=1` only if `StreamConfig.pyrowaveCompression`, `…pyrowaveLinkMbps` / `…pyrowavePaceMbps` only when > 0. |
| Stock behaviour | No marker → PyroWave is masked out of the negotiable formats → stock codec, no PyroWave attribute in ANNOUNCE. An MPEG-2 client still gets MPEG-2 from a stock host (`MPV/90000`), but never from Vibeshine's PyroWave bits. |
| Clients | common-c for all three. After the handshake, Qt (`session.cpp`) and iOS (`Connection.m`) log a warning when the bitstream id is empty or not v1. Android logs only the id (finding F8). |
| Vectors | `describe/*` (checked by common-c's ctest) |

### PW-3: PyroWave link calibration (UDP probe)

| | |
|---|---|
| Rule | `PW-1 && PyroWaveUdpProbeVersion == 1 && PyroWaveWireBudgetVersion == 1`. The calibration action also needs the host paired, online and idle (`currentgame == 0`). The calibrator checks `PyroWaveUdpProbeBurstVersion == 1` for the frame-pace step and uses `PyroWaveUdpHandshakeVersion == 1` when present. |
| Endpoints | `GET /pyrowave-udp-probe` (HTTPS, paired). Qt also uses `GET /pyrowave-bandwidth-probe`. |
| ANNOUNCE | `x-ss-video[0].pyrowavePaceMbps` = the calibrated pace, only when PyroWave was negotiated. |
| Stock behaviour | No menu entry. The link-speed hint is used instead. |
| Clients | Qt `NvComputer::canCalibratePyroWave()`. On Windows Qt also requires `PyroWaveUdpHandshakeVersion == 1` (finding F4). Android `ComputerDetails.canCalibratePyroWave()` (on top of its PW-1 variant, F1). iOS `pyroWaveCalibrationSupported`. |

### PW-4: PyroWave host link and compression

| | |
|---|---|
| Rule | `PyroWaveHostLinkMbps`: an unsigned value, 0 = unknown. Used for a launch warning and to cap calibration. `PyroWaveCompressionVersion`: compression may be offered only on an exact version match. No host advertises it today, and Vibeshine answers 400 to `pyrowaveCompression≠0`. |
| Clients | Qt: link ≤ 400000 accepted (`nvcomputer.cpp`); the compression version is parsed but `StreamConfig.pyrowaveCompression` is never set. Android / iOS: link read by the calibrator (iOS caps it at 3000 Mbps); compression is not parsed. |

### VD-1: virtual display, scale, HDR

| | |
|---|---|
| Rule | `capable = flag(VirtualDisplayCapable)`; `driver_ready = capable && flag(VirtualDisplayDriverReady)`; `hdr = capable && flag(VirtualDisplayHDRCapable)`. |
| Launch params | Only when `capable`: `&virtualDisplay=1` (user chose Always), `&virtualDisplay=0` (user chose Never), omitted for Auto / Host decides; `&scaleFactor=<n>` only when n > 0 and n ≠ 100. |
| Stock behaviour | Neither parameter is sent, and the launch is byte-for-byte stock. Qt logs "Host does not advertise VirtualDisplayCapable"; Android shows a toast if Always was chosen. |
| Driver not ready | Qt and iOS **omit** `virtualDisplay=1` and warn that the default display is used. Android's interactive launches ask first (`UiHelper.displayVdisplayConfirmationDialog`, `AppView.java` 488/519/822). Launches from a shortcut (`ShortcutTrampoline.java` 402-403) skip that check, send `virtualDisplay=1` and only warn "may fall back" (finding F3). |
| Clients | Qt `Session` (`m_VirtualDisplayRequest`), Android `NvHTTP.getVirtualDisplayQueryParameters`, iOS `StreamManager resolveVirtualDisplayOptions` + `HttpManager vibeshineLaunchParameters`. |

### SL-1: host sleep (power actions v1)

| | |
|---|---|
| Rule | serverinfo `PowerActionVersion == 1 && SleepSupported == 1 && SleepAllowed == 1` (integers on the wire). |
| Endpoints | `GET /power-actions/v1` (discovery: needs `SleepAvailable == 1`, `SleepToken` 64 lowercase hex; Qt also requires `SleepActiveSessionPolicy == idle-only`), then `POST /power-actions/v1/sleep?token=<tok>` → status 202 with `SleepAccepted == 1`. Pinned paired HTTPS only. No automatic retry. |
| Stock behaviour | No "Sleep host" entry. Nothing is requested. |
| Clients | Qt `PowerActions::advertised` (exact `"1"`, root `status_code == 200`, a duplicate `Sleep*` field rejects). iOS `intValue == 1`. **Android** `ComputerDetails.canRequestHostSleep()` parses `SleepSupported`/`SleepAllowed` as flags, so it also accepts `true` (finding F2). |

### HM-1: hardware metrics

| | |
|---|---|
| Rule | `HardwareMetricsVersion == 1` (paired HTTPS; Vibeshine sends `0` otherwise), not GFE, a pinned certificate. |
| Endpoint | `GET /api/hardware-metrics` (JSON `version == 1`, `interval_ms`), polled only while the stats overlay is visible. |
| Constants | Poll every `max(2 s, interval_ms)`. Back off ×2 up to 30 s on 503 / transport errors / 409 within the first 15 s. Stop on 403, or on 409 after 15 s. |
| Stock behaviour | Never requested. |
| Clients | Qt `HostRuntimeControl` (also stops for GFE / no cert). iOS `HostRuntimeControl.m` (`hostMetricsSupported && cert && !GFE`). Android `HostRuntimeControl.java` starts metrics before its GFE check (harmless: GFE never sends version 1). |

### RB-1: runtime bitrate (ABR capabilities)

| | |
|---|---|
| Rule | No serverinfo key. One `GET /api/abr/capabilities` per stream (not GFE, pinned cert). Supported only if status 200 and the JSON `features` array contains `"runtime_bitrate"`. A non-JSON body (stock Sunshine: HTTP 200 + XML `<root status_code="404"/>`) is unsupported, without an error log. |
| Endpoint | `GET /bitrate?bitrate=<kbps>`; the reply's `<bitrate>` is what the host applied. |
| Constants | Min 500 kbps. Cap 500000 kbps, raised to `min(max_bitrate_kbps, 2000000)` if the capabilities advertise more, or to 2000000 after the host applied a request above 500000 unclamped. Step ≈10 %, at least 1 Mbps, rounded to whole Mbps above 5 Mbps. Request timeout 5 s. |
| Stock behaviour | 404 → "This host does not support changing the bitrate while streaming"; no `/bitrate` request is ever sent. |
| Clients | Qt / Android / iOS `HostRuntimeControl` (same constants). |

### FL-1: host frame limiter (informational)

| | |
|---|---|
| Rule | Only if `flag(FrameLimiterSupported)`: text `On (<limit>)` when `flag(FrameLimiterEnabled)`, else `On for virtual displays (<limit>)` when `flag(VirtualDisplayFrameLimiterEnabled)`, else `Off`. `<limit>` = `FrameLimiterFpsLimitMilliHz / 1000` with up to 6 significant digits + ` FPS`, or `stream FPS` when 0. |
| Stock behaviour | No line in the overlay or details. |
| Clients | Qt `NvComputer::frameLimiterDescription()`, Android `ComputerDetails.frameLimiterDescription()`, iOS `ServerInfoResponse frameLimiterDescription`. Same wording in all three. |

### HP-1: host platform (informational)

| | |
|---|---|
| Rule | `HostPlatform` trimmed and lowercased; one of `windows`, `linux`, `macos`, `freebsd` is the host OS, anything else (absent, empty, unrecognised) is unknown. Sent by Vibeshine canary (`c6c5acf4b`, VS§25.9) on paired and unpaired serverinfo, no negotiation. |
| Used for | A "Host OS: <name>" line (Windows / Linux / macOS / FreeBSD) in the PC details (Qt "View Details", Android "View Details", iOS/tvOS long-press menu status). Nothing else yet; host-specific shortcuts are a separate item. |
| Stock behaviour | Stock Sunshine, GFE, Vibeshine master and older canary omit it: unknown, no line, no behaviour change. |
| Clients | Qt `NvComputer::hostPlatform` / `parseHostPlatform()` / `hostPlatformDisplayName()` (empty = unknown). Android `ComputerDetails.hostPlatform` / `parseHostPlatform()` / `hostPlatformDisplayName()` (null = unknown). iOS `TemporaryHost.hostPlatform` (`ServerInfoResponse parseHostPlatform:`, `hostPlatformDisplayName`; nil = unknown). Not persisted (refreshed by every serverinfo poll). |
| Vectors | key `host_platform` on every serverinfo vector; `vibeshine-canary-host-platform` (macos), `edge-host-platform-spelling` (` FreeBSD ` → freebsd), `edge-host-platform-unrecognised` (haiku → unknown) |

### RS-1: remote-session host controls

| | |
|---|---|
| Rule | An app whose UUID is `9a1c5a25-58fe-40e0-b9aa-7d3f0000000N` (case-insensitive, exactly that length, N = 1…7) is a host control: 1 Resume, 2 Disconnect Monitor, 3 Disconnect Input, 4 Terminate, 5 Remote Monitor, 6 Remote Input, 7 Running Game. 2–4 are actions: `/launch` answers 410 with a message instead of a stream. Host-control launches send `&appuuid=<uuid>`; normal launches send only `appid`. |
| Stock behaviour | Stock hosts never send these UUIDs, so app lists are unchanged. |
| Clients | Qt `NvApp::hostControl()`, Android `NvApp.getHostControl()`, iOS `TemporaryApp hostControl`. |

### LW-1: launch warnings

| | |
|---|---|
| Rule | Read `clientWarning` (+ optional `clientWarningMessage`) only from a successful `/launch` or `/resume` that started a stream. The known code `virtual_display_disabled_by_client` gets local text. Host text is shown as plain text, at most 512 UTF-8 bytes. |
| Stock behaviour | The fields are absent, so nothing is shown. |
| Clients | Qt `LaunchWarning::parse` (also rejects duplicates, DTDs and responses > 16 KiB). Android reads the fields in `NvHTTP.launchApp` without response-size, duplicate or `gamesession` checks, and `Game.displayClientWarning` strips Cc/Cf characters, collapses whitespace and truncates to 300 characters + "…" (finding F7). iOS `StreamManager handleClientWarningInResponse` (512-byte limit). |

### CM-1: controller model in the arrival (RTSP DESCRIBE, common-c)

| | |
|---|---|
| Rule | The controller-arrival `type` byte carries the family (`LI_CTYPE_*`) in the low nibble and a model (`LI_CMODEL_*`, Sunshine's `platf::gamepad_model_t`: 1 Xbox 360, 2 Xbox One, 3 Xbox Series, 4 DualShock 4, 5 DualSense, 6 Switch Pro) in the high nibble only when the host is Sunshine (`IS_SUNSHINE()`) and `a=x-ss-general.featureFlags` has `LI_FF_CONTROLLER_MODEL` (0x04). Clients always pack `LI_CTYPE_WITH_MODEL(family, model)`, with a model only when it agrees with the family; common-c strips the nibble for every other host. Family checks (speaker PCM on `LI_CTYPE_PS`) use `LI_CTYPE_FAMILY()`. SunshineStream/Sunshine@6537135 (#6251). |
| Stock behaviour | Older Sunshine, Vibeshine (featureFlags 0x01/0x02 as of 9a05afeb9) and GFE (no arrival packet) get the plain family byte as before. |
| Clients | common-c `sendControllerArrivalEvent` (tests/test_controller_model.c). Qt `ControllerModel::arrivalType()` (SDL controller type; Xbox Series by mapped Share button or VID 045e PID 0b12/0b13). Android `MoonBridge.guessControllerModel()` (SDL controller list by VID/PID) + `ControllerModel.pack()`. iOS: not yet (ios-controller-model-arrival). Automatic, no setting. |

### Other launch parameters (no gate: ignored by stock hosts)

| Param | Rule | Clients |
|---|---|---|
| `clientVrrRequested=1` | user opt-in, default off | Qt also sends it whenever its VRR pacer is active (finding F6). Android, iOS: the setting only. |
| `clientName=<name>` | sent when known | Qt percent-encodes it. Android strips `&=#%+?` and control characters and truncates to 64. iOS `queryEscapedClientName`. |
| `psmap=<mask>` | PlayStation controller bitmask | Qt always sends it, even `psmap=0`. Android and iOS send it only when non-zero (finding F5). |
| `gcpersist` | stock parameter | all |

### Client-declared extensions (not host-gated)

These are offered by the client and are harmless on stock hosts, so there is no host check:
`x-ml-general.featureFlags` (`ML_FF_HAPTICS_PCM`, `ML_FF_CONTROLLER_SPEAKER_PCM`, Sunshine
hosts only), controller caps `LI_CCAP_*` (check per controller type, VS§0), and
`x-ml-video.captureTiming=1` (common-c, Sunshine ≥ 7.1.431, used only when DESCRIBE has
`a=x-ss-video.captureTiming:1` exactly once). The AC-3/E-AC-3 offer is `x-ss-audio-codec-accept`
in ANNOUNCE, sent only after a single `a=x-ss-audio-codec-offer:` line in DESCRIBE and an app
opt-in (Android).

## Endpoint summary

| Endpoint | Gate | Notes |
|---|---|---|
| `GET /serverinfo` | — | HTTPS when paired (fork keys only there). |
| `GET /launch`, `/resume` + fork params | VD-1, RS-1, LW-1 | |
| `GET /api/abr/capabilities` | RB-1 (no key) | 404 on stock (HTTP 200 + XML `status_code="404"` body on Sunshine). |
| `GET /bitrate?bitrate=` | RB-1 capabilities | |
| `GET /api/hardware-metrics` | HM-1 | |
| `GET /power-actions/v1`, `POST /power-actions/v1/sleep?token=` | SL-1 | |
| `GET /pyrowave-udp-probe`, `GET /pyrowave-bandwidth-probe` (Qt) | PW-3 | |

## Findings: inconsistencies between clients

None of these is a stock-host regression: on a stock or current Vibeshine host all three clients
decide the same way (vectors `gfe`, `sunshine`, `sunshine-mpeg2-h263p`, `vibeshine-*`). Where a
synthetic vector exposes a difference, the expected value is recorded as a `key@<client>=`
override, so the test passes and the difference stays visible. These findings are listed, not
fixed.

| # | Area | Difference | Vector |
|---|---|---|---|
| F1 | PW-1 PyroWave advertised | Android uses `SCM & (0x01000000\|0x04000000)`: it ignores the PyroWave* serverinfo keys and does not require `SCM_PYROWAVE`. Qt/iOS: `SCM_PYROWAVE && (key \|\| unambiguous bit)`. A host with the base bit + keys only is "no PyroWave" on Android. A host with a 4:4:4 bit but no base bit is "PyroWave" on Android only. Vibeshine sets all four bits, so this is latent. Also affects Android calibration (PW-3). **Fixed** on Android `feat/and-capability-fixes` `ef80a15b` (merged: android `9b5341f8`, common-c `285ee2b`). | `edge-pyrowave-base-bit-with-keys`, `edge-pyrowave-444-bit-only` |
| F2 | SL-1 sleep | Android parses `SleepSupported`/`SleepAllowed` as booleans (accepts `true`). Qt requires exactly `1`, and iOS `intValue == 1`. Hosts send integers, so this is latent. **Fixed** on Android `feat/and-capability-fixes` `ef80a15b` (merged: android `9b5341f8`, common-c `285ee2b`). | `edge-flag-spellings` |
| F3 | VD-1 driver not ready | Android's interactive paths ask for confirmation first (`UiHelper.displayVdisplayConfirmationDialog` from `AppView.java` 488/519/822). Only `ShortcutTrampoline.java` 402-403 skips it: with the global "Use Virtual Display" preference on and `VirtualDisplayDriverReady=false`, it still sends `virtualDisplay=1` and only warns. Qt and iOS omit it and use the host default. **Fixed** on Android `feat/and-capability-fixes` `ef80a15b` (merged: android `9b5341f8`, common-c `285ee2b`). | not covered (launch URL) |
| F4 | PW-3 calibration | Qt on Windows also requires `PyroWaveUdpHandshakeVersion == 1`. Android/iOS and Qt on other platforms do not. Vibeshine sends it together with the probe version. | (vectors always include it) |
| F5 | `psmap` | Qt always sends `&psmap=<mask>` (also 0). Android and iOS omit it when 0. Stock hosts ignore it. | not covered (launch URL) |
| F6 | `clientVrrRequested` | Qt sends it when the user setting is on **or** its VRR pacer is active. Mobile clients send it only for the setting (they have no app-driven VRR pacer). | — |
| F7 | LW-1 launch warnings | Android sanitises the displayed text (`Game.java` 3185-3204 strips Cc/Cf, collapses whitespace) but **truncates** it to 300 characters + "…", whereas Qt and iOS **drop** host text over 512 UTF-8 bytes. `NvHTTP.java` 978-980 has no response-size, duplicate-field or `gamesession` checks (Qt `LaunchWarning::parse` has all three). `NvConnection.java` 505-506 logs the raw message with no length limit. **Fixed** on Android `feat/and-capability-fixes` `ef80a15b` (merged: android `9b5341f8`, common-c `285ee2b`). | not covered (launch response) |
| F8 | PW-2 bitstream id | Qt and iOS log a warning when a non-launch-scoped host advertises a non-v1 or empty bitstream id. Android only logs the id. common-c negotiates PyroWave either way. **Fixed** on Android `feat/and-capability-fixes` `ef80a15b` (merged: android `9b5341f8`, common-c `285ee2b`). | `describe/vibeshine-pyrowave-unknown-bitstream` |
| F9 | Docs vs code | `docs/vibeshine-client-features.md` §0 asks for the rtpmap **and** the bitstream attribute. common-c accepts **either** (`isPyroWaveOfferedBySdp`, deliberate for bitstream-only `s=Amaterasu` hosts). Fixed in the doc on 2026-11-30 (now "rtpmap or bitstream attribute, with SCM_PYROWAVE"). | `describe/*` |
| F10 | PW-4 compression | Qt parses `PyroWaveCompressionVersion` but never sets `pyrowaveCompression`. Android/iOS don't parse it. No host advertises it. | — |

## Vectors and tests

**Location.** The vectors are in `alantian/moonlight-common-c` under `tests/vectors/capability/`:

- Every client pins common-c as a submodule at the same commit, so each client's tests and CI can
  read the same files without a workspace checkout (Qt `moonlight-common-c/moonlight-common-c`,
  Android `app/src/main/jni/moonlight-core/moonlight-common-c`, iOS `moonlight-common/moonlight-common-c`).
- The vectors are versioned with the protocol constants they exercise (SCM bits, DESCRIBE parsing).
- `mine/moonlight-pyrowave` is PyroWave-only.
- The workspace is not available in client CI.

**Contents.** All data is synthetic: 192.0.2.0/24 addresses, locally administered MACs and
placeholder ids.

| Vector | Host |
|---|---|
| `serverinfo/gfe` | stock GFE 3.28 (paired) |
| `serverinfo/sunshine` | stock Sunshine (paired) |
| `serverinfo/sunshine-mpeg2-h263p` | stock Sunshine with the colliding MPEG-2/H.263+ bits |
| `serverinfo/vibeshine-stable` | Vibeshine, PyroWave off: virtual display, sleep, metrics, limiter |
| `serverinfo/vibeshine-pyrowave-probe` | Vibeshine with PyroWave + UDP probe (all PyroWave* keys) |
| `serverinfo/vibeshine-pyrowave-unpaired-http` | the same host over HTTP before pairing |
| `serverinfo/vibeshine-canary-host-platform` | Vibeshine canary with `HostPlatform` = macos (HP-1) |
| `serverinfo/edge-*` | synthetic edges for F1, F2 and flag spellings / future versions; HP-1 spelling and unrecognised value |
| `describe/*` | DESCRIBE for stock, MPEG-2, Vibeshine stable (E-AC-3 offer), PyroWave, unknown bitstream, launch-scoped `s=Amaterasu` with an incompatible id (stock fallback) |
| `apps/host-controls` | RS-1 UUIDs, including near misses |

**Tests.**

| Client | Test | Run by |
|---|---|---|
| common-c | `tests/test_capability_vectors.c`: the DESCRIBE decisions (PW-2, codec choice, audio offer) and MANIFEST integrity | ctest with `BUILD_ABI_REGRESSION_TESTS=ON` (CI job "Steam Controller regressions") |
| Qt | `app/backend/capabilityselftest.cpp` runs NvComputer / NvApp over serverinfo + apps (vectors embedded via `app/capabilityvectors.qrc`) | the `MOONLIGHT_QML_SELFTEST=1` self-test, so `tools/build-qt.sh` |
| Android | `app/src/test/java/com/limelight/nvstream/http/CapabilityVectorsTest.java` (JUnit 4 + kXML2) runs `NvHTTP.getComputerDetails()` / `NvApp` | `testNonRootDebugUnitTest` (default in `tools/build-android.sh` now), CI `gradlew build`, merge gate `build connectedCheck` |
| iOS | `MoonlightTests/CapabilityVectorsTests.m` (XCTest, hosted in the app; vectors copied into the test bundle as a folder reference) runs `ServerInfoResponse populateHost:` / `hardwareMetricsSupported` / `frameLimiterDescription` and `TemporaryApp hostControl` over `serverinfo/` + `apps/` | `MoonlightTests` (iOS) and `MoonlightTVTests` (tvOS) in the fork's `test.yml` workflow (`feat/ios-xctest`) |

**Not covered yet:** launch-URL vectors (VD-1 parameters, `psmap`, `clientName` encoding) and
launch-response vectors (LW-1). The URL builders are inline in network code in all three clients
(Qt `NvHTTP::startApp`, Android `NvHTTP.launchApp`, iOS `HttpManager`). Each needs a small
pure-function split before it can be tested without a host.

**Adding a vector:** add the files and a MANIFEST line in common-c. For Qt, also add the files to
`app/capabilityvectors.qrc` (the self-test fails on a missing file). Then bump the common-c
submodule in the clients.
