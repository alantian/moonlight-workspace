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
