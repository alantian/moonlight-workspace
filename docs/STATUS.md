# Status (updated 2026-12-27)

All `alantian/*` forks have a pushed `vibe` branch (GitHub default). Every merged feature was
reviewed by an independent agent and builds (`tools/build-qt.sh`, `tools/build-android.sh`, iOS CI,
common-c ctest). Owner-verified on real hardware so far: Qt macOS PyroWave and the Vulkan deadlock
fix. **Most other features have not been run against a live host or on a device yet.**

## Earlier feature snapshots (see Latest release below for current tips)
### moonlight-common-c (`285ee2b1`)
- Nonary/moonlight-common-c merged: PyroWave (local format bits off MPEG-2/H.263+, negotiated only
  with the host's DESCRIBE markers), DualSense haptics/speaker PCM, Steam Controller, capture timing.
- Opt-in AC-3/E-AC-3 audio negotiation; canary hardening (capture-timing tests, FEC fix for
  host-capped `packetsize`, `MOONLIGHT_CAPTURE_TIMING=0`).
- Since `vibe.1`: fresher capture-clock bound (Nonary f0de13c), PyroWave v1 bitstream family accepted,
  shared host-capability test vectors, stock-codec bitrate when PyroWave isn't negotiated, one shared
  DESCRIBE decision used by all clients.

### moonlight-pyrowave (`805795f4`)
- Shared PyroWave client stack used as a submodule by Qt, Android, iOS: codec pinned to upstream
  pyrowave a32b05e (bitstream v1, corpus-gated) + forward-ported patches (incl. Delos 0101 and the
  Metal 0012 hang fix), shared hold-last-frame policy core, tests, Android ndk-build and Xcode glue,
  shared user guide (aligned codec labels).

### moonlight-qt (`f98d5a52` = `v6.2.0-vibe.6`)
- Vibeshine launch params (clientName, VRR request, virtual display/scale, psmap, clientWarning, ArtVersion cache).
- PyroWave (shared stack; Vulkan + native Metal on macOS), UDP link calibration, Hold Last Good Frame,
  packet-loss warning, host resolution cap, stock-codec fallback at the stock bitrate.
- DualSense waveform haptics + speaker PCM (Windows/Linux/macOS; macOS hardware test pending);
  controller rumble intensity + Haptic rumble feel (Delos).
- Host actions: sleep, runtime bitrate, hardware metrics, frame limiter, in-stream Resolution…/Frame
  Rate… (Vibeshine hosts); gamepad in-stream menu (Select+L1+R1+A).
- Remote Monitor / Remote Input tiles; VRR frame pacer and Video Super Resolution (both off by default).
- Auto-reconnect; `moonlight://stream` deep links (mobile rules); aligned setting/overlay labels
  (docs/glossary.md); capability self-test from the shared common-c vectors.
- Debug mode + redacted log export (MAC addresses too), QML self-test, `scripts/install-macos.sh`.

### moonlight-android (`e11ee201` = `v12.2-vibe.4`)
- Same Vibeshine launch params; PyroWave via the shared stack + Moonlight X Vulkan renderer, link
  calibration + wired-link/pace hints, Hold Last Good Frame, packet-loss warning, resolution cap,
  separate PyroWave bitrate, stock-codec fallback; Moonlight X GPU boost (opt-in) + decoder-stall recovery.
- Host actions; in-stream Back menu aligned with iOS/Qt, incl. Resolution…/Frame Rate….
- Qt/iOS host-capability rules (PyroWave detection, sleep, virtual display only when the driver is
  ready, launch warnings) with capability unit tests; aligned labels.
- Auto-reconnect, `moonlight://stream` links, real client uniqueid for non-GFE hosts (upstream-fix).
- Dolby AC-3/E-AC-3 passthrough, Steam Controller 2026, vendor low-latency keys + AAudio (all opt-in);
  HDR-capable display mode on Android 14+; DualSense haptic PCM + speaker audio (USB), rumble de-duplication.
- Remote Monitor / Remote Input tiles; frame limiter + glass-to-glass latency in the stats overlay;
  debug logging + redacted log export.

### moonlight-ios (`7dbd01c4` = `v9.0.2-vibe.5`, iPhone/iPad/Apple TV)
- Vibeshine launch params, host actions (edge-swipe / Play-Pause menu; Resolution…/Frame Rate… hidden
  on host-control sessions), runtime bitrate, auto-reconnect.
- PyroWave via the shared stack (native Metal), separate PyroWave bitrate, stock-codec fallback, Hold
  Last Good Frame, packet-loss warning; controller rumble intensity + Haptic rumble feel;
  `moonlight://stream` links; aligned labels; UIScene lifecycle fix (iOS/tvOS 27 SDK).
- Debug logging + redacted log export (share sheet); pairing PIN / launch secrets no longer logged
  (upstream-fix). See docs/ios-plan.md.

## Latest release

December 18. Qt `v6.2.0-vibe.15` (51085f858), Android `v12.2-vibe.12` (d330e6bff),
iOS `v9.0.2-vibe.17` (dc19be4), common-c `vibe.7` (eb221a2). Shared PyroWave is at b2a3f85.

## In flight / next
- **Dec 27 integration.** Landed on `vibe` after independent review and gates.
  - common-c `0995116` (vibe.8)
  - qt `4ef3cb21d`
  - ios `c5ea748`
- Remaining merges are android. Inspect the remote heads of the in-progress branches,
  which are stacked through `feat/open-last-pc` on each client. Check exact iOS workflow results.
- Local CMake and Android builds use disposable Docker containers on this box. Run timing-sensitive
  stream tests serially here (`E2E_JOBS=1`). See [client parity](PARITY.md#december-27-integration).
- **2026-12-27 — revised catch-up plan.** Baseline before implementation.
  262 official commits outstanding. Dry merge conflicts count paths including submodules.
  Keep the Dec 26 backlog IDs. The [backlog](backlog.md) records sources and acceptance checks.
  1. Merge common-c `b9260364` (12 commits, 1 conflict) first. Review controller touch ordering
     separately before the dependent Steam Controller ports. Prepare `qt-deps-format` in parallel.
  2. Integrate Android `ac389578` (43 commits, 11 conflicts) and Qt `15b25fa0` (157, 31) first
     for the shared H.264 patcher. Run gates serially, taking the ready client first. Check Android
     NDK availability and Qt v27 Windows pins and macOS cache invalidation before builds.
  3. Integrate iOS `adb8372c` (50, 13). Upstream now carries all four reviewed PRs and the v4
     checksum. Retain safe extraction, log privacy and the zero-frame guard. Exercise teardown
     during pairing, launch and decoding. Verify iOS and tvOS CI on the exact merged revision.
  4. For each client use our merged common-c. Verify existing pairs, same-key renewal, changed
     keys, CA trust, custom ports, per-host settings and HTTP restrictions on fork features.
     Test launch and resume against both hosts, including cancellation during display wake.
     Follow with input fixes before optional settings. No protocol extension or codec bump.
     GitHub still returns 404 for bobbe3636. Its Qt review checkpoint remains unchanged.
- **2026-12-18 — bug fixes, Nightjar ideas, harness flakes — released.** Nightjar (RamazanKara) assessed and NOT
  tracked (Rust engine, mostly needs its own Rubylight host, borrowed parts come from forks we already track; see
  docs/forks-moonlight-android.md §10). Merged: 8 bug fixes (iOS controller arrival without battery info, common-c
  audio FEC under reordering, Android false dropped-frame warnings / ABR probe noise / PyroWave bitrate migration,
  blank deep-link host names, Qt Steam Controller menu-close mask, Qt pairing race), 7 Nightjar-inspired items
  (Android decoder-hang fallback, TV compositor keepalive, frontend export; dead zones, network-drop grace,
  fractional V-Sync, extra WoL addresses), harness fixes (pyrowave-stream flake: Xvfb resets + late tails; concurrent
  gates: file logs + machine-wide gate lock), iOS camera/Bluetooth purpose strings (Apple ITMS-90683, bundled SDL3).
  Tags: Qt `v6.2.0-vibe.15`, Android `v12.2-vibe.12`, iOS `v9.0.2-vibe.17` (TestFlight; vibe.16's upload was
  likely rejected for the camera string), common-c `vibe.7`. Big items awaiting owner triage include
  console-library-ui, steamgriddb-artwork, stream-doctor.
- **Catch-up 2026-12-17 — merged and released.** Upstream merged into all forks (common-c 35, Qt 23, Android 16,
  iOS 48 commits incl. upstream's UIScene lifecycle + keychain pairing; iOS minimum now 17 per owner decision
  "follow upstream"). Plus 17 reviewed items via one batch per repo, among them: game-exit quiet end (pinned-HTTPS
  check), controller model on connect (all clients), quit before host sleep (all clients), PyroWave partial grace +
  device keep-warm, input send latency, Dolby HQ audio (Android), metered VPN-over-Wi-Fi, Android surround auto +
  4K TV surface size + battery poll fix, Qt touch edge gestures / reconnect cancel keys / gamepad poll thread / axis
  fold / follow display mode, iOS setup-deps.py SHA-256 pin + symlink checks (upstream-fix/setup-deps-verify).
  Tags: Qt `v6.2.0-vibe.14` (incl. signed DMG), Android `v12.2-vibe.11`, iOS `v9.0.2-vibe.15` (TestFlight + AltStore),
  common-c `vibe.6`. Open: `ios-arrival-battery-else` (upstream bug), `e2e-pyrowave-stream-lost-buffers` (flake,
  also an empty-frame variant), PyroWave wire-value watch item `pyrowave-upstream-wire-values`, big items awaiting
  owner triage. New upstream-ready branches listed in docs/upstreamable.md.
- **Run 2026-12-17 (bookkeeping):** merged since last note: common-c `cc-dolby-audio-quality`, qt `vibeshine-game-exit-disconnect` (android counterpart 507e84a84 on its branch); `pyrowave-pin-check` fix (a missing `--ref` branch in a client is not drift). Pending: `feat/and-metered-vpn-wifi`, `ios-upstream-catchup-1217` review. No CI workflow/signing changes in this step.
- **`ios-upstream-catchup-1217`, 2026-12-17 — implemented, CI green, review pending (not merged).** `feat/ios-upstream-catchup-1217`
  tip `911a8b4` (moonlight-ios): `git merge upstream/master` (0f6c804, 48 commits) with upstream's UIScene, pairing/keypair/
  unique ID through common-c + keychain, video scaling, SDL3 and prebuilt deps; common-c bumped to vibe `190e3df`;
  upstream-fix xcode-toolchain-include / ios-log-secrets / stats-drop-percent merged. CI, IPA, Test, PyroWave green.
  **Minimum OS (owner decision: follow upstream):** our 15.0 pins are gone; Xcode 27.1/27.2 resolve upstream's
  `$(RECOMMENDED_*_DEPLOYMENT_TARGET)` to **17.0** (IPA `MinimumOSVersion` 17.0), so iOS/iPadOS/tvOS 17+ (not 18 as
  d31febf's title says). **CI change:** ipa/test/testflight.yml run `python3 setup-deps.py` (unpinned upstream release
  asset; hardening in backlog `ios-deps-pin-sha256`, due before the next iOS tag). Next: independent review, merge, tag
  `v9.0.2-vibe.15`, check testflight.yml + ipa.yml on the tag.
- **Upstream sync 2026-12-17 (common-c, Qt, Android merged; iOS deferred).** common-c vibe `190e3df` (35 upstream
  commits: crypto-agile pairing/keypair/PIN APIs, LiSetLoggingCallback, servers < 7.1.431 dropped → PTYPE_* control
  stream, PyroWave value reservations, hardening; our Vibeshine PyroWave wire values kept, see backlog
  `pyrowave-upstream-wire-values`), Qt vibe `9a530e1de` (23 commits, pairing through common-c, OpenSSL 3.5 AppImage,
  expat; Windows deps pin now v23 in tools/winbuild/versions.env), Android vibe `e65e2b3f4` (16 commits, pairing through
  common-c, RSA-4096, PiP callbacks, prebuilt deps via Gradle, upstream's own GitHub CI workflow next to ours). Gates:
  common-c ctest + regressions, Qt Linux build + unit tests + Wine Windows build, Android `build` (lint), e2e on both hosts
  (incl. qt-headless/qt-pyrowave/android-headless with the new builds; capture-content @ vibeshine failed once with the
  host not showing the picture, passed on re-run). Not tagged yet. **iOS not merged**: 48 upstream commits, 24 conflicted
  files (own UIScene, pairing via common-c, d31febf) → backlog `ios-upstream-catchup-1217`; iOS stays on common-c
  `2fb11e1` until then. All upstream-fix branches rebased; qt plvk-colorspace-hint-deadlock and ios uiscene dropped
  (fixed upstream).
- **Signed Apple builds — live since 2026-12-15.** All secrets set; first runs green after one fix
  (`ios-testflight-identity-fix`: no conditional CODE_SIGN_IDENTITY on the xcodebuild command line). Tags
  Qt `v6.2.0-vibe.13` (release has the notarized `Moonlight-Vibe-v6.2.0-vibe.13.dmg` next to the unsigned DMG) and
  iOS `v9.0.2-vibe.13` (TestFlight upload of iOS + tvOS as "Moonlight Vibe" + the usual unsigned AltStore IPAs).
  iOS CI moved to the `xcode-27` runner (Xcode 27.2, iOS/tvOS 27.2 SDK; `ios-xcode27-sdk`, vibe `371f98a`, tag
  `v9.0.2-vibe.14` uploaded to TestFlight; owner confirmed build 9.1 installs and works on an iPhone, 2026-12-17) to clear Apple's ITMS-90725; all iOS/tvOS targets pinned to 15.0 (owner decided 2026-12-17 to follow upstream's
  minimum instead; done on `feat/ios-upstream-catchup-1217`, see above). Owner keeps the current App Store Connect key for now. Docs: docs/building.md (iOS),
  docs/macos-signing.md.
- **`qt-macos-notarized-dmg`, 2026-12-09 — implemented + reviewed, not merged.** `feat/qt-macos-notarized-dmg` tip `feb5c3346` (review fixes on top of `65ca28605`) (moonlight-qt): new `.github/workflows/macos-signed.yml` (tags `v*-vibe.*` + dispatch) builds "Moonlight Vibe" (`io.github.alantian.moonlight`), fastlane match developer_id readonly, inside-out hardened-runtime signing, notarize + staple, verify; release.yml attaches `Moonlight-Vibe-<tag>.dmg` next to the unsigned DMG. Linux build OK; macOS signing path only verifiable on GitHub with the secrets. Needs: owner sets `MATCH_PASSWORD`, `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID` on alantian/moonlight-qt, review, merge, then first run `gh workflow run macos-signed.yml -R alantian/moonlight-qt --ref vibe` (dispatch needs the file on the default branch). Details: docs/macos-signing.md.
- **`ios-signed-testflight`, 2026-12-09 — implemented, not merged.** `feat/ios-signed-testflight` tip `ea77eb4` (moonlight-ios): fastlane match (readonly, jerryli27/apl_cred) + `.github/workflows/testflight.yml` (tags `v*-vibe.*` + dispatch) build signed "Moonlight Vibe" (`io.github.alantian.moonlight`, team 654S6DYXS8) for iOS + tvOS and upload to TestFlight (internal); ipa.yml / project file unchanged. Setup: docs/building.md "iOS signed TestFlight builds". Next: review; owner sets secrets `MATCH_PASSWORD`, `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (raw .p8 text) **before the next iOS vibe tag** (a tag build fails red without them); after the merge: `gh workflow run testflight.yml -R alantian/moonlight-ios --ref vibe -f platforms=both -f upload=false`, then `-f upload=true`. Owner decisions: export compliance (upstream's `ITSAppUsesNonExemptEncryption=false` kept), tvOS 120 Hz private API in an App Store-signed build.
- **Adaptive audio buffer, 2026-12-07 — merged on all clients and tagged.** From alantian/moonlight-ios PR #1
  (Aixile; merged, GitHub shows it merged): iOS `3abafea` (always on for iPad, plus our interruption fix),
  Qt `2acc7779b` and Android `db6c387c7` (opt-in "Adaptive audio buffer", default off; both shown to have the same
  drop-after-gap failure before porting). Tags: Qt `v6.2.0-vibe.12`, Android `v12.2-vibe.10`, iOS `v9.0.2-vibe.12`.
  **Owner decisions open:** (1) give iOS the same switch? (2) backlog item to trim the buffer back down after a
  stall (today latency stays ~150-220 ms for the rest of the stream after one stall)? (3) suggest the
  interruption fix to the PR author? Leftover worktrees `worktrees/catchup-1205-{common-c,qt}` (another
  session's unfinished 2026-12-05 catch-up; the Qt one has a conflicted merge) make `devbox.sh handoff` report
  NOT SAFE; left untouched.
- **`ios-ipad-audio-jitter-buffer` (PR alantian/moonlight-ios#1 by Aixile), 2026-12-07:** PR commit `1e4b621a4` + our Adapt follow-ups on `feat/ios-ipad-audio-jitter-buffer` (tip `53ec6452d`: testable `AudioJitterBuffer.h` + XCTests, idiom read on the main thread, interruption-backlog drop, README); CI/IPA/Test/PyroWave green on the tip. Reviewed + simulated; waiting for the coordinator to merge it into vibe (the PR then shows as merged). Open: the latency only grows within a stream (owner triage, see the backlog row).
- **Catch-up batch 2, 2026-12-03 evening — merged and tagged.** The 12 remaining small/medium items of the
  catch-up were implemented and independently reviewed on feat branches, then merged with the new batch gate
  (one gate per client): `host-platform-serverinfo` (CC+Qt+And+iOS), `pyrowave-auto-bitrate-clients`
  (Qt+And+iOS), `pyrowave-skip-empty-detail-bands` (PW), `qt-launch-warnings-until-connected`,
  `qt-gamepad-dropout-grace`, `qt-pointer-region-lock-setting`, `qt-windows-pen-input`,
  `and-middle-click-action-button`, `and-dualsense-hidgeneric`, `and-steam-pad-smoothing`,
  `and-metered-bitrate`, `ios-tvos-120hz`. Vibe heads: Qt `60ccf4a1f`, Android `d6a6636e1`, iOS `0c0bf8a`,
  common-c `2fb11e1`, moonlight-pyrowave `d91d98e`; pin-check RESULT OK. Tags pushed: Qt `v6.2.0-vibe.11`,
  Android `v12.2-vibe.9`, common-c `vibe.5`, iOS `v9.0.2-vibe.11` (CI green on all four heads).
  The Qt batch gate had SKIPPED the Windows VM steps (host-setup lock held); run afterwards on `60ccf4a1f`
  (= `v6.2.0-vibe.11`): native VM build OK, `qt-windows` PASS on both hosts. **Open:** (2) The post-merge review of the two PyroWave merges of batch 1
  found them acceptable; the new canary corpus set still has never run on a real GPU
  (`tools/check-pyrowave.sh` on the Mac / a GPU box). (3) Big items left for owner triage:
  `qt-nonary-unified-pacing`, `qt-mwsr-upscaler`, `and-host-connection-routes`.
- **Gate speed-up landed 2026-12-03** (workspace `b9916c7`, reviewed): `tools/merge-feature.sh --batch`
  (`<branch>[:id][@sha]`, gates once, e2e step retried once, then one-by-one fallback), `tools/e2e/run.sh -j`
  (default 4 here; `E2E_JOBS=1` = sequential), `--skip-proven` (machine-local cache; `E2E_FULL=1` runs all),
  host readiness wait. Measured: default suite 285 s -> ~100-110 s. Not measured: warm-cache Qt/Android merge
  timings, parallel `--slow`. Do not run two merge gates at the same time on one box: on 2026-12-03 `real-use`
  @ sunshine failed in both concurrent gates in the same minute (backlog `e2e-concurrent-gates`).
- **Catch-up run 2026-12-03 (moonlight-catchup workflow) — summary.** Synced all refs and triaged
  (Vibeshine canary reviewed to 63f1fcbd2; fork last-reviewed shas updated; new refs linckosz and bobbe3636
  (Qt), lajoerkk (tvOS 120 Hz); 18 new backlog rows). Landed on `vibe`, each independently reviewed and merged
  through `tools/merge-feature.sh` with gates green: `cc-enet-input-throttle` (common-c `1b495c2`, also
  `upstream-fix/enet-input-throttle`), `pyrowave-vibeshine-canary-pin` (moonlight-pyrowave `4d52671`),
  `pyrowave-wire-budget-bitrate` (moonlight-pyrowave `b2c87a0`); details in the three entries below.
  Vibe heads now: Qt `d2b7091d1`, Android `7f2d9ed9c`, iOS `7ac2ed8`, common-c `1b495c2`, moonlight-pyrowave
  `b2c87a0`; `tools/pyrowave-pin-check.sh` RESULT OK. CI at bookkeeping time: Qt, iOS, common-c green; Android
  Build on `7f2d9ed9c` still running. **Not tagged yet** — next tags once Android CI is green: Qt
  `v6.2.0-vibe.11`, Android `v12.2-vibe.9`, iOS `v9.0.2-vibe.11`, common-c `vibe.5`. No claims in progress.
  Next todo in order: `pyrowave-auto-bitrate-clients` (Qt+And+iOS, client half of the wire-budget model),
  `and-steam-pad-smoothing`, `ios-tvos-120hz`, `pyrowave-skip-empty-detail-bands`,
  `qt-launch-warnings-until-connected`; the rest is in docs/backlog.md.
- **`pyrowave-wire-budget-bitrate` merged 2026-12-03:** moonlight-pyrowave vibe `b2c87a0` (shared core follows Vibeshine canary 32a76865b / Nonary/moonlight-qt@8a33aefd: the PyroWave bitrate is the total wire budget; `pyroWaveRecommendedImageKbps()`, `packetLayout()`, `wireKbps()`, `defaultWireKbps()`; `pyroWaveRecommendedKbps()` kept as an alias; CHANGELOG conflict with the canary-pin section resolved by keeping both). Submodule bumped in Qt `d2b7091d1`, Android `7f2d9ed9c`, iOS `7ac2ed8`; gates green (check-pyrowave incl. 27 policy tests, v1 corpus SKIPPED on this GPU-less box — no codec change; Qt Linux + Wine + VM builds and e2e incl. qt-windows; Android build/lint/connectedCheck + e2e; iOS CI/IPA/Test), `tools/pyrowave-pin-check.sh` RESULT OK. Nothing for the user to do and no default changes yet (no adds-doc/README entry): Qt calibration only gets slightly more conservative. **Next:** `pyrowave-auto-bitrate-clients` (todo) makes the clients use `defaultWireKbps()`. **e2e flakiness seen during the Android gate** (3 failed runs before the green one, each a different test, none touching code this bump changes; `android-headless` alone passed 2/2 in between): `pyrowave-stream` 29 lost buffers under load (load avg ~9), `android-headless` @ vibeshine ANR "no focused window" in DeepLinkActivity, then `android-headless` add-PC poll returning no address on both hosts. Worth a look if it recurs.
- **`pyrowave-vibeshine-canary-pin` merged 2026-12-03:** moonlight-pyrowave vibe `4d52671` (second frozen v1 corpus set `v1-a32b05e0-vibeshine` from the Vibeshine canary host encoder, host pin per branch in `codec/VENDOR.txt`; pin check also reads `origin/canary`). Submodule bumped in Qt `4fb5cad46`, Android `905fa7ddd`, iOS `bb39487` (docs/tests only for clients: codec/src unchanged, no wire change); gates green, `tools/pyrowave-pin-check.sh` RESULT OK. **Open:** the set was encoded on lavapipe and the corpus gate was SKIPPED on this GPU-less devbox — run `tools/check-pyrowave.sh` once on a real GPU / the Mac (fragment/Metal tolerances of the new set are unmeasured; regenerate with `gen-corpus.sh` there if one fails).
- **`cc-enet-input-throttle` merged 2026-12-03:** common-c vibe `1b495c2` (ENet packet throttle kept open so unreliable touch/pen/controller motion packets are not dropped at the sender on jittery links; from jlobue10/moonlight-common-c@bad7f99; `upstream-fix/enet-input-throttle` 63cc433 in docs/upstreamable.md). Submodule bumped in all clients: Qt vibe `d408376a6`, Android vibe `16543f532`, iOS vibe `77b9d98` (gates green: build + unit tests, Windows Wine + VM builds, e2e on Sunshine + Vibeshine incl. qt-windows; iOS CI/IPA/Test). Not tagged yet. Nothing for the user to do (no adds-doc section). Next in line: `and-steam-pad-smoothing` (todo).
- **Windows VM (2026-12-03):** `tools/build-qt-winvm.sh` (native MSVC build on the owner's CI Windows VM with CI's steps) and e2e `qt-windows` (the real Windows app vs both hosts) are in the workspace and in the qt merge gate (`WINVM=0` opts out; SKIP without `WINVM_SSH` in `.env.local`). qt-windows: 14/14 runs passed, after the review fixes (7dd3909) 5/5 more incl. a self-healing reboot. **`qt-build-arch-buildtools`** merged into qt vibe 985b21e33 (2026-12-03; `upstream-fix/build-arch-buildtools` 069bc49eb + 498b9c0c4, listed in docs/upstreamable.md): build scripts find Build Tools-only installs that have the C++ tools. That merge was the first full gate run with the VM: Wine build OK, VM build OK (197 s), e2e all PASS incl. `qt-windows`. Not yet exercised: restart after a VM reboot mid-build, the other-user-Active reboot guard.
- **Released 2026-12-02 14:00 JST:** Qt `v6.2.0-vibe.10` (`222c83f40`), Android `v12.2-vibe.8` (`4b5d2c70a`), iOS
  `v9.0.2-vibe.10` (`75d127e`; `vibe.9` carried the tvOS launch-deadlock fix), common-c `vibe.4` (`1489f2a`, RTP reorder
  tolerance). CI green on each. Testing now: local e2e incl. real Qt + Android apps, software PyroWave, netem;
  Qt unit suite in gate + CI; iOS unit + UI tests in CI; Windows build under Wine in the Qt gate.

- **`commonc-reorder-tolerance` + `commonc-reorder-followup`**: both merged into common-c vibe (004fd4f, then 1489f2a: encrypted-video OOS detection, exact 50 ms deferral timeout, tests). With `commonc-bump-reorder2` (2026-12-02) all three clients pin 1489f2a: qt vibe 222c83f40, android vibe 4b5d2c70a, ios vibe 75d127e (gates green: build + unit tests, Windows MSVC build, e2e incl. qt-headless / android-headless, iOS CI IPA + Test; one e2e flake on the first Android gate run: pyrowave-stream 49 lost buffers under emulator load, 3/3 clean single-test reruns). Owner may still prefer the 25 ms deferral over 50 ms.
- **`qt-unit-tests`, `qt-unit-tests-followup`, `ios-xctest`**: all merged into `vibe` (2026-12-02; released in Qt `v6.2.0-vibe.10` / iOS `v9.0.2-vibe.9`+). Qt unit suite runs in the gate + CI; iOS unit + UI tests run in CI.
- **Catch-up run 2026-11-30 (moonlight-catchup workflow), landed on `vibe`** — each independently
  reviewed, merged via `tools/merge-feature.sh` with gates green:
  - `qt-ull-vrr-followup` (Qt `917f131c`): Nonary fixes — custom FPS kept with Ultra Low Latency,
    qualified Metal low-latency presentation restored, VRR/presentation hunks of 8e6638d7.
  - `rtsp-503-launch-error` (Qt `da2c29f1`, Android `e35228ea`, iOS `13605de`): RTSP 503 during
    launch shows a clear "host could not start the stream" message on all three clients.
  - `and-dualsense-voicecoil-rumble` (Android `ec364b80`, Delos): with Rumble feel = Haptic and a
    wired DualSense, ordinary rumble is synthesized on the voice coils.
  - `and-joycon-pair-rumble` (Android `e803b3bf`, Delos): Joy-Con pairs get the stronger motor on
    both halves; bug also upstream → `upstream-fix/joycon-combined-rumble` (docs/upstreamable.md).
  - Also listed as upstreamable: qt `BandwidthTracker::GetAverageMbps()` under-reports (bandwidth-average).
  - Vibe heads now: Qt `da2c29f12`, Android `e803b3bfe`, iOS `13605de32`; CI green on Qt/iOS,
    Android build on `e803b3bf` was still running at bookkeeping time. These merges are **not tagged
    yet** (last tags Qt `v6.2.0-vibe.8`, Android `v12.2-vibe.6`, iOS `v9.0.2-vibe.7`): next tags are
    Qt `vibe.9`, Android `vibe.7`, iOS `vibe.8` once CI is green.
  - New todo rows from triage: `and-fps-refresh-mismatch-hint` (MoreOrLess), `qt-dualsense-voicecoil-rumble`
    (parity). `per-app-stream-settings` stays parked for owner triage (too big). No claims in progress.
- **State at 2026-12-01 01:20 JST** (catch-up round + leftovers done; nothing in progress):
  - Released: Qt **`v6.2.0-vibe.9`** (`a172f7ac0`), Android **`v12.2-vibe.7`** (`4f959369d`), iOS **`v9.0.2-vibe.8`**
    (`af8e97d`), common-c **`vibe.3`** (`b03a617`); CI green on each.
  - This round: upstream merged everywhere; Nonary ULL VRR update; RTSP 503 launch error (all clients); Delos
    DualSense voice-coil rumble + Joy-Con pair rumble (And); MoreOrLess FPS/refresh hint (And) and gamepad-UI-nav
    toggle (Qt); Qt Steam Controller parity; deep-link PC names with spaces/non-ASCII (all, security-reviewed);
    iOS bitrate keep-off-notch + tvOS flip refine. Merge gate now runs local e2e on every merge.
  - Waiting for owner triage (big): `per-app-stream-settings` (Delos), `qt-stream-process-split` (MoreOrLess).
  - Small todo left: `qt-steam-controller-menu-close-mask`, `and-deeplink-blank-host`, `qt-fps-refresh-mismatch-hint`,
    plus the older iOS/PyroWave/e2e rows in docs/backlog.md.
  - Next after that: e2e follow-up tests (capture-content, qt-headless, input-roundtrip, reconnect,
    real-use scenarios — backlog `e2e-*`), one agent each, on the harness in tools/e2e/ (docs/E2E.md).
- Top todo otherwise: `pyrowave-metal-backend` (Mac devbox), `ios-pyrowave-deadline`; full list docs/backlog.md.

## Needs the owner
1. **Hardware tests:** macOS DualSense haptics + speaker with a real DualSense, over USB and Bluetooth
   (checklist: `mine/moonlight-qt` `tests/haptics/README.md`, macOS section); Android DualSense
   speaker audio over USB; Android DualSense voice-coil rumble (Rumble feel = Haptic, USB) and
   Joy-Con pair rumble (separate halves and joycond-merged).
2. **Live-host tests** against Vibeshine: Android PyroWave calibration, auto-reconnect, deep links;
   the Qt in-stream menu with a gamepad; in-stream resolution/FPS change (Qt, Android, iOS). Still
   untested too: Qt Linux Vulkan PyroWave, virtual display, Android Dolby passthrough, capture timing
   on canary hosts.
3. **Upstream-fix branches ready to submit** (docs/upstreamable.md; agents never open PRs; all now
   merged into `vibe`): qt `upstream-fix/plvk-colorspace-hint-deadlock` (owner-verified), qt
   `upstream-fix/vt-metal-displaylink`, android `upstream-fix/true-uid`, android
   `upstream-fix/shortcut-trampoline-browsable`, android `upstream-fix/joycon-combined-rumble`,
   qt bandwidth-average (see docs/upstreamable.md), pyrowave patches 0002/0003 + Metal 0012 (all but the
   plvk one after your own verification). Not to submit: ios `upstream-fix/uiscene` (already upstream
   PRs #729/#719); qt pacer watchdog is parked.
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
6. Mac signing: Apple Developer ID ($99/yr; removes prompts, keeps permissions across updates) — optional.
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
Agents run `tools/devbox.sh status` at session start and `tools/devbox.sh handoff` before stopping (AGENTS.md, "Devbox continuity"), so any devbox can pick up from here.
See docs/WORKFLOW.md — run the `moonlight-catchup` workflow for routine catch-up, or with
`request "…"` for new functionality. docs/backlog.md is the source of truth.
