# E2E runtime image for the real moonlight-android app (tests/android-headless.sh): the Android
# emulator + adb from the host's Android SDK (mounted read-only at /sdk, not baked in), headless
# with KVM (--device /dev/kvm), on the run's e2e network so the guest reaches the host containers
# through the emulator's user-mode NAT. Only the shared libraries the SDK's emulator links
# against, plus python for reading uiautomator dumps.
FROM docker.io/library/archlinux:latest
RUN pacman -Sy --noconfirm --needed gperftools libx11 libxcb libxext libxrender libxi libxtst \
        libxkbfile libxcomposite libxcursor libxdamage libxrandr libxfixes libxkbcommon-x11 \
        nss libpulse libdrm mesa libglvnd libbsd e2fsprogs procps-ng python iproute2 \
 && pacman -Scc --noconfirm
