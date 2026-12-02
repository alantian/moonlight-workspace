#!/bin/bash
# Container entrypoint: Xvfb + null pulse sink + host binary with test config.
# Env: HOST_BIN (sunshine|vibeshine), E2E_USER/E2E_PASS (web UI creds), RES (WxH), EXTRA_CONF (lines),
# APPS_JSON (apps.json content), LOG_LEVEL, AUDIO_SINK,
# VIBESHINE_E2E_ALLOW_CPU_VULKAN=1 (TEST-ONLY: PyroWave on Mesa lavapipe via host/e2e-lavapipe-layer.c).
set -eu
HOST_BIN=${HOST_BIN:-sunshine}
RES=${RES:-1280x720}
export DISPLAY=:99
Xvfb :99 -screen 0 "${RES}x24" -nolisten tcp >/tmp/xvfb.log 2>&1 &
for _ in $(seq 50); do xdpyinfo >/dev/null 2>&1 && break; sleep 0.1; done
# something moving on screen so the encoder produces non-idle frames
( while true; do xsetroot -solid "#$(printf '%06x' $((RANDOM*RANDOM % 16777215)))" 2>/dev/null || true; sleep 0.05; done ) &
export XDG_RUNTIME_DIR=/tmp/xdg; mkdir -p "$XDG_RUNTIME_DIR"; chmod 0700 "$XDG_RUNTIME_DIR"
pulseaudio --daemonize=yes --exit-idle-time=-1 --disallow-exit -n \
  --load="module-native-protocol-unix" --load="module-null-sink sink_name=e2e" >/tmp/pulse.log 2>&1 || true
CONF_DIR=$HOME/.config/$HOST_BIN
mkdir -p "$CONF_DIR"
# APPS_JSON: the whole apps.json to use instead of the package default (tests that launch a real app)
if [ -n "${APPS_JSON:-}" ]; then
  printf '%s\n' "$APPS_JSON" >"$CONF_DIR/e2e-apps.json"
  EXTRA_CONF="file_apps = $CONF_DIR/e2e-apps.json
${EXTRA_CONF:-}"
fi
# PyroWave on lavapipe: the implicit layer (enabled by the same env var) reports lavapipe as a GPU
# whose render node is /dev/null; point Vibeshine's capture render device there to match.
# PyroWave's encoder needs a subgroup size of 16, 32 or 64; lavapipe's is 8 on AVX2 CPUs unless its
# vector width is raised (a Mesa option, no code change).
if [ "${VIBESHINE_E2E_ALLOW_CPU_VULKAN:-0}" = 1 ]; then
  export LP_NATIVE_VECTOR_WIDTH=${LP_NATIVE_VECTOR_WIDTH:-512}
  EXTRA_CONF="adapter_name = /dev/null
${EXTRA_CONF:-}"
fi
cat >"$CONF_DIR/e2e.conf" <<CONF
capture = x11
encoder = software
sw_preset = ultrafast
audio_sink = ${AUDIO_SINK:-e2e}
origin_web_ui_allowed = wan
system_tray = disabled
min_log_level = ${LOG_LEVEL:-info}
${EXTRA_CONF:-}
CONF
"$HOST_BIN" "$CONF_DIR/e2e.conf" --creds "${E2E_USER:-e2e}" "${E2E_PASS:-e2e}" || true
exec "$HOST_BIN" "$CONF_DIR/e2e.conf"
