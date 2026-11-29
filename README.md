# moonlight-workspace

Agent-native workspace for maintaining a personal fork family of the
[Moonlight](https://moonlight-stream.org) game-streaming clients, tuned for the
[Vibeshine](https://github.com/Nonary/vibeshine) host while staying compatible with stock
Sunshine/GFE.

The forks themselves live in their own repositories:

| Repo | What |
|---|---|
| [alantian/moonlight-qt](https://github.com/alantian/moonlight-qt) | PC client (Windows/macOS/Linux) — branch `vibe` |
| [alantian/moonlight-android](https://github.com/alantian/moonlight-android) | Android client — branch `vibe` |
| [alantian/moonlight-common-c](https://github.com/alantian/moonlight-common-c) | protocol library used by both — branch `vibe` |

This repository is the **control plane**: notes for coding agents, a manifest of every
upstream/fork/reference repo, scripts to sync/build/merge/release, and a multi-agent catch-up
workflow. The code repos are cloned *inside* it (untracked) by `tools/bootstrap.sh`.

```
AGENTS.md            start here (also loaded by Claude Code via CLAUDE.md)
repos.tsv            every repo: path, URL, role (mine / official / server / fork / lib)
tools/               bootstrap, doctor, sync-refs, build-qt, build-android, merge-feature, inventory
.claude/workflows/   moonlight-catchup: sync -> triage -> implement -> review -> merge
docs/                setup, workflow, status, backlog, fork surveys, upstreamable fixes
mine/, ref-repos/    nested clones (not tracked)
```

## Quick start
See [docs/SETUP.md](docs/SETUP.md) — a step-by-step runbook (with a check after each step) that a
person *or a Claude Code agent* can follow. To let an agent do it: install Claude Code (step 3),
clone this repo, run `claude` inside it and say *"set up this machine following docs/SETUP.md"*;
it will pause for the steps that need you (GUI dialogs, browser login, sudo). In short:
```sh
git clone https://github.com/alantian/moonlight-workspace.git moonlight && cd moonlight
tools/doctor.sh && tools/bootstrap.sh
tools/build-qt.sh          # Linux: container build; macOS: native Moonlight.app
tools/build-android.sh
```

## Using this workspace for your own forks

This is alantian's working setup, published so others can reuse the workflow. Two ways to use it:

**Just build alantian's clients (read-only).** Nothing to configure; no GitHub SSH key needed
(`bootstrap.sh` falls back to read-only https clones of the public forks):
```sh
git clone https://github.com/alantian/moonlight-workspace.git moonlight && cd moonlight
tools/doctor.sh && tools/bootstrap.sh
tools/build-qt.sh            # or tools/build-android.sh, tools/build-ios.sh (macOS + Xcode)
```
Tools that push (`claim.sh`, `merge-feature.sh`, `ws-commit.sh`, the catch-up workflow) simply fail
with "permission denied" — nothing changes remotely. `bootstrap.sh` clones ~40 repos (several GB).

**Run the same agent workflow on your own forks.**
1. Make your own copy of this repo (GitHub *Use this template*, or clone and push to a new repo).
2. Fork the code repos: `alantian/moonlight-{qt,android,common-c,ios}` to start from our `vibe`, or
   `moonlight-stream/*` to start clean. In each fork make `vibe` the default branch and point the
   common-c submodule (`.gitmodules` on `vibe`) at your moonlight-common-c fork.
3. Edit `repos.tsv`: change the four `mine/*` URLs to your forks (the `ref-repos/` rows stay).
4. Make `AGENTS.md` yours (goals, layout, owner preferences) and replace `alantian` in README.md,
   docs/SETUP.md and your forks' README sections / CI badges / release workflow.
5. `docs/backlog.md`, `STATUS.md`, `INTEGRATED.md`, `upstreamable.md` and `ios-plan.md` describe *our*
   state — keep them as a record of what has been ported, or reset them.
6. Follow [docs/SETUP.md](docs/SETUP.md), start `claude` in the clone, and say *"run the
   moonlight-catchup workflow"* (it pushes only to the `origin` of this workspace and of your `mine/*` forks).

iOS on your own device: `tools/install-ios-device.sh` signs with your Apple ID (bundle id
`io.github.<your GitHub login>.moonlight-vibe`; override with `BUNDLE_ID=`).

## How changes flow
- `master` of each fork mirrors upstream exactly; `vibe` = upstream + our features (merged, never rebased).
- Features from other forks are cherry-picked with `-x` keeping original authors; adaptations are separate commits.
- Bugs that also exist upstream are fixed on `upstream-fix/*` branches based on upstream `master`
  ([docs/upstreamable.md](docs/upstreamable.md)), so they can be contributed back.
- Every feature branch gets an independent review and must build (CI covers Windows/macOS/Linux/Android).

Details: [AGENTS.md](AGENTS.md), [docs/WORKFLOW.md](docs/WORKFLOW.md).

## License
The scripts, workflow and documentation in this repository are MIT-licensed (see [LICENSE](LICENSE)).
The Moonlight forks are GPL-3.0 like upstream; see their repositories.
