#!/bin/sh
# Builds the app detection fixture with RGBDS 1.0.4. The font is the RGBDS DMG fixture's.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
rgbds=${RGBDS_HOME:-/opt/tc/rgbds}
out=${OUT_DIR:-$here/out}
mkdir -p "$out"
case $("$rgbds/rgbasm" --version) in
  "rgbasm v1.0.4") ;;
  *) echo "expected rgbasm v1.0.4" >&2; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$rgbds/rgbasm" -I "$here/../rgbds-dmg" -o "$tmp/main.o" "$here/main.asm"
"$rgbds/rgblink" -w -p 0xFF -o "$out/knock.gbc" "$tmp/main.o"
"$rgbds/rgbfix" -c -v -p 0xFF -t "KNOCK" "$out/knock.gbc"
