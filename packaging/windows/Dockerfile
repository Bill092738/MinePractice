# Build environment for the Windows MSI: wixl (from msitools) builds Windows
# Installer packages on Linux; 7-Zip unpacks the portable Ruby; ImageMagick
# makes the icons (packaging/icons/make-icons.sh); xz unpacks LDC, which cross-compiles mp-helper.
# packaging/docker.sh picks the registry.
ARG REGISTRY=docker.io/library
FROM $REGISTRY/ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        wixl msitools p7zip-full imagemagick ca-certificates curl xz-utils \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
