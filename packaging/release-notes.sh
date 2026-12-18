#!/usr/bin/env bash
# Prints the GitHub release notes for a version: an intro, the download
# table, that version's section of CHANGELOG.md, the checksums from
# dist/SHA256SUMS and a footer. The release workflow publishes its output;
# run it by hand to preview: packaging/release-notes.sh [version]
# (SHA256SUMS_FILE=... reads the checksums from another file).
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
version=${1:-$("$root/packaging/version.sh")}
sums=${SHA256SUMS_FILE:-$root/dist/SHA256SUMS}
repo=https://github.com/Bill092738/MinePractice

# Set to 0 once the MSI has been tested by hand on Windows.
msi_experimental=1

# This version's section, without its heading. Hard-wrapped lines are joined:
# GitHub shows every line break in release notes.
section=$(awk -v v="$version" '
  index($0, "## [" v "]") == 1 { on = 1; next }
  on && /^## \[/ { exit }
  !on { next }
  /^$/ || /^#/ { if (line != "") print line; line = ""; print; next }
  /^ *- / { if (line != "") print line; line = $0; next }
  { sub(/^ +/, ""); line = (line == "" ? $0 : line " " $0) }
  END { if (line != "") print line }
' "$root/CHANGELOG.md")
if [[ -z "${section//[[:space:]]/}" ]]; then
  echo "CHANGELOG.md has no section for $version" >&2
  exit 1
fi
[[ -f "$sums" ]] || { echo "no $sums; run the package builds and sha256sum first" >&2; exit 1; }

if [[ $msi_experimental == 1 ]]; then
  windows="**Windows 10/11** (x64), **experimental**"
  windows_note="The Windows installer is install-tested in CI but **hasn't been tested by hand on Windows yet**. If you try it, please [open an issue]($repo/issues) and say whether it worked."
else
  windows="**Windows 10/11** (x64)"
  windows_note=""
fi

cat <<EOF
> **Early development.** MinePractice plays Minecraft, vanilla or with Fabric or Quilt, offline or with a skin-server account such as LittleSkin. See the [roadmap]($repo/blob/main/docs/ROADMAP.md) for what's next.

## Download

| Platform | File | How to start |
| --- | --- | --- |
| **Linux** (x86-64) | \`MinePractice-$version-x86_64.AppImage\` | \`chmod +x MinePractice-$version-x86_64.AppImage\`, then double-click it |
| $windows | \`MinePractice-$version-x64.msi\` | Double-click to install, then use the Start menu. It replaces an older version |

The installer is for your user only (no admin rights) and can be removed from Settings → Apps. $windows_note

## What's new in $version
$section

## Checksums

Verify your download with \`sha256sum -c SHA256SUMS\` (Linux) or \`Get-FileHash\` (Windows PowerShell):

$(sed 's/^/    /' "$sums")

---

MinePractice is not an official Minecraft product and is not affiliated with Mojang or Microsoft. Full changes: [CHANGELOG.md]($repo/blob/main/CHANGELOG.md) · Third-party licenses: [THIRD-PARTY-NOTICES.md]($repo/blob/main/THIRD-PARTY-NOTICES.md)
EOF
