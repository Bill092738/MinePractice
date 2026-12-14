# LDC, the D compiler that builds mp-helper (helpers/d). Sourced by the
# container scripts, linux/make-appimage.sh and windows/make-msi.sh, which run
# with the repository at /src (read-only) and a download cache at /cache, and
# by CI, which sets LDC_CACHE and LDC_DIR instead.
#
# Pinned like Ruby: update the version and both checksums together, from the
# release's ldc2-<version>.sha256sums.txt.
LDC_VERSION=1.43.0
LDC_SHA256=35805db60f47fd1a162b2035da84d96beec37e6d1e7b1edf60498a90acfaedce
# Druntime, Phobos and the Windows system libraries, for building Windows programs on Linux.
LDC_WINDOWS_SHA256=88c6679eccfcbbf82b90dc15b731d07eca74aea088fe0a20e1a2780e4c2bc45d

ldc_url=https://github.com/ldc-developers/ldc/releases/download/v$LDC_VERSION
ldc_cache=${LDC_CACHE:-/cache}
ldc_dir=${LDC_DIR:-/tmp/ldc2-$LDC_VERSION}

# Downloads (once, into the cache) and checks an LDC archive; prints its path.
ldc_fetch() {
  local name=$1 sha256=$2
  mkdir -p "$ldc_cache"
  if [[ ! -f "$ldc_cache/$name" ]]; then
    curl -fsSL "$ldc_url/$name" -o "$ldc_cache/$name.part"
    mv "$ldc_cache/$name.part" "$ldc_cache/$name"
  fi
  echo "$sha256  $ldc_cache/$name" | sha256sum -c --quiet >&2
  echo "$ldc_cache/$name"
}

# Unpacks LDC and puts ldc2 and dub on PATH. With "windows", adds
# its Windows libraries, so dub can build with --arch=x86_64-windows-msvc.
ldc_install() {
  if [[ ! -x "$ldc_dir/bin/ldc2" ]]; then
    mkdir -p "$ldc_dir"
    tar -xJf "$(ldc_fetch "ldc2-$LDC_VERSION-linux-x86_64.tar.xz" "$LDC_SHA256")" -C "$ldc_dir" --strip-components=1
  fi
  if [[ "${1-}" == windows && ! -d "$ldc_dir/lib-windows-x86_64" ]]; then
    tar -xJf "$(ldc_fetch "ldc2-$LDC_VERSION-addon-windows.tar.xz" "$LDC_WINDOWS_SHA256")" -C "$ldc_dir"
  fi
  export PATH="$ldc_dir/bin:$PATH"
}

# Builds mp-helper in release mode and copies it to $1. Extra arguments go
# to dub (e.g. --arch=x86_64-windows-msvc). /src is read-only, so the build
# runs on a copy.
ldc_build_helper() {
  local out=$1; shift
  rm -rf /tmp/helper-src
  cp -r /src/helpers/d /tmp/helper-src
  rm -rf /tmp/helper-src/bin /tmp/helper-src/.dub
  (cd /tmp/helper-src && dub build -q -b release --compiler=ldc2 "$@")
  mkdir -p "$(dirname "$out")"
  cp /tmp/helper-src/bin/mp-helper* "$out"
}
