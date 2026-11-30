# Paused work (2026-11-30)

The session was paused (it was billed to an API key; resuming on the subscription). These are
uncommitted workspace doc edits from agents that were stopped mid-task. They describe settings
changes that are NOT merged yet — re-apply (`git apply`) only together with the matching merge:

- `glossary-parity-from-settings-agents.patch` — glossary/PARITY rows from the qt/and/ios owner-settings agents
- `ios-owner-settings-docs.patch` — glossary/PARITY rows from the iOS owner-settings agent

Paused feature branches (claims still held; resume from origin):
- android `feat/and-owner-settings` (WIP commit), `feat/and-pyrowave-444` (WIP; review in progress)
- qt `feat/qt-owner-settings`, `feat/qt-steam-controller`, `feat/qt-adds-doc`
- ios `feat/ios-owner-settings`, `feat/ios-adds-doc`; android `feat/and-adds-doc`
- qt/android/ios `feat/pyrowave-sync-process` (done; ready to merge)
