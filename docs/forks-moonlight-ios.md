# Third-party forks of moonlight-ios (survey, 2026-11-29)

Baseline: `moonlight-stream/moonlight-ios` `master` @ `02dc9780` ("Switch to GitHub Actions", 2026-09-26).
Ahead/behind numbers come from the GitHub compare API (`compare/master...OWNER:REPO:BRANCH`) unless noted.
Nothing was cloned for this survey (read-only `gh api`); only `ref-repos/forks/aixile__moonlight-ios` exists locally.

## Method

- Listed the forks of `moonlight-stream/moonlight-ios` with `gh api .../forks` (sort = newest, stargazers, oldest,
  watchers; 452 unique returned of 694 claimed). Ran `compare` on the default branch of all 205 pushed since 2025-01:
  57 were ≥3 commits ahead. Read the commit subjects of every fork ≥5 ahead (46) and the branch lists of the main
  candidates (several keep their work off the default branch: andygrundman, ottogiron, VoidLink, zpaulsgrove).
- Searched outside the fork network: `gh search repos` (moonlight ios / tvos / apple tv / swift, pyrowave, vibepollo ios,
  artemis ios) and code search for `SCM_PYROWAVE`, `VIDEO_FORMAT_PYROWAVE`, `clientVrrRequested`, `virtualDisplay=`,
  `pyrowave-udp-probe`. For detached repos, "has upstream history" means upstream commits resolve in the repo.
- Read the open upstream PRs (`gh pr list -R moonlight-stream/moonlight-ios`): several forks carry them, and two are
  blockers for building with current Xcode (UIScene, below).
- For the top candidates read the key diffs (`gh api repos/<r>/commits/<sha>`) and checked them against
  `docs/vibeshine-client-features.md` (VS§n) and Vibeshine's PyroWave contract (`SCM_PYROWAVE=0x00800000`,
  `PYROWAVE_BITSTREAM_ID "186f0393"`, DESCRIBE `a=x-ss-pyrowave.bitstream:`).
- Licence: every fork below is GPL-3.0 like upstream, except JKGiova/moonlight-tvos-pyrowave (MIT overlay repo whose
  patches apply to GPL code). PyroWave itself (incl. its native Metal backend) is MIT.

## Key findings

1. **iOS has no Nonary-equivalent client.** No iOS fork implements the Vibeshine launch parameters
   (`virtualDisplay`, `clientVrrRequested`, `psmap`, `clientWarning`), the PyroWave UDP probe, or DualSense PCM haptics.
   Those must be ported from our Qt/Android work as our own `Port:`/`Vibeshine:` commits.
2. **Vibeshine host extensions do exist on iOS in one place:** ScaryFr92/penumbra-ios `70419fd8` implements host sleep
   (VS§10), hardware metrics (VS§11) and session-control tiles (VS§7), gated exactly as Vibeshine advertises them.
3. **PyroWave on Apple has three incompatible lineages:**

| Fork | Wire protocol | Decoder | Works with Vibeshine? |
|---|---|---|---|
| **aixile/moonlight-ios** | Vibeshine (Nonary `pyrowaveframing.cpp`, record padding patch `0010`) | Vulkan via Granite + MoltenVK, tvOS only, 8-bit SDR 4:2:0 | **Yes** (Vibeshine named in its docs) |
| **JKGiova/moonlight-tvos-pyrowave** | Vibeshine: exactly one `a=x-ss-pyrowave.bitstream:186f0393`, Nonary common-c `d6a11bc6` donor, Nonary qt `v6.1.0-vrr18` framing | **Native Metal** (Themaister/pyrowave Metal backend pinned at `186f0393`) + an "Apple5" portable path for A12 (Apple TV 4K 2nd gen) | **Yes** (tested live against Vibeshine on A12) |
| ottogiron/moonlight-ios (`otto`) | Apollo experiment: `x-apollo-pyrowave-version:2` / `-pin:5e4a98f8`, own frame envelope | Native Metal (pyrowave `5e4a98f8`) | No |
| jonahnm/moonlight-ios | lichiheng1998 lineage: `SCM_PYROWAVE=0x01000000`, `VIDEO_FORMAT_PYROWAVE=0x00010000` | Granite/Vulkan (MoltenVK), "Add PyroWave?" + ~150 "fix" commits | No (SCM bit collides with Vibeshine's `_444`) |
| DELOS-STREAM/DELOS-apple | Delos-common-c (Vibepollo contract) | none yet: `docs/PYROWAVE_APPLE.md` is a research spike (MoltenVK vs Metal port, measured) | n/a |

   Upstream Themaister/pyrowave now ships a native **Metal backend** (`metal/`, by slouken; local
   `ref-repos/libs/pyrowave`, e.g. `3615e88` "Updated Metal port to version 1.0.0"), which removes the MoltenVK
   dependency the aixile route needs. The PyroWave deep-dive (other agent) decides between the two routes.
4. **Building with the iOS 27 SDK needs UIScene adoption.** Apps built with Xcode 27 trap at launch without a scene
   lifecycle (benjweaver `68490928` message; zpaulsgrove `39575539` "Fix launch crash on iOS 27 SDK"). Upstream has
   not merged it; open PRs #729 (iOS, antoinealbaut23 `a8e3b92f`, `6d1ba028`) and #719 (tvOS, bartleman `1fe2421b`)
   are what at least seven forks merged. This is the first thing our `vibe` branch needs if CI uses Xcode 27.

---

## 1. aixile/moonlight-ios: tvOS PyroWave (summary only; analysed in depth separately)

- URL: https://github.com/aixile/moonlight-ios · branch `master` @ `b522f5fa` · created and pushed 2026-11-28 · 0★.
- Now **is** in the fork network (GitHub parent = moonlight-stream/moonlight-ios). **2 ahead / 0 behind**.
- common-c: upstream (submodule URL unchanged); the PyroWave negotiation lives in the app + build scripts.
- Commits: `8993c5a7` "Add PyroWave streaming support on tvOS" (+1050/-92, 37 files: `PyroWaveRenderer.mm`,
  `pyrowaveframing.{h,cpp}`, Connection/StreamManager/Settings, `ThirdParty/PyroWave/patches/0001..0011`,
  `docs/pyrowave-tvos.md`), `b522f5fa` "Build PyroWave from standalone upstream sources" (Granite + MoltenVK).
- Features: PyroWave 8-bit SDR 4:2:0 on Apple TV, separate PyroWave bitrate (100–800 Mbps), "Hold Last Good Frame",
  partial-frame stats, advertises the wired Ethernet limit to hosts with PyroWave sender pacing.
- **Port rating: HIGH** (the only Vibeshine-compatible PyroWave fork in the network, two clean commits, 0 behind).
  iPhone/iPad, HDR and 4:4:4 are not covered.

## 2. JKGiova/moonlight-tvos-pyrowave: "Moonlight Pyro for Apple TV" (detached, patch overlay)

- URL: https://github.com/JKGiova/moonlight-tvos-pyrowave · branch `main` @ `81672592` · pushed 2026-11-24 · 2★ · MIT.
- Not a fork and not a moonlight-ios tree: submodules `app/Moonlight` (upstream moonlight-ios `02dc9780`) and
  `third_party/pyrowave`; the client is generated by `tools/prepare_client.py` applying `integration/patches/*.patch`
  (`moonlight-ios.patch`, `moonlight-common-c.patch`, `pyrowave-metal-apple5.patch`, `moonlight-tvos-bitrate.patch`,
  `moonlight-video-profiles.patch`, `moonlight-pyrowave-scheduling.patch`, `moonlight-host-dashboard.patch`) plus `native/`.
- Features: Vibeshine-compatible PyroWave (strict single `x-ss-pyrowave.bitstream:186f0393` match), **8-bit SDR and
  10-bit HDR10, 4:2:0 and 4:4:4** profiles; native Metal decode with backend admission (`metal-native-apple7`, and a
  portable `metal-portable-apple5` path so A12 Apple TVs work); bounded renderer (2 in flight + 1 pending); manual
  bitrate 0.5–1000 Mbps (`3d24981c`); pre-stream host dashboard; decode/timing stats; extensive docs and benchmarks
  (`docs/vibeshine-testing.md`, `docs/scheduling-comparison.md` vs Nonary and Pyrolight).
- **Port rating: HIGH as a reference, not cherry-pickable.** Best Apple PyroWave implementation for Vibeshine
  (native Metal, HDR/4:4:4, A12 support), but the code is in patch files, so it comes over as
  `Port: JKGiova/moonlight-tvos-pyrowave@<sha>` commits. tvOS only; physical tests only on A12.

## 3. ScaryFr92/penumbra-ios: "Penumbra" (Vibeshine host extensions)

- URL: https://github.com/ScaryFr92/penumbra-ios · branch `master` @ `7e977357` · pushed 2026-10-25.
- **Taken:** `70419fd8` (sleep, host metrics, session controls) cherry-picked into ios vibe via feat/ios-host-actions (2026-11-29).
- **13 ahead / 0 behind**. Each feature also has its own branch (`feat/host-capabilities`, `feat/penumbra-features`, …).
- common-c: upstream.
- Features:
  - **`70419fd8` "Use host capability extensions: PC sleep, host metrics, session controls"** (+332, 9 files):
    `/power-actions/v1` + POST `/sleep?token=` gated on `PowerActionVersion=1 & SleepSupported & SleepAllowed`
    (VS§10); `/api/hardware-metrics` in the stats overlay gated on `HardwareMetricsVersion=1` with back-off (VS§11);
    Remote Monitor / Remote Input session tiles in their own row with padded names trimmed (VS§7).
  - `d767f3d5`: left-edge swipe opens a stream menu (keyboard, paste, shortcuts, Sunshine display switch
    Ctrl+Alt+Shift+F1..F4, disconnect) instead of disconnecting; portrait streaming; **two-finger right-click fix in
    touchpad mode** (midpoint compared with one finger, likely upstream bug); momentum scroll; device-motion gyro;
    native multi-touch passthrough setting; iOS Game Mode opt-in. One mixed commit (+700).
  - `462d2600` UTF-8 soft-keyboard text + extended key toolbar; `fd5e0115` double-tap-and-hold drag.
  - Rebrand/UI: `39ac3a68`, `93d36276`, `2e72a83c`, `669ac38c`, `7e977357` (French strings), Codemagic CI.
- **Port rating: HIGH for `70419fd8`** (small, upstream-based, exactly the Vibeshine contract; needs Adapt to match our
  Qt/Android UX, e.g. sleep in the host menu, metrics opt-in). **MEDIUM for `d767f3d5`/`462d2600`** (useful, but mixed
  commits; cherry-pick then trim). Skip the rebrand.

## 4. Neguete10/twilight-ios: "Twilight" (ABR, DualSense triggers, mic)

- URL: https://github.com/Neguete10/twilight-ios · branch `master` @ `9c5045be` · pushed 2026-11-18. Companion Mac client
  Neguete10/twilight. **45 ahead / 0 behind** (38 by Cursor Agent). Branches for MetalFX upscaling and spatial audio.
- common-c: upstream, patched at build time by `moonlight-common/apply-raw-control-packet.py` (adds `LiSendRawControlStreamPacket`).
- Features: `0ce3031b` opt-in **adaptive bitrate** that runs only when the host's capability list contains
  `runtime_bitrate` (matches Vibeshine `/api/abr/capabilities`, VS§8), **DualSense adaptive triggers** through
  GameController, microphone passthrough (Vibeshine has no mic); `acf1416f` UIScene + App Store readiness; Twilight
  UI shell (`5ad43476` and later); `cursor/metalfx-*` and `cursor/spatial-audio-6608` branches.
- **Port rating: MEDIUM.** The ABR controller (`AdaptiveBitrate.m`, 425 lines) is gated the right way and is the
  cleanest iOS ABR. One mixed commit; the build-time common-c patch must become a proper common-c change. Mic: skip.

## 5. zpaulsgrove/moonlight-ios: latency + Vibepollo ABR (iPad Pro)

- URL: https://github.com/zpaulsgrove/moonlight-ios · branch `master` @ `39575539` (2026-09-21); `perf/hot-path-simplify` @ `ad753b02`.
- **34 ahead / 8 behind**. common-c: **forked** `zpaulsgrove/moonlight-common-c` (latency tip, HQ-audio SDP).
- Features: `577c00e1` Vibepollo `/bitrate` ABR + HDR client caps + native touch + Annex-B fast path; `d32aa4ab`,
  `85eca970` arrival-driven rendering, smarter drop, Lite stats bar; `c2cd50cd`/`d78f6119` IDR after soft drops;
  `54175d3b`/`4b705ed0` NWPathMonitor-driven ABR; `12470007` lower audio IO latency; `869a6349` high-quality Opus and
  surround in Settings; `39575539` UIScene. Cursor-generated, large mixed commits, depends on its common-c.
- **Port rating: MEDIUM-LOW.** Good ideas (arrival rendering, path-aware ABR, perf tests in `MoonlightTests`), but
  every commit mixes several features; take ideas or small pieces after Twilight's ABR.

## 6. andygrundman/moonlight-ios: Metal renderer, frame pacing, spatial audio (non-default branches)

- URL: https://github.com/andygrundman/moonlight-ios · `master` = upstream. Upstream contributor; high code quality. 7★.
- Branches (all 9 behind upstream):
  - `andyg.ios-frame-pacing-metal` @ `57d40a5b` (2025-09-04, 76 ahead): `9815408b` port of moonlight-qt's **Metal
    renderer**, `f9f55539` EDR, `6da6547d` **4:4:4 setting**, `102ec3be` VTDecompressionSession FrameQueue (from PR #535),
    `2a868b37` Pacer-style frame pacing, `4e36b609` match display refresh to stream FPS, `3b0de253` Opus float32,
    `cc2ef211` stats gestures, ImGui graphs (submodules imgui/implot).
  - `andyg.ios-metal-squash` @ `b2092541` (2025-10-25, 6 ahead): the same as one squash `f3c3cb7b` + spatial audio `22af2045` + `f65db27e` float32 Opus.
  - `andyg.ios-spatial-audio` @ `982925f5` (15 ahead): AudioUnit spatial audio, multichannel HDMI on Apple TV (`a12010b2`), 1440p/90 fps/7.1 settings (`b4fc6ff1`).
  - `andyg.ipad-external-display` @ `23450d16` (4 ahead): external display via the Scene API (based on upstream PR #411).
  - `andyg.wakeonlan` `700ceb7b` = upstream PR #668 (WoL refactor); `andyg.tmobile` (common-c IPv6 fix, upstreamed since).
- **Port rating: MEDIUM-HIGH** for the Metal renderer + pacing + 4:4:4 (a Metal render path is also where a native-Metal
  PyroWave would plug in), **MEDIUM** for spatial audio / Opus float32 / WoL. Large and a year old: expect conflicts
  with UIScene; prefer the squash branch for reading, the long branch for cherry-picking with history.

## 7. benjweaver/moonlight-ios: native touch and Apple Pencil (branch `modern-ui`)

- URL: https://github.com/benjweaver/moonlight-ios · branch `modern-ui` @ `ad87a621` · pushed 2026-11-23. **76 ahead / 0 behind**.
- Features: `f53406fd` sends **native touch and full Pencil input** (pressure, tilt, rotation, hover, eraser, barrel
  button) when the host advertises pen/touch events, falling back otherwise; `c117fe85` "Treat Pencil as Pen" setting;
  `00a33941`, `5539b680`, `8ebd7ae9` fixes (stuck contacts, hover-leave, per-finger size); `a5abcb19`, `3ad44644`
  easier right-click/scroll and three-finger shortcuts; `68490928` UIScene; then a SwiftUI Settings/UI rewrite
  (`564726f5` onward) and host-key bars (`2ba24aef`, `472d9891`). Clear, well-described commits.
- **Port rating: MEDIUM-HIGH for the touch/Pencil series** (stock Sunshine feature, capability-gated, upstream
  has only basic pen events). Skip the SwiftUI rewrite.

## 8. The-Fried-Fish/VoidLink (previously moonlight-zwm): the big App Store fork

- URL: https://github.com/The-Fried-Fish/VoidLink-previously-moonlight-zwm · **1.2k★**. Default branch `ReadmeBranch`
  is a README; code is on `Integration` @ `abc4fc2a` (**1490 ahead / 18 behind**, last 2026-11-15). Other branches:
  `@Acaki_frame_pacing_metal`, `iOS26UI`, `tvOS-Buildable`. Paid App Store app ("VoidLink Extreme").
- Features: native multi-touch passthrough and custom edge-swipe gestures (2024), custom on-screen controls, external
  display resolution handling, frame interpolation stats, mic, **DualSense adaptive triggers and haptics for
  Sunshine-Foundation** (`9da1121c`, `4f0be349`, qiin2333's PCM converter), native touchpad passthrough for Foundation (`236f7205`).
- **Port rating: LOW-MEDIUM.** Huge, mostly Chinese/UI, and its host extensions target AlkaidLab Foundation
  Sunshine, not Vibeshine. Mine for ideas only (touch handling, OSC layouts).

## 9. kiyor/moonlight-ios: stream side panel, in-stream quality change

- URL: https://github.com/kiyor/moonlight-ios · `master` @ `01c34614` · pushed 2026-10-17. **35 ahead / 0 behind**. Claude-written, one feature per commit.
- Features: right-edge side panel with Windows shortcuts and user key combos (`a9de0978`, `0cbf0e1a`, `10a39634`);
  per-item stats toggles (`da33ff2c`); **in-stream resolution/fps/bitrate change via reconnect** (`c0b845be`);
  **real decode time through VTDecompressionSession** (`56c87d52`, `fee41537`); **auto-reconnect on return from
  background** (`f6bf0330`); gamepad-as-mouse (`ca124c38`); custom on-screen key layout (`748b28d2`); portrait streaming (`cd0f23b9`).
- **Port rating: MEDIUM** for auto-reconnect and in-stream quality change (mirrors our qt-reconnect work), LOW for the panel UI.

## 10. Smaller forks with one useful piece

- **cole-titze/moonlight-ios** (`master` @ `1c2aac06`, 20 ahead, now superseded by its VoidLink-based `moonbeam-ios`):
  **`49a49128` stats overlay fix**: upstream prints `networkDroppedFrames / interval` (drops per second) labelled as a
  percent (`Limelight/Stream/StreamManager.m:187` at `02dc9780`); also adds bitrate and frame-queue delay. Upstream bug
  → `upstream-fix/` candidate. `da316c2b`/`30acab07` UIScene for iOS and tvOS.
- **codms-ai/moonlight-ios** (`f85c349f`, 6 ahead): Apollo `/actions/clipboard` text sync (`72d57482`), iPad as second
  monitor (`34ba27fc`), reconnect after app switch (`f85c349f`). Vibeshine has no clipboard: reference only.
- **chkkv/moonlight-ios** (`f8e51154`, 6 ahead): configurable frame playout buffer (`a1588625`), custom control layer, multitouch mode.
- **DarkPaper2022/moonlight-ios** (`dc95ef9a`, 7 ahead): audio jitter reservoir with PLC and a playout-delay slider (own common-c).
- **craigmdennis/moonlight-tvos** "Selene" (`e25b30d1`, 22 ahead): SwiftUI tvOS home + Top Shelf; `42a74ab2` "In Use"
  detection on stock Sunshine; `b84cf066` reads Vibepollo `/applist` `LastPlayed`. UX ideas for tvOS.
- **appletimemac/moonlight-ios** (`f22ab3d1`): `29fe74a2` Apollo client permissions / virtual-display capability and a
  user-chosen pairing device name instead of "roth" (cf. VS§5 `clientName`).
- **jamaikak/moonlight-ios** (`53f9ea54`): external display with the phone as touchpad (`1e87d237`), foldable/laptop modes.
- **StringWeaver/moonlight-maccatalyst** (`develop` @ `3b3d811b`, 50 ahead / 8 behind, last 2026-05): Mac Catalyst,
  sample-buffer submitter thread, system Opus decoder instead of libopus (`a0cd2032`). Not a target for us.
- **ottogiron/moonlight-ios** (`otto` @ `14280664`): see the PyroWave table; useful only as a second native-Metal PyroWave integration example.
- **jonahnm/moonlight-ios** (`90143f91`): see the PyroWave table; incompatible protocol, noisy history. Skip.

## Upstream PRs worth carrying (not merged upstream as of 2026-11-29)

| PR | Head | What | Use |
|---|---|---|---|
| #729 | antoinealbaut23 `a8e3b92f`, `6d1ba028` | UIScene lifecycle on iOS + resize video layer (iPhone Duo) | **Needed for the iOS 27 SDK** |
| #719 | bartleman `1fe2421b` | UIScene lifecycle on tvOS | same, tvOS |
| #730 | JR-Yu6197 (7 commits) | alternative UIScene + display-change relayout + video scaling Fit/Fill/Stretch | compare with #729 |
| #715 | BananaOnGitHub `300fb498` | send the real client UID to non-GFE hosts | small, check vs Vibeshine pairing/clientName |
| #712 | Yahfz `3e07e3ac` | tvOS bitrate options up to 500 Mbps | pairs with runtime-bitrate-uncap / PyroWave |
| #706, #664 | cuza; Danos0100 | device haptics as rumble; device gyro via CoreMotion | P3 input |
| #704 | linckosz `7728468f` | MetalFX Video Super Resolution | like qt-vsr, opt-in |
| #736 | Bargs `918b0c5d` | native microphone capture | Vibeshine has no mic: skip |
| #739, #738, #733 | uyafuji; ginlimeb | touchscreen gestures, toolbar keys, Korean IME fix | small UX fixes |
| #668 | andygrundman `700ceb7b` | Wake-on-LAN refactor | small |

## Appendix: also seen (not reviewed in depth)

- **DELOS-STREAM/DELOS-apple** (detached, 1875 commits, pushed daily): complete Swift 6/SwiftUI rewrite on Delos-common-c
  (Vibepollo/Apollo); the Moonlight code is gone from `main`. Useful documents only: `docs/PYROWAVE_APPLE.md`
  (MoltenVK vs Metal measurements), `DelosHost/LinkProbe*.swift` (UDP link probe, like VS§3). Not cherry-pickable.
- **Penumbra-like rebrands with UIScene + iPhone Duo**: enjoyerofslop/moonlight-neo, Metcalfe-Digital, tkanjanarux,
  AntonVantra/moonlight-ios-duo, lennyjank, Cesarus85, JordonBibian/astralight, doombadroid/moonlight-next (MoonLume,
  150 ahead), daniel-zn/artemis-ios (SwiftUI "Artemis", 87 ahead), jmmorgado/starlight-ios (SwiftUI, deep links,
  SteamGridDB, 135 ahead), KamilPostrozny (Liquid Glass, `moonlight://` deep links `9da4ae87`), Axixi2233 (Chinese UX).
- **Special-purpose**: Chapoly1305 (Apple Screen Sharing backend), experiencenet/hydra (kiosk API), kgiann/gamelink
  (single-app client), hekheler (embedded Tailscale), kumamuk-git (JIS keys, SonoBus audio), Security6699 (MOBA
  controls), MohammedScott (external monitor), PGSCOM (Pencil barrel roll), TimmyOVO/bodyhammer92 "Orion"
  (2024 native touch + MetalFX), seastwood (VoidLink + device gyro), 2026120105 (YOLO experiment).
- **RamazanKara/nightjar** iOS/iPadOS/tvOS app (Rust engine + VideoToolbox/Metal, for its own Rubylight host): assessed
  2026-12-18 with the Android app, not tracked. See docs/forks-moonlight-android.md §10.
- **Not Moonlight-based**: AmanBhardwaj25/ChloroFrame (Swift/Metal Sunshine client, 15★), NickMagic25/swiftlight,
  Alumnae/PyrowaveCast, shoesio/steam-remote-play-tvos, punktfunk, slipstream, USBridge-Remote,
  razerofficial/Razer-PC-Remote-Play-ios (no licence).

## Recommended port order (for a Vibeshine user)

1. **UIScene lifecycle** (PR #729 + #719) so `vibe` builds and launches with Xcode 27. Merge the PR heads
   (keeps authorship); keep it on an `upstream-fix/` branch too since it is upstream's open PR.
2. **PyroWave** per the separate deep-dive: aixile (cherry-pick, tvOS, MoltenVK) and/or JKGiova (native Metal,
   HDR/4:4:4, A12) — plus common-c, which our `alantian/moonlight-common-c` already has (cc-nonary-base).
3. **Vibeshine host extensions** from Penumbra `70419fd8` (sleep, metrics, session tiles) + Adapt.
4. **Vibeshine launch parameters** (VS§4,5,6,14,20) and **PyroWave UDP probe** (VS§3): no iOS source; port from our
   Qt/Android branches.
5. **Runtime bitrate / ABR** (VS§8) from Twilight `0ce3031b` (ABR part only), cross-checked with zpaulsgrove.
6. **Stats overlay fix** (cole-titze `49a49128`) as an upstream-first fix.
7. **Native touch + Pencil** (benjweaver `f53406fd`, `c117fe85`, `00a33941`, `5539b680`, `8ebd7ae9`).
8. **andygrundman Metal renderer + pacing + 4:4:4**, then spatial audio / float32 Opus.
9. **Auto-reconnect / in-stream quality change** (kiyor `f6bf0330`, `c0b845be`); stream menu from Penumbra `d767f3d5`.

## Last-reviewed shas (survey 2026-11-29, catch-up triage 2026-12-31)

Next triage starts from these.

| Fork | Branch | Last-reviewed |
|---|---|---|
| DELOS-STREAM/DELOS-apple | main | `1bf9d1f7c2` |
| pavellunev/moonlight-ios | master | `c31de98919` |
| aixile | master | `b522f5fa` |
| JKGiova/moonlight-tvos-pyrowave | main | `81672592` |
| ScaryFr92/penumbra-ios | master | `7e977357` |
| Neguete10/twilight-ios | master | `9c5045be` |
| zpaulsgrove | master / perf/hot-path-simplify | `39575539` / `ad753b02` |
| andygrundman | andyg.ios-frame-pacing-metal / andyg.ios-metal-squash / andyg.ios-spatial-audio / andyg.ipad-external-display | `57d40a5b` / `0aba4d87` / `982925f5` / `23450d16` |
| benjweaver | modern-ui | `1a87fad9` |
| The-Fried-Fish/VoidLink | Integration | `abc4fc2a` |
| kiyor | master | `01c34614` |
| cole-titze | master | `1c2aac06` |
| codms-ai | master | `f85c349f` |
| chkkv | master | `f8e51154` |
| craigmdennis/moonlight-tvos | master | `618ff366` |
| ottogiron | otto | `14280664` |
| jonahnm | master | `90143f91` |
| lajoerkk/moonlight-120hz | tvos-120hz-public | `9397c4cb` |
| upstream open PRs | — | reviewed #758 (2026-12-31) |

- 2026-11-30 triage: all tracked iOS forks unchanged except DELOS-STREAM/DELOS-apple (47 commits, Swift rewrite: mirrors Delos Android — rumble intensity/Haptic feel `66c97a56` (already done as ios-rumble-intensity), Joy-Con pair rumble `9a7799ff`, audio-engine stall rebuild + media-services-reset recovery `a9b4a13d` (AVAudioEngine-specific, not our AudioQueue path), PS Remote Play, per-app settings, UI regroup). Nothing to port; the Joy-Con idea is tracked for Android (`and-joycon-combined-rumble`). The-Fried-Fish/VoidLink is gone (404).
- 2026-11-30: JKGiova/moonlight-tvos-pyrowave read at main `8167259`; ported files as of `beb3820` (Apple5 portable decoder, MIT) into ios vibe c7e335a. Upstreamable note for JKGiova: their 10-bit pack `round(v*1023)<<6` is off by one LSB for codes ≥ ~512 when the host sends P010-style (code<<6) values; we write the decoder's R16 values unchanged.
- 2026-12-03 triage: unchanged except three. **benjweaver** `ad87a621`→`929043ba` (8 commits): on-screen game controls overhaul (`6aab7ae`, +2.2k lines), controls decoupled from the touch mode, host-key bars (Windows/Linux keys per `<HostPlatform>`), customizer sheet — their modern-ui redesign, skip (the touch/Pencil series we ported is unchanged). **DELOS-STREAM/DELOS-apple** `136967f5`→`956db8f4` (14 commits): per-choice help texts, aspect-ratio filter, Siri Remote hints, tutorial, PlayStation Remote Play, Mac language choice — own shell, nothing to port. New, added to repos.tsv: **lajoerkk/moonlight-120hz** (tvOS, 5 commits on upstream, 2★): `1f45b877` switches the Apple TV's HDMI output to a 1080p/1440p **120 Hz** mode for the stream (SDR or HDR10) through the private `CADisplay` class (`displays` → `TVOut` → `availableModes` → `setCurrentMode:`, restored on exit), lifts the `maximumFramesPerSecond` clamp only when such a mode exists, adds a presentation counter and a minimal tvOS SceneDelegate (we have ios-uiscene) → `ios-tvos-120hz` (opt-in; private API, so sideload builds only). Other tracked tips re-checked through the GitHub API on 2026-12-03 (zpaulsgrove, cole-titze, codms-ai, chkkv, craigmdennis, ottogiron, jonahnm, andygrundman side branches): unchanged.
- GitHub re-scan 2026-12-03 (forks of moonlight-stream/moonlight-ios pushed after 2026-11-30): `aeone` (8 ahead = upstream PR #730 merged into its master; see the PR table), `jmmorgado/starlight-ios` (146 ahead, for the Rubylight host), `daniel-zn/artemis-ios` (88 ahead, Apollo client on the App Store), `JmJ0809/moonlight-mytune` (Korean IME keys), `simulaxx/moonlight-ios-fh` (Foghub rental), `NicolasGuilloux/moonshine-iOS` (controller-first library UI); `sffinx`, `Starttoaster`, `TimTh3Enchant3r`, `IsThisMeta1`: nothing ahead or not comparable. None added besides lajoerkk.
- 2026-12-17 triage: **benjweaver** `929043ba`→`1a87fad9` (5 commits, `901ff43` +3.7k lines): remote-desktop UX suite of their modern-ui redesign (keyboard bar, rotation lock, viewport shift, AutoStreamSize) — skip. **lajoerkk** `206d97cb`→`9397c4cb`: README only. **craigmdennis/moonlight-tvos** `e25b30d1`→`618ff366` (20 commits, "Selene" rebrand): `8344700a` sleep through Vibepollo's `/power-actions/v1` (we have it as ios-host-actions); the host refuses sleep while an app is retained for Resume, so their tile item became "Quit and Sleep" (quit the running app first, stop if the quit fails) → `host-sleep-quit-first` (Qt+And+iOS; ours tells the user to end the game first). `9046ae96` one tile per PC with records under two host IDs (host reinstall), `7646bb18` host box art / host failure sentence, tvOS deprecation fixes: not needed. **andygrundman** `andyg.ios-metal-squash` `b2092541`→`0aba4d87`: upstream merge + README warnings. **DELOS-STREAM/DELOS-apple** `956db8f4`→`0916d273` (296 commits): Delos shell ports (Pearl/Tide upscaler and frame generation, stats notch, Kishi rumble, PlayStation, Auto surround `d7046614` — tracked for Android as `and-surround-auto`; iOS counterpart can follow it). Others unchanged (zpaulsgrove, codms-ai, chkkv, ottogiron, jonahnm checked through the GitHub API; cole-titze/moonlight-ios is gone, 404).

- 2026-12-26. All eight tracked branches and the three additional andygrundman branches were unchanged.
  DELOS-apple `0916d273..dcc32365` adds Swift shell and device-specific Kishi work. Our native sizing already rounds to even dimensions.
  Carry open upstream PRs #748 (literal keyboard input), #752 (gamepad acceleration) and #754 (zoomed stream scroll behavior)
  if still outstanding after the official merge. #753 overlaps our stats fix.
- 2026-12-27. All eight tracked branches unchanged. DELOS-apple `dcc32365..711cd190` continues
  its own Swift UI, Mac, pacing and audio work. Game Mode already configured here.
  Upstream now includes #748 (`08b87996`), #752 (`e03ec228`), #754 (`db5f81a0`) and #753
  (`686bc138`). Use the official merge for all four. Keep our zero-frame guard.
