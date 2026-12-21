#!/usr/bin/env bash
# Prints the release version, after checking that the backend, the UI, the
# helper and the Python package agree on it.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

backend=$(sed -nE 's/^ *VERSION = "([^"]+)".*/\1/p' "$root/backend/lib/minepractice/version.rb")
ui=$(sed -nE 's|.*<Version>([^<]+)</Version>.*|\1|p' "$root/src/MinePractice/MinePractice.csproj")
helper=$(sed -nE 's/^enum VERSION = "([^"]+)";.*/\1/p' "$root/helpers/d/source/minepractice/version_.d")
python=$(sed -nE 's/^version = "([^"]+)".*/\1/p' "$root/python/pyproject.toml")
python_init=$(sed -nE 's/^__version__ = "([^"]+)".*/\1/p' "$root/python/src/minepractice/__init__.py")

if [[ -z "$backend" || "$backend" != "$ui" || "$backend" != "$helper" ||
      "$backend" != "$python" || "$backend" != "$python_init" ]]; then
  echo "version mismatch: backend/lib/minepractice/version.rb says '$backend'," \
       "src/MinePractice/MinePractice.csproj says '$ui'," \
       "helpers/d/source/minepractice/version_.d says '$helper'," \
       "python/pyproject.toml says '$python'," \
       "python/src/minepractice/__init__.py says '$python_init'" >&2
  exit 1
fi
echo "$backend"
