# Feature backlog

Single source of truth for what's planned/done in `alantian/moonlight-*`.
Status: `todo | in-progress | done | rejected`. Repos: CC=common-c, Qt, And.
Spec refs: `VS§n` = docs/vibeshine-client-features.md section n; fork docs = docs/forks-*.md.

| id | repos | source | status | branch | notes |
|---|---|---|---|---|---|
| cc-nonary-base | CC | Nonary/moonlight-common-c@0577df8 merged on upstream; PyroWave renumbered (karsyboy-style) + DESCRIBE-gated | todo | feat/cc-nonary-base | VS§0, forks-common-c recommendation. Must land first. |
| qt-launch-params | Qt | VS§4,5,14,6 | todo | feat/qt-launch-params | clientName, clientVrrRequested, virtualDisplay/scaleFactor (gated on VirtualDisplayCapable), psmap, clientWarning toast |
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
