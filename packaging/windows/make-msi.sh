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
#   backend\helper\vcruntime140.dll              the Visual C++ runtime mp-helper needs, app-local
#   backend\java\                                Temurin, the Java runtime for current Minecraft
#   bin\mp.cmd                                   the `mp` command; mp offers to put bin\ on the user's PATH
set -euo pipefail
source /src/packaging/ldc.sh
source /src/packaging/temurin.sh

RUBY_RELEASE=3.4.13-1
RUBY_SHA256=228d698c2311dee6207017634faac64a07b7208cdc7a6a50972c4b19d9153a42
RUBY_URL=https://github.com/oneclick/rubyinstaller2/releases/download/RubyInstaller-$RUBY_RELEASE/rubyinstaller-$RUBY_RELEASE-x64.7z

# Microsoft's Visual C++ Redistributable, for the one DLL of it mp-helper
# uses (D's exception handling on Windows needs vcruntime140.dll). The URL is
# the versioned one https://aka.ms/vc14/vc_redist.x64.exe pointed to; the DLL
# inside is checked too.
VCREDIST_VERSION=14.52.37025
VCREDIST_URL=https://download.visualstudio.microsoft.com/download/pr/c5d455ba-0384-409f-a5c4-c8faba4b0205/7ACA0477C32519E54D888102ECF02495C8C05F83D61858A73BF75958DDC29835/VC_redist.x64.exe
VCREDIST_SHA256=7aca0477c32519e54d888102ecf02495c8c05f83d61858a73bf75958ddc29835
VCRUNTIME_SHA256=79fff492268d30dd8a9b0d36ad40f9fb1128fe9c94f3b1fb5059f31a38584055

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
# A folder of its own, so putting it on PATH adds mp and nothing else.
mkdir -p "$stage/bin"
cp /src/packaging/windows/mp.cmd "$stage/bin/"

step "Adding Temurin ${TEMURIN_RELEASE#jdk-}"
temurin_unpack windows "$stage/backend/java"

step "Building mp-helper with LDC $LDC_VERSION (for Windows)"
ldc_install windows
ldc_build_helper "$stage/backend/helper/mp-helper.exe" --arch=x86_64-windows-msvc

step "Adding vcruntime140.dll $VCREDIST_VERSION"
# Windows looks next to an exe first, so mp-helper works on PCs without the
# Redistributable installed. (ucrtbase.dll, the other C runtime DLL it uses,
# is part of Windows 10 and 11.)
vcredist=/cache/VC_redist-$VCREDIST_VERSION.x64.exe
if [[ ! -f "$vcredist" ]]; then
  curl -fsSL "$VCREDIST_URL" -o "$vcredist.part"
  mv "$vcredist.part" "$vcredist"
fi
echo "$VCREDIST_SHA256  $vcredist" | sha256sum -c --quiet
# The installer is a WiX bundle: an exe followed by two cabinets, its UI and
# its payload. The payload's last cabinet holds the x64 runtime's files,
# named by their MSI file keys.
offset=$(grep -obUaP 'MSCF\x00\x00\x00\x00' "$vcredist" | tail -1 | cut -d: -f1)
rm -rf /tmp/vcredist && mkdir -p /tmp/vcredist
tail -c +"$((offset + 1))" "$vcredist" > /tmp/vcredist/payload.cab
7z x -y -o/tmp/vcredist/payload /tmp/vcredist/payload.cab >/dev/null
for cab in /tmp/vcredist/payload/*; do
  7z e -y -o/tmp/vcredist "$cab" vcruntime140.dll_amd64 >/dev/null 2>&1 || true
done
echo "$VCRUNTIME_SHA256  /tmp/vcredist/vcruntime140.dll_amd64" | sha256sum -c --quiet
cp /tmp/vcredist/vcruntime140.dll_amd64 "$stage/backend/helper/vcruntime140.dll"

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
mkdir -p "$licenses/Temurin"
cp -r "$stage/backend/java/legal" "$stage/backend/java/NOTICE" "$licenses/Temurin/"
ruby_tarball=/cache/ruby-${RUBY_RELEASE%-*}.tar.gz
if [[ ! -f "$ruby_tarball" ]]; then
  echo "missing $ruby_tarball: run packaging/build-appimage.sh once first" >&2; exit 1
fi
tar -xzf "$ruby_tarball" -C "$licenses/Ruby" --strip-components=1 \
  "ruby-${RUBY_RELEASE%-*}/COPYING" "ruby-${RUBY_RELEASE%-*}/BSDL" "ruby-${RUBY_RELEASE%-*}/LEGAL"
find "$stage/backend/ruby" -maxdepth 1 -iname 'LICENSE*' -exec cp {} "$licenses/RubyInstaller/" \;
[[ -n "$(ls "$licenses/RubyInstaller")" ]] || { echo "RubyInstaller license not found" >&2; exit 1; }

step "Building the MSI"
# wixl resolves file paths relative to the .wxs files, and can't take absolute
# ones, so everything it reads sits together in /tmp.
cd /tmp
cp /src/packaging/windows/MinePractice.wxs /src/packaging/icons/minepractice.ico /tmp/
find stage -type f | sort | wixl-heat -p stage/ --component-group AppFiles \
  --var var.StageDir --directory-ref INSTALLDIR > /tmp/files.wxs
out="/dist/MinePractice-$VERSION-x64.msi"
wixl -a x64 -D Version="$VERSION" -D StageDir=stage -D IconFile=minepractice.ico \
  -o "$out" MinePractice.wxs files.wxs
ls -la "$out"
