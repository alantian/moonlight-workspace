# shellcheck shell=bash
# hosts: vibeshine
# tags: slow
# shared-host: no
# groups: android lavapipe
# client: android
# desc: real moonlight-android decodes PyroWave in the emulator (SwiftShader Vulkan) from a dedicated Vibeshine on lavapipe (test-only layer): the flow of android-headless with Video format PyroWave at 720p30; heartbeats must decode + render. Same SKIPs as android-headless
#
# Host: like tests/pyrowave-stream.sh (VIBESHINE_E2E_ALLOW_CPU_VULKAN=1, host/e2e-lavapipe-layer.c).
# Client: tests/android-headless.sh (sourced; same emulator, reused within a run) with the app's
# Video format setting on PyroWave (forcepyrowave). The app decodes PyroWave in its Vulkan renderer.
# The default emulator (-gpu swiftshader_indirect) can't: the app's PyroWave probe fails there
# (pyrowave_decoder_create -2 on SwiftShader). So this test boots its own emulator with -gpu host on
# the container's Mesa lavapipe (AND_GPU=lavapipe, see and_start_emulator): the guest gets an
# llvmpipe Vulkan 1.3 device (subgroup size 8). Knobs as android-headless; E2E_PYROWAVE_FPS (default 30).

# shellcheck source=android-headless.sh
. "$E2E_DIR/tests/android-headless.sh"

e2e_test() {
    local h
    AND_GPU=lavapipe
    AND_VIDEO_FORMAT=forcepyrowave
    AND_FPS="${E2E_PYROWAVE_FPS:-30}"
    AND_BITRATE=100000
    AND_CODEC_DESC="PyroWave decoded in the Vulkan renderer"
    AND_CODEC_RE='Decoding PyroWave in the Vulkan renderer'
    AND_MIN_DECODED=$(( AND_FPS * 10 / 4 ))   # 10 s at a quarter of the requested rate
    AND_MIN_RENDERED=$AND_MIN_DECODED
    # the prerequisite SKIPs of android-headless come first: no host is started on a machine without them
    [ "${E2E_ANDROID:-1}" != 0 ] || e2e_skip "disabled (E2E_ANDROID=0; tools/merge-feature.sh sets it for non-Android merges)"
    [ -r /dev/kvm ] && [ -w /dev/kvm ] || e2e_skip "no usable /dev/kvm (KVM is needed for the x86_64 emulator)"
    h="$(e2e_host_start vibeshine "" VIBESHINE_E2E_ALLOW_CPU_VULKAN=1)" || { e2e_expect "lavapipe host starts" false; e2e_done; }
    AND_TARGET="$h"
    and_main
    e2e_host_stop "$h"
    "$E2E_ENGINE" logs "$AND_CTR" >"$E2E_ART/emulator.log" 2>&1 || true
    # Known blocker (emulator 37.3, backlog e2e-android-pyrowave): the emulator's gfxstream host
    # aborts once the app's PyroWave Vulkan path starts ("FATAL | Failed to unbox VkSampler
    # 0x1cdc0de", the Vulkan loader magic), which kills the emulator mid-stream. That is not a
    # client result, so it is a SKIP; any other failure stays a FAIL.
    if grep -q 'FATAL.*Failed to unbox' "$E2E_ART/emulator.log"; then
        e2e_skip "emulator gfxstream aborted in the app's PyroWave Vulkan path ($(grep -o 'Failed to unbox [A-Za-z]* [0-9a-fx]*' "$E2E_ART/emulator.log" | head -1); backlog e2e-android-pyrowave)"
    fi
    e2e_expect "stream: PyroWave decoder running at 1280x720" grep -F 'Decoding 1280x720 ' "$AND_LOGCAT"
    e2e_expect "host: PyroWave at $AND_FPS FPS" grep -E "PyroWave pacing: .* at $AND_FPS fps," "$E2E_ART/$h.log"
    e2e_expect "host: PyroWave encoder ready on Vulkan (lavapipe)" grep -F "PyroWave encoder ready (Linux Vulkan)" "$E2E_ART/$h.log"
    e2e_expect "host: no PyroWave errors" sh -c "! grep -E 'Error: PyroWave' '$E2E_ART/$h.log'"
    e2e_done
}
