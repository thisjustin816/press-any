#!/bin/sh
# Builds the infrared fixture with the test ROM collection's pinned RGBDS 1.0.4.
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
"$rgbds/rgbasm" -o "$tmp/main.o" "$here/main.asm"
"$rgbds/rgblink" -w -p 0xFF -o "$out/ir-link.gbc" "$tmp/main.o"
"$rgbds/rgbfix" -C -v -p 0xFF -t "IR LINK" "$out/ir-link.gbc"
