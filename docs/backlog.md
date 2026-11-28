# Feature backlog

Single source of truth for what's planned/done in `alantian/moonlight-*`.
Status: `todo | in-progress | done | rejected`. Repos: CC=common-c, Qt, And.
Spec refs: `VS§n` = docs/vibeshine-client-features.md section n; fork docs = docs/forks-*.md.

| id | repos | source | status | branch | notes |
|---|---|---|---|---|---|
| cc-nonary-base | CC | Nonary/moonlight-common-c@0577df8 merged on upstream; PyroWave renumbered (karsyboy-style) + DESCRIBE-gated | done | feat/cc-nonary-base | integration = `e8068da` (merge `898201c` + Adapt `02b7e5b`, `e8068da`). Local VIDEO_FORMAT_PYROWAVE/_444/_HDR10/_HDR10_444 = 0x01000000/0x02000000/0x04000000/0x08000000 (mask 0x0F000000); wire SCM_PYROWAVE* unchanged 0x00800000..0x04000000, bitStreamFormat 3, used only when DESCRIBE has `PYROWAVE/90000` or `x-ss-pyrowave.bitstream`. New `LiIsHostPyroWaveCapable()`, `SCM_MASK_PYROWAVE_UNAMBIGUOUS`; MoreOrLess aliases `*_10BIT*`, `BUFFER_TYPE_MISSING`. Android submodule bump must add `src/VideoFormats.c` to `Android.mk`. See forks-moonlight-common-c.md "Wire-value mapping". |
| qt-launch-params | Qt | VS§4,5,6,14,20; cherry-picked Nonary/moonlight-qt@3ae5f3b0,d54e6c04; ported from @72b93617 (psmap), @052457f2 (clientVrrRequested) | review | feat/qt-launch-params | Built green, pushed, not merged. clientWarning(+Message) overlay toast (Nonary cherry-picks, adapted to stock OverlayManager); psmap; clientVrrRequested via new "Request VRR from host" (default off, as Nonary); clientName (hostname or Settings override); serverinfo VirtualDisplayCapable/DriverReady/HDRCapable -> NvComputer, virtualDisplay Auto/Always/Never + scaleFactor sent only if capable (Always skipped+warned if driver not ready, HDR warning); ArtVersion in box-art cache key. Not done: appuuid. |
| qt-pyrowave | Qt | Nonary/moonlight-qt app/streaming/video/pyrowave + vendored pyrowave | todo | feat/qt-pyrowave | VS§2; Linux Vulkan path must build in tools/build-qt.sh |
| qt-dualsense-haptics | Qt | Nonary/moonlight-qt | todo | | VS§12,13 |
| qt-host-actions | Qt | Nonary (sleep host, warnings) + VS§8,10,11 | todo | | runtime bitrate, sleep, hw-metrics overlay |
| qt-server-commands-overlay | Qt | MoreOrLessSoftware/moonlight-qt@6ddb6ba6 (mlsoft-custom2) | todo | | needs Apollo server-commands support in CC (0x3000-0x3002) — Vibeshine support unverified |
| qt-vrr-pacer | Qt | Nonary/moonlight-qt VRR pacer (~180 commits) | todo | | high conflict, optional |
| qt-pyrowave-udp-probe | Qt | VS§3 | todo | | |
| and-launch-params | And | VS§4,5,14,6 + Artemis UI ideas | todo | feat/and-launch-params | same as qt-launch-params |
| and-pyrowave | And | MoreOrLessSoftware/moonlight-android 6ea97f3c,dd4ca9fa,02c8c799 (+ Delos framing) | todo | feat/and-pyrowave | Vibeshine-protocol family only |
| and-dolby-passthrough | CC+And | VS§16 | todo | | |
| and-steam-controller | And | jlobue10/moonlight-android | todo | | VS§15 |
| and-host-actions | And | VS§8,10,11 | todo | | |
| cc-capture-timing | CC | Nonary 3fa17b6,e33c4d0,0577df8 | todo | | canary-only on host; included via cc-nonary-base, client usage later |
| qt-vsr-hdr10plus | Qt | qiin2333/moonlight-qt (host-independent parts) | todo | | medium |
| mic-passthrough | Qt/And | MoonlightVibe / vibelight | rejected (for now) | | Vibeshine has no client→host mic (VS table) |
