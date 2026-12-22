#!/usr/bin/env bash
# Idempotent, non-interactive development environment setup for MinePractice
# on Linux (Ubuntu 22.04 / 24.04+). See docs/BUILDING.md.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

SUDO=""
if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1; then
  SUDO="sudo"
fi

# Allow ~/.bashrc PATH additions to take effect in non-interactive shells (BASH_ENV).
touch "$HOME/.bashrc"
sed -i '/case \$- in/,/esac/d' "$HOME/.bashrc" 2>/dev/null || true

# 1. Mono + GTK 2 + GTK# 2 (Debian/Ubuntu; Ubuntu 24.04+ extracts GTK# 2 from 22.04).
if command -v apt-get >/dev/null 2>&1; then
  need_mono=0
  need_gtk2=0
  need_gtk_sharp=0

  (command -v mono >/dev/null 2>&1 && [ -f /usr/lib/mono/4.8-api/System.dll ]) || need_mono=1
  ldconfig -p | grep -q 'libgtk-x11-2\.0\.so\.0' || need_gtk2=1
  [ -f /usr/lib/mono/gtk-sharp-2.0/gtk-sharp.dll ] || need_gtk_sharp=1

  if [ "$need_mono" -eq 1 ] || [ "$need_gtk2" -eq 1 ] || [ "$need_gtk_sharp" -eq 1 ]; then
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    pkgs=()
    [ "$need_mono" -eq 1 ] && pkgs+=(mono-devel)

    if [ "$need_gtk_sharp" -eq 1 ] && apt-cache show libgtk2.0-cil-dev >/dev/null 2>&1; then
      pkgs+=(libgtk2.0-cil-dev)
    elif [ "$need_gtk2" -eq 1 ]; then
      if apt-cache show libgtk2.0-0t64 >/dev/null 2>&1; then
        pkgs+=(libgtk2.0-0t64)
      else
        pkgs+=(libgtk2.0-0)
      fi
    fi

    if [ "${#pkgs[@]}" -gt 0 ]; then
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${pkgs[@]}"
    fi

    if [ "$need_gtk_sharp" -eq 1 ]; then
      if [ ! -f /usr/lib/cli/gtk-sharp-2.0/gtk-sharp.dll ]; then
        tmp_gtk="$(mktemp -d)"
        trap 'rm -rf "$tmp_gtk"' EXIT
        if ! docker run --rm -v "$tmp_gtk:/out" docker.io/library/ubuntu:22.04 sh -c \
          'apt-get update -qq && cd /out && apt-get download libglib2.0-cil libgtk2.0-cil && chown "$(stat -c %u:%g /out)" *.deb'; then
          docker run --rm -v "$tmp_gtk:/out" public.ecr.aws/docker/library/ubuntu:22.04 sh -c \
            'apt-get update -qq && cd /out && apt-get download libglib2.0-cil libgtk2.0-cil && chown "$(stat -c %u:%g /out)" *.deb'
        fi
        for deb in "$tmp_gtk"/*.deb; do
          dpkg-deb -x "$deb" "$tmp_gtk/root"
        done
        $SUDO cp -a "$tmp_gtk/root/usr/lib/cli/." /usr/lib/cli/
        for dll in /usr/lib/cli/*-2.0/*.dll; do
          $SUDO gacutil -i "$dll" >/dev/null
        done
        rm -rf "$tmp_gtk"
        trap - EXIT
      fi
      $SUDO mkdir -p /usr/lib/mono/gtk-sharp-2.0
      $SUDO ln -sf /usr/lib/cli/*-sharp-2.0/*.dll /usr/lib/mono/gtk-sharp-2.0/
    fi
  fi
fi

# 2. LDC + dub (pinned in packaging/ldc.sh, including Windows cross-compile libs).
ldc_version="$(sed -nE 's/^LDC_VERSION=//p' "$root/packaging/ldc.sh")"
ldc_dir="$HOME/.local/ldc2-$ldc_version"
LDC_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/ldc" LDC_DIR="$ldc_dir" \
  bash -c 'source packaging/ldc.sh && ldc_install windows'
path_line="export PATH=\"\$HOME/.local/ldc2-$ldc_version/bin:\$PATH\""
grep -qxF "$path_line" "$HOME/.bashrc" || echo "$path_line" >> "$HOME/.bashrc"
export PATH="$ldc_dir/bin:$PATH"

# 3. Build mp-helper so backend RealHelperTest can run.
(cd "$root/helpers/d" && ([ -x bin/mp-helper ] || dub build -q))

# 4. Ruby backend test dependencies (kept in gitignored backend/vendor/bundle).
(
  cd "$root/backend"
  bundle config set --local path vendor/bundle
  bundle check >/dev/null 2>&1 || bundle install --quiet
)

# 5. Landing page npm dependencies (site/node_modules, gitignored).
if command -v npm >/dev/null 2>&1; then
  if [ ! -f "$root/site/node_modules/.package-lock.json" ] || \
     [ "$root/site/package-lock.json" -nt "$root/site/node_modules/.package-lock.json" ]; then
    (cd "$root/site" && IBM_TELEMETRY_DISABLED=true npm ci --no-audit --no-fund --silent)
  fi
fi
