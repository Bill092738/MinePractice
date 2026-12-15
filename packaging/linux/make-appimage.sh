#!/usr/bin/env bash
# Runs inside the packaging container (see build-appimage.sh). Inputs: the
# repository at /src (read-only), VERSION; outputs the AppImage to /dist, caches
# downloads and the Ruby build in /cache.
#
# The AppDir looks like this:
#   AppRun                       launcher script (packaging/linux/AppRun)
#   usr/bin/mono                 Mono runtime (relocatable: it finds usr/lib/mono and usr/etc/mono itself)
#   usr/lib/mono/                .NET class libraries and the GTK# assemblies
#   usr/lib/*.so*                GTK 2, GTK#'s glue libraries and everything they need
#   usr/lib/minepractice/        MinePractice.exe, Perspex, and backend/ (code, bundled Ruby, helper/mp-helper)
#   usr/share/minepractice/java/ Temurin, the Java runtime for current Minecraft (AppRun points the backend at it)
set -euo pipefail
source /src/packaging/ldc.sh
source /src/packaging/temurin.sh

RUBY_VERSION=3.4.13
RUBY_SHA256=d0d3bf3dd8c224a3c3b7ecd816a0f1b2cbcf4f87b5afcbdbe91d3fef177f351a
LINUXDEPLOY_URL=https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage

app=/tmp/AppDir
ruby_prefix=/cache/ruby-$RUBY_VERSION
export APPIMAGE_EXTRACT_AND_RUN=1  # no FUSE inside containers

step() { echo "==> $*"; }

# Ruby's source, cached and checked (also used for its license texts and by
# the MSI build).
ruby_tarball=/cache/ruby-$RUBY_VERSION.tar.gz
if [[ ! -f "$ruby_tarball" ]]; then
  curl -fsSL "https://cache.ruby-lang.org/pub/ruby/3.4/ruby-$RUBY_VERSION.tar.gz" -o "$ruby_tarball.part"
  mv "$ruby_tarball.part" "$ruby_tarball"
fi
echo "$RUBY_SHA256  $ruby_tarball" | sha256sum -c --quiet

# Ruby, built once and cached. --enable-load-relative makes it relocatable: it
# finds its standard library relative to the ruby binary, wherever that ends up.
if [[ ! -x "$ruby_prefix/bin/ruby" ]]; then
  step "Building Ruby $RUBY_VERSION (first time only, a few minutes)"
  build=/tmp/ruby-build
  mkdir -p "$build"
  tar -xzf "$ruby_tarball" -C "$build"
  (cd "$build/ruby-$RUBY_VERSION" &&
   ./configure --prefix="$ruby_prefix" --enable-load-relative --disable-install-doc >/dev/null &&
   make -j"$(nproc)" >/dev/null && make install >/dev/null)
fi

# mp-helper, built here so it needs no newer glibc than the rest of the AppImage.
step "Building mp-helper with LDC $LDC_VERSION"
ldc_install
ldc_build_helper /tmp/mp-helper/mp-helper
strip /tmp/mp-helper/mp-helper

if [[ ! -x /cache/linuxdeploy ]]; then
  step "Downloading linuxdeploy"
  curl -fsSL "$LINUXDEPLOY_URL" -o /cache/linuxdeploy
  chmod +x /cache/linuxdeploy
fi
echo "linuxdeploy sha256: $(sha256sum /cache/linuxdeploy | cut -d' ' -f1)"

step "Assembling the AppDir"
rm -rf "$app"
mkdir -p "$app/usr/bin" "$app/usr/lib/minepractice/backend" "$app/usr/etc/mono/4.5"

# The UI (built on the host with `dotnet build -c Release`).
cp -r /src/src/MinePractice/bin/Release/net48/. "$app/usr/lib/minepractice/"

# The backend: its code, and Ruby without headers, docs and static libraries.
cp -r /src/backend/bin /src/backend/lib "$app/usr/lib/minepractice/backend/"
cp -r "$ruby_prefix" "$app/usr/lib/minepractice/backend/ruby"
rm -rf "$app/usr/lib/minepractice/backend/ruby/"{include,share} \
       "$app/usr/lib/minepractice/backend/ruby/lib/"{pkgconfig,libruby-static.a}
mkdir -p "$app/usr/lib/minepractice/backend/helper"
cp /tmp/mp-helper/mp-helper "$app/usr/lib/minepractice/backend/helper/"

# The Java runtime for current Minecraft. Not in usr/lib, where linuxdeploy
# would try to bundle its libraries' dependencies and rewrite their paths:
# it brings what it needs, and the game runs it with the system's libraries
# (from a copy in the data dir; see bundled_java.rb).
step "Adding Temurin ${TEMURIN_RELEASE#jdk-}"
temurin_unpack linux "$app/usr/share/minepractice/java"

# Mono: the runtime, the class libraries, the GTK# assemblies and the config
# files. Ubuntu's Mono loads framework assemblies (System, System.Core, ...)
# from the GAC; lib/mono/4.5 only holds relative symlinks into it, so copy
# both with the symlinks kept.
cp -L /usr/bin/mono-sgen "$app/usr/bin/mono"
cp -L /usr/lib/libmono-native.so.0 /usr/lib/libMonoPosixHelper.so /usr/lib/libmono-btls-shared.so "$app/usr/lib/"
# Mono's config maps these by unversioned name ($mono_libdir/libmono-native.so).
ln -s libmono-native.so.0 "$app/usr/lib/libmono-native.so"
mkdir -p "$app/usr/lib/mono"
cp -a /usr/lib/mono/4.5 /usr/lib/mono/gac "$app/usr/lib/mono/"
rm -rf "$app/usr/lib/mono/4.5/"{*.exe,*.exe.config,*.pdb}
cp /etc/mono/config "$app/usr/etc/mono/config"
cp /etc/mono/4.5/machine.config "$app/usr/etc/mono/4.5/machine.config"

# GTK#'s glue libraries are mapped by absolute path (/usr/lib/cli/...); map them
# by name instead and ship them in usr/lib, where LD_LIBRARY_PATH points.
glue=()
for lib in /usr/lib/cli/*-sharp-2.0/lib*sharpglue-2.so; do
  cp "$lib" "$app/usr/lib/"
  glue+=(--library "$app/usr/lib/$(basename "$lib")")
done
sed -i -E 's#target="/usr/lib/cli/[^/]+/(lib[a-z]+sharpglue-2\.so)"#target="\1"#' \
  "$app"/usr/lib/mono/gac/*/*/*.dll.config
if grep -q '/usr/lib/cli' "$app"/usr/lib/mono/gac/*/*/*.dll.config; then
  echo "unexpected absolute path left in a GTK# config" >&2; exit 1
fi

# Libraries GTK# loads by name at run time (not linked, so not found automatically).
dlopened=()
for lib in libgtk-x11-2.0.so.0 libgdk-x11-2.0.so.0 libglib-2.0.so.0 libgobject-2.0.so.0 libgthread-2.0.so.0 \
           libatk-1.0.so.0 libpango-1.0.so.0 libpangocairo-1.0.so.0 libcairo.so.2 libgdk_pixbuf-2.0.so.0; do
  dlopened+=(--library "/usr/lib/x86_64-linux-gnu/$lib")
done

cp /src/packaging/linux/AppRun "$app/AppRun"
chmod +x "$app/AppRun"
ln -s ../../AppRun "$app/usr/bin/minepractice"

step "Bundling native libraries"
# linuxdeploy copies every library these need, except the ones every Linux
# desktop has (glibc, libGL, ...; its "excludelist").
cd /tmp
/cache/linuxdeploy \
  --appdir "$app" \
  --desktop-file /src/packaging/linux/minepractice.desktop \
  --icon-file /src/packaging/icons/minepractice.png \
  "${glue[@]}" "${dlopened[@]}" \
  --deploy-deps-only "$app/usr/bin/mono" \
  --deploy-deps-only "$app/usr/lib/libmono-native.so.0" \
  --deploy-deps-only "$app/usr/lib/minepractice/backend/ruby/bin/ruby" \
  --deploy-deps-only "$app/usr/lib/minepractice/backend/helper/mp-helper" \
  --deploy-deps-only "$app/usr/lib/minepractice/backend/ruby/lib/ruby/3.4.0/x86_64-linux" \
  >/tmp/linuxdeploy.log 2>&1 || { tail -40 /tmp/linuxdeploy.log; exit 1; }

# linuxdeploy's excludelist assumes some libraries are always there, but
# minimal installs can lack them (the Fedora smoke test found libfribidi).
for lib in libfribidi.so.0; do
  cp -L "/usr/lib/x86_64-linux-gnu/$lib" "$app/usr/lib/"
done

step "Adding license texts"
# See THIRD-PARTY-NOTICES.md. For everything that came from Ubuntu, include
# its Debian copyright file: the owners of the bundled libraries, plus the
# Mono and GTK# packages whose assemblies are in usr/lib/mono.
licenses="$app/usr/share/doc/minepractice/licenses"
mkdir -p "$licenses/Ruby" "$licenses/ubuntu"
cp /src/LICENSE "$app/usr/share/doc/minepractice/LICENSE"
cp /src/THIRD-PARTY-NOTICES.md "$app/usr/share/doc/minepractice/"
cp /src/packaging/licenses/*.txt "$licenses/"
cp /src/vendor/perspex/licence.md "$licenses/Perspex.txt"
cp "$ldc_dir/LICENSE" "$licenses/LDC.txt"
mkdir -p "$licenses/Temurin"
cp -rL "$app/usr/share/minepractice/java/legal" "$app/usr/share/minepractice/java/NOTICE" "$licenses/Temurin/"
tar -xzf "$ruby_tarball" -C "$licenses/Ruby" --strip-components=1 \
  "ruby-$RUBY_VERSION/COPYING" "ruby-$RUBY_VERSION/BSDL" "ruby-$RUBY_VERSION/LEGAL"
packages=$(
  for lib in "$app"/usr/lib/*.so*; do dpkg -S "*/$(basename "$lib")" 2>/dev/null; done | cut -d: -f1
  dpkg-query -W -f '${Package}\n' | grep -E '^(mono-|libmono-|lib.*-cil$|gtk-sharp)'
)
for pkg in $(echo "$packages" | tr ', ' '\n\n' | grep -v '^$' | sort -u); do
  if [[ -f "/usr/share/doc/$pkg/copyright" ]]; then
    mkdir -p "$licenses/ubuntu/$pkg"
    cp "/usr/share/doc/$pkg/copyright" "$licenses/ubuntu/$pkg/copyright"
  fi
done
echo "copyright files from $(ls "$licenses/ubuntu" | wc -l) Ubuntu packages"

step "Building the AppImage"
OUTPUT="/dist/MinePractice-$VERSION-x86_64.AppImage" ARCH=x86_64 /cache/linuxdeploy \
  --appdir "$app" --output appimage >/tmp/linuxdeploy-pack.log 2>&1 || { tail -40 /tmp/linuxdeploy-pack.log; exit 1; }

ls -la "/dist/MinePractice-$VERSION-x86_64.AppImage"
