# Moonlight personal-fork workspace — agent notes

This directory is **not a single repo**. It is a workspace that holds many git
repositories around the Moonlight game-streaming clients, to build the owner's
(GitHub: `alantian`) personal Moonlight clients.

## Goals (in priority order)
1. My clients (`alantian/moonlight-qt`, `alantian/moonlight-android`) support every
   client-visible feature that **Vibeshine** (the host the owner actually runs) adds on top
   of stock **Sunshine** — while staying **backward-compatible** with stock Sunshine / GFE
   (feature-detect, never assume).
2. **PyroWave** codec support (Themaister/pyrowave, Vulkan wavelet codec) on both clients.
3. Port good functionality from important third-party forks.
4. Stay continuously caught up with: official upstreams, Vibeshine, Sunshine, the tracked forks.
5. Everything on the integration branches must **compile** (see `docs/building.md`).

## Layout
| Path | What | May I edit? |
|---|---|---|
| `mine/moonlight-qt` | my fork, working clone. `origin`=alantian, `upstream`=moonlight-stream | yes (feature branches) |
| `mine/moonlight-android` | my fork, same scheme | yes |
| `mine/moonlight-common-c` | my fork of the protocol lib; both clients use it as a submodule | yes |
| `ref-repos/official/*` | moonlight-stream upstream clones | **no** (read-only, synced) |
| `ref-repos/servers/vibeshine` | Nonary/vibeshine — the host in use (fork of Sunshine) | no |
| `ref-repos/servers/sunshine` | SunshineStream/Sunshine — vibeshine's upstream | no |
| `ref-repos/forks/<owner>__<repo>` | important third-party forks (feature sources) | no |
| `ref-repos/libs/*` | libraries (pyrowave) | no |
| `repos.tsv` | **manifest of every repo** (path, url, role, notes). Add new refs here. | yes |
| `tools/sync-refs.sh` | clone-missing + fetch all + write `docs/sync-log/<date>.md` | yes |
| `tools/build-qt.sh`, `tools/build-android.sh` | containerised / SDK build checks | yes |
| `docs/` | research + plans (see below) | yes |
| `build/` | build outputs (ignored) | — |

Never commit inside `ref-repos/` — `tools/sync-refs.sh` hard-resets them to their remote.

## Relationships
```
moonlight-stream/moonlight-common-c ──fork──> alantian/moonlight-common-c ─┐ (submodule)
moonlight-stream/moonlight-qt ───────fork──> alantian/moonlight-qt <───────┤
moonlight-stream/moonlight-android ──fork──> alantian/moonlight-android <──┘
SunshineStream/Sunshine ──fork──> Nonary/vibeshine (host; pins Nonary/moonlight-common-c)
third-party client forks (see docs/forks-*.md) ──cherry-pick/port──> alantian/*
```
Submodule paths: qt `moonlight-common-c/moonlight-common-c`; android
`app/src/main/jni/moonlight-core/moonlight-common-c`. On `integration` branches these
submodules point at `https://github.com/alantian/moonlight-common-c.git`.
common-c itself has submodules `enet` (cgutman/enet) and `nanors` — left on upstream.

## Branch model (in each `mine/*` repo)
- `master` — pristine mirror of upstream master (fast-forward only, never commit).
- `integration` — the product branch: upstream + all my features. Must always build.
- `feat/<topic>` — one per feature / port; merged into `integration` after it builds.
- Upstream catch-up: `git merge upstream/master` into `integration` (merge, don't rebase —
  integration is published).
- Every port commit message records its origin: `Port: <owner>/<repo>@<sha> — <subject>`
  or `Vibeshine: <feature>` so future syncs know what's already in.

## Key docs
- `docs/WORKFLOW.md` — the repeatable catch-up / feature-port loop (read this before working).
- `docs/vibeshine-client-features.md` — what Vibeshine adds over Sunshine for clients.
- `docs/forks-moonlight-{qt,android,common-c}.md` — fork surveys + port ratings.
- `docs/backlog.md` — feature backlog & status per repo (source of truth for "what's done").
- `docs/building.md` — how to verify compilation.
- `docs/sync-log/` — dated reports of what changed upstream.

## Rules
- Backward compatibility: every Vibeshine/fork protocol feature must be negotiated
  (serverinfo fields, SDP attributes, feature flags) and degrade to stock behaviour.
- Commit/push only to `alantian/*` repos. Never open PRs/issues against upstreams or forks.
- Keep `docs/backlog.md` updated when a feature lands or is rejected.
