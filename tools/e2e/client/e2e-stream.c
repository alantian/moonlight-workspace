/*
 * e2e-stream: minimal headless moonlight-common-c client for tools/e2e.
 *
 * HTTP pairing/launch is done by e2e_client.py; this binary only runs the
 * RTSP/ENet/RTP session with fake decoder/audio renderers and prints counters.
 *
 * Output: "E2E key=value" lines (machine-readable), one final summary line.
 * Exit: 0 if the session ran for --seconds and got >= --min-frames video frames
 * (and >= --min-audio audio packets), 2 on connection failure, 3 on threshold miss.
 */
#include <Limelight.h>

#include <errno.h>
#include <inttypes.h>
#include <signal.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static atomic_int g_frames, g_idr, g_audio, g_terminated, g_term_code, g_started;
static atomic_long g_bytes;
/* frame size range and PyroWave buffer-list stats (fork-only buffer types / fields, see Limelight.h) */
static atomic_int g_min_frame = -1, g_max_frame, g_lost_buffers, g_record_starts, g_lost_frames, g_crit_frames;
static int g_setup_format = -1, g_setup_w, g_setup_h, g_setup_fps;
static int g_audio_cfg = -1;
static FILE *g_dump;
static int g_verbose;

/*
 * Network-impairment stats (tools/e2e/tests/netem-*): common-c's loss handling counted from its log
 * messages (always, also without --verbose; "Recovered ... shards" needs FEC_VERBOSE, which
 * CMakeLists.txt defines for the common-c build) and video frame pacing from dr_submit arrival times.
 */
static atomic_int g_fec_recovered_frames, g_fec_recovered_shards, g_unrecoverable, g_idr_requests, g_rfi_requests,
    g_net_dropped_frames, g_idr_waits, g_status_poor;
/*
 * PyroWave frames that common-c delivered with zero-filled holes ("Delivering frame ... without N of M
 * data packets (reason)", fork common-c): "tail" = the frame's last packets had not arrived after the
 * tail silence / on-time deadline (the host paused sending mid-frame, or they were lost), "other" =
 * interior holes or the next block / frame started first.
 */
static atomic_int g_pw_tail_frames, g_pw_tail_packets, g_pw_other_frames, g_pw_other_packets;
/*
 * Where the BUFFER_TYPE_LOST entries sit in each delivered frame (independent of common-c's log
 * reason, which says "tail" whenever the last packet is missing, even with interior holes too):
 * lost_tail = LOST entries in one run at the very end of the frame, lost_interior = all others.
 */
static atomic_int g_lost_tail_buffers, g_lost_tail_frames, g_lost_interior_buffers, g_lost_interior_frames;
#define GAP_BUCKETS 1001 /* 1 ms buckets 0..999, last = 1000 ms and more */
static int g_gap_hist[GAP_BUCKETS], g_gap_max_ms, g_gaps;
static long long g_last_frame_ns;

static int dr_setup(int videoFormat, int width, int height, int redrawRate, void *ctx, int drFlags) {
  g_setup_format = videoFormat;
  g_setup_w = width;
  g_setup_h = height;
  g_setup_fps = redrawRate;
  printf("E2E video_setup format=0x%x width=%d height=%d fps=%d\n", videoFormat, width, height, redrawRate);
  fflush(stdout);
  return 0;
}

static int dr_submit(PDECODE_UNIT du) {
  {
    /* direct submit: always called from the same receive thread */
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    long long ns = (long long) ts.tv_sec * 1000000000LL + ts.tv_nsec;
    if (g_last_frame_ns) {
      int ms = (int) ((ns - g_last_frame_ns) / 1000000);
      g_gap_hist[ms < GAP_BUCKETS - 1 ? ms : GAP_BUCKETS - 1]++;
      if (ms > g_gap_max_ms) g_gap_max_ms = ms;
      g_gaps++;
    }
    g_last_frame_ns = ns;
  }
  atomic_fetch_add(&g_frames, 1);
  atomic_fetch_add(&g_bytes, du->fullLength);
  {
    int cur = atomic_load(&g_max_frame);
    while (du->fullLength > cur && !atomic_compare_exchange_weak(&g_max_frame, &cur, du->fullLength)) {}
    cur = atomic_load(&g_min_frame);
    while ((cur < 0 || du->fullLength < cur) && !atomic_compare_exchange_weak(&g_min_frame, &cur, du->fullLength)) {}
  }
#ifdef BUFFER_TYPE_LOST
  {
    int lost = 0, run = 0;
    for (PLENTRY e = du->bufferList; e; e = e->next) {
      if (e->bufferType == BUFFER_TYPE_LOST) {
        lost++;
        run++;
      } else {
        run = 0; /* a LOST run followed by data is an interior hole */
      }
  #ifdef BUFFER_TYPE_RECORD_START
      if (e->bufferType == BUFFER_TYPE_RECORD_START) atomic_fetch_add(&g_record_starts, 1);
  #endif
    }
    atomic_fetch_add(&g_lost_buffers, lost);
    if (lost) atomic_fetch_add(&g_lost_frames, 1);
    if (run) {
      atomic_fetch_add(&g_lost_tail_buffers, run);
      atomic_fetch_add(&g_lost_tail_frames, 1);
    }
    if (lost - run) {
      atomic_fetch_add(&g_lost_interior_buffers, lost - run);
      atomic_fetch_add(&g_lost_interior_frames, 1);
    }
  }
#endif
#ifdef HAVE_PYROWAVECRITICALPACKETS
  if (du->pyrowaveCriticalPackets) atomic_fetch_add(&g_crit_frames, 1);
#endif
  if (du->frameType == FRAME_TYPE_IDR) {
    atomic_fetch_add(&g_idr, 1);
  }
  if (g_dump) {
    for (PLENTRY e = du->bufferList; e; e = e->next) {
      fwrite(e->data, 1, (size_t) e->length, g_dump);
    }
  }
  return DR_OK;
}

static int ar_init(int audioConfiguration, const POPUS_MULTISTREAM_CONFIGURATION opus, void *ctx, int arFlags) {
  g_audio_cfg = audioConfiguration;
  printf("E2E audio_init config=0x%x samplerate=%d channels=%d\n", audioConfiguration, opus ? opus->sampleRate : 0,
         opus ? opus->channelCount : 0);
  fflush(stdout);
  return 0;
}

static void ar_sample(char *data, int len) {
  atomic_fetch_add(&g_audio, 1);
}

static void cl_stage_failed(int stage, int err) {
  printf("E2E stage_failed stage=%s error=%d\n", LiGetStageName(stage), err);
  fflush(stdout);
}

static void cl_started(void) {
  atomic_store(&g_started, 1);
  printf("E2E connection_started\n");
  fflush(stdout);
}

static void cl_terminated(int err) {
  atomic_store(&g_term_code, err);
  atomic_store(&g_terminated, 1);
  printf("E2E connection_terminated error=%d\n", err);
  fflush(stdout);
}

/* common-c internal (Connection.c): the SS_ENC_* features negotiated for this session; 0x02 = video */
extern uint32_t EncryptionFeaturesEnabled;

#define LOGPFX(p) (strncmp(fmt, p, sizeof(p) - 1) == 0)
static void count_log(const char *fmt, va_list ap) {
  if (LOGPFX("Recovered %d video data shards")) {
    atomic_fetch_add(&g_fec_recovered_frames, 1);
    atomic_fetch_add(&g_fec_recovered_shards, va_arg(ap, int));
  } else if (LOGPFX("Unrecoverable frame")) {
    atomic_fetch_add(&g_unrecoverable, 1);
  } else if (LOGPFX("IDR frame request sent")) {
    atomic_fetch_add(&g_idr_requests, 1);
  } else if (LOGPFX("Invalidate reference frame request sent")) {
    atomic_fetch_add(&g_rfi_requests, 1);
  } else if (LOGPFX("Network dropped 1 frame ")) {
    atomic_fetch_add(&g_net_dropped_frames, 1);
  } else if (LOGPFX("Network dropped %d frames")) {
    atomic_fetch_add(&g_net_dropped_frames, va_arg(ap, int));
  } else if (LOGPFX("Waiting for IDR frame")) {
    atomic_fetch_add(&g_idr_waits, 1);
  } else if (LOGPFX("Delivering frame %u (block %d of %d) without %u of %u data packets (%s)")) {
    (void) va_arg(ap, unsigned int);
    (void) va_arg(ap, int);
    (void) va_arg(ap, int);
    unsigned int lost = va_arg(ap, unsigned int);
    (void) va_arg(ap, unsigned int);
    const char *reason = va_arg(ap, const char *);
    if (reason && strstr(reason, "tail")) {
      atomic_fetch_add(&g_pw_tail_frames, 1);
      atomic_fetch_add(&g_pw_tail_packets, (int) lost);
    } else {
      atomic_fetch_add(&g_pw_other_frames, 1);
      atomic_fetch_add(&g_pw_other_packets, (int) lost);
    }
  }
}

static void cl_status(int status) {
  if (status == CONN_STATUS_POOR) atomic_fetch_add(&g_status_poor, 1);
  printf("E2E connection_status status=%s\n", status == CONN_STATUS_POOR ? "poor" : "okay");
  fflush(stdout);
}

static int gap_percentile(int pct) { /* ms; frame gaps are only read after LiStopConnection */
  long need = ((long) g_gaps * pct + 99) / 100, seen = 0;
  for (int i = 0; i < GAP_BUCKETS; i++) {
    seen += g_gap_hist[i];
    if (seen >= need && need > 0) return i;
  }
  return -1;
}

static int gaps_over(int ms) {
  int n = 0;
  for (int i = ms + 1; i < GAP_BUCKETS; i++) n += g_gap_hist[i];
  return n;
}

static void cl_log(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  count_log(fmt, ap);
  va_end(ap);
  if (!g_verbose) {
    return;
  }
  va_start(ap, fmt);
  fputs("common-c: ", stderr);
  vfprintf(stderr, fmt, ap);
  va_end(ap);
}

static int g_input_sent, g_input_errors;

/*
 * --input SPEC: comma-separated operations sent through common-c once the stream runs
 * (1 s after connect, 100 ms apart so the host sees separate, un-batched packets):
 *   wait:MS                 extra pause
 *   key:VK[:MODS]           key down + up (VK = Windows virtual-key code, sent as 0x8000|VK like moonlight-qt)
 *   rel:DX:DY               relative mouse move
 *   abs:X:Y:REFW:REFH       absolute mouse position
 *   btn:N                   mouse button N press + release (1 left, 2 middle, 3 right)
 *   scroll:AMT hscroll:AMT  high-resolution vertical / horizontal scroll (120 = one click)
 *   text:STRING             UTF-8 text (no ',' or ':')
 *   pad:N:BUTTONS           controller N arrival (Xbox type) + one state packet with BUTTONS held
 * Each prints "E2E input op=<op> rc=<common-c return code>".
 */
static void run_input(const char *spec) {
  char *copy = strdup(spec), *save = NULL;
  usleep(1000 * 1000);
  for (char *op = strtok_r(copy, ",", &save); op && !atomic_load(&g_terminated); op = strtok_r(NULL, ",", &save)) {
    long v[4] = {0, 0, 0, 0};
    char name[16] = {0};
    const char *args = strchr(op, ':');
    size_t nlen = args ? (size_t) (args - op) : strlen(op);
    int rc = -1000;
    if (nlen >= sizeof(name)) nlen = sizeof(name) - 1;
    memcpy(name, op, nlen);
    if (args && strcmp(name, "text") != 0) {
      const char *q = args;
      for (int i = 0; i < 4 && q; i++) {
        v[i] = strtol(q + 1, NULL, 0);
        q = strchr(q + 1, ':');
      }
    }
    if (strcmp(name, "wait") == 0) {
      usleep((useconds_t) v[0] * 1000);
      continue;
    } else if (strcmp(name, "key") == 0) {
      rc = LiSendKeyboardEvent((short) (0x8000 | v[0]), KEY_ACTION_DOWN, (char) v[1]);
      usleep(50 * 1000);
      if (rc == 0) rc = LiSendKeyboardEvent((short) (0x8000 | v[0]), KEY_ACTION_UP, (char) v[1]);
    } else if (strcmp(name, "rel") == 0) {
      rc = LiSendMouseMoveEvent((short) v[0], (short) v[1]);
    } else if (strcmp(name, "abs") == 0) {
      rc = LiSendMousePositionEvent((short) v[0], (short) v[1], (short) v[2], (short) v[3]);
    } else if (strcmp(name, "btn") == 0) {
      rc = LiSendMouseButtonEvent(BUTTON_ACTION_PRESS, (int) v[0]);
      usleep(50 * 1000);
      if (rc == 0) rc = LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE, (int) v[0]);
    } else if (strcmp(name, "scroll") == 0) {
      rc = LiSendHighResScrollEvent((short) v[0]);
    } else if (strcmp(name, "hscroll") == 0) {
      rc = LiSendHighResHScrollEvent((short) v[0]);
    } else if (strcmp(name, "text") == 0 && args) {
      rc = LiSendUtf8TextEvent(args + 1, (unsigned int) strlen(args + 1));
    } else if (strcmp(name, "pad") == 0) {
      rc = LiSendControllerArrivalEvent((uint8_t) v[0], (uint16_t) (1 << v[0]), LI_CTYPE_XBOX, 0xFFFF, 0);
      usleep(50 * 1000);
      if (rc == 0) rc = LiSendMultiControllerEvent((short) v[0], (short) (1 << v[0]), (int) v[1], 0, 0, 0, 0, 0, 0);
    }
    g_input_sent++;
    if (rc != 0) g_input_errors++;
    printf("E2E input op=%s rc=%d\n", op, rc);
    fflush(stdout);
    usleep(100 * 1000);
  }
  free(copy);
}

static int hexval(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

static void usage(void) {
  fprintf(stderr,
          "usage: e2e-stream --launch-query\n"
          "       e2e-stream --address A --appver V --gfever V --rtsp-url U --scm N --rikey HEX32 --rikeyid N\n"
          "                  [--width 1280 --height 720 --fps 60 --bitrate 10000 --formats 0x1 --seconds 10]\n"
          "                  [--min-frames N --min-audio N --dump-video FILE --verbose]\n"
          "                  [--encryption audio|all|none|MASK]   (ENCFLG_*, default audio; all = video too, like moonlight-qt)\n"
          "                  [--input SPEC]   (wait:MS key:VK[:MODS] rel:DX:DY abs:X:Y:W:H btn:N scroll:N hscroll:N\n"
          "                                    text:S pad:N:BUTTONS, comma-separated)\n"
          "                  [--pyrowave-fallback-bitrate KBPS --audio-codecs MASK]   (fork-only fields)\n");
}

int main(int argc, char **argv) {
  SERVER_INFORMATION si;
  STREAM_CONFIGURATION sc;
  CONNECTION_LISTENER_CALLBACKS cl;
  DECODER_RENDERER_CALLBACKS dr;
  AUDIO_RENDERER_CALLBACKS ar;
  const char *rikey = NULL, *dump = NULL, *input = NULL;
  long rikeyid = 0;
  int seconds = 10, min_frames = 1, min_audio = 0;

  LiInitializeServerInformation(&si);
  LiInitializeStreamConfiguration(&sc);
  sc.width = 1280;
  sc.height = 720;
  sc.fps = 60;
  sc.bitrate = 10000;
  sc.packetSize = 1392;
  sc.streamingRemotely = STREAM_CFG_LOCAL;
  sc.audioConfiguration = AUDIO_CONFIGURATION_STEREO;
  sc.supportedVideoFormats = VIDEO_FORMAT_H264;
  sc.encryptionFlags = ENCFLG_AUDIO;

  for (int i = 1; i < argc; i++) {
    const char *a = argv[i];
    const char *v = (i + 1 < argc) ? argv[i + 1] : NULL;
#define ARG(name) (strcmp(a, name) == 0 && v && (i++, 1))
    if (strcmp(a, "--launch-query") == 0) {
      printf("%s\n", LiGetLaunchUrlQueryParameters());
      return 0;
    } else if (strcmp(a, "--verbose") == 0) {
      g_verbose = 1;
    } else if (ARG("--address")) si.address = v;
    else if (ARG("--appver")) si.serverInfoAppVersion = v;
    else if (ARG("--gfever")) si.serverInfoGfeVersion = v;
    else if (ARG("--rtsp-url")) si.rtspSessionUrl = v;
    else if (ARG("--scm")) si.serverCodecModeSupport = (int) strtol(v, NULL, 0);
    else if (ARG("--width")) sc.width = atoi(v);
    else if (ARG("--height")) sc.height = atoi(v);
    else if (ARG("--fps")) sc.fps = atoi(v);
    else if (ARG("--bitrate")) sc.bitrate = atoi(v);
    else if (ARG("--formats")) sc.supportedVideoFormats = (int) strtol(v, NULL, 0);
    else if (ARG("--rikey")) rikey = v;
    else if (ARG("--rikeyid")) rikeyid = strtol(v, NULL, 0);
    else if (ARG("--seconds")) seconds = atoi(v);
    else if (ARG("--min-frames")) min_frames = atoi(v);
    else if (ARG("--min-audio")) min_audio = atoi(v);
    else if (ARG("--dump-video")) dump = v;
    else if (ARG("--input")) input = v;
    else if (ARG("--encryption")) {
      sc.encryptionFlags = strcmp(v, "all") == 0 ? ENCFLG_ALL : strcmp(v, "audio") == 0 ? ENCFLG_AUDIO
                         : strcmp(v, "none") == 0 ? ENCFLG_NONE : (int) strtol(v, NULL, 0);
    }
    else if (ARG("--pyrowave-fallback-bitrate")) {
#ifdef HAVE_PYROWAVEFALLBACKBITRATE
      sc.pyrowaveFallbackBitrate = atoi(v);
#else
      fprintf(stderr, "e2e-stream: common-c lacks pyrowaveFallbackBitrate\n");
      return 65;
#endif
    } else if (ARG("--audio-codecs")) {
#ifdef HAVE_SUPPORTEDAUDIOCODECS
      sc.supportedAudioCodecs = (int) strtol(v, NULL, 0);
#else
      fprintf(stderr, "e2e-stream: common-c lacks supportedAudioCodecs\n");
      return 65;
#endif
    }
    else {
      usage();
      return 64;
    }
#undef ARG
  }
  if (!si.address || !si.serverInfoAppVersion || !rikey || strlen(rikey) != 32) {
    usage();
    return 64;
  }
  for (int i = 0; i < 16; i++) {
    int hi = hexval(rikey[2 * i]), lo = hexval(rikey[2 * i + 1]);
    if (hi < 0 || lo < 0) {
      usage();
      return 64;
    }
    sc.remoteInputAesKey[i] = (char) (hi << 4 | lo);
  }
  memset(sc.remoteInputAesIv, 0, sizeof(sc.remoteInputAesIv));
  {
    uint32_t id = (uint32_t) rikeyid;
    sc.remoteInputAesIv[0] = (char) (id >> 24);
    sc.remoteInputAesIv[1] = (char) (id >> 16);
    sc.remoteInputAesIv[2] = (char) (id >> 8);
    sc.remoteInputAesIv[3] = (char) id;
  }
  if (dump && !(g_dump = fopen(dump, "wb"))) {
    perror(dump);
    return 64;
  }

  LiInitializeConnectionCallbacks(&cl);
  cl.stageFailed = cl_stage_failed;
  cl.connectionStarted = cl_started;
  cl.connectionTerminated = cl_terminated;
#ifdef HAVE_SET_LOGGING_CALLBACK
  LiSetLoggingCallback(cl_log); /* common-c after upstream ec96ea0 */
#else
  cl.logMessage = cl_log;
#endif
  cl.connectionStatusUpdate = cl_status;
  LiInitializeVideoCallbacks(&dr);
  dr.setup = dr_setup;
  dr.submitDecodeUnit = dr_submit;
  dr.capabilities = CAPABILITY_DIRECT_SUBMIT;
  LiInitializeAudioCallbacks(&ar);
  ar.init = ar_init;
  ar.decodeAndPlaySample = ar_sample;
  ar.capabilities = CAPABILITY_DIRECT_SUBMIT;

  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  int rc = LiStartConnection(&si, &sc, &cl, &dr, &ar, NULL, 0, NULL, 0);
  clock_gettime(CLOCK_MONOTONIC, &t1);
  long connect_ms = (t1.tv_sec - t0.tv_sec) * 1000 + (t1.tv_nsec - t0.tv_nsec) / 1000000;
  if (rc != 0) {
    printf("E2E result=connect_failed rc=%d connect_ms=%ld\n", rc, connect_ms);
    if (g_dump) fclose(g_dump);
    return 2;
  }
#ifdef HAVE_NEGOTIATED_GETTERS
  int negotiated = LiGetNegotiatedVideoFormat();
  int negotiated_audio = LiGetNegotiatedAudioCodec();
#else
  int negotiated = g_setup_format, negotiated_audio = 0;
#endif
  printf("E2E connected connect_ms=%ld negotiated_format=0x%x negotiated_audio_codec=%d\n", connect_ms, negotiated,
         negotiated_audio);
  fflush(stdout);

  if (input) {
    run_input(input);
  }
  for (int s = 0; s < seconds * 10 && !atomic_load(&g_terminated); s++) {
    usleep(100 * 1000);
    if (s % 10 == 9) {
      struct timespec now;
      clock_gettime(CLOCK_REALTIME, &now);
      uint32_t trtt = 0, trtt_var = 0;
      if (!LiGetEstimatedRttInfo(&trtt, &trtt_var)) trtt = 0;
      printf("E2E tick t=%d frames=%d audio=%d ms=%lld idr_req=%d unrecov=%d rtt=%u\n", (s + 1) / 10, atomic_load(&g_frames),
             atomic_load(&g_audio), (long long) now.tv_sec * 1000 + now.tv_nsec / 1000000,
             atomic_load(&g_idr_requests), atomic_load(&g_unrecoverable), trtt);
      fflush(stdout);
    }
  }
  int terminated = atomic_load(&g_terminated);
  uint32_t rtt = 0, rtt_var = 0;
  if (!LiGetEstimatedRttInfo(&rtt, &rtt_var)) rtt = rtt_var = 0;
  unsigned audio_fec_recovered = 0, audio_fec_failed = 0;
#ifdef HAVE_RTP_AUDIO_STATS
  {
    RTP_AUDIO_STATS as;
    memset(&as, 0, sizeof(as));
    LiGetRTPAudioStats(&as);
    audio_fec_recovered = as.packetCountFecRecovered;
    audio_fec_failed = as.packetCountFecFailed;
  }
#endif
  int video_encrypted = (EncryptionFeaturesEnabled & 0x02) != 0;
  LiStopConnection();
  printf("E2E netstats video_encrypted=%d fec_recovered_frames=%d fec_recovered_shards=%d unrecoverable_frames=%d idr_requests=%d "
         "rfi_requests=%d net_dropped_frames=%d idr_waits=%d status_poor=%d rtt_ms=%u rtt_var_ms=%u "
         "gap_p50_ms=%d gap_p99_ms=%d gap_max_ms=%d gaps_over_50ms=%d gaps_over_100ms=%d gaps_over_250ms=%d "
         "audio_fec_recovered=%u audio_fec_failed=%u\n",
         video_encrypted, atomic_load(&g_fec_recovered_frames), atomic_load(&g_fec_recovered_shards), atomic_load(&g_unrecoverable),
         atomic_load(&g_idr_requests), atomic_load(&g_rfi_requests), atomic_load(&g_net_dropped_frames),
         atomic_load(&g_idr_waits), atomic_load(&g_status_poor), rtt, rtt_var, gap_percentile(50), gap_percentile(99),
         g_gap_max_ms, gaps_over(50), gaps_over(100), gaps_over(250), audio_fec_recovered, audio_fec_failed);
  if (g_dump) fclose(g_dump);

  int frames = atomic_load(&g_frames), audio = atomic_load(&g_audio);
  int ok = !terminated && frames >= min_frames && audio >= min_audio;
  printf("E2E result=%s frames=%d idr=%d bytes=%ld audio=%d negotiated_format=0x%x setup_format=0x%x "
         "setup_size=%dx%d setup_fps=%d audio_config=0x%x terminated=%d term_code=%d connect_ms=%ld "
         "input_sent=%d input_errors=%d min_frame_bytes=%d max_frame_bytes=%d lost_buffers=%d lost_frames=%d "
         "record_starts=%d critical_frames=%d partial_tail_frames=%d partial_tail_packets=%d "
         "partial_other_frames=%d partial_other_packets=%d lost_tail_frames=%d lost_tail_buffers=%d "
         "lost_interior_frames=%d lost_interior_buffers=%d\n",
         ok ? "ok" : "threshold_miss", frames, atomic_load(&g_idr), atomic_load(&g_bytes), audio, negotiated,
         g_setup_format, g_setup_w, g_setup_h, g_setup_fps, g_audio_cfg, terminated, atomic_load(&g_term_code),
         connect_ms, g_input_sent, g_input_errors, atomic_load(&g_min_frame), atomic_load(&g_max_frame),
         atomic_load(&g_lost_buffers), atomic_load(&g_lost_frames), atomic_load(&g_record_starts),
         atomic_load(&g_crit_frames), atomic_load(&g_pw_tail_frames), atomic_load(&g_pw_tail_packets),
         atomic_load(&g_pw_other_frames), atomic_load(&g_pw_other_packets), atomic_load(&g_lost_tail_frames),
         atomic_load(&g_lost_tail_buffers), atomic_load(&g_lost_interior_frames), atomic_load(&g_lost_interior_buffers));
  return ok ? 0 : 3;
}
