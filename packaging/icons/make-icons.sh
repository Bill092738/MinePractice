#!/usr/bin/env bash
# Makes every size of the logo from the pictures in source/, for the
# packages, the launcher and the landing page. Run it after changing one of
# them, and commit the results. Needs Ruby, and Docker for the ImageMagick in
# the MSI build's container (packaging/windows/Dockerfile).
#
#   source/tile.png    the logo: white on a blue tile, in the Windows 8 style
#   source/mark.png    the same on white, without the tile: the landing page
#   source/pixel.png   pixel art, for what the tile is too fine for: icons of
#                      24 pixels and smaller, and Windows' 256-colour icons
set -euo pipefail

if [[ "${1-}" != --in-container ]]; then
  here=$(cd "$(dirname "$0")" && pwd)
  root=$(cd "$here/../.." && pwd)
  source "$root/packaging/docker.sh"
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  docker_build minepractice-msi-builder "$root/packaging/windows"
  docker run --rm -u "$(id -u):$(id -g)" -v "$root:/src" -v "$work:/work" minepractice-msi-builder \
    bash /src/packaging/icons/make-icons.sh --in-container
  # The Windows icon. Windows picks a picture by its size and the screen's colours.
  pictures=()
  for size in 16 32 48; do pictures+=("$size:8:$work/low-$size.rgba"); done
  for size in 16 20 24 32 48 64; do pictures+=("$size:32:$work/$size.rgba"); done
  ruby "$here/make-ico.rb" "$here/minepractice.ico" "${pictures[@]}" "256:png:$here/minepractice.png"
  exit
fi

icons=/src/packaging/icons
site=/src/site/public
cd /work
png=(-strip -define png:compression-level=9 -define png:exclude-chunks=date,time)

tile() { convert "$icons/source/tile.png" -resize "$1x$1" "${png[@]}" "$2"; }
# Box averages whole pixels of the pixel art; other filters blur or ring.
pixel() {
  convert "$icons/source/pixel.png" -filter Box -resize "$1x$1" \
    -background none -gravity center -extent "$1x$1" "${png[@]}" "$2"
}

for size in 16 24; do pixel $size "$icons/minepractice-$size.png"; done
for size in 32 48 96 512; do tile $size "$icons/minepractice-$size.png"; done
tile 256 "$icons/minepractice.png"

# Raw pixels for make-ico.rb. With 256 colours a pixel is there or not, so
# those have no half-transparent edges.
for size in 16 20 24; do pixel $size "$size.png"; done
for size in 32 48 64; do tile $size "$size.png"; done
for size in 16 20 24 32 48 64; do convert "$size.png" -depth 8 "rgba:$size.rgba"; done
for size in 16 32 48; do
  pixel $size "low-$size.png"
  convert "low-$size.png" -channel A -threshold 50% +channel -colors 250 -depth 8 "rgba:low-$size.rgba"
done

# The landing page: the mark for its header, the browser's tab icons, and the
# tile for phones' home screens.
convert "$icons/source/mark.png" -resize x96 "${png[@]}" "$site/logo.png"
convert "$icons/source/mark.png" -resize 240x -background white -gravity center -extent 256x256 "${png[@]}" "$site/icon.png"
for size in 16 32; do pixel $size "$site/icon-$size.png"; done
tile 180 "$site/apple-touch-icon.png"
