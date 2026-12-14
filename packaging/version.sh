#!/usr/bin/env bash
# Prints the release version, after checking that the backend, the UI and the
# helper agree on it.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

backend=$(sed -nE 's/^ *VERSION = "([^"]+)".*/\1/p' "$root/backend/lib/minepractice/version.rb")
ui=$(sed -nE 's|.*<Version>([^<]+)</Version>.*|\1|p' "$root/src/MinePractice/MinePractice.csproj")
helper=$(sed -nE 's/^enum VERSION = "([^"]+)";.*/\1/p' "$root/helpers/d/source/minepractice/version_.d")

if [[ -z "$backend" || "$backend" != "$ui" || "$backend" != "$helper" ]]; then
  echo "version mismatch: backend/lib/minepractice/version.rb says '$backend'," \
       "src/MinePractice/MinePractice.csproj says '$ui'," \
       "helpers/d/source/minepractice/version_.d says '$helper'" >&2
  exit 1
fi
echo "$backend"
