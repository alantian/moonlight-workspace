# Upstreamable fixes

Fixes for bugs that also exist upstream, kept on `upstream-fix/<topic>` branches based on
upstream `master` (see AGENTS.md "Upstream-first fixes"). Each is merged into `vibe` as-is.
Catch-up runs rebase these onto the latest upstream so they stay ready to submit.
No PR is opened without the owner's explicit OK.

| repo | topic | branch | upstream base | merged into vibe | status | notes |
|---|---|---|---|---|---|---|
| moonlight-qt | plvk: colorspace hint while a swapchain frame is pending deadlocks the render thread (macOS black screen, can't quit) | `upstream-fix/plvk-colorspace-hint-deadlock` (07841272) | master a85f933e | via feat/fix-plvk-hint-deadlock (re-applied by hand: vibe's plvk is restructured) | ready, awaiting owner test on macOS | evidence: owner's macOS `sample` (PacerRender in vk_sw_colorspace_hint mutex wait; main in Pacer::shutdown join). libplacebo start_frame keeps p->lock (non-recursive) until submit_frame. |
