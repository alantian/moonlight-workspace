# E2E runtime image for the real moonlight-qt binary (tests/qt-headless.sh).
# BASE is the image tools/build-qt.sh built the binary in (it links that image's
# Qt / FFmpeg / SDL), plus an X server for SDL's window (the SDL "dummy" video
# driver cannot host any of moonlight-qt's renderers) and gdb for crash backtraces.
ARG BASE=localhost/moonlight-qt-build:latest
FROM ${BASE}
RUN pacman -Sy --noconfirm --needed xorg-server-xvfb xorg-xdpyinfo gdb procps-ng \
 && pacman -Scc --noconfirm
