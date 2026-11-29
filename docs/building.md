# Building moonlight-qt and moonlight-android

One-command build+verify scripts. Each exits nonzero on failure and prints a
summary block ending in `RESULT : OK|FAILED` plus the artifact path.

| Command | Default checkout | Output |
|---|---|---|
| `tools/build-qt.sh [path] [-- qmake args]` | `mine/moonlight-qt` | `build/qt-<basename>/app/moonlight` |
| `tools/build-android.sh [path] [gradle tasks…]` | `mine/moonlight-android` | `<path>/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk` |

Both accept a plain clone or a `git worktree` checkout. Missing submodules get
initialized automatically with `git submodule update --init --recursive`.

## moonlight-qt (Linux, Qt 6, containerized)

The host has only Qt 5.15, so the build runs in a rootless podman container:
`tools/containers/qt-linux/Containerfile` (Arch Linux: Qt 6 base/declarative/svg/wayland,
FFmpeg, ffnvcodec, SDL2 (sdl2-compat) + SDL2_ttf, libplacebo, Vulkan headers/loader,
glslang/shaderc/SPIRV-Tools (ready for PyroWave), libva, libvdpau, libdrm, opus,
openssl, mesa/EGL/GL, wayland, X11, pulse/alsa). Image tag: `localhost/moonlight-qt-build:latest` (~3.5 GB).

- The image is built on first use; `REBUILD_IMAGE=1` forces a fresh `--pull --no-cache` rebuild
  (Arch is rolling, so a rebuild can change Qt/FFmpeg versions).
- The source is mounted **read-only** at its host path; the build dir is mounted at its
  host path (`build/qt-<basename-of-checkout>`, out-of-tree). For worktrees the
  repo's git common dir is also mounted read-only.
- Runs `qmake6 <src>/moonlight-qt.pro CONFIG+=release` then `make -j$(nproc)`. Log: `build/qt-<name>/build.log`.
  Enabled features (qmake `Project MESSAGE:` lines) are listed in the summary; on upstream master
  that is FFmpeg, VAAPI (X11/Wayland/DRM), VDPAU, DRM + master hooks, EGL, libplacebo Vulkan, Wayland.
  CUDA is opt-in upstream: pass `-- CONFIG+=enable-cuda`.
- Env: `JOBS`, `CONFIG_NAME=debug`, `CLEAN=1`, `BUILD_DIR=…`, `CONTAINER_ENGINE=docker`.
- Builds are incremental (build dir is kept). Use `CLEAN=1` after switching branches if anything looks stale.
- After a successful build, `tools/qml-selftest.sh <build dir>` runs the binary in the container with
  `MOONLIGHT_QML_SELFTEST=1 QT_QPA_PLATFORM=offscreen` (compiles every `qrc:/gui/*.qml`, instantiates
  SettingsView standalone and inside main.qml; no network). `RESULT : OK` requires it to pass
  (`qmltest:` line in the summary). `SKIP_QML_SELFTEST=1` skips it; checkouts without the self-test
  (pre `feat/qt-debug-mode`) are skipped automatically. Output: `build/qt-<name>/qml-selftest.{txt,log}`.
  QML errors are runtime-only, so this is what catches a page that silently fails to load.

## moonlight-android (host build)

- SDK: `ANDROID_HOME` (default `~/Android/Sdk`). Reads `ndkVersion` and `compileSdk` from
  `app/build.gradle` and installs missing `ndk;<ver>` / `platforms;android-<n>` via `sdkmanager`
  (licenses auto-accepted). Native code uses ndk-build, so no SDK CMake is needed.
- JDK: uses `$JAVA_HOME`, else `tools/jdk/current`, else system `java-21`/`java-17`-openjdk.
  Gradle 9.7.1 + AGP 9.4 build fine with the host JDK 17. `JDK_DOWNLOAD=1` downloads Temurin 21
  into `tools/jdk/` (gitignored) and uses it.
- Default task `assembleNonRootDebug` (flavor dimension `root`: `root`/`nonRoot`; build types debug/release).
  Pass other tasks as extra args, e.g. `tools/build-android.sh mine/moonlight-android assembleRootDebug`.
- Writes `local.properties` (`sdk.dir=…`, gitignored upstream) into the checkout if missing.
- Env: `CLEAN=1` (adds `clean`), `GRADLE_ARGS="--offline"` etc. Log: `build/android-<name>/build.log`.
- Gradle caches live in `~/.gradle` (wrapper distribution, deps); build outputs in the checkout's `app/build/`.

## Reference timings (32 cores, upstream master, 2026-11-29)

| Step | Wall time |
|---|---|
| qt image build (first time) | ~32 s |
| moonlight-qt clean build | 27 s (19 s in a fresh worktree) |
| moonlight-qt no-op rebuild | ~1 s |
| NDK 29 download/install (first time) | ~1–2 min (not precisely timed) |
| moonlight-android cold build (incl. gradle 9.7.1 download) | 40 s |
| moonlight-android no-op rebuild | ~2 s |

## Known issues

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
