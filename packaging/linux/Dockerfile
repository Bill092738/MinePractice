# Build environment for the Linux AppImage.
#
# Ubuntu 22.04 on purpose: an AppImage only runs on systems whose glibc is at
# least as new as the one it was built against, so building on an older,
# still-supported distro makes the AppImage run on more systems.
# packaging/docker.sh picks the registry.
ARG REGISTRY=docker.io/library
FROM $REGISTRY/ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        mono-runtime libmono-system-core4.0-cil libmono-system-xml4.0-cil \
        libmono-system-xml-linq4.0-cil libmono-system-net-http4.0-cil libmono-windowsbase4.0-cil \
        libmono-system-windows-forms4.0-cil libmono-system-runtime-serialization4.0-cil \
        libmono-system-data4.0-cil libmono-system-configuration4.0-cil libmono-cairo4.0-cil \
        libmono-system-numerics4.0-cil libmono-microsoft-csharp4.0-cil \
        gtk-sharp2 libgtk2.0-0 \
        build-essential autoconf bison libssl-dev libyaml-dev zlib1g-dev libffi-dev libreadline-dev \
        ca-certificates curl file xz-utils squashfs-tools desktop-file-utils \
        xvfb xauth x11-apps imagemagick fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
