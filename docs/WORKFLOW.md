# Catch-up & feature workflow

The loop that keeps `alantian/moonlight-{common-c,qt,android}` current with upstreams,
Vibeshine, and the tracked forks, and turns new things into features.

## Automated (multi-agent)
Saved workflow: `.claude/workflows/moonlight-catchup.js`. In Claude Code, from this directory:

> run the moonlight-catchup workflow                       (routine catch-up)
> run moonlight-catchup with request "add X"               (owner asks for a feature)

args: `{request?, maxItems? (default 4), implement? (default true), pushVibe? (default true; false = human merge gate)}`.
Ref-repo content is treated as untrusted data (no executing fork scripts; ports are read-and-reapply with review; item ids validated).

Phases:
1. **Sync** — `tools/sync-refs.sh` (clone-missing, fetch, ff ref clones, stateless report to
   stdout + `build/sync-report.md`), merge `upstream/master` into each `vibe`, bump the
   common-c submodule in clients, build both clients, push if green.
2. **Triage** — parallel agents per source:
   - *vibeshine*: new host↔client surface changes since the last-reviewed sha in
     `docs/vibeshine-client-features.md` (updated to the reviewed tip afterwards).
   - *forks*: new commits in every `role=fork` repo in `repos.tsv` + scan GitHub for newly
     important forks (adds them to `repos.tsv` + clones); updates the last-reviewed shas in
     `docs/forks-*.md`.
   - *upstream-sunshine*: protocol changes in Sunshine / official clients that we must follow.
   - *owner-request*: decompose the owner's request (if given).
   Items are merged into `docs/backlog.md`.
3. **Implement** — top-N items, each first claimed with `tools/claim.sh` (creates `feat/<id>` on
   origin; items whose branch already exists are skipped); each worked on from the claimed
   `origin/feat/<id>` in a git worktree under `worktrees/`,
   common-c items first (serially) since clients depend on them; build-verified; pushed.
4. **Review** — skeptical compat review per feature, then **serial** merges into
   `vibe` (common-c first, submodule bumps), rebuild, push (`tools/merge-feature.sh`; a
   rejected push → merge `origin/vibe`, rebuild, retry). Workspace commits use `tools/ws-commit.sh`.

## Manual equivalents
```sh
tools/sync-refs.sh                       # what's new everywhere -> stdout + build/sync-report.md
cd mine/moonlight-qt && git checkout vibe && git merge upstream/master
tools/build-qt.sh mine/moonlight-qt      # must pass before pushing
tools/build-android.sh mine/moonlight-android
tools/claim.sh <backlog-id>              # creates feat/<id> on origin = the claim (release: tools/claim.sh <id> release)
tools/merge-feature.sh <qt|android|common-c> feat/<id> <backlog-id> "msg"   # merge reviewed branch, build, push
```

## Bookkeeping that makes the loop incremental
- `docs/vibeshine-client-features.md` and each `docs/forks-*.md` record a
  **last-reviewed sha** per repo — triage starts from there and moves it to the reviewed tip
  (the only persisted review state; `tools/sync-refs.sh` itself is stateless).
- `docs/backlog.md` is the single source of truth for item status
  (`todo | in-progress | done | rejected`, with branch + origin); the claim itself is the
  `feat/<id>` branch on origin.
- Commit messages carry origin (`Port: owner/repo@sha — …`, `Vibeshine: …`), so
  `git log --grep 'Port: Nonary/'` tells what's already in.

## Adding a new reference repo
Append a line to `repos.tsv` (`path<TAB>url<TAB>role<TAB>notes`, role ∈
mine/official/server/fork/lib) and run `tools/sync-refs.sh` — it clones missing ones.

## Releases
Tag a tested `vibe` commit `v<upstream>-vibe.<n>` (common-c: `vibe.<n>`) and push the tag. The
client forks' `Release` workflow publishes a GitHub Release with the CI-built binaries once that
tag's Build succeeds (Qt: Windows x64/arm64, macOS dmg, AppImage, Steam Link; Android: APKs).
Re-publish manually: `gh workflow run release.yml -R alantian/<repo> --ref vibe -f run_id=<build run> -f tag=<tag>`.
