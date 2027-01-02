# Vibeshine features a Moonlight client can use: a client-side spec

Last reviewed: master 2512c9ca1, canary 4e450f258 (2027-01-02, see §25.14)

See also the [Amaterasu and Tsuki fork surveys](nonary-rust.md) for original client features and cherry-pick leads.

Scope: everything Vibeshine (Nonary/vibeshine) exposes **on the wire** that a Moonlight
client (alantian/moonlight-qt, alantian/moonlight-android, and their moonlight-common-c)
can use, and how to use each one **without breaking stock Sunshine or GFE hosts**.

Source snapshot used for this analysis:

| Repo | Ref |
|---|---|
| Vibeshine `master` | `95254e272` (2.18.9 stable + CI) |
| Vibeshine `origin/canary` | 210 commits ahead of master; tip `63f1fcbd2` (2026-12-02); §1-§25.8 were written at `55001b69a`, §25.9 covers the delta |
| Sunshine (SunshineStream/Sunshine) | `738edb64` |
| Merge-base Vibeshine/Sunshine | `2db7176f7` (2026-05-19). That gives 2316 Vibeshine commits; `src/` alone is +182k/-6.6k lines |
| Vibeshine's common-c submodule pin | `Nonary/moonlight-common-c@4ea115e8` (2026-09-19). Nonary master `0577df8` is 102 commits ahead |
| Upstream moonlight-common-c | `b618ef2` (2026-11-27) |
| PyroWave vendored by Vibeshine | `186f0393` (ref-repos/libs/pyrowave is at `a32b05e`, 48 commits later) |

All file:line references are in `ref-repos/servers/vibeshine` at master unless marked
*canary*. The `sunshine` remote was added to the Vibeshine clone, so you can run
`git diff 2db7176f7 HEAD`.

---

## 0. Read this first: wire-value collisions with upstream Sunshine

**Upstream Sunshine and upstream common-c have now assigned the same wire values that
Vibeshine uses for PyroWave.**

| Wire item | Vibeshine meaning | Upstream Sunshine meaning (since `5f7d08e8`, 2026-11-22) / upstream common-c (`b4ee1ce`, 2026-11-22) |
|---|---|---|
| `ServerCodecModeSupport` bit `0x00800000` | `SCM_PYROWAVE` | `SCM_MPEG2` |
| `ServerCodecModeSupport` bit `0x02000000` | `SCM_PYROWAVE_HDR10` | `SCM_H263P` |
| `x-nv-vqos[0].bitStreamFormat=3` | PyroWave | MPEG-2 (`format_mpeg2`, sunshine `src/video.h:42`); `4` = H.263+ |
| client-local `VIDEO_FORMAT_0x10000` | `VIDEO_FORMAT_PYROWAVE` | `VIDEO_FORMAT_MPEG2` |
| client-local `VIDEO_FORMAT_0x40000` | `VIDEO_FORMAT_PYROWAVE_HDR10` | `VIDEO_FORMAT_H263P` |

Consequences:
* Nonary's common-c (`src/RtspConnection.c:1161-1163`) decides that PyroWave is offered
  from `serverCodecModeSupport & SCM_PYROWAVE` alone. It only uses the bitstream ID as an
  extra check for "Amaterasu" hosts. Take a stock Sunshine host with `mpeg2_mode=2` and a
  client user who picks PyroWave: the client sends `bitStreamFormat=3` and receives MPEG-2.
  Upstream defaults `mpeg2_mode`/`h263p_mode` to 0, so the risk is latent, not yet common.
* Merging upstream common-c into a PyroWave-carrying fork gives a **hard `#define`
  collision** in `Limelight.h`. Nonary's merge `064a4af` predates `b4ee1ce`, so it has not
  hit this yet.

**Required client rule (all PyroWave paths):** treat PyroWave as available only when
**both** of these hold:
1. `/serverinfo` (paired HTTPS) has `PyroWaveWireBudgetVersion` (or any `PyroWave*` key),
   or SCM bits `0x01000000|0x04000000`. Upstream does not use those two bits yet, and
   Vibeshine always sets all four PyroWave bits together (`SCM_MASK_PYROWAVE`,
   `src/nvhttp.cpp:4121-4125`).
2. RTSP DESCRIBE has `a=rtpmap:99 PYROWAVE/90000` **or** `a=x-ss-pyrowave.bitstream:<id>`,
   with `SCM_PYROWAVE` set (common-c `isPyroWaveOfferedBySdp`; Vibeshine sends both, bitstream-only
   hosts such as `s=Amaterasu` send just the attribute)
   (`src/rtsp.cpp:1842-1846`). A stock host sends `a=rtpmap:98 MPV/90000` for MPEG-2 instead.

When you merge upstream common-c, renumber the *client-local* `VIDEO_FORMAT_PYROWAVE*`
values, which never go on the wire, to a free range. Disambiguate the shared wire values
(SCM bits and bitStreamFormat 3) with the rule above. Decide early whether to support
MPEG-2/H.263+ as well.

A smaller overlap: control type `0x5502` is "Set RGB LED" host to client and
`SS_FRAME_FEC_STATUS` client to host. That is already the case upstream and is harmless.
Speaker capability `0x4000` is `LI_CCAP_STEAM_ATTRIBUTES` for `LI_CTYPE_STEAM` and
`LI_CCAP_PS_SPEAKER_PCM` for `LI_CTYPE_PS`, so always check it **per controller type**.

---

## 1. Summary table

Effort is where the client work lands. CC = common-c, Qt = moonlight-qt, And = moonlight-android.

| # | Feature | Opt-in | Detect on host | Work | Priority |
|---|---|---|---|---|---|
| 2 | PyroWave codec | ANNOUNCE `bitStreamFormat=3` + `pyrowaveFeatures=1` | §0 rule | CC + Qt (Vulkan decoder) + And (Vulkan, later) | **P1** (Qt) / P2 (And) |
| 3 | PyroWave UDP link calibration | `GET /pyrowave-udp-probe` | `PyroWaveUdpProbeVersion=1` | Qt/And | P2 |
| 4 | VRR capture request | `/launch ... &clientVrrRequested=1` | none (ignored by stock) | Qt/And (+ client VRR pacing) | **P1** |
| 5 | Virtual display / scale / client name | `/launch &virtualDisplay= &scaleFactor= &clientName=` | `VirtualDisplayCapable`, `VirtualDisplayDriverReady`, `VirtualDisplayHDRCapable` | Qt/And | **P1** |
| 6 | Client warnings | read `clientWarning`(+`clientWarningMessage` canary) in launch/resume XML | field present | Qt/And | P1 (small) |
| 7 | Remote Monitor / Remote Input / multi-client | launch synthetic apps | synthetic UUID prefix | none required; optional UX | P2 |
| 8 | Runtime bitrate + ABR | `GET /bitrate?bitrate=kbps`, `GET /api/abr/capabilities` | ABR JSON / 404 on stock | Qt/And (+ optional ABR loop) | P2 |
| 9 | Host frame limiter info | read-only serverinfo | `FrameLimiterSupported` | Qt/And UI | P3 |
| 10 | Host sleep | `/power-actions/v1` + POST `/sleep?token=` | `PowerActionVersion=1 & SleepSupported & SleepAllowed` | Qt/And | P2 |
| 11 | Hardware metrics | `GET /api/hardware-metrics` (JSON) | `HardwareMetricsVersion=1` (HTTPS) | Qt/And overlay | P2 |
| 12 | DualSense waveform haptics (actuator PCM) | `ML_FF_HAPTICS_PCM` + `LI_CCAP_HAPTICS_PCM`, ctrl `0x5601` | none needed (stock never sends) | CC + Qt (+And) | **P1** if you use DualSense |
| 13 | DualSense speaker PCM | `ML_FF_CONTROLLER_SPEAKER_PCM` + `LI_CCAP_PS_SPEAKER_PCM` + owner binding `0x55000009`, ctrl `0x5602` | same | CC + Qt | P3 |
| 14 | PlayStation launch hint | `/launch &psmap=<mask>` | none | Qt/And (1 line) | P2 (trivial) |
| 15 | Steam Controller 2026 | `LI_CTYPE_STEAM`, caps `0x200..0x4000`, ctrl `0x5504/0x5505`, input `0x55000008` | none needed | CC + And (jlobue10) / Qt | P3 |
| 16 | Dolby AC-3/E-AC-3 audio | ANNOUNCE `x-ss-audio-codec-accept` echoing DESCRIBE `x-ss-audio-codec-offer` | DESCRIBE attribute | CC + Qt/And decoder/passthrough | P2 (And passthrough) / P3 |
| 17 | Capture-timing metadata (*canary*) | ANNOUNCE `x-ml-video.captureTiming=1`; ctrl `0x5510/0x5511` | DESCRIBE `x-ss-video.captureTiming:1` | CC (+Qt stats/pacing) | P2 |
| 18 | Host adaptive pacing via FEC status | stock `ML_FF_FEC_STATUS` | n/a | **none** (stock common-c already sends) | done |
| 19 | `gcpersist` (keep controllers attached) | stock launch param | n/a | none (already in official clients) | done |
| 20 | App list extras | `UUID`, `ArtVersion`; `/launch` and `/appasset` accept `appuuid` | field present | Qt/And (cache key) | P3 |
| 21 | Input geometry versioning | host-internal | n/a | **none** | n/a |
| — | Not present | clipboard, client-to-host microphone, new pairing modes / OTP, HDR metadata format changes | — | — | — |

---

## 2. PyroWave codec

**What:** Themaister's intra-only GPU wavelet codec (Vulkan compute, CDF 9/7, 64x64 blocks,
exact rate control). Every frame is independent: no IDR or RFI, and a loss blurs detail
rather than corrupting later frames. It is meant for wired LAN at about 200+ Mbps.
Profiles: 8-bit 4:2:0, 8-bit 4:4:4, 10-bit 4:2:0 (HDR10), 10-bit 4:4:4.

**Spec:** `docs/pyrowave-protocol.md`. It is shared verbatim with Nonary/moonlight-qt as
`docs/pyrowave-protocol.md`; its §Compatibility explains framing and §Partial frames
explains recovery.

**Host code:**
* Wire constants: `src/pyrowave_protocol.h` (SCM bits, `BITSTREAM_FORMAT=3`, `BITSTREAM_ID="186f0393"`, `FEATURE_RECORD_FRAMING=0x1`, `EXTRA_FLAG_RECORD_START=0x80`)
* serverinfo: `src/nvhttp.cpp:4119-4143`
* DESCRIBE: `src/rtsp.cpp:1842-1846`
* ANNOUNCE parse: `src/rtsp.cpp:2165-2207` (`pyrowaveFeatures`, `pyrowaveAdaptiveFec`, `pyrowaveLinkMbps`, `pyrowavePaceMbps`; nonzero `pyrowaveHybrid`/`pyrowaveCompression` gets 400)
* 10-bit / HDR selection: `src/rtsp.cpp:2209-2235`
* Encoder and policy: `src/pyrowave_*.{h,cpp}`, `src/platform/windows/pyrowave_encode.cpp`, `src/video.cpp`
* Introduced in `10b48f95e` (2026-09-24, "add the wire protocol, frame framing and rate budget")

**Negotiation:**
1. serverinfo `ServerCodecModeSupport` |= `0x00800000|0x01000000|0x02000000|0x04000000`.
   Paired HTTPS also sends `PyroWaveHostLinkMbps`, `PyroWaveBandwidthProbeBytes=33554432`,
   `PyroWaveWireBudgetVersion=1`, `PyroWaveUdpProbeVersion=1`, `PyroWaveUdpHandshakeVersion=1`,
   `PyroWaveUdpProbeBurstVersion=1`, `PyroWaveCriticalFecPercentage`, `PyroWaveMinParityShards=2`.
2. DESCRIBE: `a=rtpmap:99 PYROWAVE/90000` (marker only) + `a=x-ss-pyrowave.bitstream:186f0393`.
3. ANNOUNCE (client): `x-nv-vqos[0].bitStreamFormat=3`, stock `chromaSamplingType`
   (1 = 4:4:4) and `dynamicRangeMode` (1 = 10-bit), `x-ss-video[0].pyrowaveFeatures=1`
   (record framing). Optional: `pyrowaveLinkMbps` (client wired link speed) and
   `pyrowavePaceMbps` (calibrated pace). Aurora's `pyrowaveAdaptiveFec=0` /
   `pyrowaveAdaptiveBitrate=0` also select record framing.
4. Transport: normal RTP + `NV_VIDEO_PACKET` + up to 4 FEC blocks + optional AES-GCM.
   Changes from stock:
   * The 8-byte short frame header's last 2 bytes hold the critical-packet count (LE).
   * `extraFlags & 0x80` marks shards that start with a record.
   * frameType is always 2.
   * Record framing: an 8-byte sequence header, then block records in any order, then
     padding records `0xFFFFFFFF, N, N*0`.
   * Length-prefixed framing is the fallback when no feature or attribute is sent.
5. The host ignores IDR and RFI requests for PyroWave. It sends the usual HDR-mode control
   messages, and `encoderCscMode` behaves as for other codecs.

**Client changes:**
* **CC:**
  * Add the constants. Renumber the client-local `VIDEO_FORMAT_*` values (§0).
  * Codec selection must require the DESCRIBE markers (§0).
  * Emit the ANNOUNCE attributes, but only when `IS_SUNSHINE()` and PyroWave was negotiated.
  * Depacketizer:
    * Never wait for an IDR.
    * Pass `extraFlags 0x80` up as `BUFFER_TYPE_RECORD_START (0x05)`.
    * Deliver frames with lost shards as `BUFFER_TYPE_LOST (0x04)`, zero-filled, rather
      than dropping them.
    * Expose `DECODE_UNIT.pyrowaveCriticalPackets`.
    * Add the deadline callback `LiSetVideoReassemblyDeadlineCallback()`.
    * Disable RFI and IDR requests.
  * Nonary/moonlight-common-c master already implements all of this (`src/Limelight.h`,
    `src/RtspConnection.c:1153-1210`, `src/VideoDepacketizer.c`, `src/RtpVideoQueue.c`).
    Cherry-pick from there rather than re-deriving it.
* **Qt:**
  * Vulkan decoder backend: vendor pyrowave at **exactly** the host's bitstream commit.
    Warn on an `x-ss-pyrowave.bitstream` mismatch: the bitstream has no version field.
    Upstream froze bitstream v1 on 2026-10-03. Between `186f0393` and `a32b05e` only enum
    names and a `PWV1Header` file container changed, but keep the IDs equal anyway.
  * Record parser with partial-frame recovery.
  * Three R8/R16 planes go into the renderer (placebo/Vulkan renderer is the natural fit).
  * Codec UI: explicit opt-in only, never Auto. Default bitrate around 220 Mbps at
    1080p60, about 290 Mbps at 1440p/4K60.
  * Reference implementation: Nonary/moonlight-qt (the "VRR Moonlight Client fork").
* **Android:** feasible but larger. PyroWave needs Vulkan 1.1 plus extensions
  (`572bfad`), and `setup_android_build.sh` exists in the lib. You would need a Vulkan
  render path instead of MediaCodec/SurfaceView. No Android client implementation is
  referenced in the Vibeshine docs. Aurora / "Moonlight PyroWave for Xbox" (azafrob,
  andygrundman, dimizago) use length-prefixed framing.

**Graceful degradation:** with the §0 rule unmet, never offer PyroWave and use
H.264/HEVC/AV1 as before. If the host returns 400 to ANNOUNCE with format 3, the PyroWave
probe failed on that launch: re-negotiate with a standard codec. Nonary CC does this for
"Amaterasu" hosts (`6f05ee8`).

## 3. PyroWave bandwidth calibration

**Host:**
* `GET /pyrowave-udp-probe` (`src/nvhttp.cpp:6694`, handler around `:6290-6365`; `c1a9f5dfb`)
* Legacy `GET /pyrowave-bandwidth-probe` (32 MiB HTTPS download, `:6262`)
* Spec: `docs/pyrowave-protocol.md` §FEC-inclusive recommendations

**Request:** `kbps` (5000-3000000), `port`, `packetsize` (256-1392), `token` (32 lowercase
hex), optional `handshake=1`, optional `fps`/`pacekbps` (burst mode).

**Behaviour:**
* With `handshake=1`, the host flushes the `X-PyroWave-Udp-Port` header early and waits for
  the client's token from the receiving socket.
* UDP payload: `packetsize+48` bytes = 32-byte token + BE32 sequence + filler.
* Reply XML: `expected`, `sent`, `elapsedMs`, `sendRetries`, `lastSendError`.
* The host refuses a probe while a stream is active.

**Detect:** `PyroWaveUdpProbeVersion=1` (plus `PyroWaveUdpHandshakeVersion=1` and
`PyroWaveUdpProbeBurstVersion=1`).

**Client:** Qt/And settings tool. The pass/fail thresholds and bisection are in the doc.
Feed the result into `/launch` bitrate and ANNOUNCE `x-ss-video[0].pyrowavePaceMbps`.
**P2.** Useful, but not needed to stream PyroWave.

## 4. VRR capture request

**What:** the client says it will present with VRR pacing. The Windows virtual display then
switches to a fixed 1000 Hz mode. The OS caps that on older Windows: about 463 Hz at 4K
under the 1 MHz horizontal-scan limit. On Linux the virtual display uses presentation-driven
capture. Host queues drop to minimum depth (WGC buffer size, AMD input queue), so newly
presented frames are captured with minimal delay without raising the stream FPS.

**Host:**
* `/launch|/resume` query `clientVrrRequested` (`src/nvhttp.cpp:3409`) goes to
  `config.monitor.vrr_low_latency` (`src/rtsp.cpp:2065`)
* Then `src/stream.cpp:4105`, `src/platform/windows/display_vram.cpp:2309-2314` and
  `wgc_capture_policy.h:327`
* First added in `d5860a6eb` (2026-08-02)
* Host config `frame_limiter`/`virtual_display` mode `vrr` (`docs/configuration.md:3692`)

**Detect:** none. The parameter is ignored by stock Sunshine and GFE, so it is safe to send
unconditionally when the user enables VRR pacing. It only has an effect with a virtual
display.

**Client:**
* **Qt:** append `&clientVrrRequested=1`. The real value comes from a client-side
  VRR/G-Sync/FreeSync presentation path: present each frame on arrival instead of on a
  fixed vsync. Nonary/moonlight-qt is the reference ("VRR pacing").
* **Android:** append it when the display supports adaptive refresh
  (`Surface.setFrameRate` / ARR on Android 15+).

**P1** for Qt.

## 5. Virtual display, resolution scale and client name

**Host:** `src/nvhttp.cpp:3128-3131` (`clientName` becomes the device name for the session /
virtual display identity) and `:3283-3330` (`virtualDisplay`, `scaleFactor`).

**Launch query params:**
* `virtualDisplay=0|1`
  * `1` forces a per-client virtual display.
  * `0` explicitly disables it, which triggers the warning in §6.
  * Absent means inherit the host and per-client policy.
* `scaleFactor=<percent>`: the host creates or sets the display at `mode*scale/100`, rounded
  to even, while the stream stays at the negotiated size. This is a launch-resolution
  override (`f9a4f45f9`).
* `clientName=<string>`

These are Artemis/Apollo-compatible names, so the same client code also works against
Apollo.

**Detect (serverinfo, both HTTP and HTTPS):**
* `VirtualDisplayCapable`
* `VirtualDisplayDriverReady` (false means the driver is present but broken, so the client
  can offer recovery)
* `VirtualDisplayHDRCapable`

Source: `src/nvhttp.cpp:4040-4062`. Stock Sunshine has none of these.

**Client:**
* **Qt/And:** a per-host setting with three states: "Use virtual display: Auto / Always /
  Never".
  * Send `virtualDisplay` only when not Auto **and** `VirtualDisplayCapable` is present.
  * Optional "render scale" setting, sent as `scaleFactor`.
  * Always send `clientName` (a safe no-op on stock).
* Show `VirtualDisplayDriverReady=0` as a host problem.

Every other per-client host setting is host-side and needs no client change: display mode
override, "advertise only this client's resolution", HDR profile, prefer-10-bit-SDR, output
override.

**P1.**

## 6. Client warnings on launch/resume

**Host:**
* `clientWarning=virtual_display_disabled_by_client` (`src/nvhttp.cpp:3034-3046`,
  `e261a0599`; architecture.md §"Nonblocking client display warning")
* *canary* `683bb8e17` / `43cf27252` add the generic `add_client_warning()` with
  `clientWarningMessage` (plain text, XML-safe)
* A warning never changes success status

**Client (Qt/And):**
* After a successful launch or resume, if `clientWarning` is present, show a transient
  in-stream toast.
* Use your own translation for known codes; otherwise show `clientWarningMessage`;
  otherwise show nothing.

**Detect:** field presence. **P1 (tiny).**

## 7. Remote Monitor, Remote Input and multi-client sessions

**What:**
* **Remote Monitor:** an extra client gets its own independent virtual display, streamed
  alongside the primary session.
* **Remote Input:** a client attaches input only, with no video.
* Extra tiles: Resume, Disconnect Monitor, Disconnect Input, Terminate, and a duplicate of
  the running game.

**Host:** `src/remote_session.{h,cpp}`, `src/nvhttp.cpp:4314-4395` (applist projection) and
`:4480-4890` (launch dispatch).
* Synthetic UUIDs are `9a1c5a25-58fe-40e0-b9aa-7d3f0000000N`, with N =
  1 resume, 2 disconnect_monitor, 3 disconnect_input, 4 terminate, 5 monitor, 6 input,
  7 running_game (`src/remote_session.cpp:139-153`).
* For non-owners, serverinfo reports `state=SUNSHINE_SERVER_FREE` / `currentgame=0` so
  stock Moonlight does not show "quit running app". Launching the running game's tile is
  routed to Resume.

**Client:** works with unmodified clients. Optional UX:
* Recognise the UUID prefix to show icons.
* Skip the "this will quit X" confirm.
* For the input-only role, tolerate a session with no video. Check whether common-c's
  first-frame timeout trips for Remote Input; the host side suggests it sends video, so
  verify.

**P2.**

## 8. Runtime bitrate and ABR

**Host:**
* `GET /bitrate?bitrate=<kbps>` (paired HTTPS; `src/nvhttp.cpp:6187-6229`). It clamps to
  host max and 500 Mbps. Reply XML `bitrate`; 404 if the client has no active session.
* `GET /api/abr/capabilities` returns
  `{"supported":false,"version":1,"features":["runtime_bitrate"]}` (`:6231`).
* `e8a04db1e` (2026-07-01). NVENC reconfigures live; other encoders rebuild.

**Detect:** the ABR endpoint returns JSON. On stock Sunshine it is 404 or not found, so
hide the feature.

**Client:** Qt/And in-stream bitrate control, plus an optional client-side ABR driven by the
loss stats common-c already has. Compatible with "Moonlight V+" style clients.

**P2.**

## 9. Frame-limiter integration (informational)

Source: serverinfo `FrameLimiterSupported`, `FrameLimiterEnabled`,
`VirtualDisplayFrameLimiterEnabled`, `FrameLimiterFpsLimitMilliHz`
(`src/nvhttp.cpp:4014-4038`, `2d8a7aebd`).

Only useful for a settings or status hint ("host caps the game at N fps"). **P3.**

## 10. Host sleep (power action v1)

**Spec:** `docs/power-actions.md`. **Host:** `src/nvhttp.cpp:4005-4011`, `:2864-2905`,
`:6687-6692` (`9bf0802af`).

**Detect:** paired HTTPS serverinfo `PowerActionVersion=1 && SleepSupported=1 && SleepAllowed=1`.
`SleepAllowed` needs per-device admin opt-in on the host.

**Flow:**
1. The user confirms.
2. `GET /power-actions/v1` returns XML with `SleepAvailable` and `SleepToken`; the token is
   single use and lasts 30 s.
3. `POST /power-actions/v1/sleep?token=…` with an empty body.
4. `202` with `SleepAccepted=1` means accepted.

Never retry automatically.

**Client:** a synthetic "Sleep PC" tile or menu item in Qt/And (do not inject it into the
applist). Pairs naturally with the existing Wake-on-LAN. **P2.**

## 11. Hardware metrics

**Spec:** `docs/hardware-metrics.md`. **Host:** `GET /api/hardware-metrics` on the HTTPS
port (`src/nvhttp.cpp:2790`, `:6567`, `5745ca5c3`).

**Detect:** HTTPS serverinfo `HardwareMetricsVersion=1`. It is disabled by default on the
host.

**Response:** JSON `{version, sampled_at_unix_ms, interval_ms, cpu:{cpu_usage_percent?}, gpus:[{id,name,metrics:{gpu_usage_percent, gpu_encoder_percent, gpu_temperature_c, gpu_vram_used_mb, gpu_vram_usage_percent}}]}`.

**Polling rules:**
* Only while you own a running video stream.
* At most one request in flight, no faster than `interval_ms`.
* Stop on 403/409; back off on 503.

**Client:** add these to the Qt performance overlay and the Android perf HUD. **P2.**

## 12. DualSense waveform haptics (actuator PCM)

**What:** native DualSense voice-coil haptics. Games write 4-channel 48 kHz audio to a
virtual USB DualSense. The host forwards actuator channels 3 and 4 to the client, which
renders them on the physical pad.
* On Windows this uses the optional usbip-win2 composite device.
* On Linux it goes through Inputtino.

**Host:**
* Docs: `docs/windows-dualsense-haptics.md`, `docs/linux/playstation-controllers.md:78-108`
* Code: `src/stream.cpp:1320-1335`, `:1983`; commit `0d4824386` (2026-09-19)

**Wire:**
* Session `x-ml-general.featureFlags |= ML_FF_HAPTICS_PCM (0x04)`.
* Controller arrival caps `|= LI_CCAP_HAPTICS_PCM (0x8000)`.
* Host-to-client control `0x5601` on unreliable ENet channel `0x08`. Encrypted control
  protocol is required.
* Payload: versioned, 240 stereo S16LE frames (5 ms). Layout in Nonary CC
  `src/ControllerHaptics.h`.
* Clients that negotiate this poll control every 5 ms or faster.

**Detect:** none needed. Stock hosts never send `0x5601`, and the flags are ignored.

**Client:**
* **CC:** copy `ControllerHaptics.h` and the receive path from Nonary CC (it is in
  Vibeshine's pinned commit `4ea115e8`, "negotiate and receive controller haptic PCM").
* **Qt:** the renderer. Nonary's covers Linux Bluetooth DualSense/Edge through hidraw with
  the MPL-2.0 SAxense packet format; USB DualSense would use the pad's USB audio endpoint.
* **Android:** possible for USB-connected pads via USB audio; Bluetooth needs raw HID
  output reports.

**P1** if you play with DualSense, otherwise P3.

## 13. DualSense speaker PCM

**Spec:** `docs/controller_speaker_pcm.md`. **Host:** `src/controller_speaker_pcm.h`
(`packet_type=0x5602`, `binding_magic=0x55000009`), `src/input.cpp:2045`; commits
`6523e1d18` / `397d9a9d5`; *canary* `317f6139b` (Linux producer).

**Opt-in, all three required:**
* `ML_FF_CONTROLLER_SPEAKER_PCM (0x08)`
* `LI_CCAP_PS_SPEAKER_PCM (0x4000)` on `LI_CTYPE_PS` only
* A 20-byte input owner binding (magic `0x55000009`, v1, nonzero 64-bit owner) queued
  before the arrival

**Payload:** `0x5602`, 992 bytes, v2, echoes the owner. Encrypted protocol 13 only.

**Client:** CC `ControllerSpeakerPcm.h` (Nonary master; also branch
`dot/issue-475-speaker-pcm-abi`), plus Qt output to the pad speaker. **P3.**

## 14. PlayStation-controller launch hint

Source: `/launch &psmap=<bitmask of gcmap slots that are PlayStation pads>`
(`src/nvhttp.cpp:3402-3407`, `4af992b40`).

On Linux/Proton the host waits up to 2 s for the virtual DualSense and its audio endpoint
before starting the game. Ignored by stock.

**Client:** compute it from the attached controllers' types. **P2 (one line).**

## 15. Steam Controller (2026)

**Spec:** `docs/steam_controller.md`. **Host:** `src/steam_controller_protocol.h`,
`src/stream.cpp:1439-1460`, `src/input.cpp:551`; commit `dd91f2abf` (#629).

**Wire:**
* Arrival `type=LI_CTYPE_STEAM (0x04)`.
* Caps:
  * `GRIP_SENSE 0x200`
  * `STICK_TOUCH 0x400`
  * `STEAM_HAPTIC 0x800`
  * `SC26_BUTTONS 0x1000`
  * `STEAM_SETTINGS 0x2000`
  * `STEAM_ATTRIBUTES 0x4000`
  * plus stock `DUAL_TOUCHPAD 0x100`
* Button bits `0x400000..0x20000000` in `buttonFlags2`.
* Host to client: `0x5504` (haptic report, up to 12 bytes) and `0x5505` (settings triples,
  up to 9).
* Client to host: input `0x55000008` (84-byte firmware attributes).

**Client:**
* **CC:** Nonary `3f9c009`, which comes from jlobue10.
* **Android:** jlobue10/moonlight-android is the reference.
* **Qt:** would need SDL Steam Controller HID access.

**Detect:** none. Stock hosts treat the device as a generic pad. **P3.**

## 16. Dolby AC-3 / E-AC-3 audio

**Host:** `src/rtsp.cpp:1795-1804` (DESCRIBE `a=x-ss-audio-codec-offer:AC3|EAC3`) and
`:2123-2160` (ANNOUNCE `x-ss-audio-codec-accept`). Encoder in `src/audio.cpp:170-300`,
`:503-540`; `a60d99958` (2026-10-24).

**Rules:**
* The offer happens only when the host admin set `audio_format=ac3|eac3` and FFmpeg has the
  encoder.
* The client must echo the exact codec. If it accepts but asks for an unsupported channel
  count (only 2 and 6 are supported), the host returns 400.
* Once accepted: `packetDuration` becomes 32 ms (1536 samples per frame), and the RTP audio
  payload is a raw AC-3 or E-AC-3 access unit instead of Opus.

**Client:**
* **CC:** parse the offer and add the accept attribute only on request. A new audio decoder
  callback path or codec field is needed, because common-c is built around Opus.
* **Android:** passthrough to an AV receiver (`ENCODING_AC3`/`E_AC3`), which is the real
  win. Otherwise decode with MediaCodec.
* **Qt:** FFmpeg decode.

**Detect:** the DESCRIBE attribute. Absent means Opus as usual. **P2 (Android) / P3.**

*Canary `d6c7144b8` (2026-12-04):* the host `high_quality_audio` option is retired; the
Dolby bitrate now follows the client's ANNOUNCE `x-nv-audio.surround.AudioQuality`, and the
reply echoes it. See §25.10. Standard (0): 128 kbit/s stereo, 384 AC-3 5.1, 192 E-AC-3 5.1;
high (1): 192, 640, 384. The reply header `x-nv-audio.surround.AudioQuality` is sent only for an
accepted Dolby codec. **Client (🚧 `feat/cc-dolby-audio-quality`):** CC flag
`AUDIO_CODEC_FLAG_DOLBY_HIGH_QUALITY` (0x100 in `supportedAudioCodecs`) sends AudioQuality=1 only
when `x-ss-audio-codec-accept` is sent; without it, and for Opus/stock hosts, ANNOUNCE is unchanged
(Opus surround layout untouched). `LiGetNegotiatedAudioQuality()` returns the confirmed tier
(-1 unknown). Android: "High-quality Dolby audio" (`checkbox_dolby_high_quality`, off, dependent on
Dolby passthrough). Qt/iOS n/a (no Dolby path).

## 17. Capture-timing metadata (*canary only*)

**Host (canary `55001b69a`):**
* DESCRIBE `a=x-ss-video.captureTiming:1`.
* With ANNOUNCE `x-ml-video.captureTiming=1`, every video frame's short header grows by an
  **8-byte LE host capture timestamp (µs, steady clock)**. `lastPayloadLen` and the shard
  math include it.
* Control `0x5510` (client to host, 8-byte client time) is answered by `0x5511`: 24 bytes =
  echo, host receive time, host send time. Sent unsequenced, encrypted.

**Client:**
* **CC:** Nonary `e33c4d0`, `0577df8`, `3fa17b6`. It requests the feature only when the
  host offers v1 **and** control encryption is in use, with a process opt-out.
* **Qt:** end-to-end latency stats and VRR pacing.

Requesting it from a host that did not offer it must never happen, because the frame header
would be misparsed. **P2.**

## 18-21. Already handled / nothing to do

* **18. Host adaptive pacing**
  * Host source: `07366c503`, `src/stream.cpp:1655`, `src/video_fec_status.h`.
  * It consumes the stock `SS_FRAME_FEC_STATUS` (`0x5502`) that stock common-c already sends
    under `ML_FF_FEC_STATUS`. No client change. Disabled for PyroWave.
* **19. `gcpersist`**
  * Already in official Qt/Android. Vibeshine implements it, stock Sunshine does not.
  * It also keeps the DualSense USB audio endpoint alive across pause.
* **20. App list**
  * Vibeshine adds `UUID` and `ArtVersion` per `<App>` (`src/nvhttp.cpp:4376-4390`,
    `82fd14fa5`). `/launch` and `/appasset` accept `appuuid`.
  * Include `ArtVersion` in the box-art cache key so cover changes propagate. Optional.
* **21. Input geometry (`INPUT_GEOMETRY_DESIGN.md`, #301)**
  * Purely host-internal: versioned absolute-mapping snapshots for WGC bounds changes, and
    touch/pen cancellation on remap.
  * The input packets are unchanged ("Input packets do not carry a geometry generation").
    No client work.
* **HDR**
  * The `control_hdr_mode_t` / `SS_HDR_METADATA` wire format is identical to stock.
  * New HDR behaviour (RTX HDR synthesis, prefer-10-bit-SDR, HDR kept on when ANNOUNCE says
    SDR but launch said `hdrMode=1`, `src/rtsp.cpp:2226-2232`) is host policy.
* **WebRTC browser streaming** (`src/webrtc_stream.cpp`, architecture.md §5) exists but is
  not a Moonlight surface.
* **Not found:** clipboard sync, client-to-host microphone, new pairing modes (pairing is
  stock PIN; only host-side fixes), a server-commands channel. Encryption and RTSP
  encryption (`corever>=1`) are the same as stock.

---

## 22. Detection cheat-sheet (graceful degradation)

* **Is the host Vibeshine?** Do not key on `appversion`; Vibeshine reports `2.x`. Key each
  feature on its own marker:
  * `PyroWave*` / `PowerActionVersion` / `HardwareMetricsVersion` / `FrameLimiterSupported`
    in serverinfo
  * `VirtualDisplayCapable` also appears on Apollo
* **Unknown `/launch` query params** are ignored by Sunshine, Apollo and GFE: `clientVrrRequested`,
  `virtualDisplay`, `scaleFactor`, `clientName`, `psmap`, `appuuid`. Safe to send, but send
  `virtualDisplay` only when the user chose explicitly. With `appid` keep sending the
  numeric id; `appuuid` is an addition.
* **New ANNOUNCE attributes:** add them only when `IS_SUNSHINE()`, and only for the
  negotiated feature: PyroWave, `captureTiming` when offered, `audio-codec-accept` when
  offered.
* **New `ML_FF_*` / `LI_CCAP_*` bits** are ignored by stock hosts. Stock hosts never send
  `0x5504`, `0x5505`, `0x5510`, `0x5511`, `0x5601` or `0x5602`.
* **New HTTPS endpoints** (`/bitrate`, `/api/abr/capabilities`, `/power-actions/v1*`,
  `/api/hardware-metrics`, `/pyrowave-*`): call them only after the matching serverinfo
  flag or capability probe, and treat 404 as unsupported.

## 23. Existing client implementations referenced by Vibeshine

| Client | What it has | Where referenced |
|---|---|---|
| **Nonary/moonlight-qt** ("VRR Moonlight Client fork") | PyroWave (record framing, partial frames, UDP calibration), VRR pacing / `clientVrrRequested`, DualSense waveform haptics (Linux BT, SAxense), `clientWarning` overlay, controller speaker PCM (PR #27), host sleep tile, capture timing | README, `docs/pyrowave-protocol.md`, release notes, `docs/controller_speaker_pcm.md`, architecture.md:336-338 |
| **Nonary/moonlight-common-c** | Every common-c extension above (Vibeshine pins `4ea115e8`; master `0577df8` adds capture timing and the Amaterasu fallback); also branches `dualsense-haptics`, `mac-pyrowave`, `latency`, `bitrate-stats`, `dot/issue-475-speaker-pcm-abi` | `.gitmodules`; local copy `ref-repos/forks/Nonary__moonlight-common-c` |
| **jlobue10/moonlight-android** (+ its common-c) | Steam Controller 2026 (`LI_CTYPE_STEAM`, haptics, settings, attributes) | `docs/steam_controller.md:4`, `src/steam_controller_protocol.h:4` |
| Aurora / Solarflare ("Amaterasu" host) | PyroWave, record framing via `pyrowaveAdaptiveFec`, older WiVRn-derived decoder | `docs/pyrowave-protocol.md:386`, `src/pyrowave_protocol.h:6` |
| azafrob / andygrundman / dimizago, "Moonlight PyroWave for Xbox" | PyroWave, length-prefixed framing | `docs/pyrowave-protocol.md:270` |
| Artemis (Apollo client) | `virtualDisplay` / `VirtualDisplayCapable` conventions | `src/nvhttp.cpp:4043`, architecture.md:338 |
| Moonlight V+ ("Foundation-compatible") | client-side ABR over `/bitrate` | `src/nvhttp.cpp:6235` |

## 24. Suggested order for the alantian forks

1. **CC base:** rebase onto Nonary/moonlight-common-c master. Then fix the §0 collision
   before merging upstream `b4ee1ce`: renumber the client-local PyroWave `VIDEO_FORMAT_*`
   and gate PyroWave on the DESCRIBE markers.
2. **Qt, cheap wins:**
   * `clientName`, `clientVrrRequested`, `virtualDisplay`/`scaleFactor` settings, `psmap`
   * `clientWarning` toast, `ArtVersion` cache key
3. **Qt, big features:**
   * PyroWave decoder and renderer (port from Nonary/moonlight-qt), with VRR presentation
   * DualSense actuator haptics
4. **Both clients:** runtime bitrate, hardware-metrics overlay, sleep action.
5. **Android:**
   * Same cheap wins as Qt
   * Dolby passthrough
   * Steam Controller (from jlobue10)
   * PyroWave last (Vulkan path)
6. **Canary-gated:** capture timing, once it lands on Vibeshine master.

---

## 25. Upcoming in canary (as of 55001b69a)

Range: `git log origin/master..origin/canary` in `ref-repos/servers/vibeshine` (188
non-merge commits; merge-base `9c02f262a`). Most of it is host-only: the macOS host port,
Windows display engine v2 by default, WGC/VHF/RTSS fixes, Linux greeter/HDR fixes,
Steam Big Picture opt-in, release tooling. File:line references below are at
`origin/canary`.

**Bottom line: nothing in canary breaks current alantian clients.**
* The PyroWave bitstream is unchanged. `third-party/pyrowave` is the same tree
  (`50622ce`, vendored pyrowave `186f0393`, Granite `b6cffd5`) on master and canary.
  `BITSTREAM_ID`, `FEATURE_RECORD_FRAMING=0x1` and `EXTRA_FLAG_RECORD_START=0x80` are
  unchanged.
* Record framing and length-prefixed framing are unchanged, except that the short frame
  header grows by 8 bytes when capture timing is negotiated (§25.1).
* The common-c pin is unchanged (`4ea115e8`).
* One thing to know: **our common-c negotiates capture timing by default.** As soon as
  the host runs canary, every Qt and Android session gets the 16-byte header (§25.1). The
  code handles it, but nobody has run it against a live host yet.
* One conditional risk, inherited from stock Sunshine: the host-side `packetsize` limit
  (§25.5).

### 25.1 Capture-timing metadata reaches canary (`55001b69a`)

**What:** the §17 feature is now on the canary tip, and it also covers PyroWave.
* DESCRIBE: `a=x-ss-video.captureTiming:1` is sent unconditionally.
* ANNOUNCE: the client opts in with `x-ml-video.captureTiming=1`.
* Frames: every frame's 8-byte short header is followed by a u64 LE host-monotonic
  capture-start time in µs (0 = unavailable). The extra bytes count toward
  `lastPayloadLen`, shard math, FEC and encryption.
* Clock sync: unsequenced control message `0x5510` (client time) is answered by `0x5511`
  (echo, host receive time, host send time). The reply is encrypted when
  `controlProtocolType==13`.
* PyroWave: record alignment, the critical-packet count, the record-start shard flags and
  the budget all use `header_bytes = 16`. The record layout is otherwise unchanged.
* Spec: `docs/pyrowave-protocol.md` §Capture timing.

**Host:**
* `src/rtsp.cpp:1819` (DESCRIBE), `:2029` (ANNOUNCE), `:2209` (PyroWave header bytes)
* `src/stream.cpp:151-152,1731` (clock handler), `:2480` (frame header)
* `src/pyrowave_policy.{h,cpp}`: `header_bytes` parameters

**Opt-in / detection:** the DESCRIBE attribute. Stock Sunshine and Vibeshine master never
send it.

**Client state:** our common-c (Nonary `e33c4d0`, `0577df8`) turns it on by default when
the host advertises it, `IS_SUNSHINE()` holds and the app version is at least 7.1.431.
Opt out per process with `MOONLIGHT_CAPTURE_TIMING=0`
(`src/CaptureClock.h`, `src/RtspConnection.c:989-1012,1242`, `src/SdpGenerator.c:272`).
* `src/VideoDepacketizer.c:1082` strips the 16 bytes only when the header byte is `0x01`.
* Qt and Android build PyroWave record offsets from buffer-list lengths, not from absolute
  shard math, so the longer header is transparent to them. One exception: Android's
  `vulkan/tests/pyrowave_partial_test.cpp` hard-codes an 8-byte header, but that is test
  code only.
* Qt `integration` already uses `captureStartHostUs` in the VRR pacer telemetry
  (`pacer.cpp:567-653`). Android does not use it.

**Client work:**
* Live-test against a canary host: H.264/HEVC/AV1 and PyroWave record framing, with and
  without packet loss.
* Add a capture-to-display latency line to the Android performance overlay.
* Optionally add a Qt setting that sets the opt-out.

**Priority:** P1 to verify once the host moves to canary; P2 for the Android stats line.
**Breaks current clients? no.** It is negotiated, and our common-c parses it. If you ever
see a misparse, `MOONLIGHT_CAPTURE_TIMING=0` is the escape hatch.

**Opt-out:** set the environment variable `MOONLIGHT_CAPTURE_TIMING=0` (exactly `0`) in
the client process before it connects. common-c reads it at every DESCRIBE, so the
ANNOUNCE then omits `x-ml-video.captureTiming` and frames keep the 8-byte header.
Documented in `Limelight.h` (`LiIsCaptureTimingEnabled()`).

**Unit-verified (branch `feat/cc-canary-hardening`):** common-c
`tests/test_canary_video_packets.c` packetizes frames exactly as canary `src/stream.cpp`
does and feeds them through the production RTP queue and depacketizer. It covers H.264,
AV1 and PyroWave records, multi-FEC-block frames, recovered and unrecoverable loss, and
PyroWave holes. The 16-byte header is stripped exactly once, and payloads, sizes and
`captureStartHostUs` are correct. It is still not tested against a live host.

### 25.2 PyroWave changes (`61e775f0e`, `019f6add4`, `55001b69a`)

**What:**
* No bitstream or framing change (see the bottom line above).
* The host now honours runtime bitrate changes for PyroWave above the launch rate, up to
  the routed link or the client's `pyrowaveLinkMbps` (`pyrowave_link_bitrate_limit_kbps`).
  The link cap is now applied on every platform, including the macOS host.
* `minimum_fps_target` now defaults to 20. On a static screen the host re-encodes the last
  image every 50 ms instead of once per frame interval (`docs/pyrowave-protocol.md`, last
  paragraph of rate control).

**Host:** `src/rtsp.cpp:2270-2295`; `src/pyrowave_host.h`; `src/stream.cpp` pacing.

**Opt-in / detection:** none.

**Client work:** none required.
* The Qt and Android PyroWave paths and the VRR pacer must tolerate sub-frame-rate repeats
  on idle screens. They already tolerate dropped frames.
* See §25.3 for the bitrate ceiling.

**Priority:** informational. **Breaks current clients? no.**

### 25.3 Runtime bitrate above the old 500 Mbps cap (`019f6add4`, `61e775f0e`)

**What:** `GET /bitrate?bitrate=` no longer clamps at 500 000 kbps.
* H.264/HEVC/AV1 are limited only by u32 rate-control fields and pacing;
  `MAX_ENCODER_BITRATE_KBPS = UINT32_MAX/1000`.
* PyroWave is clamped to the session's link limit.
* `root.bitrate` reports the **applied** wire rate.
* New failure: HTTP-level status 400 "Requested bitrate cannot fit the configured video
  pacing ceiling…" (see §25.4). The value parser is now strict: `from_chars` with no
  trailing junk.

**Host:** `src/nvhttp.cpp:6507-6560`, `src/video_policy.h:15`, `src/stream.cpp`
`set_bitrate_for_sessions`.

**Opt-in / detection:** none.
* Master clamps to 500 Mbps and also reports the applied value, so a higher client cap is
  safe on both.

**Client work:**
* Raise our client-side cap: Qt `app/streaming/hostruntimecontrol.cpp:25`
  `MAX_RUNTIME_BITRATE_KBPS 500000`, Android `HostRuntimeControl.java:43`. This matters
  for PyroWave at 4K, where about 290 Mbps is the default and up to roughly 1 Gbps is
  useful.
* Always show `root.bitrate`, not the requested value.
* Show a 400 `status_message` as a toast instead of a generic failure.

**Priority:** P3 (P2 for PyroWave users). **Breaks current clients? no.**

### 25.4 Host pacing ceiling and admission (`7f767e0fe`, `7f937fe43`, `d2d2f544c` AP1)

**What:** new host option `pacing_max_bitrate_kbps` (default 0 = legacy pacing). The
ceiling counts RTP, FEC and encryption overhead.
* If the nominal demand does not fit, ANNOUNCE fails with **RTSP 400 "BAD REQUEST"**
  (`START_PACING_REJECTED`).
* A runtime `/bitrate` that does not fit gets a 400 (§25.3).

**Host:** `src/rtsp.cpp:2436-2460`, `src/stream_protocol.{h,cpp}`
(`video_pacing_reservation`), `src/stream.cpp` `pacing_admits_locked`.

**Opt-in / detection:** host operator only. No serverinfo marker.

**Client work:**
* Map an ANNOUNCE 400 on a non-PyroWave launch, or on PyroWave when the host is not
  "Amaterasu", to a hint such as "the host's pacing limit is below this bitrate plus FEC;
  lower the bitrate".
* Do not treat it as a PyroWave probe failure: Nonary CC `6f05ee8` does that only for
  Amaterasu hosts.

**Priority:** P3. **Breaks current clients? no.** The stream refuses to start with a
generic RTSP error, and only when the operator set an infeasible ceiling.

### 25.5 Host `packetsize` limit (`d2d2f544c` SP1 = upstream Sunshine `3a69acef`)

**What:** the host option `packetsize` (default 0 = off, 200..65535) silently lowers the
video packet size below the client's ANNOUNCE `x-nv-video[0].packetSize`. Nothing tells
the client.

**Host:** `src/rtsp.cpp:2050-2064`, `src/config.h` `PACKETSIZE_*`.

**Opt-in / detection:** host operator only. No marker.

**Risk (suspected, unverified):**
* common-c sizes FEC recovery from `StreamConfig.packetSize`: `RtpVideoQueue.c:317`,
  `:413`, and `:483` queues recovered packets as `StreamConfig.packetSize + dataOffset`.
  It also asserts that non-EOF packets equal that size (`:1001`).
* With a smaller host packet size, a **FEC-recovered non-final shard** would carry
  trailing zero padding inside the frame.
  * H.264/HEVC/AV1: the bitstream would be corrupted.
  * PyroWave: record offsets would shift. Partial-frame recovery limits the damage to
    detail, but critical shards could still be corrupted.
* Stock Sunshine has had this option since 2026-05, so it is not Vibeshine-specific.

**Client work:**
* CC: learn the actual shard size per frame from the first non-EOF data packet's length
  and use it for RS recovery and the recovered length.
* Alternatively, expose a client packet-size setting so users can match the host.
* First write a `FEC_VALIDATION_MODE` repro.

**Priority:** P3. **Breaks current clients? conditional:** only when the operator sets
`packetsize` below the client's value, and only on frames that need FEC recovery.

**Status: confirmed and fixed in common-c** (`feat/cc-canary-hardening`, `71ae514`).
* The unit test reproduced it: recovered shards carried the extra zeros, and PyroWave
  lost-packet stand-ins had the wrong length.
* RtpVideoQueue now takes the shard size from the longest packet received in each FEC
  block (every Sunshine shard, parity included, has the same length). The host announces
  nothing.
* It logs once when the host's packets are smaller than requested.

### 25.6 Multiple Remote Monitor screens per pairing (`51d06a012`, `9b844b9c4`, `3897378f2`)

**What:** launching the synthetic **Remote Monitor** app again from a *second* Moonlight
window with the same pairing adds another virtual screen to extend the desktop.
* Slots are keyed by the client cert plus a fingerprint of `rikey`.
* Retained screens are reused.
* Concurrent monitor streams require `ML_FF_SESSION_ID_V1`. Without it the host returns
  RTSP 500 "Running multiple Remote Monitor screens requires a client with session ID
  support", or `/launch` 409 "The running Remote Monitor client does not support multiple
  screens".
* `/launch` also gains 409/403 `status_message`s for stale or revoked monitor launches.

**Host:**
* `src/nvhttp.cpp:4975-5030` (slot selection, `can_start_remote_monitor`)
* `src/rtsp.cpp:2436-2445`
* `remote_monitor_display_uuid()`

**Opt-in / detection:** the synthetic Remote Monitor UUID prefix (§7). Our common-c
already sends `ML_FF_SESSION_ID_V1`.

**Client work (optional):**
* Qt: an "Add another screen" action that starts a second stream window, for example a
  second process via `moonlight stream <host> "Remote Monitor"`. The Qt UI runs one
  session per process.
* Show `/launch` 409 `status_message` text verbatim. qt- and and-remote-session-ux
  currently special-case 410 only.
* Android: not applicable (one stream).

**Priority:** P3. **Breaks current clients? no.**

### 25.7 Smaller items (no or trivial client work)

* **`clientWarningMessage`** (`683bb8e17`, `43cf27252`; `src/nvhttp.cpp:3261-3280`) is
  canary-only. The text is sanitized to XML 1.0 and omitted above 512 UTF-8 bytes; the
  code is always sent.
  * Already handled by qt-launch-params and and-launch-params.
  * Breaks: no.
* **DualSense speaker PCM on Linux hosts** (`317f6139b`): the host forwards speaker
  channels separately from the actuator waveform and keeps short bursts. The wire is
  unchanged (session feature `0x08`, ctrl `0x5602`).
  * No client work; worth a test with qt-dualsense-haptics against a Linux host.
  * Breaks: no.
* **macOS host** (`d2743a45f`, `ed21fd9f4`, `9b00de255`, `737005eca`, …):
  * Remote Monitor, and a per-client virtual display created automatically. Serverinfo
    still reports `VirtualDisplayCapable=false` on macOS, so our clients correctly do not
    send `virtualDisplay`.
  * HDR (HEVC Main10 with the standard HDR metadata messages).
  * Pen/touch through the stock `SS_FF_PEN_TOUCH_EVENTS`.
  * GPU utilization in stats.
  * No client work.
* **RTP timestamp monotonicity after capture stalls** (`5a79ac93c`) and **Windows UDP
  batch fallback** (`f23171d20`): fewer backwards PTS values and fewer stalls. This helps
  the Android PTS latch (`34ee560b`). No work.
* **`fec_percentage=0` disables FEC** (`c49ebf6ea`, upstream). common-c already handles
  FEC-less frames. No work.
* **`SUNSHINE_CLIENT_NAME`** env var for app commands (`c51500fcb`). It is filled from
  the resolved client name, so our `clientName` launch parameter (qt- and
  and-launch-params) now also reaches host scripts. No work.
* **Host-only**:
  * Steam Big Picture on stream (`c6190e049`)
  * Windows display engine v2 default (`dec8ec75b`)
  * Linux KWin wide colour gamut and VA-API LUT (`32a6672b1`, `0d5c634a4`)
  * NVENC temporal AQ
  * Apollo low-latency thread priorities
  * Lossless Scaling profiles, VHF mouse/gamepad, RTSS, state recovery
  * `control_hdr_mode_t` / `SS_HDR_METADATA` are unchanged.
* **No new** serverinfo keys, applist fields, endpoints, ANNOUNCE codec attributes, input
  packet types or audio-codec changes, beyond what is listed above.

### 25.8 Unmerged host branches seen 2026-11-29 (no client work)

Master (`95254e272`) and canary (`55001b69a`) did not move. Recent topic branches not yet
in canary were checked for host<->client surface changes; none change serverinfo, launch
params, SDP, control packets, codec negotiation or bitstream:

| Branch (tip) | What | Client impact |
|---|---|---|
| `dot/fix-414-pyrowave-frame-budget` (`0bc850f67`) | PyroWave encoder lends up to half a nominal frame of unused wire allowance to the next short-gap frame; still capped at one nominal frame, credit cleared on bitrate change/stalls | none (frames stay within existing size bounds; record framing unchanged) |
| `codex/dualsense-speaker-canary-20261122` | already in canary as `317f6139b`: Linux speaker PCM forwarded separately, host keeps 6 pending 0x5602 blocks, feedback loop polls fast when `session_feature 0x08` negotiated | none (same packet type/ABI as VS§13) |
| `dot/fix-733-shutdown-capture-retry`, `dot/fix-732-owned-display-retirement`, `dot/fix-566-vaapi-chroma-geometry`, `dot/fix-411-windows-startup-preference`, `dot/issue-769-steam-controller-help` | capture retry/teardown, Linux private-display leases, VAAPI odd-edge chroma, installer, web-UI help | none |

### 25.9 Canary `55001b69a..63f1fcbd2` (reviewed 2026-12-03)

Master is still `95254e272`. Canary gained 15 commits (13 non-merge). One adds a
serverinfo field; the rest need no client work.

| Commit | What | Client impact |
|---|---|---|
| `c6c5acf4b` feat(nvhttp): Report the host platform in serverinfo | `/serverinfo` gains `<HostPlatform>` with the build-time `SUNSHINE_PLATFORM` string: `windows`, `linux`, `macos` or `freebsd` (`src/nvhttp.cpp:4248`, `cmake/compile_definitions/*.cmake`). Sent to every client, paired or not, with no negotiation. | **New, optional.** Stock Sunshine, GFE, Vibeshine master and older canary builds do not send it, so absent or empty must mean "unknown" and keep today's behaviour. Compare case-insensitively and treat unknown values as unknown. Use: host-appropriate shortcuts and key names (the only consumer so far is benjweaver/moonlight-ios `472d9891`, host-key bar: Mac keys for `macos`, Windows keys for `windows`, none otherwise), host OS in the PC details. Backlog: `host-platform-serverinfo`. |
| `cde10e44e` feat(macos): Add native touch and harden stream recovery | macOS 27 host: fingers go to a virtual HID touchscreen through a signed helper, otherwise the existing emulation. Keys get their intrinsic Fn/keypad flags so system shortcuts such as Control-F2/F3 fire. UDP send waits at most 50 ms per packet. | None. The advertised capability is unchanged (`platform_caps::pen_touch` -> `LI_FF_PEN_TOUCH_EVENTS`, same `SS_TOUCH`/`SS_PEN` packets), so clients that already send native touch get real touches on such a host. |
| `b07685991` fix(stream): Report socket errors when video sends fail | Host log text only (native socket error, send path, session id in the frame-abort warning). | None. |
| `7b91bdabc` Honor virtual display selections on Linux (#447) | Saved app and paired-client virtual display choices now resolve on Linux hosts. | None. Same launch params as §5. |
| `39ff03ae4`, `decfe8b7a` KMS capture gaps / output changes (Linux) | Host holds the last frame through a brief modeset and reopens capture when the output changes. | None. A client may see a short freeze instead of a stream end. |
| `4ce64fb92`, `3695c9104`, `32a76865b`, `614132219` PyroWave | **Codec pin moved on canary:** `third-party/pyrowave/VENDOR.txt` now vendors pyrowave `a32b05e0` and Granite `53090429` (was `186f0393` / `b6cffd5c`), described as the frozen upstream bitstream v1, with a new `patches/v1/` series plus local rate-allocation patches `0012` (weight discarded wavelet blocks) and `0013` (price marginal distortion). `BITSTREAM_ID` stays `186f0393`, now documented as a compatibility identifier and no longer as the vendored commit. `src/pyrowave_bandwidth.h` reserves only the critical parity a frame can use (and 4-byte aligns the image size). `docs/pyrowave-protocol.md` restates the bitrate guidance: the client bitrate is the total wire budget, with a table of defaults (1080p60 285, 1440p60 360, 4K60 365 Mbps) and four calibration targets (Minimum, Recommended, Moderate, Maximum) with relaxed pass thresholds (98% sent, under 2% loss). `FEATURE_RECORD_FRAMING` and the record framing are unchanged. | **Triaged by the separate PyroWave source** (pin check, decoder corpus, calibration targets), no item here. Nothing breaks a client built at the current pin as long as the v1 claim holds; `tools/pyrowave-pin-check.sh` will report the drift once this reaches master. |
| `525231098`, `5cf405450`, `63f1fcbd2`, merges `15d41f348`, `6a02bbad3` | Tests, macOS DMG CI, opt-in API docs, master merged into canary. | None. |

**Bottom line is unchanged: nothing in canary breaks current alantian clients.**

### 25.10 Master `95254e272..9a05afeb9`, canary `63f1fcbd2..2878011d2` (reviewed 2026-12-17)

Master gained one commit, `9a05afeb9` (GitHub issue follow-up bot and release-signing
workflow only): no client impact. Canary gained 25 commits (24 non-merge, master merged in
via `30d52846c`). One changes the Dolby audio negotiation (§16); the rest need no client work.

| Commit | What | Client impact |
|---|---|---|
| `d6c7144b8` fix(stream): Bound audio transport packets and preserve Opus RTSP headers (#430), docs `7ab81bc33` | **Dolby quality is now client-selected.** The host setting `high_quality_audio` is retired (removed from config and web UI). When the client accepted the offered Dolby codec (`x-ss-audio-codec-accept` == offer), the ANNOUNCE `x-nv-audio.surround.AudioQuality` picks the Dolby bitrate: stereo AC-3/E-AC-3 128 vs 192 kbit/s, AC-3 5.1 384 vs 640, E-AC-3 5.1 192 vs 384. The stereo "Host header is not 0.0.0.0" high-quality heuristic is kept for Opus only. The ANNOUNCE reply now carries `X-SS-Audio-Codec` and `x-nv-audio.surround.AudioQuality: 0/1` **only** when Dolby was negotiated (none for Opus, as stock). Audio packets are bounded: max Dolby access unit 2560 bytes (was a 4096 buffer), CBC ciphertext at most 2576. | **New client work (`dolby-audio-quality`).** Our common-c sends `AudioQuality=1` only for Opus high-quality surround (>2 ch, bitrate >= `HIGH_AUDIO_BITRATE_THRESHOLD`, `HighQualitySurroundSupported`, no slow decoder), so with Dolby negotiated a stereo stream always gets 128 kbit/s and users who had the host option on lose it. CC: when `NegotiatedAudioCodec != OPUS`, send `AudioQuality` from an app opt-in (default 0 = today) without touching `HighQualitySurroundEnabled`/Opus packet duration; log the reply's `x-nv-audio.surround.AudioQuality`. Android: "High quality Dolby audio" option next to the Dolby passthrough pref (default off). Stock hosts never offer Dolby, so nothing changes there. The existing `X-SS-Audio-Codec` check copes with the header being absent for Opus. 4224-byte rx buffer still fits. |
| `a2581f296` Fix #772 stream disconnects (Windows UDP send retry/fallback logging), `3f6365658`, `9a0d27014`, `c5fed0b49` | Windows host send-path and driver installer fixes. | None. |
| `2878011d2`, `2c61102da` Desktop / per-app RTX HDR and Auto HDR conversion | Host-side SDR-to-HDR conversion policy, app-editor and config options. | None (the client still just sees an HDR stream when it asked for HDR). |
| `ef36f57a2`, `3623fc837`, `bbb9a0d3f` Steam shortcut sync, box art by name, app catalog | Host app list content and artwork. | None (same `/applist` / `/appasset` surface). |
| `ed7a04d39`, `42d54dee7` stdin pairing restored (upstream Sunshine #4912) | Host-console PIN entry. | None (same pairing protocol). |
| `d41ddb3d7`, `63cb866cc` and Linux KWin/PipeWire/private-display work | Host keeps physical screens until the encoder verifies the private display; KWin capture relay; logical-size input geometry. | None. Same launch params as §5. |
| `001140788`, `e22c56337` Lossless Scaling profile, RTSS Reflex adapter | Host tooling. | None. |
| `c1fc5196a`, `b8e976613`, `211c5a30e` PyroWave | Encoder-side only: high-priority Vulkan queue (new `patches/v1/04-global-queue-priority.patch` on Granite), D3D12 conversion by default, capture-adapter check before probing. Bitstream and framing unchanged. | **Triaged by the separate PyroWave source**, no item here. |
| `e4dfe52fc`, `e05be72e7`, `729128f4f`, tests | CI and tests. | None. |

**Bottom line:** nothing in canary breaks current alantian clients; Dolby users get the
lower bitrate until `dolby-audio-quality` lands.

### 25.11 Host review, 2026-12-26

Master is unchanged. Canary `2878011d2..944013b8c` fixes missing AMD GPU usage on Windows
(`968726e72`). Keep treating absent metrics as unknown. WGC frame selection, helper retries and nightly
packaging add no client fields. Sunshine `acde255e3..1e72aee6b` changes host input device lifetime,
CUDA luma range, Flatpak command environment and administration. No client negotiation changes.
PyroWave pin check passed at `a32b05e0` with unchanged canary encoder sources.

### 25.12 Host review, 2026-12-27

Vibeshine master stayed at `9a05afeb9`. Canary `944013b8c..cc6c2ca05` changes Linux packaging,
KWin integration and CI. No new wire fields. The PyroWave pin and encoder-source checks still pass.
Sunshine `1e72aee6b..c3b0557a2` exposes client certificate fingerprints in the administration API
(`9e9e4e976`), separate from the server identity used for pairing. No client lookup needed.
Allow for its 10-second display wake retry budget in launch tests. Qt allows 120 seconds,
iOS 60 seconds and Android uses its no-read-timeout launch path. Retain cancellation and avoid
sending a second launch during the wait. RTSP accept retries are host-side.

### 25.13 Host review, 2026-12-31

Vibeshine master changed CI only. Canary includes hybrid GPU and virtual display fixes.
During adapter validation a launch can return 503. Preserve the reason and avoid duplicate launches.
A Windows input-only handoff can restrict DESCRIBE to SDR H.264. Do not force a cached codec
from serverinfo into that session. The PyroWave pin check passes.

Sunshine `2154659d5` includes [compact ports](https://github.com/SunshineStream/Sunshine/commit/2db60ea3f).
The user supplies the HTTP port. Read HttpsPort from serverinfo, RTSP from launch and resume URLs
and the UDP ports from SETUP. Common-c already parses all three returned UDP ports. Exercise
custom ports end to end before changing any fallback or diagnostic logic.

### 25.14 Host review, 2027-01-02

Vibeshine master is unchanged. Canary only adjusted Windows CI dependencies. Sunshine
`ae1f07048` added translations and dependency updates. None changes client negotiation.
The zxm2013 Qt and Android forks read a Hidden field in app lists (`1b303096` and
`5a24bcce`). Neither tracked host emits it, so leave visibility under local control.
