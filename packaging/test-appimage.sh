#!/usr/bin/env bash
# Smoke-tests dist/MinePractice-<version>-x86_64.AppImage in a clean Fedora
# container on a virtual screen: the launcher starts, and Play starts
# Minecraft 1.8.9. Needs Docker and network access.
#
# The downloads in the launcher's data folder (~/.local/share/minepractice by
# default; set MINEPRACTICE_HOME to use another) are shared with the container,
# so versions you already installed aren't downloaded again. Instances,
# settings and the game folder start empty in a scratch folder, so your own
# are never touched. Screenshots and logs end up in dist/smoke-test/.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/packaging/docker.sh"
version=$("$root/packaging/version.sh")
appimage="$root/dist/MinePractice-$version-x86_64.AppImage"
data="${MINEPRACTICE_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/minepractice}"
out="$root/dist/smoke-test"
[[ -f "$appimage" ]] || { echo "no $appimage; run packaging/build-appimage.sh first" >&2; exit 1; }

docker_build minepractice-smoke-test "$root/packaging/linux/smoke-test"
rm -rf "$out"; mkdir -p "$out" "$data"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
shared=()
for dir in versions libraries assets runtimes; do
  mkdir -p "$data/$dir" "$scratch/$dir"
  shared+=(-v "$data/$dir:/data/$dir")
done

status=0
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e MINEPRACTICE_HOME=/data \
  -v "$appimage:/app/MinePractice.AppImage:ro" -v "$root/packaging/linux/smoke-test:/test:ro" \
  -v "$scratch:/data" "${shared[@]}" -v "$out:/out" \
  minepractice-smoke-test bash /test/run.sh || status=$?
cp "$scratch"/logs/*.log "$out/" 2>/dev/null || true

# Turn the screenshots into PNGs with ImageMagick from the packaging image.
docker run --rm -u "$(id -u):$(id -g)" -v "$out:/out" minepractice-appimage-builder \
  sh -c 'for f in /out/*.xwd; do [ -e "$f" ] && convert "$f" "${f%.xwd}.png" && rm "$f"; done; true'
echo "screenshots and logs: $out"
exit $status
