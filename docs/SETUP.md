# Setting up the workspace on a new host

The workspace (`alantian/moonlight-workspace`, private) is host-independent: clone it
anywhere, run `tools/bootstrap.sh`, check with `tools/doctor.sh`, start Claude Code in the
clone. All tools resolve paths relative to the clone; nothing assumes a home directory.

Supported hosts: **macOS** (Apple Silicon, default `/bin/bash` 3.2 + BSD tools are fine) and
**Linux** (any distro with podman or docker).

## macOS (Apple Silicon)

1. **Base tools**
   ```sh
   xcode-select --install                 # compilers, make, git (full Xcode from the App Store is recommended)
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   brew install gh cmake python node shellcheck
   curl -fsSL https://claude.ai/install.sh | bash      # Claude Code CLI
   ```
2. **GitHub access** (`repos.tsv` uses SSH URLs; `gh` is used for CI/PRs)
   ```sh
   ssh-keygen -t ed25519                  # if you have no key yet
   gh auth login                          # GitHub.com → SSH → upload the key
   ssh -T git@github.com                  # "Hi alantian! You've successfully authenticated"
   ```
3. **Clone + bootstrap** (any directory works)
   ```sh
   git clone git@github.com:alantian/moonlight-workspace.git moonlight && cd moonlight
   tools/bootstrap.sh                     # clones mine/ + ref-repos/ (several GB), checks out vibe
   tools/doctor.sh                        # lists anything missing with the install command
   ```
4. **Android prerequisites** (only for Android builds)
   ```sh
   brew install --cask temurin@21         # or: JDK_DOWNLOAD=1 tools/build-android.sh (downloads into tools/jdk/)
   brew install --cask android-commandlinetools   # or Android Studio (SDK in ~/Library/Android/sdk)
   ```
   `build-android.sh` finds `~/Library/Android/sdk` or the Homebrew cmdline-tools prefix
   automatically (override with `ANDROID_HOME`), picks a JDK via `/usr/libexec/java_home -v 17+`,
   and installs the NDK/platform that `app/build.gradle` asks for via `sdkmanager`.

## Linux

1. Install `git gh cmake python3 make curl podman` (or docker) and a JDK ≥ 17 with your package
   manager, plus the Claude Code CLI (`curl -fsSL https://claude.ai/install.sh | bash`).
   Android SDK: Android Studio, or the cmdline-tools zip unpacked to
   `~/Android/Sdk/cmdline-tools/latest` (default `ANDROID_HOME` is `~/Android/Sdk`).
2. GitHub access, clone, bootstrap, doctor: same as macOS steps 2–3.

## Building

| Command | macOS | Linux |
|---|---|---|
| `tools/build-qt.sh [checkout]` | native: Qt (version from the fork's macOS CI) via aqtinstall into `tools/qt/<ver>/macos`, prebuilt deps into `<checkout>/libs/mac` → `build/qt-<name>/app/Moonlight.app` | podman/docker image (Arch, Qt 6) → `build/qt-<name>/app/moonlight` |
| `tools/build-android.sh [checkout] [tasks]` | APKs in `<checkout>/app/build/outputs/apk/` | same |

Both print `RESULT : OK|FAILED`; `build-qt.sh` also runs the QML self-test
(`MOONLIGHT_QML_SELFTEST=1`, offscreen) on the built binary. Details and env knobs:
[building.md](building.md). The first macOS Qt build downloads Qt (~1 GB) and the prebuilt
deps; later builds are incremental. Run the app on macOS with
`open build/qt-moonlight-qt/app/Moonlight.app` (or the binary in `Contents/MacOS/` for logs).
`DEPLOY=1` runs `macdeployqt` to make a self-contained bundle; `UNIVERSAL=1` builds
x86_64+arm64 like CI.

## Catch-up workflow

From the workspace directory start `claude` and say *"run the moonlight-catchup workflow"*
(or use the `/moonlight-catchup` skill). The workflow refers to the workspace root as the
current directory, so it works from any clone path. See [WORKFLOW.md](WORKFLOW.md).

## Notes

- **Claude memory is machine-local** (`~/.claude/…` and `.claude/*` except shared workflows are
  not synced). Anything durable — conventions, decisions, gotchas — goes into `AGENTS.md` or
  `docs/` and is committed, so every host sees it.
- `tools/tests/portability.sh` checks the tools for bash-3.2/BSD compatibility; run it (and
  shellcheck) after editing `tools/`. Shared helpers live in `tools/lib/common.sh`.
- Large local state is gitignored: `mine/`, `ref-repos/`, `worktrees/`, `build/`, `tools/qt/`,
  `tools/jdk/`.
