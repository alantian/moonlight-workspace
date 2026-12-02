# E2E runtime image for the real moonlight-qt binary (tests/qt-headless.sh).
# BASE is the image tools/build-qt.sh built the binary in (it links that image's
# Qt / FFmpeg / SDL), plus an X server for SDL's window (the SDL "dummy" video
# driver cannot host any of moonlight-qt's renderers), gdb for crash backtraces and Mesa lavapipe
# (vulkan-swrast, CPU Vulkan) for the PyroWave decode test (tests/qt-pyrowave.sh; moonlight-qt only uses
# a CPU Vulkan device with PLVK_ALLOW_SOFTWARE=1, so the other tests keep their renderers).
ARG BASE=localhost/moonlight-qt-build:latest
FROM ${BASE}
RUN pacman -Sy --noconfirm --needed xorg-server-xvfb xorg-xdpyinfo gdb procps-ng vulkan-swrast vulkan-icd-loader \
 && pacman -Scc --noconfirm
