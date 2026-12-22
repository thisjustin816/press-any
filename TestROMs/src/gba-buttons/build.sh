#!/bin/sh
# Builds gba-buttons.gba with Clang and LLD, which target the console's ARM7TDMI without another
# toolchain. LLVM_BIN picks the directory they are in. Output goes to $OUT_DIR (default ./out).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
llvm=${LLVM_BIN:+$LLVM_BIN/}
common=$here/../gba-common
out=${OUT_DIR:-$here/out}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
target="--target=armv4t-none-eabi -mcpu=arm7tdmi"
"${llvm}clang" $target -c "$common/start.s" -o "$tmp/start.o"
"${llvm}clang" $target -mthumb -Os -ffreestanding -fno-builtin -Wall -Wextra -c "$here/main.c" -o "$tmp/main.o"
"${llvm}ld.lld" -T "$common/link.ld" "$tmp/start.o" "$tmp/main.o" -o "$tmp/gba-buttons.elf"
"${llvm}llvm-objcopy" -O binary "$tmp/gba-buttons.elf" "$out/gba-buttons.gba"
python3 "$common/header.py" "$out/gba-buttons.gba"
