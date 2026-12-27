# Building moonlight-qt, moonlight-android and moonlight-ios

One-command build+verify scripts. Each exits nonzero on failure and prints a
summary block ending in `RESULT : OK|FAILED` plus the artifact path.

| Command | Default checkout | Output |
|---|---|---|
| `tools/build-qt.sh [path] [-- qmake args]` | `mine/moonlight-qt` | Linux: `build/qt-<basename>/app/moonlight`; macOS: `build/qt-<basename>/app/Moonlight.app` |
| `tools/build-android.sh [path] [gradle tasks…]` | `mine/moonlight-android` | `<path>/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk` |
| `tools/build-qt-windows.sh [path] [-- qmake args]` (Linux + podman, optional) | `mine/moonlight-qt` | `build/qt-win-<basename>/app/release/Moonlight.exe` |
| `tools/build-qt-winvm.sh [path]` (a Windows VM over ssh, optional) | `mine/moonlight-qt` | `build/qt-winvm-<basename>/MoonlightPortable-x64.zip` |
| `tools/build-ios.sh [path] [ios\|tvos\|all]` (macOS + full Xcode) | `mine/moonlight-ios` | `build/ios-<basename>/Moonlight-iOS.ipa`, `Moonlight-tvOS.ipa` (unsigned) |

All accept a plain clone or a `git worktree` checkout. Missing submodules get
initialized automatically with `git submodule update --init --recursive`.

New host setup: [SETUP.md](SETUP.md). `BUILD_MODE` selects how Qt is built: `container`
(default on Linux) or `native` (default on macOS; also usable on Linux with system Qt 6 +
pkg-config deps). Both write `<build dir>/.build-mode` so `tools/qml-selftest.sh` runs the
self-test the same way.

## moonlight-qt (macOS, native)

Mirrors the fork's CI (`.github/workflows/build-win-mac.yml` + `scripts/generate-dmg.sh`):
- Qt: the version from the workflow's macOS matrix entry (6.11.3 as of 2026-11), installed with
  aqtinstall (same pinned source as CI) into `tools/qt/<ver>/macos` (gitignored; venv in
  `tools/qt/.venv`). `QT_DIR=<prefix with bin/qmake>` uses an existing Qt instead (e.g.
  `$(brew --prefix qt)`), `QT_VERSION=` overrides the version.
- Deps: `python3 setup-deps.py` (prebuilt FFmpeg/SDL2/openssl/opus/MoltenVK… into
  `<checkout>/libs/mac`), re-run only when its `TAG` changes (stamp `libs/mac/.workspace-deps-tag`).
- `qmake <src>/moonlight-qt.pro CONFIG+=release QMAKE_APPLE_DEVICE_ARCHS=<host arch>` then
  `make -j<ncpu> release`. `UNIVERSAL=1` → `"x86_64 arm64"` like CI. No LTO/dmg/signing (CI-only).
- `DEPLOY=1` runs `macdeployqt … -qmldir=app/gui -appstore-compliant`. Without it the bundle
  links Qt from `tools/qt` via rpath — fine for local runs.
- QML self-test runs the bundle's binary directly (offscreen, throwaway `HOME`).
- Needs Xcode command line tools (full Xcode recommended) and python3; `tools/doctor.sh` checks.

## moonlight-qt (Linux, Qt 6, containerized)

The build runs in a rootless podman (or docker) container, independent of the host's Qt:
`tools/containers/qt-linux/Containerfile` (Arch Linux: Qt 6 base/declarative/svg/wayland,
FFmpeg, ffnvcodec, SDL2 (sdl2-compat) + SDL2_ttf, libplacebo, Vulkan headers/loader,
glslang/shaderc/SPIRV-Tools (ready for PyroWave), libva, libvdpau, libdrm, opus,
openssl, mesa/EGL/GL, wayland, X11, pulse/alsa). Image tag: `localhost/moonlight-qt-build:latest` (~3.5 GB).

- The image is built on first use; `REBUILD_IMAGE=1` forces a fresh `--pull --no-cache` rebuild
  (Arch is rolling, so a rebuild can change Qt/FFmpeg versions).
- The source is mounted **read-only** at its host path; the build dir is mounted at its
  host path (`build/qt-<basename-of-checkout>`, out-of-tree). For worktrees the
  repo's git common dir is also mounted read-only.
- Runs `qmake6 <src>/moonlight-qt.pro CONFIG+=release` then `make -j<ncpu>`. Log: `build/qt-<name>/build.log`.
  Enabled features (qmake `Project MESSAGE:` lines) are listed in the summary; on upstream master
  that is FFmpeg, VAAPI (X11/Wayland/DRM), VDPAU, DRM + master hooks, EGL, libplacebo Vulkan, Wayland.
  CUDA is opt-in upstream: pass `-- CONFIG+=enable-cuda`.
- Env: `JOBS`, `CONFIG_NAME=debug`, `CLEAN=1`, `BUILD_DIR=…`, `CONTAINER_ENGINE=docker`.
- Builds are incremental (build dir is kept). Use `CLEAN=1` after switching branches if anything looks stale.
- After a successful build, `tools/qml-selftest.sh <build dir>` runs the binary in the container with
  `MOONLIGHT_QML_SELFTEST=1 QT_QPA_PLATFORM=offscreen` (compiles every `qrc:/gui/*.qml`, instantiates
  SettingsView standalone and inside main.qml; no network) and the shared capability vectors
  (`CapabilitySelfTest`, `docs/capability-spec.md`). `RESULT : OK` requires it to pass
  (`qmltest:` line in the summary). `SKIP_QML_SELFTEST=1` skips it; checkouts without the self-test
  (pre `feat/qt-debug-mode`) are skipped automatically. Output: `build/qt-<name>/qml-selftest.{txt,log}`.
  QML errors are runtime-only, so this is what catches a page that silently fails to load.
- Then the **unit tests** (checkouts with `tests/tests.pro`): the headless Qt Test + Qt Quick Test
  suite is built with the same toolchain into `build/qt-<name>/tests` (incremental) and run with
  `QT_QPA_PLATFORM=offscreen make -k check` — in the container, or natively with the same qmake
  on macOS / `BUILD_MODE=native`. Summary line `unittests: PASSED (<checks> checks, <n> suites:
  <suite> <checks>, …)` (checks = `PASS` lines: one per Qt Test function / data row, one per
  check of the plain suites); a failing or unbuildable test prints `unittests: FAILED` with the
  failing assertions and makes `RESULT : FAILED (unit tests)`, so the merge gate blocks.
  `SKIP_UNITTESTS=1` skips it; checkouts without the suite are skipped automatically, and so are
  macOS builds with `disable-prebuilts` (the tests link OpenSSL from `libs/mac`). Building + running
  is limited to `UNITTEST_TIMEOUT` seconds (default 600): a hang prints `unittests: TIMED OUT` and fails
  the gate; after any failure the tests' build dir is wiped so the next run starts clean. Log:
  `build/qt-<name>/tests/unittests.log`. The fork's CI job `unit-tests` (`.github/workflows/build.yml`)
  runs the same `make -k check` on ubuntu-latest's Qt 6 under ASan/UBSan.
  Suites (`tests/<suite>/`): `capability` (shared capability vectors via CapabilitySelfTest),
  `deeplink`, `steamcontroller`, `qml` (Qt Quick Test of `app/gui/*.js` helpers, e.g.
  `BitrateNotches.js`: notch tables, nearest/jump/step, codec-switch bitrate rule),
  `streamingpreferences` (reload/save migrations on a temporary QSettings), `vrrratepolicy`.
  Add a suite: new `tests/<name>/<name>.pro` with `CONFIG += testcase` (`qmltestcase` for QML;
  a `tst_*.qml` in `tests/qml` needs no `.pro` change) and list it in `tests/tests.pro`. Keep tests
  headless (no network, no GPU, no real settings: point QSettings at a temporary dir).

## Windows build under Wine (local, optional)

`tools/build-qt-windows.sh [path] [-- qmake args]` compiles moonlight-qt for **Windows x64**
on a Linux x86_64 host with the real MSVC toolchain running under Wine, entirely inside a
local rootless podman image (`tools/winbuild/Containerfile`); prints `RESULT : SKIP` without
podman. Output: `build/qt-win-<basename>/app/release/Moonlight.exe` (compile + link check
only: no windeployqt / MSI / portable zip).

**Merge gate (qt, default on):** `tools/merge-feature.sh qt …` runs it on the merged
`mine/moonlight-qt` after the green Linux build and before E2E, with the persistent build dir
`build/qt-win-moonlight-qt` (successive merges are incremental, ~10 s–2 min). `RESULT : FAILED`
blocks the push; `RESULT : SKIP (<why>)` — no podman, not Linux x86_64, or the checkout's CI Qt
version / `setup-deps.ps1` tag no longer matching `tools/winbuild/versions.env` (then update the
pins + hash there) — is printed and does not block. `WIN=0` opts out (say why in the report); off
when `MERGE_BUILD_CMD` is set unless `WIN=1`. The first run on a devbox also builds the image.

**Licence:** building the image downloads Microsoft Visual Studio Build Tools and the Windows
SDK (msvc-wine's `vsdownload.py --accept-license`), so using this tool means accepting
Microsoft's Build Tools licence. The image is local only and must never be pushed to a
registry (the toolchain isn't redistributable).

- **Pinned, official sources only, every download verified** (`tools/winbuild/versions.env`,
  `aqt-requirements.txt`): base `docker.io/library/ubuntu:24.04` by digest; Wine 9.0 from
  Ubuntu's signed apt repo; `github.com/mstorsjo/msvc-wine` at a reviewed commit, whose
  `vsdownload.py` fetches MSVC 14.44 (VS 17.14) + Windows SDK 10.0.26100 from Microsoft's VS
  channel manifest (SHA-256 checked per payload); Qt (same version as the fork's Windows CI,
  `win64_msvc2022_64`) from download.qt.io via aqtinstall (archives SHA-256 checked) —
  aqtinstall itself from `github.com/miurahr/aqtinstall` at the commit the fork's CI pins,
  because PyPI's latest (3.3.0) can't install Qt 6.12; its dependencies from PyPI with
  `--require-hashes`; jom from download.qt.io (SHA-256 pinned); the
  `moonlight-stream/moonlight-qt-deps` `Windows-x64.zip` from the asset map in `setup-deps.ps1`. The tool also
  accepts older checkouts with a single `$Tag`. It checks the Qt version, release tag and, when
  supplied, the x64 digest against `versions.env`. A mismatch skips the Wine build.
- **Built once, reused**: the tag is a hash of the Containerfile + `versions.env` +
  `aqt-requirements.txt`; an existing tag is used as-is (no `podman build`), superseded tags are
  removed after a rebuild. Layers go Wine → MSVC/SDK → Qt → jom → deps → fixups, so a Qt/deps
  bump doesn't re-download MSVC. `REBUILD_IMAGE=1` forces a `--no-cache` rebuild.
- **Incremental**: the build dir is persistent per checkout + config + image (wiped only when one
  of those changes, or with `CLEAN=1`). `Moonlight.exe` is deleted before each build, so
  `RESULT : OK` means qmake + jom exited 0 *and* this run linked the exe.
- Mirrors `scripts/build-arch.bat`'s configure/compile steps: `qmake.exe` + `jom.exe release`
  with the msvc-wine x64 environment. The prebuilt deps are copied from the image into a tmpfs
  over `<checkout>/libs/windows` (the checkout stays read-only). LTCG (CI's `/GL` + `/LTCG`)
  is off by default; `LTCG=1` enables it. Env: `JOBS`, `CONFIG_NAME=debug`, `CLEAN=1`, `BUILD_DIR`.
- PyroWave's Windows subproject (Granite/Vulkan, `wsi_dxgi`) builds and links as-is.
- Wine quirks worked around (no source changes): Qt 6's `Qt6Core.dll` imports Windows' system
  `icuuc.dll`, which Wine lacks — a 20-function stub (`tools/winbuild/icuuc-stub.c`, built with
  the image's MSVC, only in the image's Wine prefix) answers "no converters"; Qt's tools need the
  MSVC 14.4x C++ runtime (copied next to them, `msvcp140*=n,b`); qmake's `system()` reports
  success for failing commands under Wine, so all `qtCompileTest()`s would "pass" (selecting the
  Steam Link build) — they are pre-marked done/negative (`CONFIG+=done_config_<test>`), which is
  what Windows CI gets; jom skips MSVC batch-mode inference rules under Wine, so qmake gets
  `CONFIG+=no_batch` (one rule per source).
- Timings (32 cores, 2026-12-01): first image build ~3–11 min (182 s with a fast Ubuntu mirror;
  the Ubuntu apt layer alone took 8 min once), image 7.7 GB; cold compile with an existing image
  130 s; warm rebuild with one `.cpp` changed 9 s; no-change rebuild (relink only) 3 s.

## Windows x64 natively on a Windows VM (optional)

`tools/build-qt-winvm.sh [path]` builds moonlight-qt on a real Windows machine over ssh, with the
fork's own CI steps (`.github/workflows/build-win-mac.yml`): `powershell ./setup-deps.ps1`, then
`scripts\build-arch.bat Release x64` with Qt's `bin` on `PATH`. That includes what the Wine build
skips: LTCG, `windeployqt`, the WiX MSI and the portable zip. The zip comes back as
`build/qt-winvm-<basename>/MoonlightPortable-x64.zip` and is what the e2e test `qt-windows` runs
(docs/E2E.md).

**Configuration (machine-local, never committed):** `WINVM_SSH=<ssh target>` in the environment or
as a line in `<workspace>/.env.local` (git-ignored). A variable set in the environment wins even
when empty, so `WINVM_SSH=` (or `WINVM=0`) turns the VM off for one command although `.env.local`
names it; empty/unset everywhere = `RESULT : SKIP`. Every setting below is read the same way.
Optional: `WINVM_BUSY_FILE=<path on this machine>`: a file another tool (e.g. host-setup tooling)
holds while it changes the VM; a per-devbox path. While it exists and is younger than 2 h
(`WINVM_BUSY_MAX_AGE`), the VM tools SKIP and never reboot the VM. `WINVM_REBOOT=0`: the e2e test
never reboots the VM. `WINVM_CLIENT_ADDR`: the address the VM must use to reach this machine, when
ssh goes through a jump host or NAT (default: the client address of the VM's ssh session). All settings and
helpers: `tools/lib/winvm.sh`. `tools/doctor.sh` reports whether the VM answers, its Qt versions,
Build Tools and the desktop session.

**What the VM must provide** (set up by the owner's host tooling, not by these tools): OpenSSH
server with key auth for a user whose default ssh shell is Windows PowerShell; Visual Studio 2022
Build Tools with MSVC x64 and a Windows SDK, plus the VC redistributable files (`VC\Redist`); Qt
`<ver>\msvc2022_64` in `C:\Qt`, where `<ver>` is the Windows `qt_version` of the checkout's
`build-win-mac.yml` (the tool checks it and SKIPs naming what is missing); 7-Zip; Windows' own
`curl.exe` and `tar.exe`; outbound internet (the deps zip from `moonlight-qt-deps`, jom, the WiX
SDK from NuGet); `C:\ci` writable and excluded from Defender. For the e2e test, an auto-logon
console session of that user (see docs/E2E.md). The tools install nothing on the VM and change no
settings, except per-run scheduled tasks `moonlight-e2e-*` of the e2e test and, when allowed, a reboot.

**On the VM** everything stays under `C:\ci`:
- `C:\ci\mlq-<kind>-<id>`: one job dir per run (source, `TEMP`/`TMP`, build tree), removed at the end
  (`KEEP_JOB=1` keeps a build's for debugging).
- `C:\ci\cache\`: persistent downloads: `jom_1_1_7` (sha256-checked) and `nuget` (`NUGET_PACKAGES`:
  the WiX SDK the MSI step restores). Safe to delete; the next run fetches them again.
- `C:\ci\mlq.lock`: one job at a time on the VM (several devboxes or agents may share it). It holds
  a token, the VM's boot time and the job kind; the holder refreshes it every 60 s from a background
  loop that stops as soon as the holder's shell is gone (also after `kill -9`). It is stale when the
  refresh is older than 10 min (`WINVM_LOCK_STALE`), or when it was taken in an earlier boot of the
  VM and neither the refresh nor the VM's uptime is younger than 180 s (`WINVM_LOCK_REBOOT_GRACE`; a
  holder that rebooted the VM itself re-stamps it on its first contact, its refresh touches it
  within 60 s). A stale lock is broken under a second mutex `C:\ci\mlq.lock.break`: the breaker
  re-reads the owner there and renames + deletes the lock only if it is still the stale one, so two
  waiters that judged it stale at the same time can't both take it (tested: 3 rounds with the
  window widened by `WINVM_LOCK_TEST_DELAY`; the loser logs "the lock changed hands meanwhile").
  Whoever takes the lock removes leftover job dirs, Moonlight processes started from them and
  `moonlight-e2e-*` tasks: with the lock held nothing can use them. A busy VM is waited for
  (`WINVM_LOCK_WAIT`, default 1 h for builds), then SKIP; a lock script that fails while the VM
  answers is a FAILED, not a SKIP.

**How the build matches CI:** the checkout's tracked files (with submodules, at their checked-out
commits; uncommitted edits to tracked files included; untracked files and `.git` not) are shipped
as a tarball, so the debug log's commit field (`git rev-parse` at qmake time) is empty for these
builds. `build-arch.bat` and `setup-deps.ps1` run unchanged; the tool only prepares the environment:
- `vcvars64.bat` and `VC_REDIST_DLL_PATH` are set before `build-arch.bat`, because its `vswhere`
  calls lack `-products *` and so find only full Visual Studio installs, not Build Tools (then it
  silently skips `vcvarsall` and the redistributable copy). That is an upstream script limitation,
  fixed on `upstream-fix/build-arch-buildtools` (`-products * -requires
  Microsoft.VisualStudio.Component.VC.Tools.x86.x64`); `WINVM_VCVARS=0` skips the workaround to
  check such a checkout.
- jom 1.1.7 from download.qt.io on `PATH`. CI gets jom from Qt Creator. jom 1.1.5 (the Wine image's
  `versions.env`) skips MSVC batch-mode inference rules natively too: it links without compiling and
  fails with LNK1181. So the Wine image's `CONFIG+=no_batch` is a jom 1.1.5 problem, not a Wine one.
- No `CI_VERSION`: the version comes from `app/version.txt`, and the portable zip has an active
  `portable.dat` (settings next to the exe), which the e2e test relies on.
- `TEMP`/`TMP` point into the job dir, so nothing is written outside `C:\ci`.

`RESULT : OK` only if both steps exited 0 and this run produced the zip. The old zip is deleted
first, so a SKIP or FAILED run never leaves a stale package for the e2e test. A lost connection makes
the tool wait for the VM (up to `WINVM_REBOOT_WAIT`, 900 s); if the VM rebooted meanwhile (new boot
time, e.g. an unattended Windows Update) it starts over once, otherwise the run fails: re-run it.

**Merge gate (qt, default on, 2026-12-03):** `tools/merge-feature.sh qt …` runs it after the Wine
build on the merged `mine/moonlight-qt`; the E2E step's `qt-windows` test then runs that package on
the VM. FAILED blocks the push; SKIP (no `WINVM_SSH`, VM unreachable, busy or missing Qt/Build
Tools) does not, and `qt-windows` SKIPs too. `WINVM=0` opts out of both (say why). Off when
`MERGE_BUILD_CMD` is set unless `WINVM=1`. Why in the gate: it is the only check that runs the
deployed Windows app (the Wine build doesn't link-test `windeployqt` output or run anything), and it
costs about 3.5 min for the build plus about 4.5 min for `qt-windows` on both hosts, next to a gate
that already takes several minutes. Without a configured VM it costs nothing.

Timings (VM: 8 vCPU, 16 GB, 2026-12-03, `vibe` 222c83f40): shipping the source (5.6 MB) about 10 s;
`setup-deps.ps1` (both deps zips, about 90 MB) plus `build-arch.bat` (LTCG, windeployqt, MSI, zip)
184 s; total 217 s including the lock and fetching the 36 MB package.

## Shared PyroWave stack (mine/moonlight-pyrowave)

- Qt builds the PyroWave codec, framing and policy core from the `moonlight-pyrowave` submodule
  (`build/*.pri`); Android/iOS adopt it in P2 (docs/pyrowave-unified.md). The codec tree is committed
  (`codec/src`, hash in `codec/src.sha256`); change it only via `codec/patches` +
  `codec/fetch.sh --regenerate` (checksummed upstream tarballs), never by hand.
- `tools/check-pyrowave.sh [path]` runs its tests (framing / LZ4 / policy vectors, fuzz, ASan+UBSan,
  core purity + tree-hash checks) and is the gate of `tools/merge-feature.sh pyrowave`.

## moonlight-android (host build)

- SDK: `ANDROID_HOME` (default `~/Android/Sdk` on Linux, `~/Library/Android/sdk` or the Homebrew
  `android-commandlinetools` prefix on macOS). Reads `ndkVersion` and `compileSdk` from
  `app/build.gradle` and installs missing `ndk;<ver>` / `platforms;android-<n>` via `sdkmanager`
  (licenses auto-accepted). Native code uses ndk-build, so no SDK CMake is needed.
- JDK (≥ 17): uses `$JAVA_HOME`, else `tools/jdk/current`, else system `java-21`/`java-17`-openjdk
  (Linux) or `/usr/libexec/java_home -v 17+` / Android Studio's JBR / Homebrew openjdk (macOS).
  Gradle 9.7.1 + AGP 9.4 build fine with the host JDK 17. `JDK_DOWNLOAD=1` downloads Temurin 21
  (linux/mac, x64/aarch64) into `tools/jdk/` (gitignored) and uses it.
- Default task `assembleNonRootDebug` (flavor dimension `root`: `root`/`nonRoot`; build types debug/release),
  plus `testNonRootDebugUnitTest` when the checkout has JVM unit tests (`app/src/test`: the shared
  capability vectors, see `docs/capability-spec.md`).
  Pass other tasks as extra args, e.g. `tools/build-android.sh mine/moonlight-android assembleRootDebug`.
- Writes `local.properties` (`sdk.dir=…`, gitignored upstream) into the checkout if missing.
- Env: `CLEAN=1` (adds `clean`), `GRADLE_ARGS="--offline"` etc. Log: `build/android-<name>/build.log`.
- Gradle caches live in `~/.gradle` (wrapper distribution, deps); build outputs in the checkout's `app/build/`.
- Newer SDKs name platforms with a minor version (`platforms;android-37.0`); the script picks
  `android-<n>.0` when plain `android-<n>` doesn't exist (otherwise sdkmanager installs nothing).

## moonlight-ios (macOS + full Xcode only)

- Dependencies: upstream (18f5040) no longer commits `libs/`; `setup-deps.py` in the checkout downloads the prebuilt
  SDL3 / opus / FFmpeg / OpenSSL / expat asset of the official `moonlight-stream/moonlight-mobile-deps` release into
  `libs/` (gitignored). `build-ios.sh`, `smoke-ios-sim.sh` and `install-ios-device.sh` run it (`ios_fetch_deps` in
  `tools/lib/common.sh`: when `libs/` is missing or `setup-deps.py` changed); the fork's workflows run it after checkout.
- `xcodebuild archive` per scheme — `Moonlight` (iPhone + iPad, sdk `iphoneos`) and
  `Moonlight TV` (Apple TV, sdk `appletvos`) — with `CODE_SIGNING_ALLOWED=NO`, then the `.app`
  is zipped into `Payload/` → unsigned `.ipa` (no Apple Developer account; sideload with AltStore
  / Sideloadly, which re-sign with the user's Apple ID).
- Second arg picks `ios`, `tvos` or `all` (default). Env: `CONFIG_NAME` (default Release),
  `CLEAN=1`, `KEEP_SUBMODULES=1`. Output + log + DerivedData in `build/ios-<name>/`.
- Linux devboxes can't build iOS: the fork's GitHub Actions workflow builds the same IPAs on
  every push (artifacts) and attaches them to releases on tags — keep its xcodebuild flags in
  sync with this script. `tools/merge-feature.sh ios …` builds locally, so run iOS merges on a Mac.
- Real device: `tools/install-ios-device.sh [path]` builds Release signed with your own (free) Apple ID
  and installs it on a USB-connected iPhone/iPad (team ID read from the keychain's "Apple Development"
  certificate, default bundle id `io.github.<your GitHub login>.moonlight-vibe`, so it sits beside the App Store app;
  app IDs are unique across Apple accounts, override with `BUNDLE_ID=`).
  Free-account signatures expire after 7 days: re-run to renew. One-time setup is in the script header
  (Apple ID in Xcode, Apple Development certificate, Developer Mode, trust the developer on the device).
  Free-account signing can't run in CI (interactive Apple ID, device registration, 7-day profiles).
- `tools/check-ios.sh [path]` = `build-ios.sh` + `smoke-ios-sim.sh` with one final verdict; it is the
  build gate of `tools/merge-feature.sh ios` (merge gates only trust the last `RESULT :` line).
- Launch smoke test: `tools/smoke-ios-sim.sh [path] [ios|tvos|all]` builds Debug for the iOS /
  tvOS Simulator, launches the app and checks it is still running after `SMOKE_SECONDS` (10);
  on a crash it prints the crashing frames. Catches launch crashes a build can't, e.g. the iOS 27
  SDK's mandatory UIScene lifecycle (apps without it trap at launch).
- **Xcode / runner (CI):** the fork-only workflows `ipa.yml`, `testflight.yml` and `test.yml` run on GitHub's
  standard `xcode-27` runner image ("macOS 27"; never the paid `xcode-27-xlarge`) with Xcode pinned by
  `XCODE_VERSION` (27.2: `sudo xcode-select -s /Applications/Xcode_27.2.app`), so builds use the iOS/tvOS 27.2 SDK
  that App Store Connect requires from April 2027 (ITMS-90725). Keep the three on the same version; each job prints
  `xcodebuild -version`, `ipa.yml` prints the app's `DTSDKName`/`MinimumOSVersion`, and the fastlane `beta` lane
  fails before upload if the IPA's SDK is older than 27 (`MIN_SDK_MAJOR`). Upstream's `ci.yml` keeps upstream's runner and Xcode
  (`xcode-27` since upstream 7676fde, default Xcode). Minimum OS: since the 2026-12-17 upstream catch-up
  (owner decision) every iOS/tvOS target (apps, the moonlight-common library, tests) uses upstream's
  `$(RECOMMENDED_IPHONEOS/TVOS_DEPLOYMENT_TARGET)` (upstream d31febf, titled "Remove support for iOS 17 and earlier",
  but Xcode 27.1/27.2 resolve it to **17.0**: CI compiles with `-target arm64-apple-ios17.0` / `tvos17.0`), so the
  minimum is iOS/iPadOS/tvOS 17; our earlier 15.0 pins are gone (releases up to `v9.0.2-vibe.14` were the last for
  iOS/tvOS 15-16). Keep `@available` guards for APIs newer than 17.0 (e.g. the iOS 17.5 Pencil squeeze). `ipa.yml`
  prints the built `MinimumOSVersion`. The project's toolchain header
  path is `$(TOOLCHAIN_DIR)` (`upstream-fix/xcode-toolchain-include`; a hardcoded `/Applications/Xcode.app` broke
  any non-default Xcode with "Redefinition of module 'SwiftBridging'").
- Tests (`ios-xctest`): the shared schemes `Moonlight` / `Moonlight TV` carry XCTest unit targets
  `MoonlightTests` / `MoonlightTVTests` (same sources in `MoonlightTests/`: deep-link parsing and the
  host-name rule, the shared capability vectors from common-c `tests/vectors/capability` (copied into
  the bundle), bitrate notch tables / migrations / tvOS codec-change rule, RumbleShaper) and XCUITest
  smoke targets `MoonlightUITests` (iPhone) / `MoonlightTVUITests` (Apple TV, XCUIRemote). Unit tests
  are hosted in the app (Debug, `BUNDLE_LOADER`), so they can call any app class. On a Mac:
  `xcodebuild test -project Moonlight.xcodeproj -scheme Moonlight -destination 'platform=iOS Simulator,name=iPhone 16'`
  (tvOS: `-scheme "Moonlight TV" -destination 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'`;
  unit tests only: `-only-testing:MoonlightTests`). Simulator builds are signed ad hoc, no team needed.
  CI: the fork-only workflow `.github/workflows/test.yml` ("Test": iOS + tvOS, simulator created from
  a pinned device type (fallback: first available iPhone / Apple TV type) and the newest runtime,
  `.xcresult` artifact on failure); `tools/check-ios-ci.sh` requires it (with "CI" and "IPA") whenever
  the commit has that file. New test files must be added to both unit targets (the project file is edited with the
  `xcodeproj` Ruby gem on Linux). Not part of `tools/check-ios.sh` yet.

### iOS signed TestFlight builds

`alantian/moonlight-ios` also ships **signed** builds to TestFlight (backlog `ios-signed-testflight`), next to the
unsigned AltStore IPAs (`ipa.yml`, unchanged). App "Moonlight Vibe", bundle ID `io.github.alantian.moonlight` (one
App ID for iOS/iPadOS and tvOS; the macOS Qt app is meant to reuse it), Apple team `654S6DYXS8`.

- **Pieces:** `fastlane/` (Gemfile + Gemfile.lock pin fastlane; Appfile = bundle ID + team; Matchfile; Fastfile lane
  `beta`) and `.github/workflows/testflight.yml` (tags `v*-vibe.*` + `workflow_dispatch`, never pushes/PRs; matrix
  iOS / tvOS on `xcode-27` with the same pinned Xcode as `ipa.yml` — keep the two in sync).
- **Build-time signing only:** the lane overrides bundle ID, team, manual signing, `Apple Distribution` identity, the
  match profile (only for `.app` targets, via `PROVISIONING_PROFILE_SPECIFIER=$(VIBE_PROFILE_$(WRAPPER_EXTENSION))`)
  and the build number as xcodebuild settings, and patches `CFBundleDisplayName` in the two Info.plists for the build
  (restored afterwards). Nothing is committed to the project file, so the upstream diff and the unsigned IPAs stay as
  they are. The app has no extensions or embedded targets that would need their own profile.
- **Versions:** `CFBundleShortVersionString` = the project's `MARKETING_VERSION` (upstream's version; a tag build fails
  if the tag's `v<version>` differs). `CFBundleVersion` = `<run_number>.<run_attempt>` of the TestFlight workflow:
  unique and increasing across tags and manual runs, as App Store Connect requires (override:
  `build_number:` lane option). It is unrelated to the IPA release's `CFBundleVersion` (= `<n>` of the tag).
- **Certificates and profiles** live in a private fastlane match repo (`git@github.com:jerryli27/apl_cred.git`, branch
  `main`, encrypted with `MATCH_PASSWORD`), maintained by the Apple team member: `certs/distribution` (Apple
  Distribution), `profiles/appstore/AppStore_io.github.alantian.moonlight.mobileprovision` and
  `..._tvos.mobileprovision`. CI uses match **readonly** and never creates, renews or revokes anything. CI reaches the
  repo with a read-only deploy key loaded into ssh-agent (pinned github.com host keys); fastlane never sees the key.
  The lane fetches all profiles first, then removes `MATCH_PASSWORD`, `ASC_*` and `SSH_AUTH_SOCK` from its
  environment before xcodebuild (build scripts inherit it).
- **Secrets** on `alantian/moonlight-ios` (same team key + match storage as the Qt signed DMG, docs/macos-signing.md — rotate both repos together; set by the owner, never by
  agents): `MATCH_GIT_PRIVATE_KEY` (deploy key, private part), `MATCH_PASSWORD`, `APPLE_TEAM_ID` (must equal the
  Appfile), `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` = the **raw text** of `AuthKey_<id>.p8` including the
  `-----BEGIN/END PRIVATE KEY-----` lines (not base64; the lane rejects anything else). The workflow fails up front
  naming any missing secret. With `upload=false` the three `ASC_*` are not needed (build + sign only).
- **Rotation:** profile/cert renewal happens outside CI (whoever holds the Apple account runs `fastlane match appstore`
  non-readonly, or `match nuke` + recreate, against the match repo); CI picks the new files up on the next run, no
  change here. New match passphrase → update `MATCH_PASSWORD`. Deploy key → add a new read-only deploy key on the match
  repo, replace `MATCH_GIT_PRIVATE_KEY`, delete the old key. API key → create a new App Store Connect key (role App
  Manager or Developer is enough to upload), replace `ASC_KEY_ID` + `ASC_KEY_P8`, revoke the old key.
- **Running it:** tag builds run on their own. By hand (the workflow file must be on the default branch `vibe` for
  `workflow_dispatch`): `gh workflow run testflight.yml -R alantian/moonlight-ios --ref vibe -f platforms=both -f upload=false`
  (sign only), then `-f upload=true`. The signed IPAs + dSYMs are run artifacts (not release assets); distribution is
  TestFlight's internal testing (no external testers, no beta review; testers must be App Store Connect users of the
  team, max. 100). Locally on a Mac:
  `BUNDLE_GEMFILE=fastlane/Gemfile bundle exec fastlane beta platforms:ios upload:false build_number:1` with the same
  environment and an ssh-agent that can read the match repo.
- **Export compliance:** both Info.plists already carry upstream's `ITSAppUsesNonExemptEncryption = false` (kept as
  is), so TestFlight does not ask per build; whether that declaration fits this fork's distribution is the owner's
  call.

## Reference timings (32 cores, upstream master, 2026-11-29)

| Step | Wall time |
|---|---|
| qt image build (first time) | ~32 s |
| moonlight-qt clean build | 27 s (19 s in a fresh worktree) |
| moonlight-qt no-op rebuild | ~1 s |
| NDK 29 download/install (first time) | ~1–2 min (not precisely timed) |
| moonlight-android cold build (incl. gradle 9.7.1 download) | 40 s |
| moonlight-android no-op rebuild | ~2 s |
| qt Windows/Wine image build (first time, 2026-12-01) | ~3–11 min (7.7 GB) |
| moonlight-qt Windows x64 cold compile under Wine | 130 s |
| moonlight-qt Windows x64 one-file rebuild / relink only | 9 s / 3 s |
| moonlight-qt Windows x64 natively on the Windows VM (8 vCPU; CI steps incl. LTCG + MSI, 2026-12-03) | 217 s |

## Known issues

- ~~macOS QML self-test false positive (Qt 6.11 ToolTip wording)~~ — fixed on `vibe` in 20eb564f.
- `sdkmanager` in current cmdline-tools is a deprecated shim over the new `android` CLI;
  it reports `platforms/android-37 not found` because the platform is installed as `android-37.0`.
  The script globs `android-<n>*` to detect it.
- Arch's `sdl2` is `sdl2-compat` (SDL2 API on SDL3). Upstream release builds use real SDL2;
  behaviour differences are possible at runtime, but it compiles cleanly.
- The qt build emits a few FFmpeg deprecation warnings (`hwcontext_vulkan` lock_queue/unlock_queue) with FFmpeg 8; harmless.
- The container binary links against the container's libraries (Qt 6, FFmpeg 8); to run it on
  the host you need matching libs, or run it from the container / package it (AppImage/Flatpak) separately.

## Submodules
Both build scripts now always run `git submodule update --init --recursive` so the build
matches the recorded submodule commits (including common-c's nested `enet`/`nanors`).
Set `KEEP_SUBMODULES=1` to build an uncommitted submodule checkout (prints a warning).

## Android: match upstream CI
Upstream moonlight-android CI (appveyor.yml) runs `gradlew build connectedCheck` on JDK 25:
all variants + **Android lint** (fails on errors) + unit tests. Our GitHub Actions workflow
(`.github/workflows/build.yml` on `vibe`) mirrors it, and `tools/merge-feature.sh android`
runs the same tasks locally (`tools/build-android.sh <path> build connectedCheck`).
The quick default (`assembleNonRootDebug`) skips lint — fine for iteration, not for merging.
