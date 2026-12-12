#!/usr/bin/env bash
# Prints the release version, after checking that the backend and the UI agree on it.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)

backend=$(sed -nE 's/^ *VERSION = "([^"]+)".*/\1/p' "$root/backend/lib/minepractice/version.rb")
ui=$(sed -nE 's|.*<Version>([^<]+)</Version>.*|\1|p' "$root/src/MinePractice/MinePractice.csproj")

if [[ -z "$backend" || "$backend" != "$ui" ]]; then
  echo "version mismatch: backend/lib/minepractice/version.rb says '$backend'," \
       "src/MinePractice/MinePractice.csproj says '$ui'" >&2
  exit 1
fi
echo "$backend"
