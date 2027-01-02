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
   - *research*: follow changed fork surveys and SDK references in `role=research` clones.
     Use the [Nonary research checklist](nonary-rust.md) to trace features to original
     commits, check for duplicates and update the three discovery checkpoints.
   - *forks*: new commits in every `role=fork` repo in `repos.tsv` + scan GitHub for newly
     important forks (adds them to `repos.tsv` + clones); updates the last-reviewed shas in
     `docs/forks-*.md`.
   - *pyrowave*: PyroWave changes from upstream pyrowave, Vibeshine and the PyroWave-carrying forks,
     routed into `mine/moonlight-pyrowave` only (see "PyroWave sync" below).
   - *upstream-sunshine*: protocol changes in Sunshine / official clients that we must follow.
   - *owner-request*: decompose the owner's request (if given).
   Items are merged into `docs/backlog.md`.
3. **Implement** — top-N items, each first claimed with `tools/claim.sh` (creates `feat/<id>` on
   origin; items whose branch already exists are skipped); each worked on from the claimed
   `origin/feat/<id>` in a git worktree under `worktrees/`,
   common-c items first (serially) since clients depend on them; build-verified; pushed.
4. **Review** — skeptical compat review per feature, then merges into `vibe` **one repo at a
   time, one batch per repo** (common-c and moonlight-pyrowave first, then the clients with their
   submodule bumps): `tools/merge-feature.sh <kind> --batch feat/a:a feat/b:b …` merges each branch
   with its own merge commit, runs the gates (build, Windows, e2e) once for the batch and pushes; if
   the batch fails it drops its unpushed merges and goes one branch at a time, so the culprit is
   named and the rest still land. A rejected push → merge `origin/vibe`, rebuild, retry. The e2e
   gate skips protocol tests already proven for the same common-c commit (docs/E2E.md "Speed").
   Workspace commits use `tools/ws-commit.sh`.
   Features touching common-c or client connection/launch code must also pass the local
   end-to-end stream tests (`tools/e2e/run.sh --commonc <branch's common-c>`, docs/E2E.md) in review.

## Manual equivalents
```sh
tools/sync-refs.sh                       # what's new everywhere -> stdout + build/sync-report.md
cd mine/moonlight-qt && git checkout vibe && git merge upstream/master
tools/build-qt.sh mine/moonlight-qt      # must pass before pushing
tools/build-android.sh mine/moonlight-android
tools/claim.sh <backlog-id>              # creates feat/<id> on origin = the claim; prints CLAIM_TOKEN=<tok>
tools/claim.sh <id> --token <tok>        # re-run: no-op success while that claim is still yours (release: tools/claim.sh <id> release --token <tok>)
tools/merge-feature.sh <qt|android|common-c> feat/<id> <backlog-id> "msg"   # merge reviewed branch, build, push
tools/merge-feature.sh qt --batch feat/a:a feat/b:b   # several reviewed branches, one gate run (one-by-one fallback on failure)
tools/e2e/run.sh [--commonc <common-c checkout>]   # e2e stream tests vs containerized Sunshine + Vibeshine (docs/E2E.md)
tools/merge-feature.sh ...               # runs the e2e suite after the build by default (common-c/qt/android; E2E=0 skips)
tools/merge-feature.sh qt ...            # also builds Windows x64 (MSVC under Wine, tools/build-qt-windows.sh) after the Linux build;
                                         #   FAILED blocks, SKIP (no podman / not Linux x86_64 / versions.env pins stale) doesn't; WIN=0 skips (say why)
                                         # and natively on the Windows VM (tools/build-qt-winvm.sh) + e2e qt-windows on it;
                                         #   FAILED blocks, SKIP (no WINVM_SSH / VM unreachable or busy) doesn't; WINVM=0 skips (say why)
```

## Re-run safety
Every tool may simply be run again — after success, after a failure, or after being killed
midway (Ctrl-C, `kill -9`, lost SSH session). What a re-run does (tests:
`tools/tests/multi-devbox.sh`, `tools/tests/portability.sh`). The tools do not guard against two
copies running at the same time in the same checkout; don't do that.

| Script | Re-run after success | Re-run after a failure / interruption |
|---|---|---|
| `bootstrap.sh` | no-op apart from fetching (remotes/clones only added when missing) | finishes the job: half clones repaired via `sync-refs.sh`; `upstream` fetched whenever its refs are missing; exits 1 with "re-run" until complete |
| `sync-refs.sh` | fetches again; report reflects only this run | clones are atomic (temp dir + rename; leftovers removed); an invalid clone dir is re-cloned (ref repos) or moved to `<path>.broken-<time>` (`mine/`); stale git `*.lock` files are reported and the repo skipped; report written atomically |
| `build-qt.sh`, `build-android.sh` | incremental rebuild (`CLEAN=1` for a full one) | make/Gradle resume; aqtinstall Qt and macOS prebuilt deps count as installed only with a success stamp; JDK download extracted to a temp dir then moved |
| `build-qt-winvm.sh` | full rebuild in a fresh VM job dir (build-arch.bat always rebuilds); caches in `C:\ci\cache` reused | a VM reboot during the build (new boot time) makes it start over once; another lost connection = FAILED: re-run. The killed run's VM lock is stale after a reboot or 10 min without its heartbeat and is removed, with its job dir, by the next run |
| `qml-selftest.sh` | runs again (read-only on the build) | temp HOME removed on exit/interrupt |
| `merge-feature.sh` | **no-op**: "already merged", only re-does the (idempotent) backlog `done` update | **resumes**: local `vibe` ahead of `origin/vibe` only by the merge of the same `origin/feat/<id>` tip (+ `origin/vibe` retry merges) → skips the merge, builds, pushes (with the usual fetch/merge/retry). Anything else, or an unfinished merge, is refused with a fix hint (`reset --hard origin/vibe`, or finish/abort the merge). `--batch`: the same per branch; after an interruption the batch's own unpushed merges are kept and the re-run gates them once; after a fallback the landed branches count as already merged. A listed branch that moved since its kept merge is refused (reset hint) |
| `claim.sh` | without token: refused (already claimed, unchanged behaviour). With `--token <tok>` from the successful run: no-op success while that claim is current (latest claim commit, `feat/<id>` present + unmerged) | failures roll back created branches. Killed between branch creation and the workspace commit (no token was printed): `claim.sh <id> release`, then claim again |
| `ws-commit.sh` | nothing to commit/push → exit 0 | a commit made but not pushed is pushed by the re-run; an unfinished rebase is never auto-aborted (exit 1 with instructions) |
| `inventory.sh` | regenerates `docs/INTEGRATED.md` | output written atomically (old file kept on interrupt) |
| `doctor.sh` | read-only | read-only |
| `scripts/install-macos.sh` (in the qt fork) | re-install of the same build is a no-op swap | stages the new app beside the old one and swaps; an app set aside by an interrupted run is restored first |

## Bookkeeping that makes the loop incremental
- `docs/vibeshine-client-features.md`, `docs/nonary-rust.md` and each `docs/forks-*.md` record a
  **last-reviewed sha** per repo — triage starts from there and moves it to the reviewed tip
  (the only persisted review state; `tools/sync-refs.sh` itself is stateless).
- `docs/backlog.md` is the single source of truth for item status
  (`todo | in-progress | done | rejected`, with branch + origin); the claim itself is the
  `feat/<id>` branch on origin.
- Commit messages carry origin (`Port: owner/repo@sha — …`, `Vibeshine: …`), so
  `git log --grep 'Port: Nonary/'` tells what's already in.

## PyroWave sync
All PyroWave code the clients run lives in one place: `alantian/moonlight-pyrowave` (codec pin +
patches + generated `codec/src`, shared core, test vectors), a submodule of Qt, Android and iOS.
- **Routing.** The catch-up's *pyrowave* triage source reviews upstream `Themaister/pyrowave`
  (commits after the shared pin), Vibeshine (`third-party/pyrowave`, `src/pyrowave_protocol.h`,
  `src/pyrowave*`), and the PyroWave work in Nonary (qt, common-c), aixile (iOS), MoreOrLessSoftware
  (qt, android), Delos (android), JKGiova (tvOS) and andygrundman (qt, common-c, iOS). Its items
  get repos `moonlight-pyrowave` (+ `moonlight-common-c` only for wire negotiation); the workflow
  drops client repos from them. Clients never carry their own copy of PyroWave code: they get
  changes by bumping the submodule when the shared-repo item merges. The vibeshine/forks sources
  move their last-reviewed shas past PyroWave commits but leave the items to this source.
- **Codec pin.** Moves only through `codec/patches` + `codec/fetch.sh --regenerate`, only within
  bitstream v1, and only when the v1 corpus passes (`tests/corpus/run.sh`, part of
  `tools/check-pyrowave.sh`). The pin may be ahead of Vibeshine's (owner decision,
  `docs/pyrowave-unified.md` §2.1, replacing the original "moves only when Vibeshine's does").
  When Vibeshine moves its pin, that is a priority-1 item: new corpus from the host encoder,
  common-c v1 allowlist, `codec/VENDOR.txt` "(Vibeshine) pins <id>".
- **Drift check.** `tools/pyrowave-pin-check.sh [--fetch] [--strict] [--ref <client branch>]
  [--pw-ref <shared-repo branch>]` (read-only): Vibeshine's vendored pin matches its advertised
  `BITSTREAM_ID` (or that id is a v1 compatibility id the common-c allowlist accepts) and the host
  pin recorded in the shared repo's `codec/VENDOR.txt`; the shared pin equals Vibeshine's or is an
  upstream descendant of it (`--strict`: must be equal); common-c's v1 allowlist accepts both ids;
  each client's submodule commit is reachable from moonlight-pyrowave `vibe`. It reads Vibeshine
  `master` and `origin/canary` and reports both host pins: canary's must equal the recorded
  "canary pins <id>", and the encoder sources canary vendors must be the ones the canary corpus set
  was encoded from (`tests/corpus/tools/host-vibeshine-canary/encoder-sources.txt` in the shared
  repo), else a new corpus set is due. Prints `ok`/`!`/`?` lines (`i` = informational, never drift)
  and `RESULT : OK|DRIFT` (exit 1 on drift). The triage source runs it; the merge step runs it
  after bumping submodules.
- **Corpus sets.** One frozen set per host encoder under the shared repo's `tests/corpus`:
  `v1-186f0393` (Vibeshine master) and `v1-a32b05e0-vibeshine` (canary: a32b05e + its encoder
  rate-allocation patches, kept as a source patch under `tests/corpus/tools/host-vibeshine-canary`
  and never added to `codec/patches`, since clients only decode). New set:
  `tests/corpus/tools/gen-corpus.sh <codec tree> <scratch> <set>`, then list it in `run.sh`.
- **Client CI.** Each client has `.github/workflows/pyrowave.yml`: the same drift check for the
  pushed commit (error on `vibe`, warning on feature branches, which may point at an unmerged
  shared-repo commit), then `PW_CORPUS=0 tests/run.sh` from the submodule (framing, LZ4 and policy
  vectors, codec tree hash). The codec corpus needs a GPU: on lavapipe (llvmpipe, subgroup size 8)
  the 186f0393 reference decoder differs from the current pin by design (upstream a32b05e fixed
  dequant for subgroups < 16), so CI doesn't run it. It stays the shared repo's pin-bump gate,
  run on a real GPU.

## Coordinator playbook (how a session runs a full round)

This is the loop the coordinator session has used since 2026-12; a fresh session (after a reboot, on another
devbox, or another agent) can follow it from here. The coordinator only plans, merges and tags; implementation,
research, reviews and long waits run in background subagents (AGENTS.md "Keep the coordinator free", models per
"Subagent model").

1. **Start:** `tools/devbox.sh status`, then read `docs/STATUS.md` ("In flight / next", "Needs the owner") and the
   `in-progress` rows of `docs/backlog.md`. An unmerged `feat/*` claim with a tip < 72 h old may be live elsewhere.
2. **Catch-up:** run the saved workflow `moonlight-catchup` (args `request`, `implement`, `pushVibe`, `root`). It syncs
   refs, merges upstream into each `vibe`, triages into the backlog and implements/reviews/merges at most `maxItems`
   (default 4). Big items become "needs owner triage" rows — never implement those without the owner's pick.
3. **The rest of the list:** run the saved workflow `moonlight-implement-review` with `{ids: [...]}` (rows must name
   repos — workspace-only rows can't be claimed by `tools/claim.sh`; give those to a single agent working on a
   workspace branch that the coordinator lands on master). It claims, implements and independently reviews each
   item on `feat/<id>`; it does NOT merge.
4. **Merge order: shared repos first, then one batch per client.**
   - common-c and moonlight-pyrowave items: `tools/merge-feature.sh common-c|pyrowave --batch feat/a:a@<sha> ...`.
     A branch the batch reports as conflicting is left out: have an agent merge the new `origin/vibe` into it, resolve,
     re-test, then merge it alone.
   - Per client (qt, android, ios) spawn one **batch-prep agent** (Opus) with: the ordered list of reviewed branches;
     "create `feat/bump-<topic>` from origin/vibe (create-only push) moving common-c / moonlight-pyrowave to their new
     vibe heads"; "merge the branches in order in a scratch worktree, resolve every conflict ON the later feat branch
     by merging the earlier one into it (plain push), redo until zero conflicts"; semantic-clash hints for that round;
     "build the combined tree" (qt: build-qt.sh + build-qt-windows.sh; android: build-android.sh build + android-headless
     e2e; ios: push the combined tree as a temporary `ci/*` branch and wait for CI/IPA/Test/PyroWave, then delete it);
     "report the final tip of every branch". Then merge with
     `tools/merge-feature.sh <client> --batch feat/x:<id>@<tip> ...` (pin every tip with `@sha`; pass `:<id>` only for
     rows owned by this repo alone — multi-repo rows are set `done` by hand after the last repo lands).
   - Run **one gate at a time** on a box (the e2e step takes a machine-wide lock anyway; docs/E2E.md "Concurrent runs").
5. **Tag** (pre-approved, AGENTS.md): after the batches, wait for green CI on each new `vibe` head, then tag
   `v<upstream>-vibe.<n+1>` (common-c `vibe.<n+1>`) with a one-paragraph "Adds over …" message and push the tag. Tags
   trigger the releases: Qt (Windows/macOS/AppImage/Steam Link + the signed, notarized `Moonlight-Vibe-<tag>.dmg`),
   Android APKs, iOS (unsigned AltStore IPAs + a signed TestFlight upload). Check the release assets afterwards.
   On devboxes configured for [remote regression tests](E2E.md#remote-regression-tests),
   run `tools/e2e/vm-regression.sh` once the Qt or Android assets are published. Check that
   the release versions in the logs match the new tags. A previous nightly result or an older
   release cannot establish coverage for a new tag. Report failures or unavailable coverage
   explicitly. Keep local inventory, logs and scheduling details outside Git.
6. **Bookkeeping + handoff:** update `docs/STATUS.md` "In flight / next" after every merge or tag; delete worktrees
   whose commits are in `vibe`; `tools/devbox.sh handoff` must print OK before ending a turn.

**Things that come back from outside, and what to do:**
- *Apple emails after a TestFlight upload* (ITMS-xxxxx): read which build they refer to (App Store Connect build
  number = `<run_number>.<run_attempt>` of `testflight.yml`). Warnings with a deadline → a backlog row with the date
  (e.g. `ios-xcode27-sdk`); required fixes (e.g. ITMS-90683 purpose strings) → fix upstream-first, merge, tag the next
  iOS version. TestFlight state can be read with the App Store Connect API (key = the `ASC_*` secrets; there is no
  copy of the `.p8` on disk — ask the owner, or add a read-only `workflow_dispatch` step) — iOS signing details in
  docs/building.md, macOS in docs/macos-signing.md.
- *Automated security-review findings on pushed commits:* verify against the code; if real, fix before the next tag
  (upstream-first when upstream has it); record a backlog row if it can't be fixed right away. Say so to the owner.
- *Owner device reports:* a bug row (`todo`, prio by impact) and a fix in the next round; don't wait for device tests
  before merging (AGENTS.md).

**Machine-local pieces a new devbox needs** (never committed; see docs/SETUP.md): `.env.local` with `WINVM_SSH`
(ssh target of the Windows VM) and optionally `WINVM_BUSY_FILE` (the owner's host-setup lock file) — without them the
Windows VM steps SKIP; `gh` logged in as the owner; the Android SDK/emulator and podman from the owner's host setup.
Signing secrets live only in GitHub Actions secrets of `alantian/moonlight-ios` and `alantian/moonlight-qt`
(`MATCH_GIT_PRIVATE_KEY`, `MATCH_PASSWORD`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`); only the
owner sets or rotates them.

## Adding a new reference repo
Append a line to `repos.tsv` (`path<TAB>url<TAB>role<TAB>notes`, role ∈
mine/official/server/fork/lib/research) and run `tools/sync-refs.sh` — it clones missing ones.

## Releases
Tag a tested `vibe` commit `v<upstream>-vibe.<n>` (common-c: `vibe.<n>`) and push the tag. The
client forks' `Release` workflow publishes a GitHub Release with the CI-built binaries once that
tag's Build succeeds (Qt: Windows x64/arm64, macOS dmg, AppImage, Steam Link; Android: APKs).
Re-publish manually: `gh workflow run release.yml -R alantian/<repo> --ref vibe -f run_id=<build run> -f tag=<tag>`.

## Triage rule (owner, 2026-11-30)
Small/medium and useful with Vibeshine/Sunshine → port. Bigger → `todo` row marked "needs owner triage", not implemented. Unique to the fork's own ecosystem (its UI redesign, own translations, bots/tooling, other host types like PlayStation Remote Play) → skip, just advance the last-reviewed sha.
