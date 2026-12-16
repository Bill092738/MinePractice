#!/usr/bin/env bash
# Builds dist/MinePractice-<version>-x86_64.AppImage.
#
# Needs the .NET SDK and Mono (to build the UI, as for development) and Docker.
# Everything else happens in an Ubuntu 22.04 container (packaging/linux), so the
# AppImage runs on distros at least as new as that. Downloads (Ruby's source,
# linuxdeploy) are cached in .cache/packaging.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/packaging/docker.sh"
version=$("$root/packaging/version.sh")
echo "Building MinePractice $version AppImage"

dotnet build -c Release "$root/src/MinePractice/MinePractice.csproj" -nologo -v q

docker_build minepractice-appimage-builder "$root/packaging/linux"

mkdir -p "$root/dist" "$root/.cache/packaging"
docker run --rm \
  -u "$(id -u):$(id -g)" -e HOME=/tmp -e VERSION="$version" \
  -v "$root:/src:ro" -v "$root/dist:/dist" -v "$root/.cache/packaging:/cache" \
  minepractice-appimage-builder /src/packaging/linux/make-appimage.sh

echo "Done: dist/MinePractice-$version-x86_64.AppImage"
