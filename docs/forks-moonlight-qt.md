# Third-party moonlight-qt forks worth knowing (survey 2026-11-29)

## Method

- Listed all forks of `moonlight-stream/moonlight-qt` with `gh api .../forks` (sort=stargazers and sort=newest; 1,462 returned, 1,607 claimed). That gave 622 unique forks pushed in 2026.
- Ran `compare/master...OWNER:DEFAULT_BRANCH` on each one. 132 were ≥3 commits ahead. Read the commit subjects for every fork ≥5 ahead (102 forks). Checked the branch lists of the main candidates (andygrundman's PyroWave work is only on a non-default branch).
- Searched outside the fork network (`gh search repos` for pyrowave, vibepollo, vibeshine moonlight, …). Found **FoggyBytes/StreamLight** (189★, a Moonlight-qt derivative with its own history) plus a few smaller ones, listed in the appendix.
- Cloned the forks below with `--filter=blob:none` to `ref-repos/forks/<owner>__moonlight-qt`. Each clone has an extra remote, `upstream`, pointing to github moonlight-stream/moonlight-qt. Counts marked "non-merge ahead" come from `git rev-list --no-merges upstream/master..HEAD`. Upstream master was `a85f933e` (2026-11-27).
- License: every fork is GPL-3.0, the same as upstream. Vendored PyroWave and Granite are MIT. Porting raises no license problem; keep the copyright headers and the MIT notices for the vendored codec.

### PyroWave wire compatibility (important for a Vibeshine user)

Vibeshine (`ref-repos/servers/vibeshine/src/pyrowave_protocol.h`, commit 95254e27) advertises these values:
- `SCM_PYROWAVE=0x00800000`, `_444=0x01000000`, `_HDR10=0x02000000`, `_HDR10_444=0x04000000`
- `bitStreamFormat=3`, `PYROWAVE_BITSTREAM_ID "186f0393"`, sent in the RTSP attribute `a=x-ss-pyrowave.bitstream:`

How each fork's common-c `Limelight.h` compares:

| Fork | PyroWave bits in its common-c | Works with Vibeshine? |
|---|---|---|
| Nonary | `VIDEO_FORMAT_PYROWAVE*=0x0F0000`, `PYROWAVE_BITSTREAM_ID "186f0393"`, plus record framing and LZ4 features | **Yes. This is the reference implementation, by the same author as Vibeshine.** |
| FoggyBytes/StreamLight | Same as Nonary (it copies Nonary's code) | Yes |
| MoreOrLessSoftware | SCM 0x00800000… ("as the Aurora, Solarflare and nonary (vibeshine) hosts define them") | Probably yes, from the SCM bits; the bitstream pin is not checked |
| andygrundman | SCM 0x00800000…; commit 91fce2ea says "Supports Vibeshine host" | Probably yes |
| Koloses/aurora | Same 0x0F0000 / SCM 0x00800000 bits, but the codec is the WiVRn PyroWave fork | Doubtful (different bitstream) |
| karsyboy/Pyrolight | New SCM 0x10000000… plus `SCM_PYROWAVE_LEGACY 0x00800000`; targets Pyroshine | Partly (legacy bit only) |
| MrOz59/Hestia | `VIDEO_FORMAT_PYROWAVE 0x01000000`, `SCM_PYROWAVE 0x40000000` (Hermes) | No |
| qiin2333 | Its own `PyrowaveProtocol.h`: 64-byte wire header, XOR FEC, `CAPABILITY_PYROWAVE 0x100` | No (foundation-Sunshine protocol) |

---

## 1. Nonary/moonlight-qt — the Vibeshine author's client

- URL: https://github.com/Nonary/moonlight-qt · branch `master` @ `41784d6c` · last push 2026-11-28 · 223★
- Compared with upstream: 389 ahead (API, merges included) / 369 non-merge ahead / 148 behind. Merge-base `17d5b1a8`.
- common-c: **forked**, `Nonary/moonlight-common-c` @ `0577df88`, 26 ahead / 2 behind upstream. Its additions:
  - PyroWave negotiation, lost-packet delivery, critical packets and record starts, LZ4 detail compression
  - controller haptics waveform protocol, DualSense speaker PCM callback, Steam Controller 2026 extensions
  - capture-timing metadata
- PyroWave is vendored as source in `pyrowave/` (pyrowave 186f0393 plus a Granite subset, with local patches; `pyrowave/VENDOR.txt`). It is not a submodule.
- Features (representative commits):
  - **PyroWave decode**, all in `app/streaming/video/pyrowave/*`, `d3d11pyrowave.cpp`, `app/backend/pyrowaveudpprobe.cpp`:
    - D3D11 surfaces: `947a3daf`
    - Decodes frames that lost packets: `8c3c0f48`, `5f9ce4a4`, `8c339704`
    - Linux libplacebo surfaces: `e1de54db`
    - Async compute: `5bb5902f`
    - Bitrate calibration against host throughput: `f1cae23e`, `af6b966d`
    - Windows NIC receive-ring fixer: `41312909`; Linux receive-buffer fixer: `6a7bfd90`
    - LZ4 detail compression: `48999f16`
    - Metal on macOS: `41d9df5c`
    - HDR fallback: `89e93e10`
  - **VRR frame-pacing engine** (~180 commits). New `app/streaming/video/ffmpeg-renderers/pacer/vrr/*` (vrrtimingcontroller.cpp is about 4.5k lines). Representative commits:
    - `cd8f7446` GPU-ready adaptive pacing
    - `eeff2646` self-calibrating playout delay
    - `f6024a84`/`118eebd1` DXGI waitable pacing
    - `fbbfd11f` goal solver
    - `17cf90ed` Ultra Low Latency mode
    - `89c48cc6`/`7d4940e5` Wayland and gamescope at 120 fps
  - **Controllers**:
    - DualSense haptics over Bluetooth and USB: `72b93617`, `3a756489`
    - DualSense speaker audio: `b72d0c20`
    - Steam Controller (2026) HID driver: `e6cd0ce7`
    - Merged-gamepad fix: `9586f815`
  - **Host integration**:
    - Shows host display warnings: `3ae5f3b0`, `d54e6c04`
    - Sleep a paired host: `696afb07`
    - Host capture-to-display latency stat: `5c716ab4`
    - Per-game video settings per host: `4aa59cf1`
  - **UI and platform**:
    - Controller-focused console UI: `17c572d7`
    - KWin direct scanout guard: `af72edf4`
    - SteamOS/Deck integration: `d1828172`
    - PresentMon/ETW diagnostics: `7a4ed660`
- About 35 branches. The VRR experiments are `vrr14`, `vrr17`, `vrr-goal-solver`, `legacy-vrr8`, … and the haptics/speaker work is `codex/dualsense-speaker-integration-20261122` and `dot/issue-475-speaker-pcm-abi`.
- **Port rating: HIGH for PyroWave and haptics, MEDIUM for VRR.**
  - PyroWave is the only implementation that is guaranteed to match the user's host (same author, same bitstream ID).
  - The fork is very large (596 files, +147k lines outside `pyrowave/`). `d3d11va.cpp` (+2.9k), `plvk.cpp` (+2.3k), `ffmpeg.cpp` and `session.cpp` are heavily modified, so conflicts with upstream and with other ports are certain.
  - Port PyroWave plus the common-c additions as one unit. Make the VRR pacer a separate, optional step.
  - StreamLight and part of MoreOrLess already depend on this code.

## 2. qiin2333/moonlight-qt — "Moonlight V+" (foundation Sunshine companion)

- URL: https://github.com/qiin2333/moonlight-qt · branch `master` @ `1a79578e` · last push 2026-11-28 · **1,293★** (the most popular fork)
- Compared with upstream: 364 ahead (API) / 320 non-merge / 102 behind.
- Branch `codex/pyrowave-vulkan-surfaces` = master + `e4b7f234` (decode directly into Vulkan surfaces). About 60 other feature branches.
- common-c: **forked**, `qiin2333/moonlight-common-c` @ `45c997fd`, 83 ahead / 69 behind. Its PyroWave protocol is incompatible with Vibeshine (see table).
- It also adds submodules: AMF, usbipdcpp, libusb, asio, spdlog.
- Features:
  - Video Super Resolution on Windows (AMD/Intel/NVIDIA) and macOS: `9e8062eb`
  - Custom remote resolution and frame rate, separate from the local display: `dbe5f86f`, `b5e21165`
  - Microphone redirect: `ec298db1`
  - 7.1.4 audio: `d4dcacef`
  - **Bidirectional clipboard** over control packet 0x5508, including PNG and blob transfer: `a1b1bae2`, `9fadede5`, `f80b8a92`. Runs in a helper process: `18ba79c2`
  - ABR client: `b1d3bbe1`
  - Auto-reconnect: `4f4f8e41`
  - HDR10+: `2ee82d5f`
  - HDR brightness profile: `196b47ff`
  - Host cursor-shape sync: `e2c1bd64`
  - DualSense haptics on Windows, macOS and USB speaker: `61a21809`, `063b5ccd`, `f5f701a3`
  - Reverse USB/IP forwarding: `7dfbb4ee`, `63af48df`
  - Client FEC settings: `99e99e1f`
  - Win11-style overlay menu: `01cadec1`
  - Searchable settings: `31ba6f9a`
  - Precision touchpad: `29985de2`
  - Experimental PyroWave: `e476a93d`
- Many commit messages are in Chinese. Several features need foundation-Sunshine host extensions (clipboard 0x5508, ABR, file mapping, USB).
- **Port rating: MEDIUM.**
  - Host-agnostic items are good picks: VSR, HDR10+, reconnect, cursor/precision touchpad, remote-resolution scaling.
  - Clipboard, mic, ABR and PyroWave use qiin's own protocol, not Vibeshine/Apollo's.
  - The UI is heavily rethemed (neo-brutalism, `21600932`), so QML conflicts will be large.

## 3. FoggyBytes/StreamLight — not part of the fork network

- URL: https://github.com/FoggyBytes/StreamLight · branch `main` @ `234c590a` · last push 2026-11-28 · 189★ · version 8.8.4
- History is not related to upstream: 773 commits starting with "Initial commit" on 2026-03-13. Most commits are "Update X.Y.Z – see changelog.txt", so ahead/behind cannot be computed.
- common-c and PyroWave are vendored in-tree. Its common-c `Limelight.h` carries Nonary's PyroWave definitions.
- Windows-only. It works with the companion host tool **FoggyBytes/StreamTweak** through a signed command bridge.
- Features, per README and changelog:
  - Gamepad-first UI with rebindable combos, on-screen keyboard, navigation sounds, grid/search library, play time, pinned games
  - Changing resolution, fps, bitrate or HDR **mid-stream** (with a reconnect)
  - Fractional V-Sync
  - "Remote Input / Remote Monitor" controls for Vibeshine/Vibepollo 2.0 hosts
  - Nonary's VRR (from 6.0.0) and PyroWave (from 6.4.0), plus a PyroWave Test
  - LG webOS TV control
- **Port rating: LOW for code, useful for UX ideas.** The squashed history makes cherry-picking impractical, and its engine work is Nonary's anyway. Take UI ideas only (mid-stream settings panel, Vibeshine host controls).

## 4. andygrundman/moonlight-qt — macOS Metal and PyroWave (non-default branch)

- URL: https://github.com/andygrundman/moonlight-qt · **branch `andyg.macos-metal-frame-pacing-pyrowave2`** @ `0d5e3b54` (2026-10-11). `master` is 0 ahead. 84★.
- Compared with upstream: 42 ahead / 86 behind.
- Related branches: `andyg.macos-metal-frame-pacing` (21 ahead), `andyg.pyrowave-macos` (19), `andyg.macos-metal-frame-pacing-pyrowave` (38), plus older `coreaudio-spatial-mixer`, `macos-edr`, `nanors-qt`, `imgui`.
- common-c: **forked**, `andygrundman/moonlight-common-c` @ `92c1cfae` (3 ahead / 62 behind). PyroWave is a **submodule** `andygrundman/pyrowave` @ `088e3b91`. Also adds imgui and implot submodules.
- Features:
  - New FrameQueue/FramePacer ported from Xbox, for vt_metal: `34050dcc`, `0a643bb5`, `f0ab310a`
  - Native CoreAudio renderer with spatial audio: `b5f0735a`
  - Metal EDR tone mapping: `31eb0e05`, `36170f37`
  - **PyroWave via the upstream Metal decoder (Vibeshine host, HDR, 4:4:4)**: `91fce2ea`, `4f996000`; high-precision mode: `48b9123b`
  - ImGui dev UI/stats: `02c3ce9b`
  - MoltenVK Vulkan option: `cb2e8376`
  - The app is renamed "Moonlight Metal.app": `37158068`
- andygrundman has contributed to upstream before, and the code quality is high.
- **Port rating: MEDIUM-HIGH if macOS matters, otherwise LOW.**
  - It overlaps with Nonary's Metal PyroWave (`41d9df5c`). Choose one of the two.
  - The rename and app-ID commits must be dropped.

## 5. MoreOrLessSoftware/moonlight-qt — pacing, PyroWave on Windows, overlay menu

- URL: https://github.com/MoreOrLessSoftware/moonlight-qt · **default branch `mlsoft-custom2`** @ `21308de4` · last push 2026-11-28
- Compared with upstream: 130 ahead / 93 behind.
- Other branches: `mlsoft-stream-process`, `sdl-raw-input`, `bitrate-button`. The same author maintains an Android fork, `ref-repos/forks/MoreOrLessSoftware__moonlight-android`.
- common-c: **forked**, `MoreOrLessSoftware/moonlight-common-c` @ `70f1fe96` (15 ahead / 62 behind; the branch is shared with their Android client, `3ce6f141`). It uses Vibeshine-compatible SCM bits.
- Features:
  - **Host-cadence frame pacer** with per-frame tearing: `5dd4c135`, `a1938068` alpha-beta filter, `cbd5d89d` UI
  - **PyroWave** on Windows D3D11:
    - Adds the codec: `63e63b41`
    - 4:4:4: `44e788a3`
    - Deadline cut: `ddf73797`
    - Record framing: `4728625f`, `c9ace1cc`
    - Plane-direct draw: `de5f7c52`
    - PyroWave 1.0.0: `c81fa360`
  - AMF decode: `87111a5b`, `9185dda9`
  - Capture-to-present latency using the host clock: `9ecd6a64`, `ef24bf2d`
  - Video presets: `3bf0cb2a`
  - FEC setting for Sunshine hosts: `8f76ba5c`
  - **In-stream overlay menu** with custom commands, which **shows the host's client commands** (Apollo/Vibeshine-style server commands): `25191cfe`, `f64f7f26`, `6ddb6ba6`; `app/streaming/hostcommands.cpp`, `app/streaming/overlaymenu.cpp`
  - GameInput Xbox path: `91c58b7e`
  - Per-gamepad gyro filtering: `7ef57d25`
  - Host LEDs and battery: `a1324a81`
  - Tabbed settings: `d9ead11b`
- **Port rating: HIGH for the overlay menu and host commands and the latency stats; MEDIUM for its PyroWave and pacer.**
  - Its PyroWave and pacer overlap with Nonary's. Choose Nonary's for the Vibeshine bitstream guarantee.
  - The overlay menu is well isolated in new files.

## 6. karsyboy/Pyrolight — PyroWave for the Pyroshine host

- URL: https://github.com/karsyboy/Pyrolight · branch `master` @ `21bee419` · last push 2026-11-24
- Compared with upstream: 109 ahead (API) / 91 non-merge / **2 behind** (closely synced).
- common-c: **forked**, `karsyboy/moonlight-common-c` @ `3264a53e` (21 ahead / 1 behind). Its PyroWave bits are new values plus a legacy bit (see table).
- PyroWave is built from Pyroshine's vendored tree: `5208bdd9`, `412ffac1`.
- Features:
  - Vulkan PyroWave HDR and 4:4:4 decoder (Linux and Windows): `d8caa278`, `ece29288`, `7b2d3454`
  - UDP bandwidth calibration: `ee7aca07`
  - VRR: `95691afa`, `5e17d18a`
  - Microphone "like Nightjar": `e791b8f4`
  - Settings IPC/CLI and stream switching: `9b84c3eb`, `b437ab92`
  - DualSense Edge identity: `bec057c0`
  - Native Wayland preference: `449fc224`
  - Packaging (.deb, .rpm, Arch): `14b24304`
  - Unit tests for framing and bandwidth: `22acc1d6`
- **Port rating: MEDIUM-LOW.**
  - It tracks upstream cleanly and has tests.
  - The PyroWave protocol targets Pyroshine, not Vibeshine, and it overlaps with Nonary's.
  - The CLI/IPC settings API is the one feature that nobody else has.

## 7. MrOz59/Hestia — client for Hermes (Apollo on Linux)

- URL: https://github.com/MrOz59/Hestia · branch `master` @ `9d50e3b9` · last push 2026-11-16 · 19★
- Compared with upstream: 57 ahead (API) / 50 non-merge / 136 behind.
- common-c: **forked**, `MrOz59/moonlight-common-c` @ `0d1a78bc` (22 ahead / 69 behind). Its PyroWave bits are Hermes-specific.
- Features:
  - **Apollo/Hermes OTP (host-initiated) pairing**: `dc919c67`
  - Clipboard sync and capability forward-compatibility: `b46ded6e`
  - `hermes_kms` virtual-display backend: `c5c11cce`
  - `hestia://` and `moonlight://` deeplinks: `fbfe1dab`
  - Codec capability probe and quality presets: `a201f5d3`, `cd15a441`
  - Pacing from the fractional refresh rate: `8b125b08`
  - Hermes diagnostics: `ded34759`, `1220aa97`
  - Open Host Web UI: `58dad63a`
  - PyroWave (Linux): `5adca01e`, `9875be3e`
- **Port rating: MEDIUM.**
  - Apollo OTP pairing and the deeplink/fractional-refresh commits are small and host-agnostic. Check whether Vibeshine supports Apollo-style OTP before porting the pairing work.
  - The diff is moderate (85 files).

## 8. Koloses/aurora-qt — the earliest PyroWave client

- URL: https://github.com/Koloses/aurora-qt · branch `master` @ `2c574a9e` · last push 2026-07-04 (stale)
- Compared with upstream: 34 ahead / 195 behind.
- common-c: **forked**, `Koloses/moonlight-common-c` @ `a5228fae` (8 ahead / 78 behind).
- Features:
  - Vendored WiVRn PyroWave fork: `1add6ce5`
  - Vulkan swapchain decoder: `76813a1d`
  - Keeps the previous picture on loss: `f64af52d`
  - Phase-locks the host to the display with `VK_KHR_present_wait`: `9fab35c8`
  - HDR10: `15e7a8b2`
  - Catmull-Rom scaling with dither: `575424f2`
  - Adaptive FEC and bitrate opt-ins: `7683c873`
- **Port rating: LOW.** It is stale, uses a different PyroWave bitstream, and later forks have superseded it. The present_wait phase-lock idea is worth reading.

## 9. vibesoftwarecoder/MoonlightVibe — mic, second stream, USB

- URL: https://github.com/vibesoftwarecoder/MoonlightVibe · branch `master` @ `ae296b0b` · last push 2026-11-25 · 13★
- Compared with upstream: 136 ahead (API) / 90 non-merge / 2 behind.
- common-c: **forked**, `vibesoftwarecoder/moonlight-common-c-mic` @ `22767401`. That repo forks `logabell/moonlight-common-c-mic`, which is outside the moonlight-stream network.
- Features:
  - **Encrypted client microphone passthrough** with capture-clock pacing: `d4cf9b09`, `e30d1c13`, `0848f61e`
  - MultiSeat seat discovery and per-seat settings: `71009e96`, `dd6221c2`
  - **Second window, second video stream**: `c66d4304` … `1a76a479`
  - USB forwarding (Windows): `21f22912`, `15c09dda`
  - Lower buffering: `31e0ded9`
- **Port rating: MEDIUM for mic.** Check that its mic protocol (logabell lineage, also used by xenstalker02/vibelight for Vibepollo) matches Vibeshine's mic receiver. The multiseat and second-stream work needs that host.

## 10. anyosag/LuzLunar — macOS client for its own Apollo fork

- URL: https://github.com/anyosag/LuzLunar · branch `master` @ `10bd8078` · last push 2026-11-22
- Compared with upstream: 255 ahead (API) / 180 non-merge / 10 behind.
- common-c: **upstream** @ `94c65fd3` (0 ahead / 2 behind). Security fixes are carried as patches: `611b0c12`.
- Features:
  - Apollo clipboard sync, including rich content and files: `0bf755e7`, `8c73586a`, `8a64cfdf`
  - Per-app stream profiles: `c00ef3af`
  - Mac modifier remapping: `61cf91f0`
  - Trackpad passthrough as a Windows touchpad: `adb86215`
  - Adaptive bitrate: `9f7f1e49`
  - One stream per Mac display: `ee17c368`
  - Mac mic and camera lent to the PC: `210265dc`, `beefeac1`
  - Native Liquid Glass UI: `b22c845f`
- **Port rating: LOW-MEDIUM.**
  - It is macOS-specific, and many features need "LuzLunar's Apollo".
  - Per-app profiles and the Apollo clipboard client (`apolloclient`) are portable ideas.
  - The diff is very large (426 files, +84k lines).

---

## 11. linckosz/moonlight-qt — Video Super Resolution and the MWSR upscaler (added 2026-12-03)

- URL: https://github.com/linckosz/moonlight-qt · branch `master` @ `65c310c4` · 5★ · 20 ahead / 47 behind upstream · pushed 2026-12-02.
  Author of the upstream VSR pull request and of moonlight-web. common-c = upstream.
- What it adds (151 files, +58k lines, much of it vendored): a new **D3D12 renderer** (`d3d12va.cpp`, 6.5k lines) with NVIDIA VSR / Intel VPL / AMD AMF
  video processors and shader upscalers (FSR1, NIS, SGSR1), and since 2026-11 **MWSR** ("MoonlightWeb Super Resolution", MIT, one-pass spatial upscaler +
  sharpen) for D3D12, the **libplacebo Vulkan renderer** (`78b1f585`, `761ba600` one pass from the decoder's planes) and the **Metal renderer** (`a005d4e8`),
  Performance/Quality modes (`65c310c4`), an "Auto" choice per GPU vendor, `videoenhancement.{cpp,h}` capability probing.
  Ships prebuilt `dxcompiler.dll` / `libvpl.dll` binaries and new submodules (AMF, DirectX-Headers, FidelityFX-FSR) — never take those as they are.
- Host-independent. Overlaps our `qt-vsr-hdr10plus` (D3D11 VSR from V+) and `ios-metalfx-upscale`.
- **Port rating: MEDIUM for the MWSR shader path on Metal + Vulkan only** (shaders ~1k lines, `vt_metal.mm` +444, `plvk.cpp` +419 — both files are heavily
  changed on our vibe by the Nonary pacer and the macOS Metal work, so it is a re-implementation around the shaders, not a cherry-pick);
  LOW for the D3D12 renderer (a second Windows renderer beside Nonary's D3D11 one). Parked as `qt-mwsr-upscaler` (owner triage).

## 12. bobbe3636/moonlight-qt_PenPressure — Windows pen input and multi-screen windows for Apollo (added 2026-12-03)

- URL: https://github.com/bobbe3636/moonlight-qt_PenPressure · branch `master` @ `29a5a494` · 0★ · 54 ahead / 10 behind · pushed 2026-12-01.
  Windows-only builds; common-c = upstream, patched at build time by `scripts/patch-common-c.py` (do not run it; read it).
- Useful with Sunshine/Vibeshine: **`321ec79d` native Windows pen input** (subclasses the stream window, reads `WM_POINTER` pen data incl. coalesced history and
  himetric positions, sends `LiSendPenEvent` with pressure, tilt/azimuth, barrel button, eraser, hover/hover-leave; hosts without pen support keep mouse
  behaviour), follow-ups `027fa1c9` (side-button clicks synthesized by the tablet driver), `c6ed6b52`/`e67c9526`/`7c728baf` (stuck buttons, per-sample pressure,
  no Windows pen/touch feedback over the stream); the Wacom raw-report / Wintab / Raw Input paths (`96308886`, `a41aaa6a`, `31e96c2f`, `92e28530`) are a
  per-tablet rabbit hole — leave them. **`551811c6`** a gamepad that disappears is kept on the host for 5 s with nothing pressed, so a wireless pad's short
  dropout (or the gone/back/gone sequence when it powers off) does not unplug and re-plug the host's virtual pad.
- Not for us: companion windows for the host's extra screens (one stream per screen; Apollo virtual displays), host pointer drawn locally (Apollo control
  messages 0x7C01–0x7C03), clipboard through Apollo's endpoints, Parsec-style stream menu, rebindable shortcuts, gamepad button remapping. `29a5a494`
  reconnect after a drop = our qt-reconnect-deeplinks; its second half sends absolute mouse positions unreliable-sequenced with a reliable resend of the last
  position (common-c patch) — idea only, changes input delivery for every host.
- **Port rating: MEDIUM** for pen input (`qt-windows-pen-input`, Windows only; iOS has Pencil, Android has upstream stylus), **small** for the dropout grace
  (`qt-gamepad-dropout-grace`).

## Appendix: also seen (not cloned)

- **kmobs/moonlight-qt** (branch `nonary`): a mirror of Nonary's fork. Skip.
- **xenstalker02/vibelight** (non-network, 15★): Steam Deck client with encrypted mic passthrough for Vibepollo. common-c is `xenstalker02/moonlight-common-c`.
- **nyteghost/vibelight**: Vibepollo-themed. Adds auto-reconnect, clipboard sync with Apollo-style hosts (`0f052e43`), and a shortcuts menu.
- **oaa20203-source/deckvoid** ("!ink", non-network): Deck client for Apollo/Vibepollo with vendored PyroWave and adaptive bitrate.
- **zevro-ai/moonlight**: a minimal PyroWave decode (4 commits).
- **simplysanatori/moonlight-xr-steam-frame** (30★): OpenXR client for the Steam Frame. A different product.
- **Eckobrew**: CVDisplayLink vsync on macOS and clipboard opt-in.
- **KotLikeCat**: macOS clipboard (MLCB bundle).
- **silverpoetry**: native cursor and touchpad gestures.
- **emog33k**: "LocalRDP" agent.
- **Simiely**: connection-quality overlay.
- **Kaynegiordano/KanePlay**: D3D11 frame doubler.
- **RamazanKara/nightjar** desktop client (Rust, SDL3/FFmpeg, Windows/Linux/macOS; for its own Rubylight host): assessed 2026-12-18 together with the Android app, not tracked. See docs/forks-moonlight-android.md §10.
- **laweirdo/bulan-qt**, **Djingerr/CocoOS**, **WonderwerksSoftware/perigee**, **BarMy49/perigee**: UI and console-shell reskins.

## Recommended port order

1. **Nonary — PyroWave plus its common-c additions.** Cherry-pick the `feat/fix(pyrowave)` series. The vendored `pyrowave/` must match Vibeshine's `BITSTREAM_ID 186f0393`. This is the only certain wire match for the user's host.
2. **Nonary — DualSense haptics and speaker, and the host-warning, sleep and latency stats.** These depend on Nonary's common-c, which item 1 already brings in.
3. **MoreOrLessSoftware — overlay menu with host client commands, and the capture-to-present latency stats.** Mostly new files, and it fits Vibeshine/Apollo server commands.
4. **Nonary — VRR pacer** as an optional, separate effort. It is very large and touches d3d11va, plvk and ffmpeg.cpp heavily; compare it with MoreOrLess's lighter host-cadence pacer first.
5. **qiin2333 — host-agnostic items:** VSR (`9e8062eb`), HDR10+ (`2ee82d5f`), auto-reconnect (`4f4f8e41`), precision touchpad and cursor sync. Skip its clipboard, mic and PyroWave (different protocol).
6. **Mic passthrough:** from MoonlightVibe or xenstalker02/vibelight, after confirming Vibeshine's mic protocol (logabell lineage).
7. **MrOz59/Hestia — small pieces:** Apollo OTP pairing (if Vibeshine supports it), deeplinks, fractional-refresh pacing (`8b125b08`).
8. **andygrundman — Metal pacer, CoreAudio and EDR** only if macOS is a target. Choose either it or Nonary's Metal PyroWave, not both.
9. For ideas only: StreamLight (mid-stream settings, Vibeshine Remote Input/Monitor UI), LuzLunar (per-app profiles, Apollo clipboard client), Pyrolight (CLI/IPC settings).

## Last-reviewed shas (catch-up triage 2026-12-17)

Next triage starts from these. Previous pass: 2026-12-03.

| Fork | Branch | Last-reviewed | New since previous pass |
|---|---|---|---|
| Nonary | master | `d3c96b9f` | 2026-12-17: 25 commits after `0feb43f9`. Take: **`c8a392e5`** sets `PKEY_EdgeGesture_DisableTouchWhenFullscreen` on the stream window (Windows) so edge and three-finger swipes reach the host in fullscreen instead of opening Action Center / Task View → `qt-windows-touch-edge-gestures`. Already have: `61cff94a` NSBonjourServices (upstream 131cb270), `4f81bf70` Steam Controller quit combo on direct HID input (our qt-steam-controller-parity routes Steam Controller reports through `processControllerButton()`, combos included). Part of the parked big item `qt-nonary-unified-pacing` (no new row): the "M6" pacing generation — `0782ec0e` scheduled VRR handoff near refresh, `8da02292` / `88ed22e6` FSR Judder Repair (frame interpolation shader on D3D11, `1a636cf6` Vulkan/libplacebo), `e8b89019` fixed 20 s host-pacing window, `7a04b3c6` / `8967bd43` / `43436cf3` end-to-end latency from display feedback per renderer (depends on the M6 pacer telemetry). Skip: game-library / controller-UI polish (`cff8d617`, `53f25106`, `6f810bd1`, `b3c38948`, `648c5bed`), Flatpak Gamescope launcher (`aba1c92c`), CI / issue bots / DMG scripts (`6000db60`, `93c43e74`, `eb128260`, `d3c96b9f`, `f0333249`, `a4502e75`). PyroWave bits (`1a636cf6` direct FIFO rendering) left to the pyrowave triage source. |
| qiin2333 | master | `bea71e76` | 2026-12-17: 31 commits after `e59630a8`. Take: **`bea71e76`** "follow the current screen" for stream resolution and frame rate, resolved at launch from the screen the stream window opens on (upstream's Native entry is resolved once, in the settings page) → `qt-follow-display-mode` (own small implementation; theirs is tangled with their settings-page rewrite). Not taken: `c15c7d27` physical DualSense haptics over Bluetooth (V+'s own `LI_DS5_HAPTICS_IR_FRAME_V2` contract; our qt-dualsense-haptics already drives Bluetooth through `dualsensebtaudio.h`), `1a61b2e6` `LSSupportsGameMode`/`GCSupportsGameMode` false on macOS (Bluetooth mouse stutter vs. Game Mode's doubled controller/AirPods sampling; upstream ships them true deliberately — a trade-off, not a fix), `5ff5cd17` abort the in-flight HTTP request when the reconnect is cancelled (ours already cancels with Esc / controller B between attempts), `95c411d9` stream/system volume in their overlay, `83b31e8f` / `ee2b0c8d` / `ce8ff81c` their overlay. Skip: `b1f08daf` HDR10+ capability report (Foundation Sunshine negotiation), `e1545cea` / `94f94ce8` / `8620b8b5` clipboard files (Foundation), `57fef9e7` signed update feed, i18n, CI. |
| FoggyBytes/StreamLight | main | `2dee89a5` | 2026-12-17: releases 9.0.0 (`91fe370d`), 9.1.0 (`41ba622c`), 9.2.0 (`5ee8f466`), squashed. Take (from 9.0.0, `session.cpp`): a game quit from inside the game on a Vibeshine/Vibepollo host ends as "Connection terminated, error -1" — the host sends the termination and drops the ENet peer a few ms later, and when both arrive in one ENet service round `enet_protocol_handle_disconnect()` resets the peer queues and the termination message is lost; StreamLight holds the -1 and asks `/serverinfo` (twice, 1 s apart) whether a game still runs — none: say nothing → `vibeshine-game-exit-disconnect` (for us also stops a pointless auto-reconnect attempt). Skip: new Home / game wallpapers / host page / launch curtain (their UI), Quick menu of Windows key commands, shortcut on/off, LG TV service, StreamTweak host bridge; "retry once as resume when the control stream fails right after WOL" (10055 on their box only). |
| andygrundman | andyg.macos-metal-frame-pacing-pyrowave2 | `0d5e3b54` | none |
| MoreOrLessSoftware | mlsoft-custom2 | `8cff99fb` | 2026-12-17: 16 commits after `4b4c2c6b`. Take: **`646afa91`** stats-overlay text drawn on its own thread instead of the decoder thread (SDL_ttf took 1.3–4 ms per update on a Radeon 780M, delaying the frame being decoded) → `qt-overlay-text-render-thread`. Skip: `83066677` split-frame AMF decode (needs MLX Sunshine's Sequential halves), `43bc606e` / `8cff99fb` / `d89b3539` session tracing (MLX host), `f4d2903c` / `bb5be9d6` their in-stream menu commands, `255e895b` / `dfa54908` settings UI, `fce1ba17` their stats layout. PyroWave (`d888bbe8` partial-frame grace, `55647507` GPU keep-warm, `7c4f89d4`, `488a4245`, `0957bd4c` 2000 Mbps slider) left to the pyrowave triage source. |
| karsyboy/Pyrolight | master | `77ef09df` | 2026-12-17: upstream merges (through c8b3e891, 2026-12-10) + PyroWave on upstream's reserved protocol values (`4264e473`, `2dc0aac1`; tracked as pyrowave-upstream-wire-values). Nothing else. |
| MrOz59/Hestia | master | `9d50e3b9` | none |
| Koloses/aurora-qt | master | `2c574a9e` | none (stale) |
| vibesoftwarecoder/MoonlightVibe | master | `e0ce7f35` | 2026-12-17: upstream merge only (`5ec6ff27`). |
| anyosag/LuzLunar | master | `26abef72` | 2026-12-17: 47 commits after `10bd8078` (most are upstream). Take: **`94618de6`** (+ `8c0a2db9`) the axis-batching loop in `handleControllerAxisEvent()` peeks the next `SDL_CONTROLLERAXISMOTION` by type, reaching past a queued button event, so a later report's stick values go out before the button (upstream bug; with SDL3/sdl2-compat the fold must also look past raw joystick events) → `qt-gamepad-axis-fold-order`; **`94658dd0`** (+ `8c0a2db9`, their common-c patch 0006) input-send latency in common-c: skip the 1 ms mouse/pen batching sleep when a controller packet waits behind it, wake the control receive thread every 1 ms for 50 ms after an input send so a lost input packet's resend is not up to 10 ms late, user-interactive QoS for the input send / control receive threads on Apple → `cc-input-send-latency`. `dc2befb7` / `29f16146` (+ `8c0a2db9` idle interval) gamepads read on a 250 µs thread (opt-in) → `qt-gamepad-poll-thread` (re-implemented, broader locking). Not taken: the macOS NSActivityLatencyCritical stream activity (unmeasured), the gamepad-health logging and `LiGetForkInputStats()` (patch 0005), `2e4bb371` SDL built with libusb (build), `9bf92598` / `cb09e20e` audio reserve (we have qt-audio-jitter-buffer), mic engine. |
| linckosz | master | `4b80e6df` | 2026-12-17: upstream only. |
| bobbe3636 | master | `29a5a494` | none |

GitHub re-scan 2026-12-17 (forks of moonlight-stream/moonlight-qt pushed after 2026-12-03, compared against upstream master): nothing new worth cloning. Seen: `nyteghost/vibelight` (Nonary-based "VibeLight" rebrand, 201 ahead of Nonary: floating Shortcuts button, custom shortcuts, global mouse grab toggle, Vibepollo palette), `clayne11` (3 ahead: opt-in mic forwarding — mic-passthrough stays rejected), `yuejiancc/moonlight-qt-plus` (V+-style status bar, Precision Touchpad gestures), `danalec` (10 ahead: wheel scaling to Windows settings, Apollo clipboard), `Aitherium/awbeam` (rebrand, own mesh), `airos-works` (Haiku port), `th3d3ck3r/moonlight-native-glass` (LG webOS), `simplysanatori/moonlight-xr-steam-frame` (46★, separate history: XR), `Daviex` (merges only); 0 ahead: `meinzeug/beagle-stream-client`, `Beam2026/beam-view`, `ballfn/moonlight-qt-scale`, `hnt510-great` (its upstream PR c096ffef is merged), `REMvisual`. None added to repos.tsv.

GitHub re-scan 2026-12-03 (forks of moonlight-stream/moonlight-qt pushed after 2026-11-30; `gh` repository search for pyrowave / vibeshine / "moonlight sunshine client" pushed after 2026-11-30). Added to repos.tsv: `linckosz/moonlight-qt`, `bobbe3636/moonlight-qt_PenPressure`. Seen, not added: `danalec/moonlight-qt` (4 ahead: clipboard sync through `/actions/clipboard`, an Apollo endpoint Vibeshine does not have), `leopck` (4 ahead: Windows clipboard + combined displays for its own host), `Goeroesmonk/moonlight-tailscale` (19 ahead: embedded Tailscale/WireGuard bridge in Go), `joehyunwoo/remotepcr-player` (28 ahead, rebrand), `A-Rushton` (24 ahead: mic AEC3 — only if mic passthrough is revived), `Simiely` (83 ahead: own overlay), `playertwo1`, `sleepgoose`/`bitness` (CI), mirrors of V+ (`Garyu-tt`, `sirius128`) and of Nonary (`LeeroyDing`); 0 ahead: `ignot0x`, `marekbujko`, `ToddAWalter`, `Chroma01`, `Alex-Baldwin`, `blowingwind05/moonlight-aurora`. Outside the network: `leonidas10009/Artemis-pc` (for its own "Apollo 2026" host), `Apkeniqo/Moonlight-WinUI`, `opsbsligm/moonlight-macos-enhanced`, `Lunamana00/moonlight-companion` (wrapper), `karsyboy/pyrowave-packages`, `system-vr/PyrolinkVR` (VR, own protocol), `SunshineStream/Sunshine-client` (LizardByte's own client, separate codebase), `USBridge-Technologies/USBridge-Remote`, `RamazanKara/nightjar`. Earlier scans (2026-11-29/30): `eskeartjom/moonlight-pyrowave`, `puigjoaco`, `WriesArtz/MoonAero`, `marcosmmb`, `etcherfx`, `arf-io`, `botiwiz`, `chentaoart`, `Dusk-islumi`, `FishOrBear`, `n3ptune-cpu`, `HM-321`, `Akiwane`, `mspeedo`, `samirmartins/vibelight-tizen`, `with-developer/emberwave`, `FoggyBytes/StreamTweak`.
