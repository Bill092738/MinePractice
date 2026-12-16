#!/usr/bin/env bash
# Builds dist/MinePractice-<version>-x64.msi. EXPERIMENTAL: built on Linux and
# not yet tested on Windows.
#
# Needs the .NET SDK and Mono (as for development) and Docker. The UI is built
# here with Perspex's Windows backends (Win32 + Direct2D); the MSI is put
# together in an Ubuntu container with wixl. The portable Ruby is cached in
# .cache/packaging.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/packaging/docker.sh"
version=$("$root/packaging/version.sh")
echo "Building MinePractice $version MSI (experimental)"

build="$root/.cache/packaging/windows-build"
rm -rf "$build"
dotnet build -c Release -p:PerspexBackend=win32 -p:OutputPath="$build/" \
  "$root/src/MinePractice/MinePractice.csproj" -nologo -v q

docker_build minepractice-msi-builder "$root/packaging/windows"

mkdir -p "$root/dist"
docker run --rm \
  -u "$(id -u):$(id -g)" -e HOME=/tmp -e VERSION="$version" \
  -v "$root:/src:ro" -v "$build:/build:ro" -v "$root/dist:/dist" -v "$root/.cache/packaging:/cache" \
  minepractice-msi-builder /src/packaging/windows/make-msi.sh

echo "Done: dist/MinePractice-$version-x64.msi"
