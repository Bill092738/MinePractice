# Eclipse Temurin, the Java runtime the packages bring for current Minecraft
# (see backend/lib/minepractice/bundled_java.rb). Sourced by the container
# scripts, linux/make-appimage.sh and windows/make-msi.sh, which run with a
# download cache at /cache.
#
# Pinned like Ruby and LDC: update the version and both checksums together,
# from https://adoptium.net/temurin/releases/ (JRE, x64), or
#   curl 'https://api.adoptium.net/v3/assets/latest/25/hotspot?architecture=x64&image_type=jre&os=linux&vendor=eclipse'
# The major version must stay the one current Minecraft asks for
# ("javaVersion" in its version file); otherwise the launcher won't use it.
TEMURIN_RELEASE=jdk-25.0.5.1+2
TEMURIN_LINUX=OpenJDK25U-jre_x64_linux_hotspot_25.0.5.1_2.tar.gz
TEMURIN_LINUX_SHA256=2edef9e4f81ec5ee426d023336d4cfbd7b4644e99884e7a73a6a867b70b17acf
TEMURIN_WINDOWS=OpenJDK25U-jre_x64_windows_hotspot_25.0.5.1_2.zip
TEMURIN_WINDOWS_SHA256=3260a1b9899f30ac80d737daafc053042c525249f52d066101fbf81d78d73f25

temurin_url=https://github.com/adoptium/temurin25-binaries/releases/download/${TEMURIN_RELEASE/+/%2B}

# Downloads (once, into /cache) and checks a Temurin archive; prints its path.
temurin_fetch() {
  local name=$1 sha256=$2
  if [[ ! -f "/cache/$name" ]]; then
    curl -fsSL "$temurin_url/$name" -o "/cache/$name.part"
    mv "/cache/$name.part" "/cache/$name"
  fi
  echo "$sha256  /cache/$name" | sha256sum -c --quiet >&2
  echo "/cache/$name"
}

# Unpacks the JRE for "linux" or "windows" into $2, without the archive's
# top-level folder, and checks that it is the pinned release.
temurin_unpack() {
  local os=$1 dest=$2 tmp=/tmp/temurin-$1
  rm -rf "$tmp" "$dest"
  mkdir -p "$tmp" "$(dirname "$dest")"
  if [[ $os == linux ]]; then
    tar -xzf "$(temurin_fetch "$TEMURIN_LINUX" "$TEMURIN_LINUX_SHA256")" -C "$tmp"
  else
    7z x -y -o"$tmp" "$(temurin_fetch "$TEMURIN_WINDOWS" "$TEMURIN_WINDOWS_SHA256")" >/dev/null
  fi
  mv "$tmp"/*/ "$dest"
  grep -q "^IMPLEMENTOR_VERSION=\"Temurin-${TEMURIN_RELEASE#jdk-}\"" "$dest/release" || {
    echo "unexpected Temurin release in $dest/release" >&2; return 1
  }
}
