# A clean desktop-like Fedora for smoke-testing the AppImage: no Mono, no Ruby,
# no GTK 2, no Java. Just an X server (Xvfb, invisible), OpenGL in software
# (Mesa), fonts, the MIME database every desktop has (GTK recognizes PNG files
# with it), and tools to click and take screenshots.
# packaging/docker.sh picks the registry.
ARG REGISTRY=docker.io/library
FROM $REGISTRY/fedora:latest
RUN dnf install -y --setopt=install_weak_deps=False \
        xorg-x11-server-Xvfb xdotool xwd xrandr mesa-dri-drivers mesa-libGL \
        libXcursor libXrandr libXi libXxf86vm libXtst alsa-lib dejavu-sans-fonts fontconfig shared-mime-info procps-ng \
    && dnf clean all
