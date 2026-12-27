#!/usr/bin/env bash
# Prints the GitHub release notes for the version in VERSION: its section of CHANGELOG.md, then what
# each download is for. Fails when the changelog has no such section.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
version="$(<"$here/VERSION")"
# GitHub shows a line break in release notes wherever the text has one, so wrapped lines are joined.
changes="$(awk -v heading="## $version" '
  /^## / { inside = $0 == heading; next }
  !inside { next }
  /^$/ { if (line != "") print line; line = ""; print; next }
  /^- / { if (line != "") print line; line = $0; next }
  { sub(/^ +/, ""); line = line == "" ? $0 : line " " $0 }
  END { if (line != "") print line }
' "$here/CHANGELOG.md")"
if [[ -z ${changes//[[:space:]]/} ]]; then
  echo "WebPlayer/CHANGELOG.md has no section for $version." >&2
  exit 1
fi

cat <<NOTES
${changes#$'\n'}

## Downloads

- \`press-any-web-player-$version.zip\` is for an itch.io page or any other site. Put your ROM next to \`index.html\` and set its name in that file.
- \`press-any-gb-studio-plugin-$version.zip\` adds Press Any as a web template in GB Studio 4.3.2 or later.

Both play the one game you choose. The [README](https://github.com/thisjustin816/press-any/blob/web-player-v$version/WebPlayer/README.md) has the setup steps, the options, and the browsers they need.
NOTES
