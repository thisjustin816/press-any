#!/bin/sh
# Builds gba-tilt.gba, gba-turn.gba and gba-light.gba with Clang and LLD, which target the console's
# ARM7TDMI without another toolchain. LLVM_BIN picks the directory they are in. Output goes to $OUT_DIR (default ./out).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
llvm=${LLVM_BIN:+$LLVM_BIN/}
common=$here/../gba-common
out=${OUT_DIR:-$here/out}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
target="--target=armv4t-none-eabi -mcpu=arm7tdmi"
"${llvm}clang" $target -Wa,-defsym,GPIO=1 -c "$common/start.s" -o "$tmp/start.o"
"${llvm}clang" $target -mthumb -Os -ffreestanding -fno-builtin -Wall -Wextra -c "$here/main.c" -o "$tmp/main.o"
"${llvm}ld.lld" -T "$common/link.ld" "$tmp/start.o" "$tmp/main.o" -o "$tmp/gba-sensors.elf"
for image in tilt:KYGE turn:RZWE light:U3IE; do
  "${llvm}llvm-objcopy" -O binary "$tmp/gba-sensors.elf" "$out/gba-${image%%:*}.gba"
  python3 "$common/header.py" "$out/gba-${image%%:*}.gba" "${image#*:}"
done
