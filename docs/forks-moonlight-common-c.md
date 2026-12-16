# moonlight-common-c forks survey (2026-11-29)

Baseline: upstream `moonlight-stream/moonlight-common-c` master = `b618ef2`
("Fix C23 const correctness warnings"). It includes `b4ee1ce` "Add MPEG-2 and
H.263+ codec negotiation (#175)", which matters a lot for PyroWave (see the
bit collision section). `mine/moonlight-common-c` (alantian) is currently at
that same upstream master.

Clones (all `--filter=blob:none`, read-only references) are in
`ref-repos/forks/<owner>__moonlight-common-c`.

Method: `gh api repos/moonlight-stream/moonlight-common-c/forks` (368 forks,
184 pushed in 2026), then the compare API for each 2026 fork's default branch
plus per-branch compares for the candidates, plus `gh search code` for
`SCM_PYROWAVE` / `pyrowaveAdaptiveFec` to find PyroWave clients that vendor or
patch common-c without forking it.

---

## 1. Nonary/moonlight-common-c (Vibeshine / Vibepollo / Amaterasu protocol)

Clone: `ref-repos/forks/Nonary__moonlight-common-c` (remote `upstream` = GitHub upstream).

### 1.1 What Vibeshine pins

`ref-repos/servers/vibeshine` master (and GitHub `Nonary/vibeshine` master as of
2026-11-28) pins `third-party/moonlight-common-c` at
**`4ea115e8` "feat(protocol): negotiate and receive controller haptic PCM"**.
That commit only exists on branch `vibeshine-dualsense-haptics`. It is upstream
`2600bea` (2026-05-14, "Add support for controllers with dual touchpads") plus
one commit. It does **not** include PyroWave. The host only uses common-c for
headers and constants. Vibeshine defines its PyroWave wire constants itself in
`src/pyrowave_protocol.h` (`SCM_PYROWAVE*` = 0x00800000..0x04000000,
`a=rtpmap:99 PYROWAVE/90000`, `a=x-ss-pyrowave.bitstream:186f0393`), and those
must match the client fork. Older vibeshine branches pin `2600bea` or `5f22802`.

**For clients, the reference is `Nonary/master` (`0577df8`, 2026-11-27): 26 commits ahead of upstream and 2 behind (missing `b4ee1ce` and `b618ef2`).**

### 1.2 Extensions on Nonary master (oldest first)

| Area | Commits | Files | Wire details |
|---|---|---|---|
| Controller haptic PCM (DualSense/native waveforms) | `5ba64cd`, `dda8295` (the pin `4ea115e` is the same idea, on the other branch) | `src/ControllerHaptics.h` (new), `ControlStream.c`, `SdpGenerator.c`, `Limelight.h` | Control packet **0x5601** on channel 0x08. Payload v1 is 48 kHz S16LE stereo, 12-byte header, at most 240 frames. Client flag `ML_FF_HAPTICS_PCM=0x04` in `x-ml-general.featureFlags`, sent only when the `controllerHaptics` callback is set. Controller cap `LI_CCAP_HAPTICS_PCM=0x8000`. A new `controllerHaptics` field is appended to `CONNECTION_LISTENER_CALLBACKS`. |
| **PyroWave codec** | `57def66` negotiate, `5862e83` deliver lossy frames, `927eba9` critical packets + record starts, `dafbfdb` rcvbuf warning, `c41f01a`, `992c287` deadline release, `d6a11bc`, `3bbe8e8` LZ4 detail compression, `9ab9949` link speed, `9348def` lost tails + pace | `Limelight.h`, `RtspConnection.c`, `SdpGenerator.c`, `RtpVideoQueue.[ch]`, `VideoDepacketizer.c`, `VideoStream.c`, `Video.h`, `PlatformSockets.[ch]` | `VIDEO_FORMAT_PYROWAVE{,_444,_HDR10,_HDR10_444}` = 0x10000/0x20000/0x40000/0x80000, `MASK_PYROWAVE`=0x0F0000. `SCM_PYROWAVE*` = 0x00800000/0x01000000/0x02000000/0x04000000. Reads `a=x-ss-pyrowave.bitstream:` from DESCRIBE (`PYROWAVE_BITSTREAM_ID "186f0393"`, which is Themaister/pyrowave commit 186f0393). ANNOUNCE sends `x-nv-vqos[0].bitStreamFormat=3`, `x-ss-video[0].pyrowaveAdaptiveFec=0`, `pyrowaveAdaptiveBitrate=0`, `pyrowaveFeatures` (bit 0x1 = record framing, 0x8 = LZ4 compression), `pyrowaveCompression=1`, `pyrowaveLinkMbps`, `pyrowavePaceMbps`. Video packet extra flag `0x80` marks a record start. New `BUFFER_TYPE_LOST`(4) and `BUFFER_TYPE_RECORD_START`(5). Adds `DECODE_UNIT.pyrowaveCriticalPackets` and `STREAM_CONFIGURATION.pyrowave{Compression,LinkMbps,PaceMbps}`. Frames with lost packets are delivered to the decoder, with partial-frame release driven by a client deadline callback (`LiSetVideoReassemblyDeadlineCallback`). |
| Controller speaker PCM (PS5 speaker) | `8f3de30`, `f05b067`, `cb15903`, `6ab59a5`, `d6119a9`, `57f6dac` (merged as PR #2, `8101f71`) | `src/ControllerSpeakerPcm.h` (new), `InputStream.c`, `LinkedBlockingQueue.[ch]`, tests | Control packet **0x5602**. Client flag `ML_FF_CONTROLLER_SPEAKER_PCM=0x08`. Input packet magic **0x55000009** binds a speaker owner to a controller. Cap `LI_CCAP_PS_SPEAKER_PCM=0x4000`, which only means this on PS-type controllers (the same value is `LI_CCAP_STEAM_ATTRIBUTES` elsewhere). New ABI-safe entry point `LiStartConnectionWithSpeakerPcm()` and `LiSendControllerSpeakerArrivalEvent()`. |
| Steam Controller (2026) | `3f9c009` (jlobue10, PR #1) | `Limelight.h`, `Input.h`, `ControlStream.c`, `InputStream.c`, tests | Host-to-client control packets **0x5504** (Steam haptic report) and **0x5505** (Steam settings write), labelled "Vibepollo extension". Input magic **0x55000008** carries controller firmware attributes. Button flags 0x400000..0x20000000 cover grip touch, stick touch, SC26 pad and trigger clicks. Caps 0x200..0x4000 (`GRIP_SENSE`, `STICK_TOUCH`, `STEAM_HAPTIC`, `SC26_BUTTONS`, `STEAM_SETTINGS`, `STEAM_ATTRIBUTES`). Adds `LiStartConnectionWithSteamController()`. |
| Upstream merge | `064a4af` | | |
| Amaterasu per-launch PyroWave offer | `6f05ee8` | `RtspConnection.c` | If the DESCRIBE response contains `s=Amaterasu`, PyroWave is used only when the bitstream id matches. Otherwise the client falls back to AV1/HEVC (respecting HDR) and sends the `X-Amaterasu-Codec-Fallback` header. Amaterasu is Nonary's Rust host, `nonary-streams/amaterasu`. |
| Host capture timing | `3fa17b6` first-packet RTP timing callback, `e33c4d0`, `0577df8` | `src/CaptureClock.h` (new), `RtspConnection.c`, `SdpGenerator.c`, `ControlStream.c`, `VideoDepacketizer.c`, `VideoStream.c` | Used only if the host sends `a=x-ss-video.captureTiming:1`, the host is Sunshine with appVersion ≥ 7.1.431, and env `MOONLIGHT_CAPTURE_TIMING` is not `0`. The client then answers `x-ml-video.captureTiming=1`. Clock probes use control packets **0x5510/0x5511** (NTP-style offset). The short frame header carries the host capture timestamp (`DECODE_UNIT.captureStartHostUs`). APIs: `LiIsCaptureTimingEnabled`, `LiGetCaptureClockOffset`. On by default. |
| Misc | (inside the above) | `.github/workflows/ci.yml`, `CMakeLists.txt`, `tests/*` | Adds a regression test suite (`tests/run-regressions.sh`) and legacy-ABI layout tests. |

Unmerged Nonary branches worth knowing about: `bitrate-stats` (`36d9720`, received video traffic including FEC), `latency` (`abb309a` frameCaptureLatency from the Vibeshine short header, `6ec1190`), `mac-pyrowave` (older snapshot, includes Steam Controller).

---

## 2. Other important forks

| Fork (clone) | Branch / head | Ahead/behind upstream | Who uses it | Extensions |
|---|---|---|---|---|
| **ClassicOldSong** (`ClassicOldSong__moonlight-common-c`) | master `c999436` (2025-09-01, stale) | +6 / -106 | Artemis (ClassicOldSong/moonlight-android), papi-ux/nova (applies its own patches on top) | `84af637d` Apollo server commands: control packets **0x3000** exec server cmd, **0x3001** set clipboard, **0x3002** file-transfer nonce, `CTRL_CHANNEL_SERVERCTL=0x08`, `LiSendExecServerCmd()`. `c9994368` `LiSendEmptyPayload()`. Very small and old: it needs an upstream merge. |
| **jlobue10** (`jlobue10__moonlight-common-c`) | `pyrowave` `45bc817` (2026-11-03) | +182 / -38 | Steam Deck Artemis/PyroWave builds (joemossjr16/pyrowave-streaming lineage) | Artemis (ClassicOldSong) base, plus Joe Moss PyroWave (`73118626`, `c94eed3c`, `8411b38e`), Steam haptic/settings/attributes (the source of Nonary `3f9c009`), Android control-thread boost, and about 40 audit/fix branches (`audit*/…`) with many robustness fixes (STUN padding, audio reorder grace, motion admission, teardown). Uses the same PyroWave bits as Nonary. |
| **karsyboy** (`karsyboy__moonlight-common-c`) | master `3264a53` (2026-11-24) | +21 / -1 | (own client) | Kept current with upstream. **It already solved the MPEG-2 collision.** Local `VIDEO_FORMAT_PYROWAVE*` moved to 0x01000000/0x02000000/0x04000000. Wire `SCM_PYROWAVE*` moved to 0x10000000.., with the old 0x00800000.. kept as `SCM_PYROWAVE_LEGACY*`. Adds `PYROWAVE_DIALECT` (native wire v1 vs record-framed) and `LiGetPyroWaveCompatibilityError()`, `LiPyroWaveAdvertisedModes` (`ef69ca44`), extended FEC block layout (`91622553`), audio-quality request (`6e1b223f`), Apollo-style microphone stream (`b6606ce0`), DualSense Edge / Elite / Valve controller caps (`4fadb03a`, `db7a644c`). |
| **qiin2333** (`qiin2333__moonlight-common-c`) | `mic` `45c997f` (2026-11-26); default master is 0 ahead | +83 / -69 | Foundation Sunshine + moonlight-vplus (CN ecosystem) | Largest independent protocol set, documented in `docs/protocol-extension-registry.md`. Microphone (**0x5504/0x5505**), dynamic params 0x5506, resolution change 0x5507, clipboard 0x5508, cursor shape 0x5509, DS5 PCM haptics 0x550A, DS5 IR v2 0x550B, remote text context 0x550C, DS5 state 0x550D, session lock 0x550E, FEC summary **0x5510**. Client flags 0x04..0x100 (0x20 = `ML_FF_PYROWAVE`, a different PyroWave contract with a frame envelope and dynamic HDR metadata). Also dynamic HDR / HDR10+ / Dolby Vision 8.4 constants, native touchpad, live MAT audio, UDP endpoint refresh. |
| **MoonCastDev** (`MoonCastDev__moonlight-common-c`) | `mooncast-android` `f71557e` (`mooncast-ios` is the same set) | +9 / -67 | MoonCast clients | Small, clean PyroWave port for Nonary hosts (`92b67187`, `f4a2e6c8`, `f81f41be`, 8192-packet buffer `448b89ea`), ABR receive totals (`1bdb3ca5`), RFI fixes (`5377906a`, `76a54195`, `f71557ec`; partly upstreamed since). |
| **andygrundman** (`andygrundman__moonlight-common-c`) | `andyg.xbox-oct-2026` `8d665ce` | +11 / -59 | moonlight-xbox (and the iOS rollup) | PyroWave + "Vibeshine compat and partial frames" (`9c3c0ba8`, `3d81e54f`), detailed packet-loss stats, slab packet pool, Tracy instrumentation, 10 ms audio for UWP. `andyg.pyrowave` holds the 3-commit portable PyroWave set. |

Found but not cloned (niche, or conflicting dialects):
- `itsme228` master (+33): USBridge host. Own PyroWave bits, raw HID/MIDI/camera uplink, FramePacer jitter buffer, phase-lock packet 0x5530.
- `OnePlay-Internet` (+112/-119): cloud gaming. **0x5505 = open URL**, 0x5506 = end session, 0x5508 = OSK closed, ABR, microphone.
- `fxgl` (+8): remote-desktop extensions (keyboard layout sync, clipboard image, pause video).
- `mspeedo` (+12): FEC health stats API.
- `blowingwind05/moonlight-common-c-aurora` branch `aurora` (+4): Aurora host port forwarding, require-encryption, reliable display confirm.
- `DeleteElf` (+174, CN): keyframe/drop counters, input queue changes.

Not forks, but they carry common-c PyroWave patches:
- `JKGiova/moonlight-tvos-pyrowave` (`integration/patches/moonlight-common-c.patch`): a minimal "adapted Nonary" patch with the same bits.
- `papi-ux/nova` (Polaris host): 13 patches over ClassicOldSong's fork, using the same SCM bits but requiring `a=rtpmap:99 PYROWAVE/90000` plus a profile token.
- `FoggyBytes/StreamLight`, `onaiaku/ArtMoon`, `finaltwinsen/VipleStream`: vendored copies.

---

## 3. Identifier collisions (the central compatibility problem)

Each fork extends the same namespaces without coordinating:

| Namespace | Upstream / stock Sunshine | Nonary (Vibeshine) | Others |
|---|---|---|---|
| `VIDEO_FORMAT_*` 0x10000 / 0x40000 | **MPEG2 / H263P** (`b4ee1ce`) | PYROWAVE / PYROWAVE_HDR10 | karsyboy moved PyroWave to 0x01000000+ |
| `SCM_*` 0x00800000 / 0x02000000 (serverinfo `ServerCodecModeSupport`) | **SCM_MPEG2 / SCM_H263P**, which stock Sunshine now advertises when `mpeg2_mode`/`h263p_mode`=2 (default 0) | SCM_PYROWAVE / SCM_PYROWAVE_HDR10 | Polaris uses the same values as Nonary. karsyboy uses 0x10000000+ and treats the old values as legacy. |
| `x-nv-vqos[0].bitStreamFormat` | 3 = MPEG-2, 4 = H.263+ | 3 = PyroWave | |
| `x-ml-general.featureFlags` | 0x01, 0x02 | 0x04 haptics PCM, 0x08 speaker PCM | Foundation: 0x04 DS5 PCM, 0x08 DS5 IR v2, 0x20 PyroWave… |
| Control packet types | 0x5500–0x5503 | 0x5504/0x5505 Steam, 0x5510/0x5511 clock, 0x5601/0x5602 PCM | Foundation: 0x5504/0x5505 mic, 0x5510 FEC summary. OnePlay: 0x5505 URL. Apollo: 0x3000–0x3002. |
| `LI_CCAP_*` | up to 0x100 | 0x200–0x8000 (0x4000 has two meanings, depending on controller type) | |

## 4. Backward-compatibility analysis (Nonary extensions vs stock Sunshine / GFE)

- **PyroWave: NOT safe as written once rebased on current upstream.** Nonary chooses PyroWave when the client mask has PyroWave and `serverCodecModeSupport & SCM_PYROWAVE`. It only cross-checks the bitstream id for Amaterasu (`s=Amaterasu`). A stock Sunshine with `mpeg2_mode=2` sets 0x00800000, so a Nonary-based client would request bitStreamFormat 3 and receive **MPEG-2** that it tries to decode as PyroWave. After a naive merge, the local bit 0x10000 also means both `VIDEO_FORMAT_MPEG2` and `VIDEO_FORMAT_PYROWAVE`. GFE never sets these bits, so GFE is fine. Fix: require the DESCRIBE marker (`a=rtpmap:99 PYROWAVE/90000` and/or `a=x-ss-pyrowave.bitstream:`; Vibeshine `rtsp.cpp:1843` always emits both when PyroWave is on) before trusting the SCM bit, and move the local VIDEO_FORMAT bits as karsyboy does.
- **Capture timing: safe.** It is triple-gated (host SDP attribute, Sunshine version, env var). The frame header changes only when negotiated. Note that the local vibeshine clone (2026-11-18) does not emit `x-ss-video.captureTiming` yet, so it is effectively dormant with the user's current host build.
- **Haptics PCM / speaker PCM: safe for stock Sunshine and GFE.** Flags go only to Sunshine (`IS_SUNSHINE()`) and are sent only if the app sets the callbacks. Stock Sunshine ignores unknown flags. **Unsafe with Foundation Sunshine**, which reads 0x04/0x08 as its own DS5 PCM / IR v2. Acceptable if you only target Vibeshine.
- **Steam Controller: mostly safe.** The attributes packet (magic 0x55000008) is sent to any Sunshine host and is dropped as unknown by stock Sunshine. Extra button and cap bits are ignored. Packets 0x5504/0x5505 are host-to-client only, from Vibepollo/Vibeshine. Against a Foundation host they would be its mic packets, but Foundation does not send those to clients.
- **Struct and ABI changes:** `CONNECTION_LISTENER_CALLBACKS` gains a trailing field and `DECODE_UNIT`/`STREAM_CONFIGURATION` gain fields. That is fine for submodule builds (moonlight-qt and moonlight-android compile common-c in-tree), but every client must zero-init these structs (`LiInitializeConnectionCallbacks` etc.).

## 5. Recommendation for alantian/moonlight-common-c

The target host is Vibeshine, so **use Nonary/master as the feature source**, rebased onto current upstream, with a collision fix. Do not take Foundation (qiin2333) or OnePlay opcodes; they conflict at the wire level.

Suggested order (on a branch off upstream master `b618ef2`):

1. **`git merge Nonary/master`** (merging keeps future Nonary syncs cheap, since Nonary itself merges upstream). A trial merge onto `b618ef2` conflicts in exactly **`src/Limelight.h`** (VIDEO_FORMAT/SCM bit tables and masks), **`src/RtspConnection.c`** (upstream moved codec selection into `VideoFormats.c`/`getVideoFormatFromSdp()`, while Nonary inlined the PyroWave/AV1/HEVC selection) and **`src/SdpGenerator.c`** (upstream now uses `getVideoBitStreamFormat()`; Nonary hardcodes "3"). `VideoDepacketizer.c` auto-merges but needs review (the MPEG2/H263P branch sits next to PyroWave's opaque picdata branch).
   - Resolution: keep upstream MPEG2/H263P at 0x10000/0x40000. Move local `VIDEO_FORMAT_PYROWAVE*` to free bits (e.g. 0x01000000/0x02000000/0x04000000/0x08000000, mirroring karsyboy), fix `MASK_10BIT`/`MASK_YUV444`, and add PyroWave as a case in `getVideoFormatFromSdp`/`getVideoBitStreamFormat` (bitStreamFormat 3 is still what Vibeshine expects, but only after the SDP marker check).
   - Keep wire `SCM_PYROWAVE*` at 0x00800000.. (Vibeshine's values), but **gate on `PYROWAVE/90000` / `x-ss-pyrowave.bitstream` in DESCRIBE**, so that a stock Sunshine advertising SCM_MPEG2 is never treated as PyroWave.
   - Client side (moonlight-qt / moonlight-android) must use the renamed local bits.
2. If you would rather cherry-pick in layers, use this order. Each layer is independent and negotiated:
   a. Haptics PCM (`5ba64cd`, `dda8295`): small.
   b. PyroWave negotiation and transport (`57def66` … `9348def`, then `6f05ee8`): this is where the conflicts from step 1 land. It also needs a PyroWave decoder in the client (Themaister/pyrowave @186f0393).
   c. Speaker PCM (`8f3de30` … `57f6dac`).
   d. Steam Controller (`3f9c009`): touches the same `ControlStream.c` queueing code as c, so apply it after c.
   e. Capture timing (`3fa17b6`, `e33c4d0`, `0577df8`): touches `VideoDepacketizer.c`/`VideoStream.c` after PyroWave.
   f. Tests and CI from the same commits come along naturally.
3. Optional and low-risk, if wanted: Apollo server commands (ClassicOldSong `84af637d`, opcodes 0x3000–0x3002, which do not collide with Nonary). Only useful against Apollo/Vibepollo hosts. Expect conflicts with Nonary's `packetTypes[]` index table in `ControlStream.c` (both append IDX 12–14; renumber).
4. Watch karsyboy's `PYROWAVE_DIALECT`/legacy-bit design and Nonary's `latency` and `bitrate-stats` branches. If Vibeshine moves its SCM bits off 0x00800000 (likely, given the upstream MPEG-2 conflict), karsyboy's layout is the template.

Expected maintenance cost: the `Limelight.h` bit tables and `RtspConnection.c` negotiation will conflict on every upstream codec change. Keep the PyroWave negotiation in its own helper (e.g. `src/PyroWaveNegotiation.c`) so that future merges touch only a few lines.

## 6. Wire-value mapping (alantian/moonlight-common-c `integration`, since `e8068da`)

Landed as backlog `cc-nonary-base`: a real merge of Nonary/master `0577df8` (`898201c`) plus
two `Adapt(Nonary/moonlight-common-c)` commits (`02b7e5b` renumbering, `e8068da` DESCRIBE gating).

| Item | Upstream | Nonary/master | alantian (ours) | Wire? |
|---|---|---|---|---|
| `VIDEO_FORMAT_MPEG2` / `_H263P` | 0x10000 / 0x40000 | (absent) | 0x10000 / 0x40000 (upstream) | no |
| `VIDEO_FORMAT_PYROWAVE` | — | 0x010000 | **0x01000000** | no |
| `VIDEO_FORMAT_PYROWAVE_444` | — | 0x020000 | **0x02000000** | no |
| `VIDEO_FORMAT_PYROWAVE_HDR10` (alias `_10BIT`) | — | 0x040000 | **0x04000000** | no |
| `VIDEO_FORMAT_PYROWAVE_HDR10_444` (alias `_10BIT_444`) | — | 0x080000 | **0x08000000** | no |
| `VIDEO_FORMAT_MASK_PYROWAVE` | — | 0x0F0000 | **0x0F000000** | no |
| `VIDEO_FORMAT_MASK_10BIT` / `_YUV444` | 0xAA00 / 0xCC04 | include PyroWave | upstream value + PyroWave HDR / 4:4:4 bits | no |
| `SCM_PYROWAVE` / `_444` / `_HDR10` / `_HDR10_444` | 0x00800000 = `SCM_MPEG2`, 0x02000000 = `SCM_H263P` | 0x00800000 / 0x01000000 / 0x02000000 / 0x04000000 | unchanged (Vibeshine values) | yes |
| `SCM_MASK_10BIT` / `SCM_MASK_YUV444` | no PyroWave | include PyroWave | **upstream** (no PyroWave; 0x02000000 could be H.263+) | — |
| `SCM_MASK_PYROWAVE_UNAMBIGUOUS` | — | — | 0x05000000 (pre-launch hint only) | — |
| `x-nv-vqos[0].bitStreamFormat` | 3 = MPEG-2 | 3 = PyroWave | 3 for both; the meaning follows the negotiated codec | yes |
| `BUFFER_TYPE_LOST` (alias `BUFFER_TYPE_MISSING`) / `_RECORD_START` | — | 4 / 5 | 4 / 5 (LOST data is zero-filled, not NULL as in MoreOrLess) | no |

Negotiation rule (`src/VideoFormats.c`): PyroWave is chosen only if the client set a
`VIDEO_FORMAT_PYROWAVE*` bit, the host set `SCM_PYROWAVE`, **and** the DESCRIBE has
`PYROWAVE/90000` or `a=x-ss-pyrowave.bitstream:`. Without the markers, 0x00800000 is
upstream MPEG-2, which still needs an `MPV/90000` rtpmap. Amaterasu's launch-scoped
offer and fallback are kept. `LiIsHostPyroWaveCapable()` reports the result after
the handshake. `LiGetHostFeatureFlags()` is unchanged: it still returns only the host's
`x-ss-general.featureFlags`, with no PyroWave bit.

Porting notes for clients:
* Nonary/moonlight-qt: use the macro names (unchanged). For pre-launch UI gating, do not
  rely on `serverCodecModeSupport & SCM_PYROWAVE` alone. Use `SCM_MASK_PYROWAVE_UNAMBIGUOUS`
  or a serverinfo `PyroWave*` key.
* MoreOrLessSoftware/moonlight-android: `MoonBridge.java` hardcodes VIDEO_FORMAT literals
  (0x10000/0x20000/0x30000), which must change to the values above. The SCM literals stay.
  Replace `LiSetPartialFrameDeadline()` with `LiSetVideoReassemblyDeadlineCallback()`
  (a different model). `DECODE_UNIT.partialFrame`/`partialRecords` and
  `CAPABILITY_PARTIAL_FRAMES` do not exist here. `LiGetHostPyroWaveBitstreamId()` exists.
* Leave `STREAM_CONFIGURATION.pyrowaveCompression` at 0 for Vibeshine: it returns 400 for a
  nonzero `pyrowaveCompression`.
* Other Nonary extensions are app opt-in. Haptics PCM needs the `controllerHaptics` callback.
  Speaker PCM and Steam need `LiStartConnectionWith{SpeakerPcm,SteamController}`. Steam
  attributes need an explicit `LiSendSteamControllerAttributesEvent`. Capture timing needs
  the host's `x-ss-video.captureTiming:1` and Sunshine ≥ 7.1.431. Stock clients therefore
  send nothing new. Foundation Sunshine reuses `ML_FF` 0x04/0x08 and 0x5504/0x5505/0x5510,
  so do not enable those callbacks against Foundation hosts.

## 7. Known test failures (checked 2026-11-29)

`tests/run-regressions.sh` reports **3 failing `input_motion` checks** ("controller -1 / -16 / -32768
is rejected"). This is **pre-existing on pure Nonary master (`0577df8`)**, not caused by our merge:
`src/InputStream.c` on `integration` (`e8068da`) is byte-identical to Nonary's, and Nonary master
fails the same 3 checks. Pure upstream has no `tests/` directory.

Cause: the checks come from Nonary `3f9c009` (2026-10-24), written when `LiSendMultiControllerEvent()`
took a signed `short controllerNumber`. Upstream `a1aa0a1` (2026-11-12, "Change LiSendMultiControllerEvent
number/mask arguments to unsigned") changed it to `uint8_t`, which Nonary then merged. Negative test
values now wrap to 255 / 240 / 0, and the `% MAX_GAMEPADS` reduction turns those into valid controller
slots, so the call queues the event and returns 0. A negative controller number can no longer reach
the library, so the guard these checks test is obsolete. No code change made. The checks should be
dropped or rewritten upstream in Nonary. All other regression checks and all 7 ctest ABI tests
(`-DBUILD_ABI_REGRESSION_TESTS=ON`) pass on `integration`.

> **Update (882dea7):** the 3 obsolete `input_motion` checks were replaced by wrap-around checks
> (mod 4 for GFE, mod 16 for Sunshine-family hosts); `run-regressions.sh` is now fully green.

## Last-reviewed shas (catch-up triage 2026-12-17)

Tips reviewed in this pass (compare against `origin/<branch>`; several local clones have a different checked-out HEAD). Previous pass: 2026-12-03.

| Fork | Branch | Last-reviewed | New since previous pass |
|---|---|---|---|
| Nonary | master | `3904f225` | 2026-12-17: **`3904f22`** DualSense extended output controls (host→client 0x5506: player LEDs, LED brightness, mic LED, speaker/headphone volume; opt-in through `x-ml-general.featureFlags` 0x10 when the client registers `LiSetDualSenseOutputCallback`), client→host 3.5 mm jack / mic-mute status (input magic 0x5500000A) and controller mic audio (0x5603, `LiSetControllerMicEnabled`). Labelled a Vibepollo extension; Vibeshine master (pin 4ea115e8, last commit 2026-12-04) has no host side yet, so nothing usable today and no row. Revisit (merge Nonary/master into our common-c, then client wiring) once Vibeshine handles 0x5506 / 0x5603 — check `docs/vibeshine-client-features.md`. |
| ClassicOldSong | master | `c9994368` | none |
| jlobue10 | pyrowave | `1035adbb` | 2026-12-17: upstream sync (`1035adb`: upstream through 10f876b, incl. the PyroWave reserved values 7a4d01a, received byte counts, MPEG-2/H.263+ negotiation) + the same Nonary DualSense commit (`3d08bd3`) + `4ce1474` re-indent and a test of the PyroWave capability-bit move. Nothing to port (we merge upstream ourselves; wire values tracked as pyrowave-upstream-wire-values). |
| karsyboy | master | `cc80b4f1` | 2026-12-17: upstream PyroWave reservation adopted (`cc80b4f`, `13755e1`), nanors bump. Nothing to port (pyrowave-upstream-wire-values). |
| qiin2333 | mic | `39e442e1` | 2026-12-17: `39e442e` `LI_CCAP_DUALSENSE_IDENTITY` for controller arrival (Foundation Sunshine / V+ contract). Nothing to port. |
| MoonCastDev | mooncast-android | `f71557ec` | none |
| andygrundman | andyg.xbox-oct-2026 | `c68523c8` | 2026-12-17: `c68523c` SPTP (Simple Precision Time Protocol, Meta's library) so the client can use timestamps on the host's clock. Host side only on Vibeshine branch `andyg.sptp-clock-sync`, not master; watch, no row (our cc-capture-clock-bound covers clock mapping today). |

Other source (not a tracked fork): anyosag/LuzLunar (Qt fork, see docs/forks-moonlight-qt.md) carries common-c patches as files; its patch 0006 (input send latency) → `cc-input-send-latency`.

Note for client ports: upstream **Sunshine** sends control packet **0x5504 = set player indicator LEDs**
(`ref-repos/servers/sunshine/src/stream.cpp:72`); MoreOrLessSoftware's common-c/Android (`423694dd`) consume it.
Vibeshine reuses **0x5504 as the Steam Controller haptic report**. Our common-c follows Nonary/Vibeshine, so a
player-LED port would need host-dialect detection first; not planned.
