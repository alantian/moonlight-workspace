# E2E client image: toolchain + Python deps + the harness client files.
# moonlight-common-c and e2e-stream are compiled at test time from a read-only
# mounted checkout, so the image never needs rebuilding when common-c changes.
# ffmpeg is there for picture-content tests.
FROM docker.io/library/archlinux:latest
RUN pacman -Syu --noconfirm --needed gcc make cmake openssl python python-cryptography ffmpeg \
      iproute2 procps-ng \
 && pacman -Scc --noconfirm
COPY e2e_client.py e2e_video_check.py e2e-stream.c CMakeLists.txt /opt/e2e-client/
# Keep the sources readable under restrictive checkout umasks and classic Docker.
RUN chmod 0644 /opt/e2e-client/*
