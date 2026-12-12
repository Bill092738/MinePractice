# A clean desktop-like Fedora for smoke-testing the AppImage: no Mono, no Ruby,
# no GTK 2, no Java. Just an X server (Xvfb, invisible), OpenGL in software
# (Mesa), fonts, and tools to click and take screenshots.
FROM fedora:latest
RUN dnf install -y --setopt=install_weak_deps=False \
        xorg-x11-server-Xvfb xdotool xwd xrandr mesa-dri-drivers mesa-libGL \
        libXcursor libXrandr libXi libXxf86vm libXtst alsa-lib dejavu-sans-fonts fontconfig procps-ng \
    && dnf clean all
