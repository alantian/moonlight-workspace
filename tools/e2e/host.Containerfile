# Experimental E2E host image: stock Sunshine or Vibeshine from the projects'
# official Arch release packages, headless (Xvfb + x11 capture + libx264).
# Build context: a directory containing the downloaded *.pkg.tar.zst (see host.sh).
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
COPY --chmod=0755 entrypoint.sh /entrypoint.sh
USER host
WORKDIR /home/host
EXPOSE 47984-47990/tcp 48010/tcp 47998-48010/udp
ENTRYPOINT ["/entrypoint.sh"]
