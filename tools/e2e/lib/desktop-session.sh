#!/usr/bin/env bash
# Runs on the test desktop. stdout carries only the stream log.
set -euo pipefail
[[ "$1" =~ ^/tmp/moonlight-e2e\.[a-zA-Z0-9]{8}$ ]] || exit 1
cd "$1"
endpoint=$2
pin=$3
exec 9>"$XDG_RUNTIME_DIR/moonlight-e2e.lock"
# The controller is already waiting to submit a PIN. Do not queue behind a
# different devbox for longer than the pairing window.
flock -n 9 || { echo "desktop already in use" >&2; exit 1; }
job="$PWD"
pid=
cleanup() {
    if [ -n "$pid" ]; then kill -KILL "$pid" 2>/dev/null || true; fi
    # Remove the pairing identity even if SSH goes away.
    rm -rf -- "$job"
}
trap cleanup EXIT
trap 'exit 1' TERM HUP INT
# Import only display variables, never evaluate the session's environment.
while IFS= read -r line; do
    case "$line" in DISPLAY=*|XAUTHORITY=*|WAYLAND_DISPLAY=*) export "${line?}" ;; esac
done < <(systemctl --user show-environment)
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
export HOME="$PWD" XDG_CONFIG_HOME="$PWD/.config" XDG_DATA_HOME="$PWD/.local/share" XDG_CACHE_HOME="$PWD/.cache"
export QT_QPA_PLATFORM=xcb SDL_VIDEODRIVER=x11 SDL_VIDEO_DRIVER=x11
xdpyinfo -display "${DISPLAY:?no active desktop}" | grep dimensions >&2
chmod +x app
./app --appimage-extract >/dev/null
app=./squashfs-root/AppRun
"$app" --version >&2
"$app" --debug pair "$endpoint" --pin "$pin" >&2 &
pid=$!
cert="$XDG_CONFIG_HOME/Moonlight Game Streaming Project/Moonlight.conf"
for ((i=0; i<100; i++)); do
    grep -q 'srvcert=@ByteArray(-----BEGIN' "$cert" 2>/dev/null && break
    kill -0 "$pid"
    sleep 0.3
done
grep -q 'srvcert=@ByteArray(-----BEGIN' "$cert"
kill -TERM "$pid" || true
wait "$pid" || true
pid=
timeout 30 "$app" list "$endpoint" >apps
grep -x Desktop apps >&2
"$app" --debug stream "$endpoint" Desktop --720 --fps 60 --bitrate 8000 \
    --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after >stream.log 2>&1 &
pid=$!
for ((i=0; i<90; i++)); do
    [ "$(grep -c '\[debug\] heartbeat t=' stream.log || true)" -ge 2 ] && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
done
kill -TERM "$pid" || true
rc=0
wait "$pid" || rc=$?
pid=
cat stream.log
[ "$rc" -eq 0 ]
timeout -k 5 30 "$app" --debug quit "$endpoint" >quit.log 2>&1
grep -E 'Executing request: "/cancel"|Quit response: .*<cancel>1</cancel>' quit.log >&2
