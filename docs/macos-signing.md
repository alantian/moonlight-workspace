# macOS Developer ID signing + notarization (Qt client)

Owner decision 2026-12-09: macOS is distributed as a **Developer ID-signed, notarized DMG on GitHub
Releases** (not the Mac App Store), built by GitHub Actions on release tags. Backlog row:
`qt-macos-notarized-dmg`. The iOS/tvOS counterpart (TestFlight, same Apple team, same match
storage, same secret names and encodings) is `ios-signed-testflight` in `mine/moonlight-ios`.

## What gets built

| | unsigned (unchanged) | signed |
|---|---|---|
| workflow | `Build` → `build-win-mac.yml` (every push) | `macOS Signed` → `.github/workflows/macos-signed.yml` (tags `v*-vibe.*` + manual dispatch; never PRs) |
| release asset | `Moonlight-<sha6>.dmg` | `Moonlight-Vibe-<tag>.dmg` (manual runs: `Moonlight-Vibe-<sha6>.dmg`, artifact only) |
| app | `Moonlight.app`, `com.moonlight-stream.Moonlight` (upstream's, from `app/Info.plist`) | `Moonlight Vibe.app`, `io.github.alantian.moonlight`, team `654S6DYXS8` |

`release.yml` publishes on the success of either workflow for a vibe tag (whichever finishes first
creates the release, the other uploads into it; runs for one tag are serialized). Both DMGs are kept.
`scripts/install-macos.sh` keeps installing the unsigned `Moonlight.app` (it skips `Moonlight-Vibe-*`).

Live since 2026-12-15 (first signed release `v6.2.0-vibe.13`; every vibe tag since carries the signed DMG).

## How the signed job works (mine/moonlight-qt)

Runner: GitHub's `macos-26` image with its default Xcode (the iOS fork pins Xcode 27.2 on `xcode-27`
instead; the Qt build doesn't need the newest SDK).

1. Checks that all six secrets are set (fails with the names of the missing ones).
2. Installs create-dmg (`npm ci` from `.github/macos-signed/package-lock.json`: `8.1.0` and every
   dependency pinned with integrity hashes), Qt (`jurplel/install-qt-action` pinned by sha,
   aqtinstall pinned by sha, cache off), Ruby (`ruby/setup-ruby` pinned by sha) and fastlane via
   `bundle install` with the frozen `fastlane/Gemfile.lock` (fastlane 2.242.0, checksums).
   All third-party actions run before any secret is used.
3. One step "Signing setup": loads `MATCH_GIT_PRIVATE_KEY` into an `ssh-agent` (piped to `ssh-add -`,
   no file; github.com host keys pinned, `StrictHostKeyChecking=yes`) that exists only for this step
   (EXIT trap kills it, nothing goes to `$GITHUB_ENV`), as in the iOS workflow, and runs
4. `bundle exec fastlane mac developer_id_setup` (`fastlane/Fastfile`): `setup_ci` (temporary
   keychain), `app_store_connect_api_key` from env, `match(type developer_id, platform macos,
   readonly, skip_provisioning_profiles)` → installs the **existing** Developer ID Application
   certificate, never creates one. It then picks the single valid `Developer ID Application: … (team)`
   identity in that keychain and stores a notarytool keychain profile from the API key (the .p8 is
   written to a 0600 temp file only for that call). Exports `SIGNING_IDENTITY` (SHA-1),
   `NOTARY_KEYCHAIN_PROFILE`, `NOTARY_KEYCHAIN` via `$GITHUB_ENV`.
5. `scripts/generate-dmg.sh Release` with `BUNDLE_ID_OVERRIDE`, `BUNDLE_NAME_OVERRIDE`,
   `DMG_BASENAME`, `CODESIGN_ENTITLEMENTS`: build as always → macdeployqt → Info.plist edited with
   `plutil` (bundle id, name, display name, URL type name) and the bundle renamed → inside-out
   signing (`scripts/codesign-macos-app.sh`: every nested Mach-O incl. QML plugins in Resources,
   then frameworks, then the app with `app/macos-developer-id.entitlements`; all with hardened
   runtime + secure timestamp) → create-dmg (signs the DMG) → `notarytool submit --wait` →
   `stapler staple`.
6. Verifies: bundle id, `codesign --verify --deep --strict`, team id, `spctl -t exec` on the app,
   `spctl -t open --context context:primary-signature` on the DMG, `stapler validate`.
7. Always: deletes the temporary keychain (it is unlocked from step 4 on, so every tool that runs in
   the job — Qt, the compiler, macdeployqt, create-dmg — must be trusted; hence the pins). Then uploads the DMG + dSYM artifacts.

Without the env overrides `generate-dmg.sh` behaves like upstream's (local signing with
`SIGNING_IDENTITY` / `NOTARY_KEYCHAIN_PROFILE` still works; signing is now inside-out instead of
`--deep`, which missed Mach-O files outside the standard nested-code folders).

## Secrets (repository secrets on alantian/moonlight-qt; values never in git or logs)

| name | content | rotation |
|---|---|---|
| `MATCH_GIT_PRIVATE_KEY` | private half of a **read-only deploy key** on `jerryli27/apl_cred` | new keypair → add public key as read-only deploy key on apl_cred, replace secret, delete old deploy key |
| `MATCH_PASSWORD` | match storage passphrase | changes only if the storage is re-encrypted (`fastlane match change_password`, done by the Apple team member); update the secret in qt **and** ios |
| `ASC_KEY_P8` | **raw PEM text** of `AuthKey_<id>.p8` incl. `-----BEGIN PRIVATE KEY-----` lines (not base64) — same encoding as the iOS workflow | new API key in App Store Connect (Users and Access → Integrations) → update `ASC_KEY_P8` + `ASC_KEY_ID`, revoke the old key |
| `ASC_KEY_ID` | API key id | with the key |
| `ASC_ISSUER_ID` | issuer id of the team's API keys | stable |
| `APPLE_TEAM_ID` | `654S6DYXS8` (public anyway, also in `fastlane/Appfile`) | — |

**Who rotates:** only the owner (Apple team access); agents never touch them. The App Store Connect API key
(`ASC_KEY_ID` / `ASC_ISSUER_ID` / `ASC_KEY_P8`) and the match secrets belong to the one Apple team and match storage used by
`alantian/moonlight-qt` and `alantian/moonlight-ios`: a rotation must update both repos. Owner decision
(2026-12): the current API key is kept for now (no rotation planned).

Agents never set or read secret values (`gh secret list -R alantian/moonlight-qt` shows names only).
Developer ID Application certificates are valid for 5 years; renewal happens in the match storage
(by the Apple team member, not CI). If two valid Developer ID identities ever exist in the storage,
the lane fails and asks for the old one to be removed.

## Settings / identity consequences of the new bundle ID

Qt stores settings (including paired hosts and the client pairing certificate/key) via `QSettings`,
which on macOS uses the **organization domain** set in `main.cpp` (`moonlight-stream.com` +
`Moonlight` → `~/Library/Preferences/com.moonlight-stream.Moonlight.plist`), not the bundle ID; the
cache (`~/Library/Caches/Moonlight Game Streaming Project/Moonlight`) is also name-based. So the
signed app **keeps** existing settings and pairings, shared with the unsigned fork build and stock
Moonlight. No keychain storage is used. What does change: macOS privacy grants (Local Network,
Input Monitoring/Bluetooth if they were granted) are keyed by bundle ID + signature, so macOS asks
again once; Cocoa-level `NSUserDefaults` (window restoration) start fresh. Both apps register the
`moonlight://` URL scheme; Launch Services picks one. Don't run two Moonlight builds at the same
time: they share one settings domain and can overwrite each other's changes (e.g. the host list).

## Entitlements

`app/macos-developer-id.entitlements` is intentionally empty (rationale in the file): upstream ships
its notarized hardened-runtime build with no entitlements; no JIT/unsigned memory is needed, every
bundled library is re-signed with our team (no `disable-library-validation`), and the app never
records audio (no `device.audio-input`). Local network access needs only the Info.plist keys already
in `app/Info.plist`.

## First run / re-runs

```sh
gh secret list -R alantian/moonlight-qt          # all six names present?
gh workflow run macos-signed.yml -R alantian/moonlight-qt --ref <branch>   # manual test run, artifact only
gh run list -R alantian/moonlight-qt --workflow macos-signed.yml --limit 3
```
A manual run on `vibe` (after merge) is the cheapest end-to-end test; tag pushes then publish. To
attach a signed DMG to a release whose tag was pushed before this workflow existed (or whose signed
run failed): dispatch `macos-signed.yml` on the tag (`--ref <tag>`; a dispatch run is not published
automatically) and then `gh workflow run release.yml -f run_id=<that run id> -f tag=<tag>`.
