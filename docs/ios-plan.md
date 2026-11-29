# moonlight-ios fork — plan and owner decisions

Status (2026-11-29): **scaffold done, research done, features next.**
- `alantian/moonlight-ios` created (public, default branch `vibe` = upstream 9.0.2 + IPA CI workflow
  `.github/workflows/ipa.yml` + README fork section). Workspace: `repos.tsv`, `tools/build-ios.sh`,
  doctor iOS section, `claim.sh`/`merge-feature.sh` know `iOS`/`ios`.
- Research: `docs/forks-moonlight-ios.md` (fork survey), backlog rows `ios-*` (port plan for aixile
  PyroWave + Vibeshine parity, ordered by prio). Next: `ios-vibe-base` → `ios-uiscene` →
  `ios-pyrowave` / `ios-launch-params` → `ios-host-actions` → rest.

## Idea
Same as the Android fork: port what Vibeshine adds for clients (see
`vibeshine-client-features.md`) into iOS so it works on iPhone, iPad and Apple TV, plus PyroWave
and good third-party fork features. Stay backward-compatible with stock Sunshine / GFE
(feature-detect; new behaviour default off / capability-gated). Reference implementations: our
Qt and Android forks.

## Owner decisions (2026-11-29)
- Fork `moonlight-stream/moonlight-ios` → **`alantian/moonlight-ios`, public**, same branch model
  as the other forks (`master` mirror, `vibe` default, `feat/*`, `upstream-fix/*`, tags
  `v<upstream>-vibe.<n>`, README fork section). common-c submodule → `alantian/moonlight-common-c`.
- Targets: **iPhone, iPad and Apple TV (tvOS)** from the start.
- **No Apple Developer account (yet)** → unsigned IPAs only, installed by sideloading
  (AltStore / Sideloadly re-sign with the user's Apple ID). Signed CI job can be added later via
  repo secrets if an account appears.
- **IPAs are built in CI** (main deliverable): GitHub Actions macOS job on every push to
  `vibe` / `feat/*` uploads `Moonlight-iOS.ipa` (iPhone/iPad) and `Moonlight-tvOS.ipa` as
  artifacts; tags attach them to a GitHub Release. Green CI with IPAs = done for iOS branches
  (Linux devboxes can't build iOS; CI is their check).

## Plan
0. **Scaffold**: fork + enable Actions; branches; submodule → our common-c (watch: our
   common-c renumbered the PyroWave VIDEO_FORMAT bits — upstream/aixile code may need Adapt);
   `repos.tsv` (mine + `ref-repos/official/moonlight-ios` + forks), `bootstrap.sh`, `doctor.sh`
   iOS section, `tools/build-ios.sh` (local, needs full Xcode), SETUP/building docs, CI IPA
   workflow (reuse an existing upstream/fork workflow if one exists).
1. **Research** (parallel, read-only): fork survey → `docs/forks-moonlight-ios.md` + backlog rows;
   https://github.com/aixile/moonlight-ios PyroWave analysis (commits, MoltenVK/Metal path,
   common-c assumptions, cherry-pick plan); Vibeshine-parity gap vs Qt/Android.
2. **Implement** serial `feat/*` (skeptical review each, porting policy: cherry-pick `-x` +
   `Adapt(...)`): PyroWave (aixile) first, then fork features, then Vibeshine parity (launch
   params, clientName, virtual display, sleep host, runtime bitrate, …).
3. **Release**: tag → release with both IPAs.
