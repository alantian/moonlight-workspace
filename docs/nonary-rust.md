# Nonary’s fork surveys as a source of cherry-pick candidates

Owner direction, 2027-01-02. Use these repositories to discover what other forks offer.
Amaterasu compatibility, host migration and SDK adoption are outside this work.
Only propose features useful in our Moonlight clients with Vibeshine or stock hosts.

## Last-reviewed discovery checkpoints

| Clone | SHA | Where to look |
|---|---|---|
| Nonary__Amaterasu | 93b4c6c364af | [Fork inventory](https://github.com/Nonary/Amaterasu/blob/93b4c6c364af/docs/client-fork-revisions.md), [caller analysis](https://github.com/Nonary/Amaterasu/blob/93b4c6c364af/docs/client-fork-gaps.md) and docs/client-forks.md |
| Nonary__Tsuki | 1c40baa7648d | [Feature catalog with source links](https://github.com/Nonary/Tsuki/blob/1c40baa7648d/docs/client-forks.md) and docs/client-protocol.md |
| Nonary__Streaming-SDK | 226c54c6018a | [Runtime](https://github.com/Nonary/Streaming-SDK/tree/79e63e23386b/runtime) and plugin references that help trace a feature to its source |

These are discovery baselines. The initial review sampled the catalog. Many older entries
still merit investigation. The three full clones live under `ref-repos/research/`.

## At each catch-up

1. Run `tools/sync-refs.sh`. Compare each checkpoint with `origin/HEAD`. Start with
   `git diff <sha>..origin/HEAD -- docs` in the host and client clones. Check for new
   survey files, citations, implementation references and interesting forks outside
   the current manifest. Skip packaging, SDK plumbing and product-specific changes.
2. Treat survey claims as leads. Follow a cited file at the pinned revision and use
   `git log -S`, `git blame` and `git show` in the original fork to find the introducing
   commit and follow-up fixes. Never run reference code. A snapshot can be a version bump.
3. Check our current code, [backlog](backlog.md), parity and fork surveys. Exclude our own
   work cited back to us. Verify which host features are actually needed and distinguish
   proposed designs from working code. Record verified leads with original commit links,
   affected clients, dependencies and a decision. Apply the [usual port policy](../AGENTS.md).
4. Add actionable items to the backlog once. Keep the original author's commit with
   `git cherry-pick -x` where possible and adapt separately. Update only the discovery
   SHAs reviewed above. Direct fork checkpoints remain independent.

## Leads checked on 2027-01-02

- **Candidate for Qt** — [Pyrolight JSON app listing](https://github.com/karsyboy/Pyrolight/commit/6d15e4c182909698e215bbf2ee9e4c2191da24ce).
  Found while tracing Tsuki’s Pyrolight citation. Our CLI offers text and CSV for apps.
  The separate offline `hosts` command lists computers. See `qt-list-apps-json` in the backlog.
- **Skip conditional quit** — Tsuki links to a Pyrolight snapshot at `d705bc1d`.
  The [implementation](https://github.com/karsyboy/Pyrolight/commit/9b84c3ebabba368ff6860c22f7a4468fde56ea9d)
  and [follow-up](https://github.com/karsyboy/Pyrolight/commit/e7256b0cce731f9defb824bcfacf77c09a4bcad1)
  require a host that checks the expected app ID. Neither target host implements this safeguard.
- **Defer Android QR entry** — [Nightjar’s scanner](https://github.com/RamazanKara/nightjar/commit/c0be6daf288d09dc29d1958da9a50be827f8a6f4)
  expects RubyLight pairing credentials. Tsuki describes a simpler address-only design.
  Reconsider if a target host provides compatible codes. Keep explicit confirmation and PIN pairing.
- **Already ours** — Tsuki cites our Qt cover invalidation and display fallback, Android live
  bitrate and launch warnings, and common-c audio negotiation. Avoid duplicate ports.

The next sync added SDK `226c54c6` (Linux ABI inventory, constants and sandbox checks).
No new client citations. Both product surveys were unchanged. The JSON listing lead
advanced to implementation. None of these products is a required compatibility target.

Tsuki’s monitor shortcut citation led to the [original iOS NE gesture](https://github.com/TimmyOVO/moonlight-ios-NE/commit/6c1fcb559521ead8b7c7d0a5579c61e5de462f1a).
Both hosts recognize the underlying keyboard shortcut in `src/input.cpp`. See
`ios-monitor-shortcut` for a possible explicit menu action.
