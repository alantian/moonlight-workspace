# Nonary’s Rust stack and our Moonlight clients

Initial assessment, 2027-01-02. This is a release snapshot and source review. We have
no live Amaterasu stream results yet. Keep Vibeshine 2.x as the primary compatibility
target pending a decision about host migration. Keep stock Sunshine and GFE fallbacks.

## What to follow

| Project | Version examined | Relevance |
|---|---|---|
| [Amaterasu](https://github.com/Nonary/Amaterasu/releases/tag/v1.0.8) | 9064aba9, [SDK b76328d2](https://github.com/Nonary/Streaming-SDK/tree/b76328d29afe86457dd19f374778adf6eeed7702) | Successor host. Check encoder preflight, advertised capabilities and the wire protocol. |
| [Tsuki](https://github.com/Nonary/Tsuki/releases/tag/v1.0.8) | 5ec98507, [SDK cb1d07a1](https://github.com/Nonary/Streaming-SDK/tree/cb1d07a101e549a0c3ba4538fbdb41a8a07a7f3a) | Desktop client. Follow the SDK’s [extended session implementation](https://github.com/Nonary/Streaming-SDK/blob/cb1d07a101e549a0c3ba4538fbdb41a8a07a7f3a/runtime/src/session/extended.rs) as well as Nonary’s C and Qt forks. |

The two v1.0.8 releases pin different SDK revisions. Compare each product with its own
gitlink before drawing conclusions from SDK HEAD. New extensions may require independent
ports to common-c. Tsuki’s [fork survey](https://github.com/Nonary/Tsuki/blob/v1.0.8/docs/client-forks.md)
uses our cover invalidation, display fallback, live bitrate, launch warning and audio codec
code as examples. Those entries describe design options and do not establish support.

## Initial comparison with common-c vibe.9

The [host compatibility guide](https://github.com/Nonary/Amaterasu/blob/v1.0.8/docs/stream-compatibility.md)
describes ordinary GameStream clients and PyroWave payload 99, bitstream 186f0393.
Check the actual launch’s DESCRIBE as well as the HTTP codec mask. The original mask
overlaps Sunshine MPEG-2. Follow the [capability rules](capability-spec.md) on all clients.

- [SdpGenerator.c](https://github.com/alantian/moonlight-common-c/blob/d86447f/src/SdpGenerator.c#L352-L368)
  requests record framing and sends pyrowaveAdaptiveFec=0. The host treats presence of
  this field as a framing signal even at zero. Dropping it and the feature bit risks
  getting legacy packet lists for format 3.
- [RtspConnection.c](https://github.com/alantian/moonlight-common-c/blob/d86447f/src/RtspConnection.c)
  already handles a launch-scoped codec fallback and checks the capture timing offer.
  Verify the client response and actual frame timing before marking parity.
- Speaker PCM (0x5602), microphone (0x5603), extended DualSense (0x5506) and E-AC-3
  remain unverified. Search results alone cannot establish that the host lacks support.
  Preserve existing negotiation and defaults. No client patch follows from this review.

## Proposed validation

1. Track Amaterasu, Tsuki and Streaming-SDK together if the owner adopts ongoing tracking.
   Record product versions, SDK pins and active module versions for reproducible tests.
2. Add an isolated Amaterasu host lane alongside the existing [stream tests](E2E.md).
   Start with pairing, launch, H.264 decode, input, resume and quit. Keep the existing
   Sunshine and Vibeshine lanes. Separate Windows secure desktop failures from client
   negotiation failures ([host issue 7](https://github.com/Nonary/Amaterasu/issues/7)).
3. Exercise PyroWave preflight success and rejection, record decoding, capture timing
   enabled and disabled, then the audio and controller cases above. Check advertised
   support, negotiated state and actual media or input separately. Log unsupported
   hardware as a skip. Use these results to decide whether any client work is needed.
