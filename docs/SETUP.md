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
  `docs/vibeshine-client-features.md` / `docs/forks-*.md` (stdout + `build/sync-report.md`,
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
