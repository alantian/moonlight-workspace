# Status (updated 2026-12-31)

## Latest release

All four forks include the 262 upstream commits reviewed on December 27. The 20 selected
[backlog](backlog.md) items are complete. See [history and test results](HISTORY.md),
[client parity](PARITY.md#december-27-integration) and the [inventory](INTEGRATED.md).

| Repo | Tag | Commit |
|---|---|---|
| common-c | [vibe.8](https://github.com/alantian/moonlight-common-c/tree/vibe.8) | 0995116 |
| Qt | [v6.2.0-vibe.16](https://github.com/alantian/moonlight-qt/releases/tag/v6.2.0-vibe.16) | 4ef3cb21d |
| Android | [v12.2-vibe.13](https://github.com/alantian/moonlight-android/releases/tag/v12.2-vibe.13) | e67cb9955 |
| iOS and tvOS | [v9.0.2-vibe.18](https://github.com/alantian/moonlight-ios/releases/tag/v9.0.2-vibe.18) | c5ea748 |

## In flight / next

- All tag workflows passed. Verified 11 published assets, including the signed and notarized
  macOS DMG. Both TestFlight upload jobs succeeded. All 19 rebased standalone fixes passed CI.
- December 31 integration in progress. All 13 client and library rows are claimed. The common-c
  merge retains our existing wait logic and passes 13 debug tests. Qt now targets f84445e54
  (67 commits, 22 conflict paths). Apply the v28 dependency pin on Windows.
- Stacks in merge order, each branch containing its predecessors
  - Qt `qt-upstream-1231`, `qt-toolbar-keys`, `qt-hosts-cli`, `qt-dualsense-usb`,
    `qt-steam-ble-followup`, `pcm-catchup-parity`.
  - Android `and-recovery-handoff`, `and-tv-mode-release`, `and-dolby-partial-write`,
    `and-8bitdo-receiver`, `route-packet-size`.
  - Apple `ios-pan-video`, `route-packet-size`, `pcm-catchup-parity`.
- Prioritize recovery, input and audio stability. Keep the larger UI changes, tablet gestures
  and overlapping changes to session startup and audio focus for separate review.
- GitHub returned 404 for the bobbe3636 reference. Keep its previous review checkpoint.

## Needs the owner
1. **Hardware tests:** macOS DualSense haptics + speaker with a real DualSense, over USB and Bluetooth
   (checklist: `mine/moonlight-qt` `tests/haptics/README.md`, macOS section); Android DualSense
   speaker audio over USB; Android DualSense voice-coil rumble (Rumble feel = Haptic, USB) and
   Joy-Con pair rumble (separate halves and joycond-merged).
2. **Live-host tests** against Vibeshine: Android PyroWave calibration, auto-reconnect, deep links;
   the Qt in-stream menu with a gamepad; in-stream resolution/FPS change (Qt, Android, iOS). Still
   untested too: Qt Linux Vulkan PyroWave, virtual display, Android Dolby passthrough, capture timing
   on canary hosts.
3. **Upstream submissions** are owner-managed. See [the current list](upstreamable.md) for
   active, superseded and parked fixes. Verify candidates before submission.
4. **Setting decisions** (docs/glossary.md, "Owner decisions"; nothing changed yet):
   1. Android virtual display: checkbox → three-way list like Qt/iOS (key migration)?
   2. Host display scale range: 50–200 in 25% steps everywhere (Android would clamp below 50)?
   3. PyroWave bitrate: Qt widens the video slider (5–3000 Mbps) instead of a separate
      `pyroWaveBitrate` like Android/iOS. Align Qt or keep it?
   4. PyroWave pace / calibration: Qt global "Packet speed" + wizard vs per-host calibration on mobile.
   5. Locations: virtual display, display scale and auto-reconnect all under Host Settings?
   6. One PyroWave overlay stat for all clients (suggest iOS's "frames with missing packets: n/m")?
   7. iOS-only "Bitrate" overlay line: add to Qt and Android, or drop?
   8. DualSense haptics default on (Qt + Android; capability-gated) — confirm the exception to
      "default off".
5. Metal renderer HDR: SDR-like colours reported; needs a debug-mode HDR log to check.
6. Maintain the signing credentials described in [macOS signing](macos-signing.md).
7. Small doc decision: Android `docs/STEAM_CONTROLLER.md` names a wrong settings section.
8. **Triage of big items from the 2026-12-03 catch-up** (backlog rows `todo`, "needs owner triage", not
   started): `qt-nonary-unified-pacing` (Nonary's new frame-pacing generation), `qt-mwsr-upscaler` (linckosz
   shader upscaler for Metal + Vulkan), `and-host-connection-routes` (vplus per-host address routes). Still
   waiting from earlier: `per-app-stream-settings`, `qt-stream-process-split`.
9. **PyroWave corpus on a real GPU:** the new Vibeshine-canary corpus set (`v1-a32b05e0-vibeshine`) was
   encoded on lavapipe and the corpus gate is SKIPPED on the GPU-less devbox — run
   `tools/check-pyrowave.sh` once on the Mac or a GPU box.
10. `upstream-fix/enet-input-throttle` (common-c, docs/upstreamable.md) is ready to submit with the others in item 3.

## How to continue
Run `tools/devbox.sh status` at session start and `tools/devbox.sh handoff` before stopping.
Follow [the workflow](WORKFLOW.md) and use [the backlog](backlog.md) as the source of truth.
