# Experimental E2E host image: stock Sunshine or Vibeshine from the projects'
# official Arch release packages, headless (Xvfb + x11 capture + libx264).
# Build context: a directory containing the downloaded *.pkg.tar.zst (see host.sh).
# Stage 1: the test-pattern X client (tools/e2e/host/e2e-xapp.c) and the TEST-ONLY lavapipe Vulkan
# layer (host/e2e-lavapipe-layer.c, inert unless VIBESHINE_E2E_ALLOW_CPU_VULKAN=1), built here so the
# host image needs no compiler.
FROM docker.io/library/archlinux:latest AS xapp
RUN pacman -Syu --noconfirm --needed gcc libx11 xorgproto vulkan-headers && pacman -Scc --noconfirm
COPY e2e-xapp.c e2e-lavapipe-layer.c /src/
RUN gcc -O2 -Wall -o /e2e-xapp /src/e2e-xapp.c -lX11 \
 && gcc -O2 -Wall -Werror -shared -fPIC -fvisibility=hidden -o /libe2e-lavapipe-layer.so /src/e2e-lavapipe-layer.c

FROM docker.io/library/archlinux:latest
ARG PKG
RUN pacman -Syu --noconfirm --needed xorg-server-xvfb xorg-xdpyinfo xorg-xrandr xorg-xsetroot \
      pulseaudio vulkan-swrast mesa curl jq openssl openssl-3 procps-ng iproute2 \
 && pacman -Scc --noconfirm
COPY ${PKG} /tmp/
# --noscriptlet: the packages' install hooks set file caps / udev / systemd units,
# none of which apply in an unprivileged test container.
RUN pacman -U --noconfirm --noscriptlet /tmp/${PKG} && rm /tmp/${PKG} && pacman -Scc --noconfirm
RUN useradd -m -u 1000 host
COPY entrypoint.sh /entrypoint.sh
COPY --from=xapp /e2e-xapp /usr/local/bin/e2e-xapp
COPY --from=xapp /libe2e-lavapipe-layer.so /usr/local/lib/libe2e-lavapipe-layer.so
COPY e2e-lavapipe-layer.json /usr/share/vulkan/implicit_layer.d/e2e-lavapipe-layer.json
# The remote Android runner also builds with classic Docker.
RUN chmod 0755 /entrypoint.sh /usr/local/bin/e2e-xapp /usr/local/lib/libe2e-lavapipe-layer.so \
 && chmod 0644 /usr/share/vulkan/implicit_layer.d/e2e-lavapipe-layer.json
USER host
WORKDIR /home/host
EXPOSE 47984-47990/tcp 48010/tcp 47998-48010/udp
ENTRYPOINT ["/entrypoint.sh"]
