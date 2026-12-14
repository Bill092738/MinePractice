#!/usr/bin/env bash
# Runs inside the MSI build container (see build-msi.sh). Inputs: the repository
# at /src (read-only), the Windows build of the UI at /build, VERSION; outputs
# the MSI to /dist; caches the portable Ruby in /cache.
#
# Installed layout (%LOCALAPPDATA%\Programs\MinePractice):
#   MinePractice.exe, Perspex and SharpDX DLLs   the UI (.NET Framework 4.8 is part of Windows 10/11)
#   System.*.dll                                 .NET Standard facades the UI's binding redirects need
#                                                (see build/windows-facades.targets)
#   backend\bin\mp, backend\lib\                 the backend's code
#   backend\ruby\                                RubyInstaller's portable Ruby
#   backend\helper\mp-helper.exe                 mp-helper, cross-compiled here with LDC
set -euo pipefail
source /src/packaging/ldc.sh

RUBY_RELEASE=3.4.13-1
RUBY_SHA256=228d698c2311dee6207017634faac64a07b7208cdc7a6a50972c4b19d9153a42
RUBY_URL=https://github.com/oneclick/rubyinstaller2/releases/download/RubyInstaller-$RUBY_RELEASE/rubyinstaller-$RUBY_RELEASE-x64.7z

stage=/tmp/stage
step() { echo "==> $*"; }

ruby_archive=/cache/rubyinstaller-$RUBY_RELEASE-x64.7z
if [[ ! -f "$ruby_archive" ]]; then
  step "Downloading RubyInstaller $RUBY_RELEASE (portable)"
  curl -fsSL "$RUBY_URL" -o "$ruby_archive.part"
  mv "$ruby_archive.part" "$ruby_archive"
fi
echo "$RUBY_SHA256  $ruby_archive" | sha256sum -c --quiet

step "Staging files"
rm -rf "$stage"
mkdir -p "$stage/backend"
cp -r /build/. "$stage/"
rm -f "$stage"/*.pdb
cp -r /src/backend/bin /src/backend/lib "$stage/backend/"
7z x -y -o/tmp/ruby "$ruby_archive" >/dev/null
mv /tmp/ruby/rubyinstaller-$RUBY_RELEASE-x64 "$stage/backend/ruby"
rm -rf "$stage/backend/ruby/"{include,share}

step "Building mp-helper with LDC $LDC_VERSION (for Windows)"
ldc_install windows
ldc_build_helper "$stage/backend/helper/mp-helper.exe" --arch=x86_64-windows-msvc

step "Adding license texts"
# See THIRD-PARTY-NOTICES.md. Ruby's own license texts come from its source
# tarball, which the AppImage build caches.
licenses="$stage/licenses"
mkdir -p "$licenses/Ruby" "$licenses/RubyInstaller"
cp /src/LICENSE "$stage/LICENSE.txt"
cp /src/THIRD-PARTY-NOTICES.md "$stage/"
cp /src/packaging/licenses/*.txt /src/packaging/licenses/windows/*.txt "$licenses/"
cp /src/vendor/perspex/licence.md "$licenses/Perspex.txt"
cp /src/vendor/perspex/src/Perspex.ReactiveUI/src/COPYING "$licenses/ReactiveUI.txt"
cp /src/vendor/sharpdx/LICENSE "$licenses/SharpDX.txt"
cp "$ldc_dir/LICENSE" "$licenses/LDC.txt"
ruby_tarball=/cache/ruby-${RUBY_RELEASE%-*}.tar.gz
if [[ ! -f "$ruby_tarball" ]]; then
  echo "missing $ruby_tarball: run packaging/build-appimage.sh once first" >&2; exit 1
fi
tar -xzf "$ruby_tarball" -C "$licenses/Ruby" --strip-components=1 \
  "ruby-${RUBY_RELEASE%-*}/COPYING" "ruby-${RUBY_RELEASE%-*}/BSDL" "ruby-${RUBY_RELEASE%-*}/LEGAL"
find "$stage/backend/ruby" -maxdepth 1 -iname 'LICENSE*' -exec cp {} "$licenses/RubyInstaller/" \;
[[ -n "$(ls "$licenses/RubyInstaller")" ]] || { echo "RubyInstaller license not found" >&2; exit 1; }

step "Making the icon"
convert /src/packaging/icons/minepractice.png -define icon:auto-resize=256,48,32,16 /tmp/minepractice.ico

step "Building the MSI"
# wixl resolves file paths relative to the .wxs files, and can't take absolute
# ones, so everything it reads sits together in /tmp.
cd /tmp
cp /src/packaging/windows/MinePractice.wxs /tmp/MinePractice.wxs
find stage -type f | sort | wixl-heat -p stage/ --component-group AppFiles \
  --var var.StageDir --directory-ref INSTALLDIR > /tmp/files.wxs
out="/dist/MinePractice-$VERSION-x64.msi"
wixl -a x64 -D Version="$VERSION" -D StageDir=stage -D IconFile=minepractice.ico \
  -o "$out" MinePractice.wxs files.wxs
ls -la "$out"
