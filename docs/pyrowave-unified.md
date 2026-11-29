# PyroWave unification: codec compatibility evidence and the shared design

P0 of the unification plan (backlog `pyrowave-unified-design`). Date: 2026-11-29.

The three clients are Qt (`mine/moonlight-qt`), Android (`mine/moonlight-android`) and iOS/tvOS
(`mine/moonlight-ios`), all on `vibe`. The host is Vibeshine, which pins pyrowave `186f0393` with
patches 0001/0002/0003/0010 and advertises `a=x-ss-pyrowave.bitstream:186f0393`.

This document has two parts:
1. An empirical test: can a client built from a newer pyrowave (upstream master `a32b05e`, 48
   commits past the pin, including the bitstream freeze and the Metal 1.0 port) decode what a
   `186f0393` host sends? It can.
2. The best source for each component, the layout of the shared repo `alantian/moonlight-pyrowave`,
   and the migration order P1–P5.

---

## 1. Bitstream compatibility: 186f0393 vs upstream master

### Verdict

**Compatible, with no adaptation and no header shim.**

- Payloads that a `186f0393` encoder produces, called exactly as Vibeshine calls it, decode on
  master's Vulkan decoder **bit-exactly** the same as on the `186f0393` decoder. This holds for
  8-bit and 16-bit (10-bit content) output, 4:2:0 and 4:4:4, and every framing and loss mode
  tested.
- Master's native Metal decoder produces output **bit-identical** to the Metal decoder already
  present at `186f0393`. It is within 1 LSB at 8 bits of the Vulkan compute path, at ≥ 69.8 dB.
- In the reverse direction (master encoder, with our 444 sizing patch, decoded by `186f0393`), the
  results are the same.

The pyrowave bitstream is "v1": upstream froze it on 2026-10-03, and `186f0393` (2026-09-23)
already produces v1 on the wire.

### What changed between the revisions, and why none of it reaches the wire

`git diff 186f0393 a32b05e -- bitstream/bitstream.md pyrowave_common.hpp` shows these changes:

- **Spec status.** The header now reads "Bitstream definition (v1) … frozen on 2026-10-03". The
  disclaimer that the draft "may change" is gone.
- **Enum renames only.** `COLOR_PRIMARIES_BT709` became `COLOR_PRIMARIES_SRGB`, and
  `TRANSFER_FUNCTION_BT709` became `TRANSFER_FUNCTION_SRGB`. The value is still 0. These fields are
  VUI only and have no decode semantics.
- **New `PWV1Header` "raw disk format" (a62f374, 14ac4ac, 215d3f3, 03391df).**
  - Layout: `magic 'PWV1'`, `BitstreamSequenceHeader`, `frame_rate_num/den`, `reference_bit_depth`,
    `header_version=1` and padding.
  - It is a file and MKV global header only: "This format is not required if this information is
    signaled by other means".
  - The network never carries it. Vibeshine sends the 8-byte `BitstreamSequenceHeader` followed by
    block records, in record framing or length-prefixed framing.
  - **No shim is needed.**
- **The 8-byte `BitstreamSequenceHeader` and `BitstreamHeader` are unchanged:**
  - `ballot:16`, `payload_words:12`, `sequence:3`, `extended:1`, `quant_code:8`, `block_index:24`
  - block coding, dequant and the CDF 9/7 definition
- **The C++ parser is unchanged.** `Decoder::Impl::push_packet` is identical in both revisions.
  `metal/pyrowave_bitstream.cpp` is unchanged too.
- **Decoder-side code changes:**

| Commit | Change | Effect |
|---|---|---|
| a32b05e | dequant offsets for subgroup < 16 | correctness fix for small subgroups (some mobile GPUs) |
| a0d2e71 | Fragment iDWT edge mirroring (`vIntCoord < 2.0`, `INPUT_PLANES` typo) | fixes a real artifact, measured below |
| 146d5a3 / 79a3232 | P010 `RangeScale` specialization constant | defaults to 1.0, which is the old behaviour |
| 572bfad | Vulkan 1.1 lowering | |
| efb6230 | OOB in analyze RDO | encoder only |
| e87453a / e79b273 | rate control | encoder only; changes quant choices at low budgets but stays v1 |

### Test setup (reproducible)

Scratch directory: `build/pyrowave-compat/`. Its `README.txt` lists every piece; the scripts are
`gen_inputs.sh`, `run_compat.sh` and `summarize.sh`. Raw numbers are in `results.txt`.

**Platform.** This Mac (Apple Silicon), with Vulkan through Homebrew MoltenVK 1.4.2 and loader
1.4.363. Native Metal was used for the Metal port.

**Builds:**

| Build | Contents | Role |
|---|---|---|
| `tree-qt186f` | Copy of `mine/moonlight-qt/pyrowave/pyrowave`: `186f0393` plus our 9 patches | Host-equivalent encoder: the host's 0001/0002/0003 are byte-identical to ours, and its 0010 differs only in SPIR-V blob offsets. Also the reference decoder. |
| `src-master` | Upstream `a32b05e` with Granite `53090429` | Unpatched, except for our `0011-macos-portability` (needed to compile on Darwin, `TIMER_ABSTIME`). Its own `pyrowave-c-test` passes on MoltenVK. |
| `src-masterp` | master plus our 0002, 0003, 0007 | Reverse-direction encoder |
| Metal | Upstream `metal/` at `186f0393` (API 0.5) and at master (API 1.0) | |

**Encoder harness (`harness/pw_enc.cpp`).** It uses the C++ API exactly like Vibeshine
`src/platform/linux/pyrowave_core.cpp`: `Encoder::init`, `encode` (`target_size` = budget), then
`packetize`.
- The planes are R8 or R16_UNORM, matching how the host feeds 8-bit and HDR10.
- Boundary `UINT32_MAX` gives one packet. That is what Vibeshine record framing splits into
  records.
- Boundary 1024 gives Vibeshine's length-prefixed mode.

**Decoders:**
- `pw_dec_vk`: the Vulkan C API, which is what the clients call. Compute and fragment paths;
  `pyrowave_decoder_decode_cpu_buffer_synchronous`.
- `pw_dec_metal`: the upstream Metal C API into `r8Unorm`/`r16Unorm` textures.

**Feeding modes, emulating the client framing:**

| Mode | How the payload is pushed |
|---|---|
| `whole` | the single packet |
| `pkts` | the 1024-byte packets |
| `records` | Split exactly like Vibeshine `write_record_frame`, order **reversed**, regrouped into ≤1392-byte pushes, sequence header in the first push only |
| `partial` | Like `records`, but every 5th fine-level record is dropped. Decoded with `decode_is_ready_with_sideband(true, 0, 0, …)`, as Qt `pyrowavedecoder.cpp` does |

**Corpus.** 6 frames per configuration:
- Content: the natural photo `DefaultAerial.jpg`, testsrc2, SMPTE HD bars, mandelbrot,
  4-colour gradients, and full-range luma noise.
- Resolutions: 1920×1080 and 1366×768. The latter is not a multiple of 32 and has odd chroma
  width, to exercise edges.
- Formats: yuv420p, yuv444p, and 10-bit content in 16-bit 4:2:0 and 4:4:4.
- Budgets: 1,041,664 B/frame (≈500 Mbps at 60 fps) and 208,332 B/frame (≈100 Mbps at 60 fps).
- Total: 16 configurations × 4 modes × 6 decoders, for each of 2 encoders.

### Results (reference = `186f0393` Vulkan compute decode of the same payload)

The comparison tool is `harness/pw_cmp`, which reports max |diff| and PSNR per plane over all
frames.

| Decoder | Modes | Bit-exact | Worst max diff | Worst PSNR |
|---|---|---|---|---|
| master Vulkan compute | whole / pkts / records / partial | **16/16 each** | 0 | ∞ |
| master Metal | all | 0/16 (float path) | 1 LSB at 8-bit; 144/65535 at 16-bit | 69.8 dB |
| 186f Metal | all | **bit-identical to master Metal** (verified byte-for-byte in `whole` mode for all 16 configurations; identical statistics in the other modes) | | |
| master Vulkan fragment | all | – | 1 LSB at 8-bit; 356/65535 at 16-bit | 61.4 dB |
| 186f Vulkan fragment | all | – | **24–38 LSB at 8-bit**; 9730/65535 at 16-bit | 58.6 dB |

- With encoder = master+0002/0003/0007, all of the above repeat. The 186f decoders are bit-exact
  with the master Vulkan decoder.
- **Encoder output comparison.**
  - Frame 0 of each run is byte-identical between the 186f and master encoders.
  - Later frames differ only in record payload bits that the decoder ignores, which is the stale
    data our patch `0010-deterministic-record-padding` zeroes. Without 0010, master is not even
    run-to-run deterministic. Headers are identical.
  - At the low budget the rate-control fixes legitimately change the chosen quantizers. That stays
    v1, and the decode results above still hold.
- `pw_where` localises the 186f fragment-path error:

| Region | 186f fragment | master fragment |
|---|---|---|
| image border | max 24–25 LSB | 1 LSB |
| interior, at sub-band edges | max 4–6 LSB | 1 LSB |

  This is a0d2e71. **Every client on a GPU that prefers the fragment path decodes with this bug today. On Android that means Qualcomm, Mali and PowerVR.**

### Other findings from the test (these feed the patch plan)

1. **Upstream master still has the zero-length duplicate-block hang, in both Vulkan and Metal.**
   - A crafted payload (sequence header, one record, then a duplicate header with
     `payload_words=0`) makes master Vulkan and both Metal decoders spin forever. `timeout`
     returns 124.
   - With our `0003-decoder-reject-short-block`, `push_packet` is rejected (`-2`).
   - 0003 applies cleanly to master. The Metal parser needs the same check: the worktrees carry it
     as Qt `0012-metal-decoder-reject-short-block` and iOS metal patch `0002`, which should become
     one shared patch.
2. **Upstream master still lacks `0002-payload-data-444-sizing`.** The unpatched master encoder
   overran its payload buffer on busy 4:4:4 at the low budget. It emitted a 614 KB "frame" against a
   208 KB budget, with zeroed records. This matters to the host and to any client-side encoder use
   (self-tests), not to decoding.
3. **Our patches against master** (dry run, then build):

| Patch | Status on master |
|---|---|
| 0002, 0003, 0007 | apply and build |
| 0005 (output-view cache, context timing, D3D11 interop) | applies, but needs a 2-line adaptation: `views.range_scale` is set through a const pointer |
| 0006, 0010 | shader sources apply; the generated `shaders/slangmosh.hpp` hunks must be regenerated (we have `glslc`; use `slangmosh.sh` plus `scripts/regenerate-pyrowave-block-packing.py`) |
| 0001 (encoder buffer pool) | fails: master reworked the CPU encoder API (0688380, 9ae4ea5) and the pool must be re-done or dropped |
| 0004 (CPU 16-bit decode) | fails and is **superseded**: master adds `YUV420P10/444P10/420P16/444P16` |
| 0011 (macOS) | applies to master Granite |
| Android 0101 (Delos Adreno query pool) | applies to master Granite (`-p7`) |

   **ABI trap:** our 0004 gave `YUV420P16=3, YUV444P16=4`, but master's values are `P10=3/4` and
   `P16=5/6`. Every caller must be rebuilt against the new header. Never mix a 0.6-patched header
   with a 1.0 library.
4. **C API 0.6 → 1.0 renames that clients must follow:**
   - `pyrowave_encoder_encode_{cpu,gpu,gpu_scaled}_synchronous` become `…_encode_{cpu,gpu,gpu_scaled}`
   - New: `pyrowave_{encoder,decoder}_set_ycbcr_scaling_factor`, `pyrowave_encoder_set_frame_context`,
     `pyrowave_decoder_decode_cpu_buffer_{async,complete}`
   - `pyrowave.h` now includes `vulkan.h` itself when needed.
   - Metal: `encode_*_synchronous` become `encode_*`, and `pyrowave_device_report_performance_stats`
     is added.
   - The decoder entry points (`push_packet`, `decode_is_ready[_with_sideband]`,
     `decode_gpu_buffer`) are unchanged.
5. **The compatibility gate in common-c would break if we bump the define naively.**
   - `RtspConnection.c:1180` drops PyroWave for launch-scoped (Amaterasu) offers unless
     `strcmp(hostId, PYROWAVE_BITSTREAM_ID) == 0`.
   - Qt `session.cpp:565` and iOS `Connection.m:96` warn on mismatch.
   - Bumping `PYROWAVE_BITSTREAM_ID` to `a32b05e…` would therefore make a 186f host fall back to
     H.26x.
   - Separate *"codec built"* from *"bitstreams accepted"*: see §2.1.
   - Also, `mine/moonlight-qt/app/streaming/video/pyrowave/pyrowaveprotocol.h` defines
     `PYROWAVE_BITSTREAM_ID` as the **integer** `0x186f0393`. Nothing includes it, so it is an
     orphan: delete it in P1.

---

## 2. Unified design

### 2.1 Codec revision policy (driven by §1)

**Recommendation: one recent upstream revision in all three clients, and accept the v1 family of
host ids.** Do not hold the clients back at 186f, and do not ship dual decoders.

1. **The shared repo pins upstream master**, currently `a32b05e`. It carries the forward-ported
   patch set from §2.2, and Granite `53090429`.
2. **Accepting host ids:**
   - common-c gets `PYROWAVE_BITSTREAM_FAMILY "v1"`, plus a short list of host ids verified as v1.
     The list is `186f0393` and any later upstream commit, because the spec has been frozen since
     2026-10-03.
   - A predicate `LiIsPyroWaveBitstreamCompatible(id)` replaces the three `strcmp`s
     (common-c launch-scoped gate, Qt session, iOS Connection; Android has no check today).
   - `PYROWAVE_BITSTREAM_ID` remains the id of the codec we link, for logs only.
   - Unknown ids: warn and still offer PyroWave on Vibeshine-style hosts, as today. For
     launch-scoped offers, use the allowlist.
   - This is gated and backward-compatible: hosts without the attribute behave as now.
3. **Every bump of the pin is gated by a compatibility corpus** (§2.7). It holds frozen payloads
   produced by the host's encoder revision (today 186f+host patches) at fixed budgets, together
   with reference decodes.
   - CI for each client must decode the corpus bit-exactly on Vulkan compute, or within ≤1 LSB at
     8 bits (≥ 60 dB) on fragment/Metal.
   - A pin that fails is not taken. Dual decoders, selected by the advertised id, stay a documented
     fallback that we do not build unless a v2 ever appears. v2 would need its own SCM bit or
     SDP id anyway.
4. **Vibeshine is the host and stays wherever it is.** The client pin no longer has to follow it
   ("codec pin moves only when Vibeshine's does" in `pyrowave-sync-process` becomes "client pin
   may move ahead within v1, gated by the corpus").

Why not stay on 186f with backports?
- master's decoder changes are the fixes we would backport anyway (a0d2e71, a32b05e), plus Vulkan
  1.1 lowering (good for Android), P010 and the Metal 1.0 API.
- The bitstream is frozen.
- Keeping the clients on a stale tree only grows the patch rebase later.

### 2.2 Shared patch set on top of master

Keep the patches as numbered files with the same headers as today; the sources stay pristine.

| Patch | Keep? | Notes |
|---|---|---|
| 0002 payload-data-444-sizing | keep | still missing upstream; upstreamable |
| 0003 decoder-reject-short-block (Vulkan) **+ the Metal parser equivalent** | keep, merge the two worktree copies into one patch | hang confirmed on master Vulkan and Metal; upstreamable to Themaister |
| 0005 output-view-cache / context timing / D3D11 interop | rebase (range_scale fix) | Qt (D3D11, Vulkan presenter) |
| 0006 RADV coalesced dequant stores | rebase plus regenerate slangmosh | the decoder dequant shader also changed in a32b05e; re-verify on RADV |
| 0007 device frame contexts | keep (applies) | compare with master's new `pyrowave_encoder_set_frame_context`, it may become redundant |
| 0010 deterministic record padding | rebase plus regenerate | needed for deterministic output and the LZ4 path; master is non-deterministic without it |
| 0011 macOS portability (Granite) | keep (applies) | required for any Darwin build of the Vulkan path |
| 0101 Delos Adreno query pool (Granite) | move into the shared set (`pyrowave-adreno-patch-shared`) | harmless elsewhere: it only removes the WAIT bit for perf timestamps |
| 0001 encoder buffer pool | drop or redo | conflicts with master's encoder rework; it only matters to client-side encoder use |
| 0004 CPU 16-bit decode | **drop** | superseded by master P16/P10 formats (enum renumbered!) |
| Metal symbol isolation (`pyrowave_metal_symbols.h` / `pwmtl_*`) | keep, shared | needed when Vulkan (MoltenVK fallback) and Metal link in one binary |

### 2.3 Best source per component

The evidence comes from the code survey of our three vibe branches, Nonary master, aixile, Moonlight
X, Delos, JKGiova, andygrundman, and the two Metal worktrees.

| Component | Best source | Plan |
|---|---|---|
| Codec pin, patches, build recipe | aixile's **pinned, checksummed source fetch** (ours at `mine/moonlight-ios/BuildScripts/prepare-pyrowave.sh`: codeload tarball plus `shasum -a 256 --check`, patch apply, cache keyed on script+patch hash), applied to Qt's patch set | One recipe in the shared repo, consumed by all three build systems (§2.5). Moonlight X's prebuilt `.so` at 7fe0e26 is rejected: binaries, not reproducible. |
| Framing / depacketization | **Our Qt** `app/streaming/video/pyrowave/pyrowaveframing.{h,cpp}` = Nonary plus our host-resolution cap (b8d83d6e, ca0bd829) plus the passive LZ4 group expander | Shared C++ core. Fold in JKGiova's hardening (overflow-safe maps, duplicate-block reject, quant-exponent bounds; `native/protocol/pyrowaveframing.*`). This replaces iOS's older Nonary copy (black screen on capped hosts) and Android's Moonlight X re-implementation (`jni/vulkan/pyrowave_bitstream.h`). |
| LZ4 compression | Qt `pyrowave/compression/` plus the framing expander (magic 0xFFFFFFFE) | **Keep, gated** on a host advertising `PyroWaveCompressionVersion` (none does today: Vibeshine d1c93a155 removed it, and Vibeshine answers 400 to `pyrowaveCompression≠0`). Today Qt never sets `StreamConfig.pyrowaveCompression`, so wire the gate explicitly: offer only if advertised, default on when advertised, test vector. |
| Partial frames / loss | Qt / Nonary: partial decode when the coarse level is intact, `decode_is_ready_with_sideband`, severe-loss reject (c83a60e6/679f8431) | Shared policy header. Android keeps its vsync cut-short (390f5fed) as a renderer concern. |
| Hold last good frame | aixile iOS `PyroWaveRenderer.mm` (`kMaxHoldDuration=0.1`) | Same option name and default (off) on Qt and Android (P3). The decision logic lives in the shared core; presenting is per platform. |
| Packet-loss warning | Nonary `pyrowavepacketlosswarning.h` (1b1c070a/4411b6f2) | Shared header; strings in the shared catalog (P3). |
| Bitrate model / link policy / calibration / UDP probe | Qt: `pyrowavebitrate.h`, `pyrowavebandwidth.h`, `pyrowavelinkpolicy.h`, `pyrowavecalibrationpolicy.h`, calibrator + UDP probe (Nonary 92ea3c29/244779f9 + our latency fixes). Port Nonary's newer ef8dbe1b / c891f1f6 (calibration discovery UI) to Qt in the next catch-up. | Pure policy headers and the probe core go into the shared repo (no Qt types). UI stays per client. Android has **none** today; Delos `shell/link/{LinkProbeClient,LinkRecommendation}.kt` + `PyroWaveHostInfo.java` (with tests) is the reference for the Kotlin/Java glue, driving the shared C++ probe via JNI. Link-hint fallback (aixile) everywhere. |
| GPU backends | Vulkan: Qt/libplacebo + D3D11 interop (Windows/Linux), Android MLX Vulkan renderer (keep). Apple: **upstream native Metal port** (Apple7+), from worktree `qt-macos-andyg` 91ee207c/ea619660 and `ios-metal-pyrowave` 102b0e8/a6f5090; **JKGiova Apple5 decoder** (047b052) for A12 Apple TV; MoltenVK as the last fallback. | Metal is compatible at any revision: 186f Metal == master Metal, bit-identical. So P4 is no longer blocked on compatibility. Use master's Metal (API 1.0, perf stats), plus the shared short-block patch, plus symbol isolation. |
| Presentation | per platform (libplacebo/D3D11/Metal layer on Qt; IOSurface→AVSampleBufferDisplayLayer / CAMetalLayer on iOS; Android Vulkan swapchain) | Not shared. Share only the frame-pacing rules where the platforms allow (PARITY "Rendering / pacing"). |
| Gating | common-c (`LiGetHostPyroWaveBitstreamId`, SCM mask, DESCRIBE markers); JKGiova's strict single-line SDP id parser | Add the v1-family predicate to common-c (§2.1). Each client's "is PyroWave advertised" (Qt `nvcomputer.h:108`, iOS `ServerInfoResponse.m:120`, Android `NvConnection.java:251`) is validated against the shared serverinfo vectors (`capability-spec-vectors`). |
| Tests | Nonary `tests/pyrowave/` (framing, compression, linkpolicy, sdp, roundtrip, udpreceive, fixtures); JKGiova framing/codec-layout/dequant fixtures; Android `pyrowave_partial_test`; this P0 harness | Shared repo `tests/` (§2.7). |
| Docs | Vibeshine `docs/pyrowave-protocol.md` (canonical wire doc); Qt `docs/network-link-testing.md`; iOS `docs/pyrowave-tvos.md` | Shared `docs/`: protocol notes (link to Vibeshine's), the codec/patch policy (this file), one user guide (`pyrowave-user-doc`). |

### 2.4 Shared repo `alantian/moonlight-pyrowave` (submodule in each client, like common-c)

```
moonlight-pyrowave/
  README.md                  what/why, pin, patch table, how clients consume it
  VENDOR.txt                 upstream pyrowave sha, Granite sha (+volk, vulkan-headers), sha256 of each tarball
  codec/
    fetch.sh                 pinned, checksummed fetch + patch apply (bash 3.2/BSD-safe), cache keyed on
                             VENDOR.txt+patches hash; output: build-dir/pyrowave-src (never committed)
    patches/vulkan/*.patch   0002 0003 0005 0006 0007 0010 (+ regenerated slangmosh hunks)
    patches/granite/*.patch  0011-macos, 0101-adreno
    patches/metal/*.patch    short-block reject, symbol isolation
    apple5/                  JKGiova portable Metal decoder (MIT) + its patch, if kept as a separate decoder
    scripts/regenerate-slangmosh.sh   wraps upstream slangmosh.sh + block-packing regenerator
  core/                      plain C++17, no Qt/SDL/ObjC/JNI types
    pyrowaveframing.{h,cpp}  Nonary + host-resolution cap + JKGiova hardening
    compression/             LZ4 group expander (gated)
    policy/                  bitrate, bandwidth, link policy, calibration policy, loss warning, hold-frame policy
    probe/                   UDP probe + calibration core (socket abstraction injected)
    bitstream_compat.{h,c}   v1-family id table (mirrors common-c; single source, test-checked)
  build/
    pyrowave.pri             qmake: codec sources + core (replaces mine/moonlight-qt/pyrowave/pyrowave.pri)
    Android.mk               ndk-build module(s): libpyrowave + libpyrowave-core
    xcode-run-script.sh      Xcode build phase: fetch.sh + build codec (Vulkan/MoltenVK + Metal) into DERIVED_FILE_DIR
    CMakeLists.txt           standalone build for tests / CI
  tests/
    framing/                 vectors: record, length-prefixed, padding, lost segments, record-start flags,
                             geometry change / host cap, malformed (short block, overflow), LZ4 groups
    gating/                  serverinfo + DESCRIBE/ANNOUNCE vectors (shared with capability-spec-vectors)
    policy/                  bitrate/link/calibration tables
    corpus/                  v1 compatibility corpus: payloads from the host encoder rev + reference decodes
                             (small: e.g. 640x360 + 1366x768 crops, 8/10-bit, 420/444) and the harness from P0
    run_tests.sh             host-side ctest; clients also run framing+gating vectors in their own CI
  docs/
    codec-policy.md          §2.1/§2.2 condensed; how to bump the pin
    user-guide.md            pyrowave-user-doc
```

### 2.5 Build glue

- **Qt (qmake):** `app.pro` includes `moonlight-pyrowave/build/pyrowave.pri`.
  - The `.pri` adds the codec sources from the fetched tree plus `core/`.
  - A qmake `system()` step, or a prebuild step in CI, runs `codec/fetch.sh`. For Windows CI, the
    existing `vendor-pyrowave.ps1` becomes a thin wrapper that calls the same patch list.
  - Alternative if network fetch at build time is unwanted: commit the patched sources in the
    shared repo under `codec/src/`, generated by `fetch.sh`, the way Qt vendors today. The owner
    decides (decision 3).
- **Android (ndk-build):** `app/src/main/jni/Android.mk` includes
  `moonlight-pyrowave/build/Android.mk` (submodule at `app/src/main/jni/moonlight-pyrowave`). The
  JNI and Kotlin glue for the probe and settings stays in the app.
- **iOS/tvOS (Xcode):** the existing run-script phase calls `build/xcode-run-script.sh`.
  `prepare-pyrowave.sh` loses its own pin and patches. The MoltenVK sha256 pin stays in the iOS
  repo, because it is iOS-only.

### 2.6 Gating summary (unchanged behaviour for stock hosts)

| Gate | Rule |
|---|---|
| Offer PyroWave | the SCM PyroWave bits (unambiguous mask) **and** the DESCRIBE `a=rtpmap:99 PYROWAVE` marker; launch-scoped hosts: v1-family id |
| Record framing | always announce `pyrowaveFeatures=1`; length-prefixed stays supported for older hosts |
| LZ4 | only if `PyroWaveCompressionVersion` is advertised; never sent otherwise (Vibeshine would answer 400) |
| Calibration / UDP probe | `PyroWaveUdpProbeVersion=1` (+ handshake/burst versions) and paired; otherwise the link-speed hint |
| Hold-last-frame, loss warning | client options, default off / on as iOS today; no host dependency |

### 2.7 Tests

1. **Framing vectors.** Binary inputs plus the expected spans and partial/critical flags. Run them
   in each client's CI:
   - Qt: ctest
   - Android: a host-side gtest built with the NDK toolchain or plain clang, in the
     `build-android` check
   - iOS: an XCTest target, or the `check-ios` script
2. **Gating vectors.** These are shared with `capability-spec-vectors`.
3. **v1 compatibility corpus** (gates every pin bump):
   - The P0 harness (`build/pyrowave-compat/harness`) moves to `tests/corpus/`.
   - CI decodes it with the pinned Vulkan decoder: compute bit-exact, fragment ≤1 LSB.
   - macOS CI also decodes with the Metal decoder.
4. **Robustness vector.** The crafted duplicate zero-length block must be rejected by Vulkan and
   Metal, not hang.

---

## 3. Migration order

The phases are consistent with the backlog rows. The change is that the codec bump becomes an
explicit step.

| Phase | Backlog id | Content | Exit criterion |
|---|---|---|---|
| P0 | `pyrowave-unified-design` | this doc + the compatibility evidence | owner decisions below |
| P1 | `pyrowave-shared-repo` | Create `alantian/moonlight-pyrowave` with the layout above. First commit: pin **186f0393** plus today's patches, the framing/policy core and tests, so Qt is wired to it with **no behaviour change** (build-qt + CI + vectors). Delete the orphan integer `pyrowaveprotocol.h`. | Qt vibe builds; vectors green |
| P1b | new row `pyrowave-codec-v1-bump` | Bump the shared pin to master (`a32b05e` or later); forward-port the patches (§2.2); follow the API renames in Qt; add the common-c v1-family predicate (common-c bump in all three clients together); add the corpus to CI | corpus green on Vulkan compute/fragment + Metal; Qt still streams from a 186f Vibeshine |
| P2 | `ios-pyrowave-shared`, `and-pyrowave-shared` | iOS and Android adopt the shared repo (framing + policy + pin). iOS gets the resolution cap and LZ4 gate; Android replaces the Moonlight X framing and gets the Adreno patch via the shared set, and the fragment-path edge fix comes with the pin | both build; manual stream test against Vibeshine |
| P3 | `pyrowave-shared-features` | hold-last-frame (Qt, Android), loss warning (iOS, Android), link hint everywhere, Android calibration/probe (`and-pyrowave-calibration` via the shared probe core), unified setting names, user guide | PARITY rows green |
| P4 | `pyrowave-metal-backend` | One native Metal decoder for macOS and iOS/tvOS from the shared repo (master Metal + short-block patch + symbol isolation), Apple5 decoder for A12, MoltenVK fallback. **No longer blocked on compatibility** (Metal is v1-compatible at 186f and master). | macOS + iOS decode the corpus within tolerance |
| P5 | `pyrowave-sync-process` | catch-up routes all PyroWave updates into the shared repo; the pin may move within v1 when the corpus passes; drift check; upstreamable patches (0002, 0003 + Metal) listed in `docs/upstreamable.md` | workflow doc updated |

## 4. Decisions for the owner

1. **Client pin policy:** move all clients to recent upstream master within v1, gated by the
   corpus (recommended), or keep pinning to Vibeshine's revision. The evidence supports the former.
2. **Host-id acceptance:** replace the exact `strcmp` against `186f0393` with a v1-family allowlist
   in common-c. This is needed for (1), and it also keeps us working if Vibeshine bumps its pin.
3. **Shared repo source form:** fetch pinned, checksummed upstream tarballs at build time (aixile
   style, reproducible, smaller repo), or commit the patched sources (works offline and on Windows
   CI without bash). Recommendation: commit the generated tree **and** keep `fetch.sh` + checksums
   to regenerate and verify it.
4. **Upstream contributions:**
   - 0002 (444 sizing) and 0003 (short-block hang, Vulkan + Metal) are real upstream bugs on
     current master.
   - Keep them PR-ready per the upstream-first rule; the owner submits.
