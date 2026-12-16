# Third-party forks of moonlight-android (survey, 2026-11-29)

Baseline: `moonlight-stream/moonlight-android` `master` (local clone at `b48494cb`, "Version 12.2", 2026-09-12).
Ahead/behind numbers come from the GitHub compare API (`compare/master...OWNER:REPO:BRANCH`) unless noted.
Local clones are in `ref-repos/forks/<owner>__moonlight-android` (blob-less). Each has a
`refs/remotes/upstream/master` ref fetched from the official clone, so `git log upstream/master..HEAD` works offline.

## Method

- Listed about 470 direct forks (sorted by stars and by newest, 3 pages each) and kept those pushed in 2026.
  Then listed the forks of the three largest forks (Artemis, V+, Axixi).
- Searched GitHub for repos outside the fork network (`pyrowave`, `artemis moonlight`, `vibepollo`, and others) and
  code-searched `VIDEO_FORMAT_PYROWAVE`. That search found Delos (Kotlin/Java, has upstream history but is detached
  from the fork network), Nova, Nightjar and StreamLight.
- Checked the host side in `ref-repos/servers/vibeshine/src/pyrowave_protocol.h` and `docs/pyrowave-protocol.md`.
  This shows which client PyroWave protocols Vibeshine actually speaks.

## Key finding: there are three incompatible PyroWave wire protocols on Android

| Protocol family | Host | Android clients |
|---|---|---|
| **Vibeshine / Solarflare**: `SCM_PYROWAVE=0x00800000` (+444/HDR10 bits), `bitStreamFormat=3`, DESCRIBE `a=x-ss-pyrowave.bitstream:<8-hex>`, ANNOUNCE `x-ss-video[0].pyrowaveFeatures` (record framing, padding records, partial-frame decode), and length-prefixed fallback | **Vibeshine (the user's host)**, Vibepollo, MoreOrLessSoftware Sunshine, Koloses/Solarflare | **Moonlight X** (MoreOrLessSoftware), **Delos**, Aurora (Koloses), MoonCast (copied from Moonlight X) |
| joemossjr16: same SCM bit and `bitStreamFormat=3`, but each frame is a `PYRW` big-endian container (`pyrowave_renderer.cpp:49`) | joemossjr16/pyrowave-vibepollo | joemossjr16/artemis-android-pyrowave |
| AlkaidLab "Frame Envelope": `x-ss-pyrowave.*` / `x-ml-pyrowave.*`, native API 101.0.0, block-aware FEC (`docs/pyrowave-client-contract.md`) | AlkaidLab Foundation Sunshine | Moonlight V+ (qiin2333) |

`docs/pyrowave-protocol.md` in Vibeshine lists these compatible clients: Nonary/moonlight-qt (recommended), the "Aurora
client" (record framing, bitstream must match `186f0393`), and the azafrob/andygrundman/dimizago clients
(length-prefixed framing). The joemoss `PYRW` container is neither of those framings, so it most likely does not work
with Vibeshine. Delos's framing parser says it is ported from Nonary/moonlight-qt ("the official Vibepollo client"), and
Moonlight X has commit `02c8c799` "Support PyroWave from nonary (vibeshine) hosts". **For a Vibeshine user, the
Android PyroWave code worth porting is in Moonlight X or Delos, not V+ or joemoss.**

Licence: every fork below is GPL-3.0, the same as upstream. PyroWave itself is MIT.

---

## 1. MoreOrLessSoftware/moonlight-android: "Moonlight X"

- URL: https://github.com/MoreOrLessSoftware/moonlight-android. Branch `mlsoft-x` (also `main`, `backup/mlsoft-x-pre-12.2`).
- **321 ahead / 0 behind** (rebased onto 12.2). Last push 2026-11-26. 52 stars. Licence GPL-3.0.
- common-c: `https://github.com/MoreOrLessSoftware/moonlight-common-c.git` @ `70f1fe96` (repo default branch `mlsoft-custom2`; the PyroWave work is on the `mlsoft-pyrowave` line).
- Companion host: MoreOrLessSoftware/Sunshine. Also works with Vibeshine for PyroWave.
- Features:
  - **PyroWave in Vulkan compute** (Vulkan 1.1): `6ea97f3c` adds it as a codec, `dd4ca9fa` decodes partial (lossy) frames, `02c8c799` adds Vibeshine host support, `fd2e0c4b`/`0268990f` move to PyroWave 1.0 on Vulkan 1.1, `fa7e5cb2` updates PyroWave to 7fe0e26, `8a55d50d` sets a per-frame deadline for late frames.
  - **Vulkan video renderer with host-timed frame pacing and a jitter buffer**: `5451564f`, `6d175406`, `12468f6e`; front-buffer mode `46c2c453`; host clock calibration to the microhertz `f2dec9a4`.
  - **Host client commands** in the overlay menu (`81c3b4e3`, `cf7b8fce`) and custom key-combo commands.
  - **Stats overlay modes** with capture→present latency (`85d98daf`, `2bd96a4e`, `ef51ba7b`, `9c6b93ba`).
  - FEC percentage and send-rate settings (`c69e7815`). Decoder-slice request (`2fe2d3ed`). Decoder stall recovery (`87baed52`).
  - Artemis vendor low-latency decoder flags (`90b73c5e`, `98d82e73`). Force-HDR, Quick Launch presets, per-app overrides.
- **Port rating: HIGH.** It is cleanly rebased on current upstream (0 behind). Its PyroWave works with Vibeshine.
  The commits are small and well described, so they can be cherry-picked. The pacing and stats work is generic.

## 2. DELOS-STREAM/DELOS-android: "Delos" (detached from the fork network)

- URL: https://github.com/DELOS-STREAM/DELOS-android. Branch `main`. Created 2026-10-19. 19 stars. Licence GPL-3.0.
- Full upstream history. Merge-base with official is `b48494cb` (12.2). **3659 ahead / 0 behind** (computed locally; this includes Artemis's history plus about 1030 Delos commits since 2026-10-01).
- common-c: `https://github.com/DELOS-STREAM/Delos-common-c` @ `9c35a86c`. Adds `pyrowaveAdaptiveFec`, `pyrowaveAdaptiveBitrate`, `pyrowaveFeatures`, `pyrowaveCompression`, `pyrowaveLinkMbps` and `pyrowavePaceMbps` to the ANNOUNCE.
- Built and tested with **Vibepollo**. Started as a fork of Artemis.
- Features:
  - **PyroWave** (`61b48f04` "Vibepollo's GPU wavelet codec as a codec choice", `7ce3e6b4` HDR10). Files are in `app/src/main/jni/pyrowave-renderer/` (`pyrowaveframing.{h,cpp}` is ported from Nonary/moonlight-qt and handles both record and length-prefixed framing, with partial frames).
  - **PyroWave UDP link probe and wire budget** (`16a97820`). This matches Vibeshine's `/pyrowave-udp-probe`.
  - SGSR 1 / SGSR2 upscaling and frame generation (`23659017`, `670bf6c1`). VRR (`7d9a1f6f`). Native DualSense haptics from Vibepollo (`3357805c`).
  - Apollo-style `virtualDisplay` launch argument (`1ec3bf57`). Server commands (`79bb6251`). Clipboard sync (`ab3abe38`).
  - Stats health colours (`71f53919`). A clean-room PlayStation Remote Play stack (`865db2ea` and later).
- **Port rating: HIGH for the PyroWave parts** (framing parser, Vulkan/GL renderer, UDP probe, bitrate model), because
  they follow the same contract as the user's host. **LOW for anything else**: the UI is completely rewritten, the
  project is only weeks old and is changing fast (more than 30 commits per day).

## 3. qiin2333/moonlight-vplus: "Moonlight V+"

- URL: https://github.com/qiin2333/moonlight-vplus. Branch `master` (more than 40 `feat/`, `fix/` and `codex/` branches).
- **969 ahead / 72 behind**. Last push 2026-11-28. **4.8k stars**. Licence GPL-3.0.
- common-c: `https://github.com/qiin2333/moonlight-common-c.git` @ `7f996093` (docs reference the `mic` branch).
  Other submodules: `AlkaidLab/pyrowave` (`third-party/pyrowave`) and `AlkaidLab/lsfg-vk-android-legacy` (frame generation).
- Companion host: AlkaidLab **Foundation Sunshine**.
- Features:
  - PyroWave Vulkan decode with HDR (`dfb84462`, `2cabf6bf`, `ca594c73`, `35721623`, `72f4a3ed`). Uses the Foundation Sunshine Frame Envelope protocol, **not Vibeshine's**.
  - HDR10+ end to end (`1e4149c5`). Dolby Vision 8.1/8.4 (`a4d7ce0e`, `874d365c`). Manual HDR brightness calibration (`cd7ed355`).
  - Mic redirection (`7e755993`, `222f614f`, `c97c6d53`). Live bitrate change (`c00fb262`). Hot-switching resolution (`0ef771f6`).
  - Sunshine-style clipboard (text and PNG) (`4e6f9b8e`, `e5af4c25`). Negotiation of the host's virtual display driver (`c4ae06b6`).
  - Performance HUD (`d3f35941`, `7cebe39c`). Frame generation (`3c42127c`). Android USB/IP forwarding (`4b9deb85`). DualSense haptics, adaptive triggers and touchpad (`aec7bfbc`, `8df1e5bb`, `4c544706`).
  - Host PTS / host-cadence presentation (`4066c683`, `ee0e8dee`). Client FEC settings (`735ff524`).
- **Port rating: MEDIUM.** This is the largest feature set of any fork, but the extensions target Foundation Sunshine,
  not Vibeshine: the PyroWave, mic and clipboard wire formats are not Vibeshine's. The code is Kotlin/Compose-heavy and
  the commit messages are mostly in Chinese. Good to borrow from: HDR10+/DV decoder routing, the perf HUD,
  DualSense haptics, and host-cadence presentation.

## 4. ClassicOldSong/moonlight-android: "Artemis" (Apollo companion)

- URL: https://github.com/ClassicOldSong/moonlight-android. Default branch `moonlight-noir` (also `master` = upstream 2024, and `next` = an old 2024 Compose experiment, 114 ahead).
- **555 ahead / 55 behind**. Last push 2026-09-09. The last code commit was 2026-07-05; most work happened in 2024–2025. **4.3k stars**. Licence GPL-3.0.
- common-c: `https://github.com/ClassicOldSong/moonlight-common-c` @ `c9994368`.
- Features (Apollo protocol extensions, which Vibepollo inherits and Vibeshine partly accepts, for example the `virtualDisplay` launch argument in `src/nvhttp.cpp`):
  - Virtual display launch: `4764931c` ("Start in Virtual Display", needs Apollo), `11146303`, `30617f54`, `da323169`.
  - Resolution scale factor (`ca94c2a5`). OTP pairing (`a4f6bd63`). Server commands (`f9136f61`). Permission listing (`39dbfda8`).
  - Clipboard sync (`54f22817`, `e65e7338`, `b5559f8a`). Launching apps by UUID and app ordering (`47ad549e`, `e1b18d56`).
  - Custom and fractional FPS (`6857dd69`). Ultra-low-latency mode and vendor decoder flags (`88fe59ab`, `c5f203b6`, `3c8b9600`, `431ffebf`).
  - Secondary/external display controller (`5c290a9d` and later). Performance overlay at the bottom (`db47ced5`). Trackpad and keyboard improvements.
- **Port rating: HIGH for the Apollo-protocol client pieces** (virtual display, server commands, clipboard,
  scale factor, OTP), because they are the reference implementation that Vibepollo, and partly Vibeshine, expect.
  Check host support against the `vibeshine-diff` findings first. Activity has slowed and the branch is 55 behind upstream.

## 5. joemossjr16/artemis-android-pyrowave: "Pyrollo"

- URL: https://github.com/joemossjr16/artemis-android-pyrowave (a fork of Artemis). Branches `pyrowave` (default) and `pyrowave-adreno-tile` (adds HDR10 and fold split, 586 ahead).
- **569 ahead / 55 behind** (only 14 commits on top of Artemis). Last push 2026-09-29. Licence GPL-3.0.
- common-c: `https://github.com/joemossjr16/moonlight-common-c` @ `dd78c36b` (`pyrowave` branch: negotiation, nanors FEC, larger video buffer).
- Features: opt-in Vulkan PyroWave renderer `7e149968` (`app/src/main/jni/pyrowave-renderer/pyrowave_renderer.cpp`), 4:4:4 `dd462dbe`, quality and bitrate cap `b8dec24f`, PyroWave HDR10 `1a578abd` (adreno-tile branch). Umbrella docs are in https://github.com/joemossjr16/pyrowave-streaming. Measured about 5.7 ms decode on Adreno 840.
- **Port rating: LOW to MEDIUM.** It is small and easy to read, a good first study of a Vulkan PyroWave renderer on
  Android. But its `PYRW` frame container does not match Vibeshine's framings, and Moonlight X and Delos have since
  gone further.

## 6. Koloses/aurora-android: "Aurora"

- URL: https://github.com/Koloses/aurora-android. Branch `master`. **22 ahead / 72 behind**. Last push 2026-07-04. 6 stars. Licence GPL-3.0.
- common-c: `https://github.com/Koloses/moonlight-common-c.git` @ `0c3f6333`. Host: Koloses/Solarflare.
- Features (all PyroWave): vendored WiVRn-fork PyroWave `287653a9`, Vulkan decoder `c9a53802`, pipeline `47e520ed`, loss recovery `d0fbb4b7`/`20f70b7c`, display-timing phase lock `b9f175dc`, adaptive FEC and bitrate options `e8fb0b83`.
- **Port rating: MEDIUM (reference only).** It is the smallest diff on top of upstream, so the minimum set of changes is easy to see. Vibeshine names it as a compatible client, but its decoder is an old WiVRn-derived build (the bitstream must match) and it has been inactive since July.

## 7. derflacco/moonlight-android: "Artemide" (Artemis descendant)

- URL: https://github.com/derflacco/moonlight-android. Active branch `Artemide_Experimental_Async` (**926 ahead / 55 behind**, 375 ahead of Artemis). Default branch `moonlight-noir` is stale (2025-11). Last push 2026-11-26. 295 stars. Licence GPL-3.0.
- common-c: `.gitmodules` points to `https://github.com/derflacco/moonlight-common-c`, gitlink `c9994368` (the same commit as Artemis).
- Features: MTK, Amlogic and NVIDIA decode-latency tuning (`bb54ded9`, `794382c3`, `56d5de76`). Experimental FSR GL upscaler (`ee8e44c1` and later). Overlay Lite with HDR detection. AAudio low-latency renderer (`cfea5985`). CPU boost/affinity (`40dea096`). Settings export/import (`c7f10e62`).
- **Port rating: MEDIUM** for the decoder-latency tweaks and the AAudio renderer. Many commits are experimental.

## 8. MoonCastDev/moonlight-android: "MoonCast"

- URL: https://github.com/MoonCastDev/moonlight-android. Branch `release/1.0-beta6`. **286 ahead / 0 behind**. Last push 2026-11-10. Licence GPL-3.0.
- common-c: `https://github.com/MoonCastDev/moonlight-common-c.git` @ `f71557ec`. Also a `chiaki-ng-mooncast` submodule.
- Features: controller-first UI, PS5 and Xbox streaming, automatic bitrate (`7ab4efa6`, `e1977c9a`), PyroWave copied from Moonlight X (`19a7a655`, `82cba04a`).
- **Port rating: LOW.** Its PyroWave comes from Moonlight X, and the rest is UI and console streaming.

## 9. Axixi2233/moonlight-android: "阿西西修改版"

- URL: https://github.com/Axixi2233/moonlight-android. Branch `master` (also `dev`). **159 ahead / 72 behind**. Last push 2026-11-06. 2.4k stars. Licence GPL-3.0.
- common-c: `https://github.com/Axixi2233/moonlight-common-c.git` @ `44094274`.
- Features: touch, keyboard and gamepad UX, DualSense protocol (`91b6392f`), USB/IP to "StarCore PC" (`27b19702`), five settings profiles (`dd900633`). Commit messages are terse and in Chinese.
- **Port rating: LOW.**

## Noted, not cloned

- **Gilleece/moonlight-android-xr** (539 stars, 276 ahead): OpenXR/3D, niche.
- **bcrtvkcs/moonlight-zenith-android** (64 ahead) and **ductai199x desktop-mode** (28 ahead): small UX forks.
- **Taveszfito/Artemis-Extended…** (DualSense controller emulation).
- **Starwire** (`com.starwire`, used in zeedif/vibepollo-tuner benchmarks): no public source repo found.
- **papi-ux/nova** (Kotlin, Polaris host) and **RamazanKara/nightjar** (Rust protocol core): separate codebases, not practical to port from.
- **Nonary/moonlight-android**: last pushed 2022. Nonary's active client work is in **Nonary/moonlight-qt** and **Nonary/moonlight-common-c** (covered by the qt and common-c surveys). This is the reference PyroWave/VRR client for Vibeshine.

## Recommended port order (for a Vibeshine user)

1. **Moonlight X: PyroWave (Vibeshine-compatible) and its common-c changes.** Rebased on 12.2, with clean commits: `6ea97f3c`, `dd4ca9fa`, `02c8c799`, `fd2e0c4b`, `0268990f`, `8a55d50d`, plus MoreOrLessSoftware/moonlight-common-c `70f1fe96`. Cross-check against Nonary/moonlight-qt and the Vibeshine `docs/pyrowave-protocol.md` contract (bitstream ID `186f0393`).
2. **Delos: the PyroWave framing parser, partial-frame handling and UDP link probe** (`pyrowaveframing.*`, `16a97820`). Port only the parts that follow the Vibeshine contract.
3. **Artemis: Apollo-protocol client features.** Virtual display launch (`4764931c`, `11146303`), server commands (`f9136f61`), clipboard (`54f22817`), scale factor (`ca94c2a5`), OTP pairing (`a4f6bd63`). Port only what Vibeshine actually serves.
4. **Moonlight X: Vulkan renderer with host-timed pacing and stats modes** (`5451564f`, `12468f6e`, `85d98daf`), FEC settings (`c69e7815`), and host client commands (`81c3b4e3`, if Vibeshine has an equivalent).
5. **Artemis and Artemide: vendor low-latency decoder flags** (`c5f203b6`, `431ffebf`, `bb54ded9`, `56d5de76`) and the AAudio renderer (`cfea5985`).
6. **Moonlight V+: HDR10+/Dolby Vision routing** (`1e4149c5`, `202c7338`) and the perf HUD. The mic and clipboard are worth porting only if Vibeshine's protocol matches Foundation Sunshine's (unverified).

## Last-reviewed shas (catch-up triage 2026-12-17)

Tips reviewed in this pass (next triage starts here). Previous pass: 2026-12-03.

| Fork | Branch | Last-reviewed | New since previous pass (what matters) |
|---|---|---|---|
| MoreOrLessSoftware (Moonlight X) | mlsoft-x | `d0a9cd38` | 2026-12-17: 4 commits after `6ac26ce1`. Take: **`93a61a2c`** stream surface sized to the stream (fitted inside the display mode's physical size) instead of the view: Android TV lays views out at 1080p on a 4K mode, so the SurfaceView buffers and with them the Vulkan swapchain came out at 1080p → `and-pyrowave-tv-surface-size` (our PyroWave Vulkan renderer has the same `sizeSurfaceForStream()` path; MediaCodec output is unaffected). Skip: `00c1997a` session tracing (MLX's own Sunshine fork `/sessiontrace`), `d0a9cd38` common-c bump for the frame-timing doc / split frames / partial-frame grace (MLX host or PyroWave triage), `30995576` front-buffer keep-awake pixel (MLX Vulkan renderer feature we don't have). |
| DELOS-STREAM (Delos) | main | `8f4056bf` | 2026-12-17: 537 commits after `0c27b877`, nearly all Delos shell (tutorial, hints, media viewer, benchmark, DELOS Pearl/Tide upscaler and frame generation, PlayStation Remote Play, AYN/Kishi glyphs and rumble, desktop twin, l10n, docs). Take: **`f1ba78a8`** (+ fix **`e17b55ac`**) Auto surround: Stereo / 5.1 / 7.1 / Auto, Auto asks for 7.1 when the game output has eight channels or Android 13's spatializer renders 7.1 for USAGE_GAME, 5.1 for six channels, stereo otherwise; settings show what Auto gives now → `and-surround-auto`. Checked and not needed: `d903d376` Shield TV gamepad Select reported as Back (Delos-specific: there the press opened their own stream menu), `5d8f5b04` / `cb4a6e47` stream-lifecycle rules of their shell, `ce796533` OpenSSL SVE guard (their own vendored OpenSSL build). |
| qiin2333 (V+) | master | `b0b68158` | 2026-12-17: 73 commits after `5165d0e5`. Take: **`22e6d207e`** metered check that sees through a VPN: since Android 10 a VPN without `setMetered(false)` reports metered over unmetered Wi-Fi, so our and-metered-bitrate picks the metered bitrate on Wi-Fi + Tailscale/WireGuard; V+ resolves the VPN's underlying transport and only stays metered if a matching non-VPN network is metered → `and-metered-vpn-wifi` (the "metered connection" warning has the same issue in upstream). Not taken: `a15a1abd1` removes generic `InputDevice.getBatteryState()` polling (upstream issues moonlight-android#1389/#1395, system-wide input stalls on some devices; unverified, drops battery reporting for non-SHIELD pads — revisit if upstream acts), `94bcac94a` trigger-pressure merge + stale input after focus loss (their shared-player/gyro code), `44e4cfea2` / `5b2c9aea6` API 22 passthrough crashes (their Kotlin renderers). Skip: EasyTier remote routes, Crown virtual keys, settings search, controller diagnostics, CI/release. |
| derflacco (Artemide) | Artemide_Experimental_Async | `bfdadbb8` | none |
| ClassicOldSong (Artemis) | moonlight-noir | `c5cf27f4` | none |
| joemossjr16 | pyrowave | `387d3a5c` | none |
| Koloses (Aurora) | master | `4c8d1aff` | none |
| MoonCastDev | release/1.0-beta6 | `5e41a3a1` | none |
| Axixi2233 | master | `f0c5967c` | 2026-12-17: 23 commits after `d04d6a79`: StarCore QR pairing (IPv6), optional Vulkan render mode + frame generation, GLES HDR metadata / HDR headroom for their FSR GL path, `enforceDisplayMode` pinning (their setting), configurable decode frame queue, macOS-host shortcut sets (StarCore host identity; ours is host-platform-serverinfo), cross-subnet discovery sweeps. Nothing to port. |
| jlobue10 | moonlight-noir | `c09e3f0d` | 2026-12-17: upstream merge (pairing APIs, RSA-4096, GitHub Actions; we merge upstream ourselves) + version bump to common-c pyrowave `3d08bd3`. Nothing to port. |

GitHub re-scan 2026-12-17 (forks of moonlight-stream/moonlight-android pushed after 2026-12-03, compared against upstream master): nothing new worth cloning. Seen: `Gilleece/moonlight-android-xr` (552★, 282 ahead: Android XR headsets, stereo layers — own platform), `bcrtvkcs/moonlight-zenith-android` (71 ahead: Windows media keys in Picture-in-Picture, rebrand), `waw1w1/moonbeam-android` (38 ahead: partial lossless updates and mic for its own host), `Eckobrew` (97 ahead: Material You UI, WoL on tap), `jsphgei-dot/moonlight-htpc` (QR pairing and phone motion for its own HTPC suite), `luoanb/moonlight-quest` (Quest pointer), `brrrassica/omascreencast-tv-client` (screencast product), `amarinne` (USB tethering), `nlevi-dev/MoonlightAndroidLegacy` (TLS 1.2 on old Android), `super-vegeto`; 0 ahead: `ebowwa`, `TheRealKasumi`, `HYB08d8`, `hamzajazib`, `Howard20181`. None added to repos.tsv.

GitHub re-scan 2026-12-03 (forks of moonlight-stream/moonlight-android pushed after 2026-11-30; `gh` repository search for pyrowave / vibeshine / "moonlight sunshine client" pushed after 2026-11-30): nothing new worth cloning. Seen: `MatteoGisondi/moonlight-android` branch `dualsense` (2 ahead; `87c3f103` DualSense on Android 11 where the kernel binds it to hid-generic but the hid-playstation key layout is installed → `and-dualsense-hidgeneric`, small enough to port from the single commit), `jonas-oliveira-coder` (13 ahead: session/display-mode picker and USB-tethering bridge for its own host setup), `Ainierheokami` (272 ahead, Axixi-based), `yjwffgsfm` (Axixi mirror), `dcatcher9` (974 ahead, Galaxy XR SBS/depth on Artemis), `mmaxx112233ax-byte` (rental UI), `bbusn`, `fanray84` (CI). Outside the network: `leonidas10009/Artemis-2026` + `artemis_android_tv` (for its own "Apollo 2026" host), `SunshineStream/Sunshine-client` (LizardByte's own multi-platform client incl. Xbox/Android, a separate codebase). Earlier scans (2026-11-29/30): `dknz22/moonlight-android-foghub`, `predmore/foldcade-moonlight`, `chenjunhuayu`, `Soleil-des-chats/moonlight-vr`, `RamazanKara/nightjar`, `daniel-zn/artemis-android-tv`, `chent1030`, `qingyechan`, `tonocarvacho`, `captantan`, `waw1w1`, `Xu-Perry/sidelantern-android`, `ineedmypills/Vibemis`. None added to repos.tsv.
