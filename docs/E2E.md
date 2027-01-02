# End-to-end stream tests (`tools/e2e/`) — experimental

These tests stream from a real Sunshine or Vibeshine host to our moonlight-common-c on one machine.
The host runs headless in a container (Xvfb, x11 capture, libx264, a pulse null sink). It needs no
GPU, no uinput and no privileges. A headless client pairs on its own (the PIN goes through the
host's web API), launches Desktop and streams. Each test then checks the protocol results. Use it
on protocol, common-c or connection changes before they merge.

```sh
tools/e2e/run.sh                         # all quick tests vs stock Sunshine + Vibeshine
tools/e2e/run.sh --host vibeshine        # one host
tools/e2e/run.sh --test smoke-h264       # one test (repeatable; also selects --slow tests by name)
tools/e2e/run.sh --commonc worktrees/cc-foo/moonlight-common-c   # test a common-c branch/worktree
tools/e2e/run.sh --slow                  # include tests tagged slow
tools/e2e/run.sh --list                  # tests, their hosts/tags/description
tools/e2e/run.sh --keep                  # leave containers + network up for poking (prints label)
tools/e2e/run.sh -j1                     # one test at a time on one shared host per kind (the old way)
tools/e2e/run.sh --skip-proven --client qt   # what a Qt merge gate runs (see "Speed" below)
```
The script prints `PASS|FAIL|SKIP  <host>  <test>  (<s>)` (sorted by host, then test, at the end)
and exits non-zero if any test fails.
Artifacts go to `build/e2e/runs/<run-id>/`: host logs, the JSON for each stream, the stderr of
e2e-stream, and the common-c build log. Requirements: podman (or docker via `CONTAINER_ENGINE`),
curl and network access on the first run. It has been tested on Linux (x86_64). On macOS, podman
machine should work but is untested. The packages are x86_64 only.

**Timings** (32-core devbox, 2026-11-30):
- Cold run: 107 s. That includes 59 s to download the pinned packages and build the host and
  client images. The archlinux base image was already pulled.
- Warm run (images cached): about 50 s for the 4 test×host pairs.
- Per test: smoke-h264 takes about 12 s, qt-headless about 23 s. Each host takes about 2 s to start and pair.
- Building common-c and e2e-stream takes about 5 s per run.
- android-headless (2026-12-01): about 70 s on the first host (25 to 30 s of it is the emulator's
  cold boot) and about 50 s on the second, which reuses the emulator: about 2 min per run.
- qt-windows (2026-12-03, interactive session on the 8-vCPU VM): 134-139 s per host (lock, session
  check and unpacking about 20 s; every remote step costs 1.5-2.5 s of PowerShell start-up); `ssh`
  session mode 110 s; with a self-healing reboot (Disc session) 195-207 s (VM back in 45-62 s).
- PyroWave on lavapipe (2026-12-02): `pyrowave-stream` about 16 s, `qt-pyrowave` about 24 s (each
  starts its own host; the probe takes about 3 s). `android-pyrowave` (slow) about 2 min with its own
  emulator boot. A full default run (both hosts, Android, other runs in parallel) took 6:20.
- Several runs can go at once. Each run uses its own network and its own container names.
- Parallel runs and proven-skip (2026-12-03): see "Speed" below.

## Remote regression tests

Run `tools/e2e/vm-regression.sh` from the workspace to test both clients against
both pinned hosts. This is a separate regression suite. It leaves the regular
merge gates and their local SDK checks unchanged. The wrapper takes the
`e2e-gate` lock and runs both suites even if the first fails. Its exit status is
zero only when all four streams pass. Missing results and skips count as failures.

Set `DESKTOP_VM_SSH` and `ANDROID_VM_SSH` in the environment or as one
`KEY=value` per line in the ignored `.env.local`. Use SSH destinations that
already support noninteractive key authentication and host verification.
Keep account names, addresses, SSH configuration, scheduler units and VM
inventory outside Git. The controller needs the usual local E2E tools plus
OpenSSH, Git, tar, curl, jq and sha256sum or shasum.

By default the wrapper finds the latest published vibe release for each client
through the public GitHub API. If that lookup fails and the GitHub CLI is installed,
the wrapper retries the same endpoint with `gh api` using the configured account.
It checks the AppImage and nonRoot debug APK
against their release SHA-256 digests on each run. Downloads are cached in
`build/e2e/releases/`. An unavailable release or digest fails that suite.
To test local builds, set `QT_VM_APPIMAGE` or `E2E_ANDROID_APK` to trusted files.
These overrides bypass release lookup for that client.

- **Linux desktop** runs `qt-desktop` in the graphical user's active X11 session.
  The guest needs systemd user session display variables, xdpyinfo, flock, timeout,
  a writable and executable temporary directory and a compatible x86_64 desktop.
  The controller must be directly reachable from the guest over IPv4. The harness
  binds the same streaming ports as `qt-windows` on the controller's guest-facing
  address, leaving the web API inside the container. Use a trusted test network.
  The extracted AppImage gets a temporary profile. The test pairs, lists Desktop,
  streams 720p60 H.264 with software decoding, checks audio and two frame-flow
  heartbeats using the Qt assertions, stops the stream and verifies host cancellation.
  It opens visible windows. Only an explicit `--test qt-desktop` selects it, even
  with `--slow`. It does not switch sessions or test native Wayland.
- **Android** runs `android-headless` and both host containers on a Linux x86_64
  Docker guest with KVM, flock and the SDK described below. The runner reads
  `~/Android/env.sh` if present. It transfers the tracked harness, common-c with
  submodules and the APK over SSH, and returns artifacts without pairing state.
  The emulator is disposable. Leave it to the harness while the UI tests run.
  The H.264 check reads the configured decoder dimensions and frame rate because
  the app redacts launch query parameters.

For a single client, export the relevant SSH variable and run
`QT_VM_APPIMAGE=/path/to/Moonlight.AppImage tools/e2e/run.sh --test qt-desktop`
or `E2E_ANDROID_APK=/path/to/debug.apk tools/e2e/android-remote.sh`.
The single-client commands do not perform release lookup. The standard
`run.sh` skip semantics still apply to the direct desktop command.

For unattended runs, schedule the wrapper under the devbox user with the
workspace as the working directory. Allow time for the merge lock and a cold
emulator boot. Check the scheduler exit status and `build/e2e/regression.*/summary`.
Per-suite logs point to the desktop run under `build/e2e/runs/` and the returned
Android logs and screenshots under `build/e2e/android-remote.*/`. These directories
can contain private test data. Keep them local. Run `tools/tests/vm-regression.sh`
for offline checks of the wrapper's exit status and configuration handling.

## What is covered
| test | hosts | checks |
|---|---|---|
| `smoke-h264` | sunshine, vibeshine | 10 s H.264 session at 1280x720@60: at least 200 video frames (about 600 arrive), at least 100 Opus packets, an IDR, negotiated format 0x1, decoder set up at 1280x720, no early termination |
| `compact-ports` | sunshine | Pairs via HTTP 50005 and advertised HTTPS 50004. Launch and resume use RTSP 50003, video, audio and control on negotiated UDP ports. Cancels the app. Set `E2E_IPV6=1` to create a dual-stack test network and use the host IPv6 literal for this case (requires an engine supporting `network create --ipv6`). |
| `qt-compact-ports` | sunshine | Real Qt pairing, list, streaming and quit with the compact profile on the default HTTP port. |
| `capture-content` | sunshine, vibeshine | The host screen shows a known picture (`e2e-xapp`: 8 colour bars and a marker moving at 3/16 of the width per second). The 6 s H.264 dump is decoded with FFmpeg in software. Every bar must be within 16/255 per channel of its colour (about 2 is measured), the marker must be visible in at least 90 % of the frames and move forward, and its travel must be within 20 % of the expected distance. PNGs (1 per second) and the dump are kept on failure |
| `input-roundtrip` | sunshine, vibeshine | A dedicated host with `min_log_level = verbose`. The client sends key A, Shift+Z, a relative and an absolute mouse move, left and right button, vertical and horizontal scroll, UTF-8 text, and a controller arrival plus one state packet through common-c (`e2e-stream --input`). Each must show up in the host's input log with the same values. This proves the path client → common-c → encrypted control stream → host decode. It does **not** prove injection into the OS: both hosts need `/dev/uinput` for that (there is no XTest fallback), and the containers have none on purpose |
| `qt-desktop` (explicit) | sunshine, vibeshine | Real Linux AppImage on an X11 desktop over SSH. See [remote regression tests](#remote-regression-tests). |
| `qt-headless` | sunshine, vibeshine | The **real moonlight-qt binary** (a `tools/build-qt.sh` container build), headless in its own container. `moonlight pair <host> --pin` (the harness enters the PIN in the host's web API) must save the host with its server certificate; `moonlight list` must show Desktop and `moonlight list --verbose --json` must return one schema 1 JSON line with the host identity and Desktop app ID; `moonlight --debug stream <host> Desktop` (720p60 H.264, software decode) must run for two 5 s debug heartbeats that each decode and render frames, with at least 300 decoded and 200 rendered frames in total (about 630 on the devbox), audio, a chosen renderer, received frames and `status: ok` in every heartbeat, and no `Qt Critical` line; after SIGTERM it must leave the stream as requested, stop the connection and exit 0 within 20 s; `moonlight quit <host>` must end the app on the host and exit by itself. If pairing saved no server certificate (a rare flake), `qt-pair-diag.log` gets Moonlight.conf without the client identity, per-thread state/wchan and a gdb backtrace of every thread of the still-running moonlight (the container has `SYS_PTRACE` for that). **SKIP** when there is no Qt build |
| `qt-windows` (tag `winvm`) | sunshine, vibeshine | **The real moonlight-qt Windows x64 app** (the portable package of `tools/build-qt-winvm.sh`, built natively with CI's steps) on a Windows VM over ssh, against a dedicated host whose ports are published on this machine. The same flow and stream assertions as `qt-headless` (shared `qt_stream_checks`): `pair <addr>:<port> --pin` saves the host with its server certificate, `list` shows Desktop, `--debug stream … Desktop` 720p60 H.264 with software decode runs two heartbeats that each receive, decode and render frames with `status: ok` (about 890 decoded and 620 rendered in 15 s on WARP), at least 300 / 200 in total, audio, no `Qt Critical`; then the stream window is closed (WM_CLOSE, no SIGTERM on Windows): it must leave the stream without an unexpected termination (`exit app afterwards: no`), stop the connection and exit 0 within 20 s (about 0.43 s measured); `quit` must cancel the app on the host and exit by itself. About 135 s per host. **SKIP** without `WINVM_SSH`, an answering VM, the package, or with `E2E_WINVM=0` |
| `android-headless` | sunshine, vibeshine | The **real moonlight-android debug APK** (a `tools/build-android.sh` build) in a headless x86_64 Android emulator (API 35, KVM) in its own container. Fresh install with Debug logging on, H.264 only, 1280x720 at 60 FPS and 8 Mbps. **Add PC Manually** with the host's address must list the host; tapping it must show the PIN dialog, and after the harness enters that PIN in the host's web API the app list must open. A `moonlight://stream?host=<address>&app=Desktop` deep link must ask for confirmation; after **Yes** the stream must run for two 5 s debug heartbeats, each with received, decoded and rendered frames and `status: ok`, and at least 300 decoded and 200 rendered frames in total (about 630 on the devbox), a launch and an H.264 decoder configured for 1280x720x60, video and audio. Back (on Vibeshine: Back, then **Disconnect** in the stream menu) must stop and clean up the connection with no unexpected termination, crash or ANR, and the app must stay alive. **SKIP** without Linux + KVM, an SDK with the emulator, the system image and adb, or the APK, and for an APK without the Debug logging heartbeat |
| `reconnect` | sunshine, vibeshine | A dedicated host is taken off the network for 4 s in the middle of a 13 s stream (Docker toggles the host interface inside its container network namespace to reserve the address during parallel tests. Podman uses `network disconnect` / `connect`.). No frames may arrive during the outage, at least 100 must arrive after it, the session must not terminate, and the host must have seen one session only. Recovery happens inside the session (a second IDR is logged) |
| `reconnect-resume` (slow) | sunshine, vibeshine | The same, but the network stays away. The client must report termination (common-c does after about 10 s, error -1), the host must log `CLIENT DISCONNECTED`, and the app must still be running (`currentgame` ≠ 0). After the network returns, `/resume` must give a stream with at least 100 frames in 5 s. About 25 s |
| `qt-game-exit` | sunshine, vibeshine | **The real moonlight-qt** streams the apps.json app `E2E Pattern` (e2e-xapp) from a dedicated host; after two heartbeats the app is killed on the host (SIGKILL: Vibeshine's children inherit its blocked SIGTERM), like quitting a game from inside it. Qt (with `--auto-reconnect`) must leave the stream and exit 0 by itself within 30 s, with no `Reconnect attempt` and no `Error code:` (a CLI stream with an error keeps its dialog open), and the host must report `currentgame` 0. Logs which way the host ended it: Sunshine sends its termination (graceful 0); Vibeshine's termination was lost in the ENet disconnect (-1) in every run so far, and Qt must have resolved it via /serverinfo (`the game ended on the host`). The vibe build before backlog vibeshine-game-exit-disconnect fails it (auto-reconnect against the ended game). About 20 s per host. **SKIP** without a Qt build |
| `qt-gamepad-poll-thread` (tag `slow`) | sunshine, vibeshine | **The real moonlight-qt** streams Desktop like `qt-headless` but with `--gamepad-poll-thread` ("Read controllers on their own thread", backlog qt-gamepad-poll-thread): the log must show `Reading gamepads on their own thread, every 250 us` (sdl2-compat detected in the image) and no refusal, the stream must pass the shared `qt_stream_checks` (two heartbeats with decoded/rendered/received frames, audio, `status: ok`) and SIGTERM must end it with exit 0 within 20 s. The container has no gamepads, so it covers the thread's idle pacing and its SDL_LockJoysticks() hand-off with the main loop (a deadlock shows as a stalled heartbeat or a hung exit), not pad reading. About 20 s per host. **SKIP** without a Qt build; the option only exists on builds with the feature |
| `qt-reconnect-cancel` (slow) | sunshine, vibeshine | **The real moonlight-qt with `--auto-reconnect`** on a dedicated host (Desktop, 720p60 H.264, software decode). (1) The host is taken off the network until common-c ends the connection (-1 after about 10 s, Qt logs `Connection interrupted`); the network returns and Qt's own reconnect loop must /resume within 60 s (`Reconnected`), with two more heartbeats that decode frames and no `Error code:`. (2) The network goes away again; once a `Reconnect attempt` is running and its /resume is pending on the unreachable host, SIGTERM (SDL_QUIT, like a window close) must cancel it: `Reconnect ended: user cancelled`, no `Error code:`, exit 0 within 3 s (about 0.7 s; the vibe build before backlog qt-reconnect-cancel-keys took 4.2 s, waiting for the request's connect timeout). About 55 s per host. **SKIP** without a Qt build |
| `real-use` | sunshine, vibeshine | A dedicated host with its own apps.json (`Desktop` and `E2E Pattern` = `e2e-xapp`). (1) Launching the app starts the process, and the decoded picture is the app's. (2) After the client quits the app keeps running (`currentgame` ≠ 0, same pid); `/resume` at 960x540@30 sets the decoder up at that size and rate, gives about 120 frames in 4 s, and the picture is right at the new size. (3) `/cancel` ends the process and `currentgame` returns to 0. (4) `virtualDisplay=1`: stock Sunshine ignores it; Vibeshine honours it and, having no private display here, refuses with a clean 503. (5) A Desktop session with `clientName`, `virtualDisplay=0` and `scaleFactor` works on both. 23 to 30 s |
| `real-use-soak` (slow) | sunshine, vibeshine | A 2 min stream of the test picture: at least 95 % of the frames, no second with fewer than 30 frames or 100 audio packets, no termination, and host / e2e-stream RSS growth below 64 MB / 16 MB between 20 s and the end (0 is measured) |
| `stock-compat` | sunshine | The client offers H.264, all PyroWave formats, AC3/E-AC3 (with the high-quality Dolby flag) and a 200 Mbps PyroWave bitrate with an 8 Mbps fallback. Stock Sunshine must still give H.264 (no SCM_MPEG2↔PyroWave mixup) and Opus, and its session bitrate must be the fallback |
| `pyrowave-negotiation` | vibeshine | The same offer. If PyroWave is advertised, it must be negotiated. Otherwise the test checks a clean H.264 fallback and fallback bitrate, then reports **SKIP** with the host's reason (the shared hosts are stock, so this SKIPs here; the positive path is `pyrowave-stream`) |
| `pyrowave-stream` | vibeshine | **PyroWave positive path on lavapipe** (see "PyroWave without a GPU" below). A dedicated Vibeshine with `VIBESHINE_E2E_ALLOW_CPU_VULKAN=1` showing the test picture; e2e-stream offers PyroWave 4:2:0 + H.264 at 1280x720@30 (`E2E_PYROWAVE_FPS`), 100 Mbps with an 8 Mbps fallback, for 8 s. The host's probe must find PyroWave and serverinfo advertise `SCM_PYROWAVE`; PyroWave (0x1000000) must be negotiated, not H.264, and the decoder set up for it at 1280x720; the host's encoder must be ready on Vulkan with no PyroWave errors. common-c must reassemble at least half the requested rate (231 frames = 29 fps on the devbox), every frame independent (IDR) and announcing its critical packets, at least one record-start buffer per frame (record framing; about 67), frames of at least 20 kB (about 91 kB), no lost packets, audio, no early termination, and the host must log the disconnect and the session end. About 16 s |
| `qt-pyrowave` | vibeshine | **The real moonlight-qt decodes PyroWave.** SDL uses the X screen dimensions for the recording. Xvfb can advertise a taller RandR mode and centre the stream outside the 720p capture. A dedicated lavapipe Vibeshine as above; Qt pairs with it and runs `stream --video-codec PyroWave` at 720p30 with `PLVK_ALLOW_SOFTWARE=1`, so its Vulkan (libplacebo) renderer and PyroWave decoder run on the Qt container's lavapipe. Two 5 s heartbeats must each decode and render frames with `status: ok`, at least a quarter of the rate in total (about 265 of 300), format 0x1000000 at 1280x720x30, clean SIGTERM exit. 4 s of the Qt window are recorded (x11grab, lossless) and checked like `capture-content`: bars within 16/255 (1 measured), marker visible, moving forward at the right speed. About 24 s. **SKIP** without a Qt build |
| `qt-pyrowave-gpu-boost` | vibeshine | **"PyroWave GPU boost" in the real moonlight-qt** (backlog `pyrowave-device-keep-warm`). The `qt-pyrowave` flow and all its checks, with `pyrowavegpuboost=true` written into the Qt container's `Moonlight.conf` after pairing: the stream log must show the keep-warm thread starting (4 MiB job after 5000 us idle), no failed `pyrowave_device_keep_warm` job, and at stop its totals: at least 10 jobs and 10 decodes (about 1130 jobs alongside 240 decodes at 30 fps on lavapipe). Proves the setting is read at stream start, the jobs succeed on the renderer's shared Vulkan device from their own thread, and the decoded, rendered picture is unchanged. About 25 s. **SKIP** without a Qt build, or with one that has no such setting |
| `qt-audio-burst` (slow) | sunshine, vibeshine | **Qt "Adaptive audio buffer" under Wi-Fi-like bursts.** A dedicated host; Qt pairs and runs `--debug stream … Desktop` (720p60 H.264, software decode) with `--adaptive-audio-buffer`; after the first heartbeat netem holds the host's packets and releases them every 100 ms (`slot 100ms 100ms`, down only) for two heartbeats, then clears. The SDL audio queue (dummy driver, drained in real time) must run dry and refill at least once with a target of 90–180 ms (163 ms after a 103 ms gap measured), playback must restart after every refill (initial priming + one per refill), a teardown summary, no audio-renderer reinit, frames decoded in every heartbeat, clean SIGTERM exit. About 27 s. **SKIP** without a Qt build or netem |
| `qt-network-grace` (slow) | vibeshine | **"Wait through network dropouts" in the real moonlight-qt** (backlog `network-drop-grace`). A dedicated Vibeshine with `ping_timeout = 40000` and `control_peer_timeout = 40000`; `networkdropgrace=30` written into the Qt container's `Moonlight.conf` after pairing; Qt runs `--debug stream … Desktop` (720p60 H.264, software decode) and after the first heartbeat netem drops 100 % both ways for 15 s (`E2E_NETWORK_GRACE_OUTAGE_S`), longer than common-c's default 10 s control peer timeout. The log must show the setting and `Control peer timeout: 30000 ms`, no reconnect attempt, frames decoded again in the last heartbeat, a quit without unexpected termination, and the host a single `CLIENT CONNECTED`. `E2E_NETWORK_GRACE_S=0` runs it with the setting Off as a control: Qt then times out at 10 s and reconnects (the test FAILs). Vibeshine only: with `control_peer_timeout` at 0 Vibeshine drops a silent client after ENet's 5 s minimum, and the e2e Sunshine release predates #6136 (v2026.1214, ping_timeout applied to the ENet peer), so it does the same. About 41 s. **SKIP** without a Qt build, netem, or with a build that lacks the setting |
| `android-pyrowave` (slow) | vibeshine | The `android-headless` flow (shared code) against a dedicated lavapipe Vibeshine, with Video format **PyroWave** at 720p30 and 100 Mbps; the app must decode PyroWave in its Vulkan renderer. It boots its own emulator with `-gpu host` on the container's lavapipe, because the app's PyroWave probe fails on the default SwiftShader Vulkan (`pyrowave_decoder_create ... -2`). **Currently SKIPs**: emulator 37.3's gfxstream aborts once the app's PyroWave Vulkan path starts (`FATAL Failed to unbox VkSampler 0x1cdc0de`), backlog `e2e-android-pyrowave`. Same SKIPs as `android-headless` |
| `netem-loss` | sunshine, vibeshine | **Network impairment** (section below). 5 % random packet loss each way for a 10 s 720p60 stream. Video FEC must repair the losses: at least 5 frames repaired by FEC (31-51 measured), at most 5 unrecoverable frames, 10 frames lost before the depacketizer and 5 IDR requests (0 measured), at least 570 frames and 50 in the slowest second (603 / 60), p99 frame gap at most 34 ms (17), audio, no termination, and netem must have dropped at least 100 host→client packets (about 220). About 20 s |
| `netem-loss-1pct` (slow) | sunshine, vibeshine | 1 % loss each way, 30 s: at least 1740 frames and 54 in the slowest second (1804 / 60), FEC repairs at least 3 frames (16-26), at most 2 unrecoverable frames and 2 IDR requests (0), p99 gap at most 20 ms (17). About 34 s |
| `netem-latency` (slow) | sunshine, vibeshine | 50±10 ms each way, in order (RTT about 110 ms). common-c's RTT estimate must be 90-160 ms (109-117), at least 570 frames, 54 in the slowest second, at most 2 unrecoverable frames / IDR requests (0; 1 since the delay starts mid-stream), p99 gap at most 60 ms (38-42), longest gap at most 100 ms (44-51; 67-78 with the delay starting mid-stream). About 20 s |
| `netem-jitter` (slow) | sunshine, vibeshine | Jitter in order: down 20±10 ms, up 10±5 ms, 15 s. RTT estimate at least 20 ms (39-41), at least 870 frames, 54 in the slowest second, at most 2 unrecoverable frames / IDR requests (0), p99 gap at most 60 ms (37-40), longest gap at most 100 ms (44-53). About 20 s |
| `netem-reorder` (slow) | sunshine, vibeshine | Reordering: down 20±10 ms in order, but every 5th packet goes out at once with 25 % chance (about 5 % of the packets arrive about 20 ms early), 15 s. common-c holds packets of later frames until the frame before them is complete (`commonc-reorder-tolerance`, `upstream-fix/rtp-reorder-tolerance`): at least 850 frames and 50 in the slowest second (895-901 / 58-59), at most 6 unrecoverable frames (0-1), 10 frames lost before the depacketizer (0-2) and 8 IDR requests (0-2), p99 frame gap at most 80 ms (51-55), audio, no termination. Without the fix (common-c before it, upstream master): 354-422 frames, 64-97 unrecoverable, 218-248 IDR requests. Audio is checked on the same profile by `netem-reorder-audio`. With `commonc-reorder-followup` (deferral time exact and 50 ms): 898-900 frames, 0-2 unrecoverable, 1-2 IDR requests; an exact 25 ms gives 862-879 frames and 6-10 IDR requests and fails this test. About 20 s |
| `netem-reorder-enc` (slow) | sunshine, vibeshine | `netem-reorder` with video encryption (`--encryption all` = ENCFLG_ALL, what moonlight-qt uses; dedicated host with `lan_encryption_mode = 1`, otherwise the hosts don't offer video encryption on a LAN). common-c drops packets of old frames before decrypting them, except those of a frame it skipped, which it needs to notice the reordering (`commonc-reorder-followup`). Must negotiate video encryption (`video_encrypted=1`) and meet the limits of `netem-reorder` (measured 897-901 frames, 0-2 unrecoverable, 1 IDR request). About 20 s |
| `netem-reorder-audio` (slow) | sunshine, vibeshine | The `netem-reorder` profile (15 s), checked for audio: common-c's audio RTP queue must wait for packets reordered across its 20 ms FEC blocks (`commonc-audio-reorder-tolerance`, `upstream-fix/audio-reorder-tolerance`): at most 40 audio FEC blocks given up (5-9 measured), at least 50 shards recovered by FEC (165-188), at most 50 gaps in the sequence handed to the decoder (`Network dropped audio data` lines: given-up plus skipped blocks; 4-8), at least 2000 audio packets, no termination. Without the fix (vibe 76c028a, upstream master): 214-253 blocks given up, 5-9 recovered, 262-287 gaps. About 27 s |
| `netem-burst` (slow) | sunshine, vibeshine | A 3 s burst outage (100 % loss both ways, `E2E_NETEM_OUTAGE_S`) in the middle of a 12 s stream, well below common-c's 10 s termination: frames stop, then at least 150 arrive after it in the same session (about 320), at most 3 IDR requests (1), longest frame gap at most outage + 1 s (3.3-3.4 s), no termination, one host session. Unlike `reconnect`, the interface stays up. About 17 s |

**PyroWave without a GPU (lavapipe, test-only).** Vibeshine's Linux PyroWave encoder
(`src/platform/linux/pyrowave_core.cpp`, 2.23.0) only accepts a Vulkan device that is not
`VK_PHYSICAL_DEVICE_TYPE_CPU` and whose `VkPhysicalDeviceDrmPropertiesEXT` names the capture render
device (`adapter_name`, else `/dev/dri/renderD128`, which must be a character device). So stock
Vibeshine rejects Mesa lavapipe, and the shared hosts report "capture render device is not a DRM
node". For the PyroWave tests a dedicated host is started with `VIBESHINE_E2E_ALLOW_CPU_VULKAN=1`:
- **What is changed:** not Vibeshine. The host image is the official release package, and a source
  build would cost tens of minutes (CUDA, WebRTC) and run ref-repo scripts. Instead
  `tools/e2e/host/e2e-lavapipe-layer.c` is a ~130-line Vulkan layer, built in the image's first
  stage and installed as an **implicit layer** whose manifest (`e2e-lavapipe-layer.json`) has
  `enable_environment: VIBESHINE_E2E_ALLOW_CPU_VULKAN=1`. Without that variable the loader never
  loads it, so every other test runs the unmodified host. With it, it changes two answers of
  `vkGetPhysicalDeviceProperties{,2,2KHR}`, for CPU devices only: `deviceType` CPU → integrated GPU,
  and the DRM properties report a render node equal to `/dev/null` (char 1:3;
  `VIBESHINE_E2E_RENDER_NODE` overrides). Nothing else is intercepted.
- **The entrypoint**, with the same variable, adds `adapter_name = /dev/null` (on Linux it is only
  read by the VA-API/Vulkan-encode/KMS/Wayland paths, which `encoder=software` + `capture=x11`
  don't use, and by PyroWave's device match) and sets `LP_NATIVE_VECTOR_WIDTH=512`. PyroWave's
  encoder needs a subgroup size of 16, 32 or 64, and lavapipe's is 8 on AVX2 CPUs unless its
  vector width is raised. That is a Mesa option, not a code change.
- **Frames** come from the x11 capture in RAM and are uploaded to the Vulkan device
  (`source.pixels` in `pyrowave_core.cpp`). That is the same path Vibeshine's own startup probe
  encodes through. The probe takes about 2.7 s on lavapipe.
- **Speed (32-core devbox):** the encoder takes about 19 ms per 720p frame (DWT 10 ms). It holds
  30 fps even with `LP_NUM_THREADS=2`; 60 fps gives about 41. So the tests use 720p30.
- **`LP_NUM_THREADS=4`** (entrypoint, with the same variable; 2026-12-18). `pyrowave-stream` used to fail
  "no lost packets" about 1 run in 10 even alone, and most runs on a busy machine. Every such loss was
  common-c delivering a frame without its last packets after its 3 ms tail silence
  (`PYROWAVE_TAIL_SILENCE_US`, logged "Delivering frame N ... without K of M data packets (tail
  silence)"), always whole 10-packet pacing groups. No packet was dropped anywhere: the UDP and
  interface drop counters of both containers stayed 0, and a packet capture in the client's network
  namespace showed the "lost" packets arriving after gaps of 3-6 ms in the middle of frames. Those
  gaps are Vibeshine's pacer (1 ms sleeps between 10-packet groups) waking late: it can't raise its
  thread priority in the container (no CAP_SYS_NICE), and lavapipe's default one worker per CPU (32)
  kept every core busy at each frame. Interleaved runs at load 15-40: default threads gave a median
  largest gap within a frame of 2.1-3.0 ms and gaps over 3 ms in 18-50 % of frames; 4 workers gave
  1.06 ms (the pacing itself), over 3 ms in 0-4 % of frames, and more fps (27-29 instead of 12-23).
- **Loss checks in `pyrowave-stream`:** (1) no kernel drop (UDP receive / send buffer, UDP errors and
  interface drops of the client's and host's namespaces, `e2e_netcounters`); (2) no lost packet inside
  a frame: `e2e-stream` looks at each delivered frame's buffer list and counts LOST buffers in one run
  at the very end as `lost_tail_*`, all others as `lost_interior_*`, which must be 0 (common-c's log
  reason is not enough: it says "tail" whenever the last packet is missing, even with interior holes
  too); (3) no hole common-c delivered at the next block / frame boundary (log, `partial_other_*`);
  (4) every lost buffer is in a frame tail and in common-c's log; (5) late-tail frames at most
  max(2, 5 % of the frames received).
  **What this can't tell:** common-c discards late packets of a delivered frame without a trace, so a
  tail lost in the network looks like a late one. The checks catch interior loss and gross tail-cut
  rates (a systematic cut, e.g. every frame), not a regression that cuts a few % of tails. The limit
  is a trade-off: with LP_NUM_THREADS=4 the late-tail frames were 0-3 of about 230 per run (at most
  1.4 %, load 3-15, 35 runs), so 5 % leaves about 3.5x margin; at load 15-40 the share of frames with a
  pacing gap over 3 ms (the precondition) was 0-4 %, so a run on a heavily loaded machine can still
  fail it. The floor of 2 frames keeps short / slow runs from failing on one or two late tails.
- **The test picture** must be on the screen before the stream: without it the host encodes the
  entrypoint's changing root colours, 5-9 kB frames ("smallest frame" failed 2 of 12 runs on an idle
  machine, 2026-12-18). e2e-xapp had exited at once with "cannot open display": Xvfb resets itself when
  its last client disconnects, the entrypoint's xsetroot loop connects and disconnects every 50 ms, and a
  connection during a reset fails (xdpyinfo in a loop beside it, 3 busy CPUs: 10 of 4900 failed; with
  `-noreset` 0 of 3400; during the host's CPU-heavy PyroWave startup probe far more often). The same
  race explains hosts that logged "Unable to initialize capture method" at startup (7 runs since
  2026-12-02). Xvfb now runs with `-noreset`, and `e2e_pattern_start` waits for e2e-xapp's "drawn" line
  (its first full picture), retries up to 3 times and logs what it saw; `pyrowave-stream` checks the
  picture before and after the stream instead of ignoring a failed start.
- **Not covered:** Vibeshine's real GPU path (KMS/DMA-BUF capture import, GPU colour conversion on
  the capture device, NVENC-class pacing): backlog `e2e-pyrowave-gpu` (a GPU render node passed
  into the container). The layer changes what the device reports, so device-selection bugs on real
  GPUs are not tested either.
- **Clients:** the Qt image has lavapipe too (`vulkan-swrast`); moonlight-qt uses a CPU Vulkan device
  only with its own `PLVK_ALLOW_SOFTWARE=1`, which only `qt-pyrowave` sets. Its decoder accepts
  lavapipe's subgroup size 8, so no Mesa option is needed there.

The iOS/tvOS client has no e2e test (no iOS Simulator on Linux). Its XCTest unit tests and XCUITest
smoke tests (no host) run in the fork's GitHub CI instead, see docs/building.md "moonlight-ios".

Not covered yet (backlog rows `e2e-*`): HEVC/AV1, Dolby, capture timing, PyroWave on a real GPU
(`e2e-pyrowave-gpu`) and in the Android app (`e2e-android-pyrowave`), OS-level input injection
(needs uinput) and Qt auto-reconnect.
Controller re-arrival after a client auto-reconnect (`gamepad-rearrival-after-reconnect`) is not an
e2e test either: the client reconnect loops live in Qt/Android/iOS (e2e-stream has none), the
container clients have no gamepad, and without uinput the host only logs the packets, so whether a
typed or a generic pad is allocated can't be observed. It is verified by code reading (host:
Vibeshine `src/input.cpp` allocates a generic pad on a state packet without an arrival).

**Network impairment (netem).** `tests/netem-*.sh` and `lib/netem.sh` set `tc`/netem inside the network
namespace of a dedicated host container. Short-lived helper containers (the client image with
`--network container:<host> --cap-add NET_ADMIN`) run `tc`; nothing changes on the machine, and the
namespace goes away with the host. Host→client traffic (video, audio, control replies) is impaired on
the host's interface, client→host traffic (control stream, IDR requests, input) on an `ifb` device that
gets the host's ingress. The kernel loads `sch_netem`, `ifb`, `act_mirred` and `cls_matchall` on demand
(rootless podman is enough); where it can't, the tests SKIP and say so.
- **Impaired window.** `netem_stream_test DOWN UP SECONDS` streams SECONDS + 6 s, sets the impairment
  only once frames flow (first 1 s tick, i.e. after HTTPS `/launch` and RTSP setup) and clears it after
  SECONDS more ticks, before the stream ends. The tests are about media resilience: with the impairment
  in place from the start, 5 % loss sometimes timed out the `/launch` TLS handshake (10 s) before any
  video (2026-12-02). `frames`, `audio`, `fps_min` / `fps_avg` / `stall_s` and `rtt_ms` (from the tick
  lines, which carry `rtt`) cover exactly the SECONDS impaired ticks (`window_ticks` in the summary;
  `stream_frames` / `stream_audio` / `stream_rtt_ms` are the whole-stream values); the netstats
  counters are whole-stream (the unimpaired seconds add about nothing). `netem-burst` does its own
  timing.
- **UDP GSO pitfall.** Sunshine and Vibeshine send each video frame with one `sendmsg` and
  `UDP_SEGMENT`, so a qdisc on the host's interface sees the whole frame as one packet: netem would drop
  whole frames (5 % loss looked like 5 % lost frames, no FEC recovery at all). The host's egress is
  therefore first redirected to an `ifb` with `gso_max_segs 1`, which segments it, and netem (the root
  qdisc of the interface) sees the real packets when the `ifb` sends them back.
- **Jitter keeps packets in order** (`rate 1gbit` in the profile). Without a rate, netem reorders
  jittered packets freely; with 50±10 ms that gave 32-45 fps and 26-49 IDR requests in 10 s.
  Reordering has its own test, `netem-reorder`.
- **Statistics** (`E2E netstats` line of e2e-stream, also in the stream JSON): `video_encrypted` (1 if video encryption was negotiated; e2e-stream asks for audio only unless `--encryption all|none|MASK` is given, and `NETEM_HOST_ENV="EXTRA_CONF=lan_encryption_mode = 1"` before `netem_stream_test` makes the host offer it), `fec_recovered_frames`
  / `fec_recovered_shards` (video FEC repairs; the common-c build defines `FEC_VERBOSE` so release
  builds log them too), `unrecoverable_frames`, `net_dropped_frames` (frames the depacketizer never
  got), `idr_requests`, `rfi_requests`, `idr_waits`, `status_poor` (connection status callbacks),
  `rtt_ms` / `rtt_var_ms` (common-c's estimate), frame gaps `gap_p50_ms` / `gap_p99_ms` / `gap_max_ms`
  / `gaps_over_{50,100,250}ms`, and `audio_fec_recovered` / `audio_fec_failed`. Tick lines carry
  `idr_req`, `unrecov` and `rtt`. `lib/netem.sh` adds `fps_min` / `fps_avg` / `stall_s` (per second,
  over the impaired window; `netem-burst`: from tick 2) and netem's own packet counters (`down_sent`, `down_dropped`, `up_sent`, `up_dropped`);
  every test logs one summary line with all of them (`$E2E_ART/summary.txt`).
- **Thresholds** come from 3-4 runs per profile on each host (32-core devbox, 2026-12-02; the measured
  values are in the table above). Both hosts behave the same; limits have a margin of about 2x
  (counts) or 5-10 % (frames).
- **Checking that a test fails:** `E2E_NETEM_DOWN` / `E2E_NETEM_UP` replace a test's profile, e.g.
  `E2E_NETEM_DOWN="loss 40%" E2E_NETEM_UP="loss 40%" tools/e2e/run.sh --test netem-loss`.
  Checked 2026-12-02 on both hosts: 40 % loss each way fails every netem test (before the impaired
  window existed the session couldn't even be set up; with it, `netem-loss` fails on 482-489 frames,
  25-30 unrecoverable, 54-58 IDR requests, p99 gap 84 ms); 25 % down / 5 % up fails `netem-loss` on its
  stream checks (8 IDR requests, p99 gap 50 ms) while frames still flow; 15 % each way still passes
  (FEC at the hosts' default 20 %, at least 2 parity packets per frame, repairs 85-104 frames, 0-3 IDR
  requests); `E2E_NETEM_OUTAGE_S=8` fails `netem-burst` (no frames after the outage before the stream ends).
- Only `netem-loss` is quick (it covers the FEC path); the others are slow (`--slow`, about 4 min for
  both hosts).

**Host behaviour seen by these tests** (not client bugs; Vibeshine 2.23.0, Linux build):
- Vibeshine logs `Ignoring unknown input packet magic 0x0000000D` once per session. That is the
  haptics-enable packet every Moonlight client sends. Stock Sunshine ignores it silently.
- After `/cancel`, Vibeshine does not notice that the app has exited (the killed process stays a
  zombie), so `/cancel` answers only after its 10 s exit timeout. Stock Sunshine answers in 2 s.
- Vibeshine's applist has two built-in entries (`Remote Input`, `Remote Monitor`) besides apps.json.

## How it works
- **Hosts** (`tools/e2e/host.Containerfile`, `entrypoint.sh`, `hosts.conf`): the official
  **Arch release packages** of Sunshine (SunshineStream/Sunshine) and Vibeshine (Nonary/vibeshine).
  Each is pinned by tag and sha256 in `hosts.conf` and installed with `pacman -U --noscriptlet` on
  `archlinux:latest`. The scriptlets would set caps, udev rules and systemd units, which we don't
  want. `openssl-3` is added because the Sunshine release links libssl.so.3.
  - The entrypoint starts Xvfb (`RES`, default 1280x720) with a root window whose colour keeps
    changing, plus pulseaudio with a null sink called `e2e`.
  - It writes a config with `capture=x11`, `encoder=software`, `sw_preset=ultrafast`,
    `audio_sink=e2e`, `system_tray=disabled` and `origin_web_ui_allowed=wan`. Add more lines with
    `EXTRA_CONF`. `APPS_JSON` replaces the package's apps.json (see `real-use`), and
    `LOG_LEVEL` sets `min_log_level`.
  - It sets the web credentials (`--creds e2e e2e`).
  - **Why not build from source?** The refs' official recipe is `docker/*.dockerfile` →
    `scripts/linux_build.sh`. It installs CUDA and builds all the third-party submodules (WebRTC,
    depot_tools, …). That costs tens of minutes and GBs, and it would run ref-repo scripts. The
    release packages are the same upstream builds, checked by hash. A source build would only be
    worth it for unreleased host commits, for example a Vibeshine canary (`e2e-capture-timing`).
  - Pinned versions: Sunshine `v2026.1230.190632`, Vibeshine `2.23.0` (nightly). To bump one, edit
    `hosts.conf` (tag, asset, sha256) and re-run. The image tag changes, so it rebuilds.
  - `e2e-xapp` (`tools/e2e/host/e2e-xapp.c`, built in a first image stage) is a tiny X client. It
    covers the screen with the test picture: 8 colour bars on the top 3/4 and a white marker
    moving along a black strip below. It is not started by default: a test shows it with
    `e2e_pattern_start`.
- **Client** (`tools/e2e/client/`, image `client.Containerfile`):
  - `e2e_client.py` is a Python port of moonlight-qt's NvHTTP. It does serverinfo, the full PIN
    pairing handshake (SHA-256 gen 7+) and applist, then launch/resume with rikey and cancel.
    During pairing it submits the PIN through `POST /api/pin` with basic auth. Newer stock Sunshine
    needs the `pairing_id` from `GET /api/pin`; Vibeshine takes `{pin,name}`.
  - `e2e-stream.c` is a minimal common-c client. It calls `LiStartConnection` with fake decoder
    and audio callbacks that count frames, IDRs, bytes and audio packets, and it can dump the
    Annex-B stream (`--dump-video`). It also reports the smallest and largest frame and, with a
    fork common-c, PyroWave buffer-list stats: `lost_buffers` / `lost_frames` (`BUFFER_TYPE_LOST`),
    `record_starts` (`BUFFER_TYPE_RECORD_START`) and `critical_frames` (`pyrowaveCriticalPackets`
    set). It prints `E2E key=value` lines. It is compiled at test time
    from the read-only mounted `--commonc` checkout. Fork-only fields such as
    `pyrowaveFallbackBitrate` and `supportedAudioCodecs` are detected from `Limelight.h`, so an
    upstream checkout builds too.
  - `e2e_video_check.py` decodes a `--dump-video` file with FFmpeg (software) and checks that it
    shows the `e2e-xapp` picture: bar colours, marker visible, marker moving forward at the right
    speed. It prints JSON with a `checks` map and writes PNGs when a check fails.
- **Qt client** (`tests/qt-headless.sh`, image `qt.Containerfile`): the first test that runs the Qt
  session code (ComputerManager, NvHTTP, pairing, Session, the FFmpeg decoder and a renderer).
  - It tests the build in `E2E_QT_BUILD` (default `build/qt-moonlight-qt`, the output of
    `tools/build-qt.sh` for `mine/moonlight-qt`). For a branch:
    `tools/build-qt.sh worktrees/<wt>` then `E2E_QT_BUILD=build/qt-<wt> tools/e2e/run.sh --test qt-headless`.
    Without a container-mode build (or the `moonlight-qt-build` image) the test reports SKIP.
  - The binary runs in the image it was built in, plus Xvfb and gdb. Qt uses
    `QT_QPA_PLATFORM=offscreen`. SDL draws to the container's own Xvfb (`SDL_VIDEODRIVER=x11`,
    GL through llvmpipe, so the SDL renderer is chosen) and uses the dummy audio driver.
  - **SDL's `dummy` video driver does not work**: the SDL renderer needs `SDL_GetWindowWMInfo`,
    which `dummy` does not have, and the Vulkan renderer crashed in it before backlog
    `qt-plvk-novulkan-crash` (now it fails cleanly). `E2E_QT_SDL_VIDEODRIVER=dummy` shows that.
  - Qt pairs by itself with a fresh identity, so its pairing code is tested too. The settings
    (with the client key) stay in the container and are not written to the artifacts.
  - The stream is stopped with SIGTERM, which moonlight-qt turns into a normal quit.
  - Artifacts: `qt-{version,pair,list,stream,quit}.log`. After a crash the stream is run again
    under gdb and the backtrace goes to `qt-crash-backtrace.log` and the console.
  - Regression checks for bugs this test found: every debug heartbeat must count received
    frames and say `status: ok` (`qt-debug-heartbeat-received`), and `moonlight quit` must exit
    by itself within 5 s of the app quitting (`qt-cli-quit-hang`). Builds without those fixes
    fail these two checks.
- **Windows client** (`tests/qt-windows.sh`, `winvm/run-moonlight.ps1`, `tools/lib/winvm.sh`): runs
  the app built by `tools/build-qt-winvm.sh` on the Windows VM of `WINVM_SSH` (machine-local; setup
  and VM requirements in docs/building.md "Windows x64 natively on a Windows VM").
  - **Package:** `E2E_QT_WINBUILD`, default `build/qt-winvm-moonlight-qt/MoonlightPortable-x64.zip`.
    The test logs the commit it was built from (`.source` next to the zip) and notes when, for the
    default package, that isn't `mine/moonlight-qt`'s HEAD.
    For a branch: `tools/build-qt-winvm.sh worktrees/<wt>` then
    `E2E_QT_WINBUILD=build/qt-winvm-<wt>/MoonlightPortable-x64.zip tools/e2e/run.sh --test qt-windows`.
  - **Network:** the run's hosts aren't reachable from the LAN (rootless podman network), so the test
    starts its own host with `port = <base>` (a random base in 40005-45605) and publishes its ports on
    this machine, bound to `<addr>` only: TCP base-5 (HTTPS), base (HTTP), base+21 (RTSP), UDP
    base+9..base+13 (video, control, audio, mic). The web UI (base+1, test credentials) is not
    published: the PIN goes in through `exec` inside the container. Moonlight derives every port from
    the HTTP port, so the app is pointed at `<addr>:<base>`; `<addr>` is this machine's address as the
    VM sees it (`WINVM_CLIENT_ADDR`, else the client address in the VM's `SSH_CONNECTION`; set the
    variable when ssh goes through a jump host or NAT), nothing is hard-coded. The host is stopped by
    the test's EXIT trap, also after a SKIP or an early FAIL. The VM's inbound traffic may be blocked: all
    connections go from the VM to this machine. This machine's firewall must let the LAN reach those
    ports (it did here with no rule changes). `E2E_HOST_RUN_ARGS` / `E2E_HOST_PORT` in `lib/e2e.sh`
    and `E2E_HTTP_PORT` in `e2e_client.py` exist for this.
  - **VM job:** under the VM lock (docs/building.md), a job dir `C:\ci\mlq-e2e-<id>` gets the zip
    (unpacked with `tar.exe`) and the runner. Each Moonlight call (`--version`, `pair`, `list`,
    `stream`, `quit`) goes through `run-moonlight.ps1`: arguments from a file (so `--debug` never
    meets PowerShell's parameter parsing), started with `Start-Process` and stderr redirected to
    `<name>.log` (Moonlight then keeps its log there instead of `%TEMP%`; stdout, e.g. `list`'s output,
    is appended at the end; `cmd /c` would neither wait for this GUI-subsystem exe nor return its exit code), control files `<name>.stop` (WM_CLOSE to the app's
    top-level windows) and `<name>.kill`, and `<name>.result` (exit code, windows closed, ms from
    the close to the exit). The devbox polls over ssh. The portable package keeps its settings
    (client identity included) in the job dir, which is deleted at the end; nothing goes to the
    artifacts but the logs.
  - **Session** (`E2E_WINVM_SESSION`, default `auto`): an **interactive** desktop session of the
    ssh user is used when one is `Active` (`query user`), through a per-run scheduled task
    `moonlight-e2e-<run>-<host>` ("run only when the user is logged on"), created and deleted by the
    test. There the app runs as deployed: Qt on its `windows` platform with the D3D11 RHI, SDL's
    `direct3d11` renderer, both on WARP ("Microsoft Basic Render Driver", no GPU), about 40 fps
    rendered. A disconnected session (`Disc`, e.g. after an RDP logon) does not work: the task starts
    there but SDL fails with `SDL_InitSubSystem(SDL_INIT_VIDEO) failed: No displays available`. When the
    ssh user's session is plainly `Disc` or absent, **no other user has an Active session**,
    `WINVM_REBOOT` isn't 0 and `WINVM_BUSY_FILE` isn't fresh, the test **reboots the VM** (lock held,
    re-stamped on the first contact after the boot) to get the auto-logon console session back,
    waiting up to `WINVM_SESSION_WAIT` (300 s). The ssh user's own disconnected session (e.g. a left
    RDP logon) is rebooted away; the owner accepted that (2026-12-03). A session state that can't be
    read (ssh or PowerShell failure) never leads to a reboot. If the VM doesn't come back or the lock
    was lost meanwhile, the test SKIPs (it never continues without the lock); if it comes back without
    an Active session, `auto` falls back to `ssh` and `interactive` SKIPs. The test's timeout is
    1500 s (`# timeout:` header) so that lock wait (300 s), reboot and the test itself fit. **`ssh`** runs in the ssh logon's
    session 0 (no desktop): `QT_QPA_PLATFORM=offscreen` (the test copies `qoffscreen.dll` of the same
    Qt version from the VM's Qt into its copy of the app, since `windeployqt` doesn't deploy it), and
    SDL's `windows` video driver still creates its window on the non-interactive window station, with
    SDL's `software` renderer (D3D11 isn't available there), about 60 fps. Both modes pass. Audio is
    `SDL_AUDIODRIVER=dummy` in both.
  - **Ending the stream:** Windows has no SIGTERM, and Moonlight installs no console-control
    handler. The runner posts WM_CLOSE to the app's windows (it must be the process that started
    it: only that window station sees them), like a user closing the stream window. Differences from
    `qt-headless`: the quit path says `exit app afterwards: no` (SIGTERM sets it), the app still
    quits by itself as a CLI stream; and `pair`, whose dialog has no native window in `ssh` mode, is
    ended with a kill once the host is saved (`qt-headless` sends SIGTERM there, also unchecked).
  - **Not covered:** hardware decoding and D3D11VA (the VM has no GPU), HDR, the Vulkan/libplacebo
    renderer (no Vulkan on WARP: it fails cleanly and the SDL renderer is used), gamepads, PyroWave.
  - Artifacts: `qt-{version,pair,list,stream,quit}.{log,result,args}` (+ `.task.cmd` in interactive
    mode) and `qt-windows-session.txt`.
- **Android client** (`tests/android-headless.sh`, image `android.Containerfile`, `android/`): runs
  the app's own add-PC, pairing, deep-link, Game and MediaCodec code.
  - **Prerequisites** (the test SKIPs, naming what is missing): Linux with a usable `/dev/kvm`; an
    Android SDK (`ANDROID_HOME`, else the defaults of `tools/build-android.sh`) with the
    `emulator` package, the x86_64 **Google APIs** system image for API 35
    (`system-images;android-35;google_apis;x86_64`) and platform-tools. The test installs
    nothing: setting up the SDK is the machine owner's job. The SDK is mounted read-only into the
    container, which only adds the shared libraries the emulator links against.
  - **APK:** `E2E_ANDROID_APK`, default `mine/moonlight-android/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk`
    (what `tools/build-android.sh` builds). For a branch: `tools/build-android.sh worktrees/<wt>`
    then `E2E_ANDROID_APK=worktrees/<wt>/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk tools/e2e/run.sh --test android-headless`.
    The checks read the **Debug logging frame-flow heartbeat** (`[debug] heartbeat t=…`, same
    wording as Qt; backlog `e2e-android-hooks`), so an APK without it is a SKIP, not a FAIL.
  - Other knobs: `E2E_ANDROID_IMAGE` (default `android-35;google_apis;x86_64`), `E2E_ANDROID=0`
    (skip; `tools/merge-feature.sh` sets it for non-Android merges).
  - **Emulator:** the emulator runs in a container on the run's network with `--device /dev/kvm`
    (`-no-window -no-audio -gpu swiftshader_indirect`). The guest reaches the host containers
    through the emulator's user-mode NAT, TCP and UDP, with no published ports. The emulator on
    the host machine could not: rootless podman networks are not reachable from the host. The
    AVD (`android/config.ini`, 1280x720 landscape, 4 cores, 4 GB) is created in the container
    and boots cold with `-wipe-data` (25 to 30 s), once per run. The second host's test reuses
    the running emulator, with the app uninstalled and installed again. There is no snapshot:
    a cold boot is quick enough, and a snapshot would tie a cached AVD to one emulator version.
  - **Privacy:** the emulator runs with `-no-metrics -crash-report-mode disabled` (no usage
    statistics, no crash reports to Google). netsim's WiFi packet streamer, web UI and CLI UI and
    UWB are off (`-feature -WiFiPacketStream -feature -NetsimWebUi -feature -NetsimCliUi -feature -Uwb`).
    `netsimd` itself still starts for Bluetooth, inside the container only. The emulator's home
    and the AVD live only in the container, so no consent or metrics files land in the user's
    home and nothing persists between runs.
  - **Driving the UI:** `adb` plus `android/ui.py` (`uiautomator dump`, find a view by resource id
    or text, tap its centre). Settings are written before the first start with `run-as`, since the
    debug APK is debuggable. Animations and the "Viewing full screen" hint are turned off. The PC
    is added by address, because mDNS does not cross the NAT. The decoder is the emulator's
    `c2.goldfish.h264.decoder` (decoded in the emulator process, no GPU), which the app picks
    over Android's software `c2.android.avc.decoder`.
  - Artifacts: `app.log` (app and common-c logcat), `logcat.txt` (everything), `stream.png` and
    `after.png`, `install.log`, plus `ui-*.txt` and a screenshot of the failing step.
  - The emulator stays up (idle) while the other tests run, until the run ends.
  - `AND_GPU=lavapipe` (set by `android-pyrowave`, which sources `android-headless.sh` and sets the
    stream parameters `AND_*`) starts a second emulator container (`…-android-lavapipe`) with
    `-gpu host` on the container's Mesa lavapipe. GLES goes through llvmpipe on an Xvfb screen
    inside the container. The guest then sees an `llvmpipe` Vulkan 1.3 device.
  - CI (`e2e.yml`) builds no APK, so the test SKIPs there.
- **Isolation:** each run has a run id (parallel tests within a run: "Speed" below). The network is `e2e-<id>` and the containers are labelled
  `e2e.run=<id>`; they are removed on exit, even after Ctrl-C. No host ports are published (the
  client container is on the same network), except by `qt-windows` for its own host.
- **Container logs** go to a file per container (`--log-driver k8s-file`; docker: `json-file`), not
  to journald, podman's default here: see "Concurrent runs".
- **Caching:** image tags are `e2e-host-<kind>:<tag>-<cksum of Containerfile+entrypoint>` and
  `e2e-client:<cksum of client files>`. Use `--rebuild` to force a rebuild (it still uses the
  layer cache). Downloads are cached under `build/e2e/pkgs/`.

## Speed: parallel tests and proven-skip (2026-12-03)
**Parallel (`-j N`, `E2E_JOBS`).** Default: cores/4, at most 4 (1 on a 4-vCPU CI runner, which keeps
the nightly run sequential). `-j1` is the old behaviour: one shared, paired host per kind, tests one
after another, output streamed. With `-j2` and more:
- Up to N (host, test) pairs run at once, both hosts mixed. A test that uses the shared host (no
  `# shared-host: no` header) gets **its own freshly started and paired host** instead (about 2-3 s),
  so no two tests ever share a host's session, "current game" or pairing list. Tests that start
  their own hosts (`# shared-host: no`) don't get one.
- `# groups:` limits what may overlap. Tests that name the same group never run at the same time:
  `android` (the run's one emulator, reused by the second host's test as before), `winvm` (the
  Windows VM: the two hosts' `qt-windows` run one after another, so the VM lock is never waited on
  inside the run and the published-port ranges of one run can't collide), `lavapipe` (CPU-heavy
  software Vulkan: `pyrowave-stream`, `qt-pyrowave`, `android-pyrowave`). Group `timing` (tests with
  frame-rate, frame-gap or outage thresholds: `netem-*`, `reconnect*`, `real-use*`,
  `capture-content`) allows `E2E_TIMING_JOBS` (default 2) at once. Group `solo` runs alone, first,
  before the fan-out: `pyrowave-stream`, whose loss checks (about 65 UDP packets per 90 kB frame, no
  FEC) are CPU-sensitive: its "lost packets" were late packets, not lost ones (cause and fix in
  "PyroWave without a GPU" above).
- **Xvfb 26** (Arch, December 2026) reports a 1280x1024 RandR output whatever the screen size unless
  `-crtcs 1@WxH` is given; the hosts then capture outside the screen ("Could not get image reply",
  3 frames in 8 s). The entrypoint passes `-crtcs` when the Xvfb has it (older ones refuse the option).
- Hosts count as ready only when serverinfo answers **and** their X screen is up (`xdpyinfo`, up to
  60 s). The entrypoint waits only 5 s for Xvfb; on a busy machine a host started before its screen
  was up gave "Could not open X11 display" or an empty picture (PyroWave frames of 5 kB).
- Order: longest first, from the durations of earlier runs (`build/e2e/durations.tsv`,
  machine-local; unknown tests count as 60 s).
- Output: `== start <test> @ <host>` when one starts, and its whole log (artifact `test.log`) as one
  block when it ends; the `PASS|FAIL|SKIP` lines at the end are sorted as before. Per-test timeouts
  are unchanged and don't include waiting for a free slot. Images (host, client) and the common-c
  build are made once before the fan-out; the Qt test image is built under a run-wide lock
  (`e2e_lock`), the Android image inside the `android` group.
- Isolation: per-test host containers are named `e2e-<run>-<host>-<test>`; podman's IPAM hands out
  addresses round-robin (a freed address is not reused until the /24 wraps), so a container taken off
  the network by `reconnect*` gets its own address back. The client identity is created once before
  the fan-out. netem changes only the namespace of its own dedicated host.
- Teardown: on exit, Ctrl-C or SIGTERM the run first kills every process it started (test jobs,
  their podman calls), then removes its containers (label `e2e.run=<id>`) and network. Checked with
  SIGTERM mid-run: no container, network or process of the run left.

**Proven-skip (`--skip-proven`, `E2E_SKIP_PROVEN=1`; the merge gate uses it).** Opt-in per test:
only tests with the header `# proven: protocol` (and no `# client:`) are ever recorded or skipped; every
test must declare `# proven: protocol`, `# proven: never` or `# client: <name>` (run.sh refuses to run
otherwise, `tools/tests/portability.sh` checks it), so a new test is never skipped by accident. Such a
test is not run again if it already PASSed with exactly the same inputs; it is reported as
`SKIP  <host>  <test>  (0s) already passed for common-c <sha> (run <id>)`, and merge-feature prints how
many were skipped. The key is a sha256 over: the common-c commit (only for a clean checkout: any local
change or untracked file turns proven-skip off and records nothing) and its submodule commits; every
file under `tools/e2e` plus `tools/lib/common.sh` and `tools/lib/winvm.sh` (so any harness, test, host
pin or Containerfile change); the host and client image ids (a rebuilt image is a new key); the
container engine; and every `E2E_*` variable the caller set except exactly these (client-test and
scheduling knobs): `E2E_ANDROID`, `E2E_ANDROID_APK`, `E2E_ANDROID_IMAGE`, `E2E_QT_BUILD`,
`E2E_QT_WINBUILD`, `E2E_QT_SDL_VIDEODRIVER`, `E2E_WINVM`, `E2E_WINVM_SESSION`, `E2E_WINVM_LOCK_WAIT`,
`E2E_JOBS`, `E2E_TIMING_JOBS`, `E2E_SKIP_PROVEN`, `E2E_FULL`. `--proven-key` prints the inputs. The
record is machine-local (`build/e2e/proven/<key>/<host>--<test>`, never committed). Only a run
**without any FAIL** records its PASSes; SKIPs are never recorded; client tests (`qt-*`, `android-*`)
are never skipped as proven (their binary is not in the key); `smoke-h264` (`# proven: never`) always
runs as the minimal smoke. `E2E_FULL=1` turns it off; runs without the flag (manual runs, the nightly
CI) are unaffected.
**`--client qt|android`** (the merge gate passes the merged client): client tests of the *other*
client are skipped, with that reason (e.g. an Android merge doesn't run `qt-headless` against
whatever Qt build happens to be on the machine; it never contained the Android merge's common-c).

So a Qt merge whose common-c already passed (any earlier merge or run with the same submodule commit)
runs `qt-headless`, `qt-pyrowave`, `qt-windows` and `smoke-h264` only; an Android merge
`android-headless` and `smoke-h264`. A common-c change (new sha) runs everything.

## Concurrent runs (2026-12-18, backlog e2e-concurrent-gates)
Several runs may execute at once (other agents, two merge gates); names, networks, labels, run dirs
and the client identity are per run. Two shared things bit:
- **journald's rate limit** (fixed): with podman's default log driver every container's output goes
  to journald, which rate-limits per systemd unit, and every rootless container of the user counts
  against one unit, `user@<uid>.service`: `RateLimitBurst` (10000) lines per 30 s, scaled up with free
  disk space (22500 kept of a 40000-line burst on 2026-12-18), for all of them together. On
  2026-12-03 two gates ran at once (verbose hosts of `input-roundtrip`, about 3000 lines each per 30 s):
  `journalctl --user` shows 11083 and 10094 lines in the 30 s before two silent gaps of 5-14 s, and
  both gates' `real-use` @ sunshine failed "host saw 4 sessions" because their saved host log
  (`podman logs`) had lost the first sessions (the journal itself has only 229 of the container's
  lines). Reproduced 2026-12-18: one `real-use` @ sunshine run while another container wrote 40000
  lines failed "host saw 4 sessions" 3 of 3 times with journald, passed 3 of 3 with the file log driver.
  Containers now log to their own files (above), so no run can lose another run's logs.
- **CPU** (lock): timing and loss checks assume the run's own scheduling (`solo`, `timing` groups).
  Merge gates therefore take a machine-local lock for their e2e step (Workflow integration).
  Manual runs beside a gate or a build can still be slower; look at the load before blaming a test.

## Writing a test
Add one file, `tools/e2e/tests/<name>.sh`. Tests are discovered automatically, so there is no
registry to edit. Header lines tell run.sh which hosts and tags apply. Define `e2e_test`, which
uses the helpers in `tools/e2e/lib/e2e.sh` (the API is documented at the top of that file):

```bash
# shellcheck shell=bash
# hosts: sunshine vibeshine          # or one of them
# tags: quick                        # "slow" = only with --slow or --test <name>
# desc: one line for --list
# shared-host: no                    # optional: the test starts its own hosts (no E2E_HOST_NAME needed)
# groups: timing                     # optional: see "Speed" (timing, lavapipe, android, winvm)
# proven: protocol                   # required: protocol | never, or instead "# client: <qt|android>"
e2e_test() {
    local f="$E2E_ART/stream.json" rc=0
    e2e_stream "$E2E_HOST_NAME" stream --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds 5 --min-frames 100 || rc=$?
    e2e_expect_int "exit code" "$rc" -eq 0
    e2e_expect_int "frames" "$(e2e_json "$f" 'd["stream"]["frames"]')" -ge 100
    e2e_done                         # exit 1 if any expectation failed
}
```
- **Environment:** `E2E_HOST` (kind), `E2E_HOST_NAME` (a host of that kind, already paired
  with the run's client identity: shared by the kind's tests with `-j1`, the test's own with `-j2+`;
  empty for `# shared-host: no` tests in parallel runs), `E2E_ART` (this test's artifact dir), `E2E_RUN_DIR` and
  `E2E_CLIENT`.
- **Helpers:**
  - `e2e_stream HOST OUT [e2e_client stream opts] [-- e2e-stream opts]`: launch, stream and
    cancel. Writes `$E2E_ART/OUT.json` with `serverinfo`, `launch` and `stream` (all the
    `E2E key=value` fields plus `rc`).
  - `e2e_client HOST <subcmd>`: raw calls (`serverinfo`, `applist`, `pair`, `cancel`, `stream`).
  - `e2e_host_start KIND [NAME] [K=V…]`: start a dedicated host with its own config (for example
    `EXTRA_CONF=$'hevc_mode = 2'` or `RES=1920x1080`), then `e2e_pair`.
  - `e2e_host_stop NAME`.
  - `e2e_host_logs NAME`, which saves to `$E2E_ART/NAME.log`.
  - `e2e_host_bitrate LOG`.
  - `e2e_net_disconnect NAME` and `e2e_net_connect NAME`: take a container off the run's network and
    put it back with the same IP address. Use a dedicated host, not the shared one. The container
    returns with a new MAC address, so the helper makes it contact the client once; without that the
    client's stale ARP entry can stall its next connection for up to 40 s.
  - `e2e_now_ms`, `e2e_frames_at FILE MS` (frame count at the last 1 s tick at or before a wall-clock
    time) and `e2e_wait_for SECONDS CMD…` (poll until CMD succeeds). `e2e_stream … &` can run in the
    background: e2e-stream's lines appear in `$E2E_ART/OUT.stderr` as they are printed.
  - `e2e_host_exec NAME CMD…` and `e2e_host_spawn NAME CMD…` (detached): run a command in a host
    container with `DISPLAY` set to the Xvfb screen.
  - `e2e_pattern_start NAME` and `e2e_pattern_stop NAME`: show and remove the test picture.
  - `e2e_video_check DUMP OUT [--fps N --tolerance N --codec h264]`: check a video dump against
    the test picture. Writes `$E2E_ART/OUT.json`; PNGs go to `$E2E_ART/OUT-png/` on failure.
  - `e2e_json FILE EXPR`: a Python expression over `d`, run in the client container, so the host
    machine needs no Python.
  - `e2e_expect`, `e2e_expect_int`.
  - `e2e_skip REASON` exits with 77, which run.sh reports as SKIP.
- **Options:**
  - Stream options: `--app NAME|ID`, `--width/--height/--fps`, `--resume`, `--no-cancel`,
    `--launch-extra '&clientName=x'`.
  - e2e-stream options: `--formats MASK`, `--bitrate KBPS`, `--seconds N`, `--min-frames N`,
    `--min-audio N`, `--pyrowave-fallback-bitrate KBPS`, `--audio-codecs MASK`,
    `--dump-video FILE`, `--verbose` (common-c log), `--input SPEC` (comma-separated
    `wait:MS`, `key:VK[:MODS]`, `rel:DX:DY`, `abs:X:Y:W:H`, `btn:N`, `scroll:N`, `hscroll:N`,
    `text:S`, `pad:N:BUTTONS`; sent 1 s after connect, 100 ms apart).
- **New client capability:** if you need input, reconnect and so on, extend `e2e-stream.c` with
  a flag. If you change client files, the image tag changes and the image rebuilds by itself.
- **Limits:** each test runs under a 300 s timeout (`E2E_TEST_TIMEOUT`; a `# timeout: <s>` header line
  sets a test's own default, e.g. `qt-windows`, which may reboot the VM). Keep quick tests under
  about 15 s, and tag anything longer `slow`.
- **Before committing:** run shellcheck and `tools/tests/portability.sh` (it covers
  `tools/e2e/`).

## Workflow integration
- **Before merging** protocol, common-c or connection changes (common-c, or a client's
  connection/launch code), run `tools/e2e/run.sh --commonc <the branch's common-c>`.
- `tools/merge-feature.sh …` runs the suite after every green build for common-c/qt/android (default on since 2026-11-30, owner; `E2E=0` skips),
  with `--skip-proven` and, for client merges, `--client qt|android` ("Speed" above; `E2E_FULL=1` runs everything)
  (using that repo's common-c). A failure blocks the push. Android merges run `android-headless`
  on the debug APK that the gate just built from the merged tree (`E2E_ANDROID_APK`). Other merges
  skip it (`E2E_ANDROID=0`), because an APK from another build says nothing about them. Likewise
  `qt-windows` runs only in Qt merges whose native VM build (`tools/build-qt-winvm.sh`, same gate)
  succeeded, on that package; otherwise the gate sets `E2E_WINVM=0` and it SKIPs.
- **One gate's e2e step at a time per machine** (2026-12-18): the step holds a per-user,
  machine-wide lock, whatever checkout or worktree the gate runs from
  (`${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/moonlight-locks-<uid>/e2e-gate`, a symlink naming the holder and
  what it is, in a mode-700 dir that must be ours and not a symlink; `machine_lock`
  in `tools/lib/common.sh`; `WS_LOCK_DIR` overrides the dir). A second gate prints
  `>> waiting for another e2e-gate on this machine: pid N, merge gate <kind> (<branches>)` every minute
  until it is free. A lock whose holder process is gone (killed gate) is taken over (atomically:
  under a second lock, after re-reading the holder); Ctrl-C / SIGTERM of the gate releases it. After
  `E2E_GATE_LOCK_WAIT` seconds (default 3600), or if the lock dir can't be written, the gate warns and
  runs anyway: the lock makes e2e results steadier, it doesn't make a merge correct, so it never blocks
  one. `E2E_GATE_LOCK=0` skips the lock. Manual `run.sh` runs don't take it. Why: within one run the
  scheduler keeps `solo` tests alone and caps the `timing` group, but two gates' runs at once share
  the CPU and undo that (see "Concurrent runs" above). Checked by `tools/tests/multi-devbox.sh`.
- The catch-up workflow's review step runs it when a feature touches common-c or connection code.

## CI (`.github/workflows/e2e.yml`)
The workflow `e2e` in this workspace repo runs `tools/e2e/run.sh` on GitHub's `ubuntu-latest`
runner with the preinstalled rootless podman (5.7, netavark). The hosts need no GPU and no
privileges, so nothing had to change for the hosted runner. It uses no secret and only reads
public repos.

| trigger | what runs |
|---|---|
| nightly (18:17 UTC) | common-c `vibe`, all quick tests, plus a moonlight-qt `vibe` build for `qt-headless` |
| manual (`gh workflow run e2e.yml -f commonc_ref=<ref> -f run_args="--slow" -f qt=true -f qt_ref=<ref>`) | any common-c branch, tag or sha; extra `run.sh` arguments; Qt only when `qt=true` |

- **Bootstrap:** it does not run `tools/bootstrap.sh` (that clones every repo). It fetches only
  `mine/moonlight-common-c` at the ref (depth 1, with the enet and nanors submodules) and, for
  Qt runs, `mine/moonlight-qt` with its submodules. Host packages are downloaded by `run.sh`.
- **Image cache:** the host and client images are saved with `podman save` (4 GB) and kept by
  `actions/cache`. The key is the month plus a hash of `hosts.conf`, the Containerfiles,
  `entrypoint.sh`, `host/` and `client/`. So a change to one of them, or a new month, rebuilds
  from a fresh Arch base. The Qt build image is not cached.
- **Timings** (4-vCPU runner, 2026-11-30): 5 min cold without Qt (images 109 s, tests 76 s);
  10 min with Qt and cached images (Qt image + build 5 min, tests 132 s).
- **On failure** it uploads `build/e2e/runs/` (without the common-c build tree and the throwaway
  client key), the run output and the Qt build log, kept for 14 days. The job summary always
  shows the PASS/FAIL/SKIP lines and the commits tested.
- **Local runs are the main use** (owner, 2026-11-30): `tools/e2e/run.sh` on the devbox before merges, as above. The
  nightly CI run is only a safety net; there is deliberately no trigger from other repos (it would need
  a cross-repo write token).
- Check it with `gh run list -R alantian/moonlight-workspace --workflow e2e.yml`.

## Recommendation / next steps
- **Locally:** run it before merges that touch protocol code (above).
- **CI:** runs nightly (section "CI" above).
- **Risks:**
  - `archlinux:latest` drift can break a fresh image build. The Sunshine package already needed
    `openssl-3`. Cached images are not affected; if this becomes a problem, pin a dated archlinux
    tag.
  - Nightly Vibeshine releases might be pruned. Bump the pin when that happens.
