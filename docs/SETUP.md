# Setting up a new host (macOS or Linux)

The workspace (`alantian/moonlight-workspace`) is host-independent and stateless: clone it
anywhere, bootstrap, verify, start Claude Code in the clone. Nothing is configured per machine.

Supported: **macOS** (Apple Silicon; default `/bin/bash` 3.2 + BSD tools are fine) and **Linux**
(any distro with podman or docker).

## Instructions for agents (read first)

You can run this runbook for the owner on a new box:
- Do the steps **in order**. After each step run its **Verify** command; continue only if it shows
  the expected result. If a step is already satisfied (Verify passes), skip it — every step is
  safe to re-run.
- **`~/moonlight` is only a suggestion, not enforced.** If the workspace is already cloned
  anywhere (e.g. you're already running inside the clone), prioritize that existing clone: `cd`
  into it, use relative paths (`tools/...`), and **skip the `git clone` in step 5** — just run
  `tools/bootstrap.sh` there. The tools are path-independent, so any clone location works.
- Steps marked **[HUMAN]** need the owner (GUI dialogs, browser login, `sudo` password, uploading
  an SSH key). Run the command, then **stop and tell the owner exactly what to click/type**; resume
  once they confirm. Never ask for or handle passwords/tokens yourself.
- Finish with `tools/doctor.sh` (must exit 0) and a build (`RESULT : OK`). If a workspace script
  fails, fix the script (it's ours), commit with `tools/ws-commit.sh`, and continue.
- Don't commit anything personal (logs, hostnames, IPs) — see AGENTS.md rules.

## 0. Only want to *use* Moonlight on a Mac (no dev setup)
```sh
curl -fsSL https://raw.githubusercontent.com/alantian/moonlight-qt/vibe/scripts/install-macos.sh | bash
```
Installs the latest `vibe` release to `/Applications` without the Gatekeeper prompt (re-run to
update). **Verify:** `defaults read /Applications/Moonlight.app/Contents/Info CFBundleShortVersionString`
prints a version. In the app: pair the host; for PyroWave choose Settings → Video codec → PyroWave
(wired LAN, high bitrate).

## macOS (Apple Silicon) — dev setup, ~30–45 min

1. **Command line tools** — **[HUMAN]** (a dialog asks to install)
   ```sh
   xcode-select --install        # full Xcode from the App Store is recommended (CLT-only is untested)
   ```
   **Verify:** `xcode-select -p` prints a path; `clang --version` works.
2. **Homebrew + packages** — **[HUMAN]** for the `sudo` password on first Homebrew install
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   eval "$(/opt/homebrew/bin/brew shellenv)"
   brew install gh cmake python node shellcheck
   ```
   **Verify:** `brew --version && gh --version && cmake --version` all print versions.
3. **Claude Code CLI**
   ```sh
   curl -fsSL https://claude.ai/install.sh | bash
   ```
   **Verify:** `claude --version`.
4. **GitHub access** — **[HUMAN]** (`gh auth login` opens a browser / one-time code)
   ```sh
   [ -f ~/.ssh/id_ed25519 ] || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
   gh auth login --git-protocol ssh --web      # choose GitHub.com; let it upload the SSH key
   ```
   **Verify:** `ssh -T git@github.com` says "Hi alantian!" and `gh auth status` shows logged in.
5. **Clone + bootstrap** (any directory; several GB — if already cloned, skip the clone and just
   `cd` in + `tools/bootstrap.sh`)
   ```sh
   git clone git@github.com:alantian/moonlight-workspace.git ~/moonlight && cd ~/moonlight
   tools/bootstrap.sh
   ```
   **Verify:** the last lines are `ready: mine/moonlight-qt (vibe)` etc. and "Workspace ready".
6. **Check prerequisites**
   ```sh
   tools/doctor.sh --no-android       # drop --no-android if this Mac will build Android
   ```
   **Verify:** ends with `doctor: all required items present` (exit 0). Install anything it lists.
7. **Build and run Moonlight from source** (first run downloads Qt ~1–2 GB)
   ```sh
   tools/build-qt.sh
   open build/qt-moonlight-qt/app/Moonlight.app
   ```
   **Verify:** `RESULT : OK` (includes the QML self-test); the app window opens.
8. *(optional)* **Android builds on this Mac**
   ```sh
   brew install --cask temurin@21 android-commandlinetools
   tools/build-android.sh
   ```
   **Verify:** `RESULT : OK` and an APK path. `build-android.sh` finds `~/Library/Android/sdk` or
   the Homebrew cmdline-tools prefix (override `ANDROID_HOME`), picks a JDK via
   `/usr/libexec/java_home -v 17+`, and installs the NDK/platform `app/build.gradle` asks for.
9. *(optional)* **iOS / tvOS builds on this Mac** — needs **full Xcode** (App Store) selected:
   ```sh
   sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept   # [HUMAN]
   tools/build-ios.sh
   ```
   **Verify:** `tools/doctor.sh` shows Xcode + iOS/tvOS SDKs `[ok]`; `RESULT : OK` and two
   unsigned IPA paths. Missing platform: `xcodebuild -downloadPlatform iOS` (or `tvOS`).
10. **Start working:** `cd ~/moonlight && claude` — it reads `AGENTS.md`.

## Linux — dev setup

1. **Packages** — **[HUMAN]** for `sudo`; on the owner's devboxes this comes from the owner's host-setup
   tooling (agents don't install system packages themselves). Otherwise install with your package manager:
   `git gh cmake python3 make curl` + `podman` (or docker) + a JDK ≥ 17.
   e.g. Arch: `sudo pacman -S git github-cli cmake python make curl podman jdk17-openjdk`;
   Debian/Ubuntu: `sudo apt install git gh cmake python3 make curl podman openjdk-17-jdk`.
   **Verify:** `git --version && gh --version && podman --version && java -version`.
2. **Claude Code CLI:** `curl -fsSL https://claude.ai/install.sh | bash` — **Verify:** `claude --version`.
3. **GitHub access** — **[HUMAN]**: same as macOS step 4.
4. **Clone + bootstrap + doctor:** same as macOS steps 5–6 (`tools/doctor.sh`; add `--no-android`
   if not building Android).
5. **Android SDK** (only for Android): Android Studio, or the cmdline-tools zip unpacked to
   `~/Android/Sdk/cmdline-tools/latest` (default `ANDROID_HOME`). **Verify:** `tools/doctor.sh`
   shows the SDK `[ok]`, then `tools/build-android.sh` → `RESULT : OK`.
6. **Build:** `tools/build-qt.sh` (container build; first run builds the image) → `RESULT : OK`.
7. **Start working:** `claude` in the clone.

## Machine-local pieces (never committed)

What makes one devbox different from another lives outside git; a new box either provides it or
knowingly runs without it (the tools then SKIP with a message naming what is missing):

| Piece | Where | Without it |
|---|---|---|
| `gh` logged in as the owner, ssh key for github.com | `gh auth login` (steps above) | nothing can be pushed / claimed |
| `.env.local` in the workspace root (git-ignored via `.env*`) with `WINVM_SSH=<ssh target or ~/.ssh/config alias>` and, optionally, `WINVM_BUSY_FILE=<path on this box>` (the file the owner's host-setup tooling holds while it changes the VM) | written by the owner / the owner's host-setup tooling — never commit the values (host names, users, paths) | the Windows VM steps of the Qt merge gate (`tools/build-qt-winvm.sh`, e2e `qt-windows`) print SKIP; the Wine build still runs. Details: docs/building.md "Windows x64 natively on a Windows VM" |
| podman (rootless), Android SDK + emulator system image, KVM access | the owner's separate host-setup tooling (AGENTS.md "Host setup is not this repo's job"); agents never install these ad hoc | `tools/doctor.sh` names what is missing; container builds / e2e / Android emulator tests SKIP or fail with that name — ask the owner |
| Xcode (Mac only) | App Store, step 9 above | iOS merges on Linux use `tools/check-ios-ci.sh` (the fork's GitHub CI) instead of a local build |
| `build/` (incl. `build/e2e/proven/` proven-skip records), `worktrees/`, `tools/qt/`, `tools/jdk/`, Claude memory | created by the tools | rebuilt on demand; the first e2e run on a new box runs every test (nothing is proven there yet) |

Apple signing secrets are not machine-local: they exist only as GitHub Actions secrets of
`alantian/moonlight-qt` and `alantian/moonlight-ios` (names in docs/macos-signing.md and docs/building.md
"iOS signed TestFlight builds"); only the owner sets or rotates them. Check `tools/doctor.sh` on a new
box: its "Windows VM" section says "not configured" (fine, the steps SKIP) or whether the VM answers.

## Building

| Command | macOS | Linux |
|---|---|---|
| `tools/build-qt.sh [checkout]` | native: Qt (version from the fork's macOS CI) via aqtinstall into `tools/qt/<ver>/macos`, prebuilt deps into `<checkout>/libs/mac` → `build/qt-<name>/app/Moonlight.app` | podman/docker image (Arch, Qt 6) → `build/qt-<name>/app/moonlight` |
| `tools/build-android.sh [checkout] [tasks]` | APKs in `<checkout>/app/build/outputs/apk/` | same |
| `tools/build-ios.sh [checkout] [ios\|tvos\|all]` | unsigned IPAs in `build/ios-<name>/` (needs full Xcode) | not possible — the fork's CI builds them |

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

## Multiple devboxes

The workspace may be cloned on several machines at once (this Linux box, several Macs), all
pushing to the same GitHub repos. Rules (also in `AGENTS.md`):

- **Stateless — nothing to configure per machine**: no devbox names or ids; everything is derived
  from git/GitHub state.
- **Shared state lives only on GitHub**: the workspace repo (docs, backlog, tools) and the
  `alantian/*` forks (incl. `feat/<id>` claim branches). **Machine-local, never shared**: `build/`, `worktrees/`,
  `mine/`/`ref-repos/` working state, `tools/qt|jdk`, Claude memory.
- **Claim before working**: `tools/claim.sh <backlog-id>` creates `feat/<id>` at `origin/vibe` on
  origin of every repo the backlog row lists, with a create-only push
  (`--force-with-lease=refs/heads/feat/<id>:` — never overwrites; a plain push would
  fast-forward an existing branch). If the branch already exists the item is taken (exit 1);
  of two machines racing, exactly one wins; multi-repo items roll back on partial failure. Then
  the row becomes `in-progress` with the branch column set (pushed as commit
  `backlog: claim <id>`). Work starts from `origin/feat/<id>`.
- **Stale claims**: newest of (`feat/<id>` tip commit date, last `backlog: claim <id>` commit)
  older than 72 h (`CLAIM_TTL_HOURS`) and not merged into `vibe` → `tools/claim.sh <id>
  --force-takeover` keeps the old tip as `stale/<id>-<sha8>` and resets `feat/<id>` to
  `origin/vibe` (`--force-with-lease` against the observed sha).
- `tools/claim.sh <id> release` deletes `feat/<id>` only if it has no commits beyond
  `origin/vibe` (otherwise refuses) and puts the row back to `todo`.
- **Workspace commits** go through `tools/ws-commit.sh "<msg>" <paths...>` (`ws_commit_push` in
  `tools/lib/common.sh`): commits only those paths, `git pull --rebase`, pushes, retries up to 5
  times; exit 3 = a real conflict (rebase aborted, commit kept locally — resolve by hand).
- **Merges serialize through non-fast-forward rejection + retry**: `tools/merge-feature.sh`
  fast-forwards to `origin/vibe`, builds, pushes; if someone else pushed first it merges
  `origin/vibe` (no rebase), rebuilds and retries (max 3). **Never force-push `vibe`/`master`.**
- `tools/sync-refs.sh` keeps no state: it reports what this run's fetch brought in, upstream
  commits not yet in `vibe`, and commits since the last-reviewed shas in
  `docs/vibeshine-client-features.md` / `docs/forks-*.md` / `docs/nonary-rust.md` (stdout + `build/sync-report.md`,
  ignored). Triage updates those shas — the only persisted "what was reviewed" state.
- Self-test (temporary bare remotes under `$TMPDIR`, never GitHub): `tools/tests/multi-devbox.sh`.

## Notes

- **Claude memory is machine-local** (`~/.claude/…` and `.claude/*` except shared workflows are
  not synced). Anything durable — conventions, decisions, gotchas — goes into `AGENTS.md` or
  `docs/` and is committed, so every host sees it.
- `tools/tests/portability.sh` checks the tools for bash-3.2/BSD compatibility; run it (and
  shellcheck) after editing `tools/`. Shared helpers live in `tools/lib/common.sh`.
- Large local state is gitignored: `mine/`, `ref-repos/`, `worktrees/`, `build/`, `tools/qt/`,
  `tools/jdk/`.
