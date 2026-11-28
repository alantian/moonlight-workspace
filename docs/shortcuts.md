# In-stream shortcuts (integration branches)

Audited 2026-11-29 on `feat/integration-audit-fixes` (qt 094a14be + fixes, android 7804b0eb + fixes).
No collisions: every key combo maps to exactly one action per client.

## moonlight-qt — keyboard (all Ctrl+Alt+Shift+key; SDL keycode first, then scancode fallback)

| Key | Action | Origin | Notes |
|---|---|---|---|
| Q | Quit stream (disconnect) | upstream | |
| E | Quit app on host and exit | upstream | |
| Z | Release / capture mouse + keyboard | upstream | desktop environments only |
| X | Toggle fullscreen / windowed | upstream | desktop environments only |
| S | Toggle performance stats overlay | upstream | Vibeshine host-metrics + frame-limiter lines are appended to it |
| F | Toggle frametime graph | Nonary (VRR pacer) | |
| M | Toggle mouse mode (game / remote desktop) | upstream | |
| C | Show / hide local cursor | upstream | |
| D | Minimize window | upstream | desktop environments only |
| V | Type clipboard text on host | upstream | |
| L | Lock pointer to window region | upstream | |
| K | Toggle system keyboard grab | upstream | desktop environments only |
| Up | Bitrate +~10% (min 1 Mbps step) | ours (Vibeshine runtime bitrate) | toast; "not supported" toast on stock hosts |
| Down | Bitrate -~10% | ours | as above |
| Esc (during auto-reconnect countdown) | Cancel reconnect | qiin2333 auto-reconnect | also gamepad B / Back |

## moonlight-qt — gamepad

| Combo | Action | Origin |
|---|---|---|
| Start+Select+L1+R1 | Quit stream (`NO_GAMEPAD_QUIT=1` disables) | upstream |
| Select+L1+R1+X | Toggle stats overlay | upstream |
| Select+L1+R1+Y (Triangle) | Toggle frametime graph | Nonary |
| Hold Start | Gamepad mouse mode (setting) | upstream |
| Select+PS (pads without clickpad mapping) | Touchpad click | upstream |
| B or Back (during reconnect countdown) | Cancel reconnect | qiin2333 |

There are no VRR- or PyroWave-specific hotkeys (Nonary's VRR/PyroWave controls are settings only).

## moonlight-android — keyboard (Ctrl+Alt+Shift+key)

| Key | Action | Origin | Notes |
|---|---|---|---|
| Q | Quit stream | upstream | |
| Z | Toggle input grab | upstream | |
| C | Toggle cursor visibility | upstream | |
| Up / Down | Bitrate up / down | ours | only consumed when the host supports runtime bitrate |

## moonlight-android — system / gamepad

| Input | Action | Origin |
|---|---|---|
| System Back | Stream menu (bitrate, disconnect) when the host supports runtime bitrate and the setting is on; else disconnect | ours |
| Gamepad Back/Select | Sent to host (never opens the stream menu) | upstream |
| Start+Back+LB+RB | Quit | upstream |
| Start+Select (pads without Mode) / Start+RB (pads without Select) | Guide/Home | upstream |
| Start+LB (pads without Select) | Select | upstream |
| Select+LB (clickpad emulation) | Touchpad click | upstream |
