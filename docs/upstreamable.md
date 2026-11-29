# Upstreamable fixes

Fixes for bugs that also exist upstream, kept on `upstream-fix/<topic>` branches based on
upstream `master` (see AGENTS.md "Upstream-first fixes"). Each is merged into `vibe` as-is.
Catch-up runs rebase these onto the latest upstream so they stay ready to submit.
**Owner decision (2026-11-29): do not submit any PR.** The owner will batch these later after their own
verification and refinement (upstream may not welcome AI-assisted changes as-is). Agents only keep
the branches rebased, minimal and PR-ready; they never open PRs or issues upstream.

| repo | topic | branch | upstream base | merged into vibe | status | notes |
|---|---|---|---|---|---|---|
| moonlight-qt | plvk: colorspace hint while a swapchain frame is pending deadlocks the render thread (macOS black screen, can't quit) | `upstream-fix/plvk-colorspace-hint-deadlock` (07841272) | master a85f933e | via feat/fix-plvk-hint-deadlock (re-applied by hand: vibe's plvk is restructured) | **ready to submit** — owner-verified on macOS (M4 Max) 2026-11-29; upstream master a85f933e still has the bug | evidence: owner's macOS `sample` (PacerRender in vk_sw_colorspace_hint mutex wait; main in Pacer::shutdown join). libplacebo start_frame keeps p->lock (non-recursive) until submit_frame. |
| moonlight-qt | Pacer: bounded render-thread join + stuck-render watchdog (Quit can't hang forever) | `upstream-fix/pacer-render-thread-watchdog` (de0e767e) | master a85f933e | no | parked — defensive; leaks the renderer on a wedged thread, debatable for upstream. Not needed now that the root cause is fixed. | from the plvk-hang investigation |
| moonlight-qt | VTMetalRenderer: CAMetalDisplayLink and its (weak) DisplayLinkDelegate leaked every start/stop cycle; delegate init skipped `[super init]` | `upstream-fix/vt-metal-displaylink` (6021db9d) | master a85f933e | yes — vibe 6f425c8c via feat/qt-macos-vt-displaylink (conflict: vibe's VTMetalRenderer is restructured; same change applied by hand) | ready to submit after owner verification (macOS 14+, Apple Silicon, display-sync path) | found by a macOS-only code review on a Mac devbox (Linux devboxes can't compile vt_metal.mm); independent review approved, its nit (link itself leaked) folded in. Built on plain upstream + vibe. |
| moonlight-ios | UIScene lifecycle (apps built with the iOS/tvOS 27 SDK trap at launch in _UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption) | `upstream-fix/uiscene` (5b8d9ec) | master 02dc978 | yes — vibe 252895d via feat/ios-uiscene | **already open upstream as PRs #729 (antoinealbaut23) + #719 (bartleman) — do not re-submit**; drop our copies once upstream merges them | third-party commits cherry-picked -x unchanged. Crash reproduced on the iOS 27.2 / tvOS 27.2 simulators (tools/smoke-ios-sim.sh); fixed build launches on both. Independent review approved (nits: tvOS Info.plist keeps a dead UIMainStoryboardFile; tvOS SceneDelegate lacks the saveContext-on-background the iOS one adds). |
