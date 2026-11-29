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
