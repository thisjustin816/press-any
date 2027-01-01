#!/usr/bin/env bash
# Runs community accuracy test ROMs through SameBoyBridge, the way the app runs a game, and
# compares each result with Scripts/tests/accuracy-expected.txt. SameBoy already passes these
# suites upstream; this catches Press Any's own setup (models, boot ROMs, the bridge) changing a
# result, and shows what a SameBoy update changes. The suites are fetched at pinned commits and
# built here, never committed.
#
# usage: Scripts/test-accuracy-roms.sh [--update]
#   --update  rewrite the expected results instead of comparing with them
#
# Needs git, curl, Python 3, a C compiler, pkg-config and libpng, cmake and make for wla-dx, and RGBDS
# for the boot ROMs when Packages/EmulatorKit/Sources/SameBoyAdapter/Resources/BootROMs has none.
# TEST_ROMS_DIR keeps the fetched suites between runs.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/Scripts/lib/sameboy-source.sh"
SAMEBOY="$(resolve_sameboy_root "$ROOT_DIR")" || {
  echo "SameBoy source not found. Run: git submodule update --init" >&2
  exit 1
}
BRIDGE="$ROOT_DIR/Packages/EmulatorKit/Sources/SameBoyBridge"
BOOT_ROMS="$ROOT_DIR/Packages/EmulatorKit/Sources/SameBoyAdapter/Resources/BootROMs"
EXPECTED="$ROOT_DIR/Scripts/tests/accuracy-expected.txt"
CACHE="${TEST_ROMS_DIR:-${TMPDIR:-/tmp}/press-any-test-roms}"
BUILD="${TMPDIR:-/tmp}/press-any-accuracy-build"
CC="${CC:-cc}"
png_flags=$(pkg-config --cflags --libs libpng)
read -r -a png_args <<< "$png_flags"

# The commits game-boy-test-roms v7.0 builds (github.com/c-sp/game-boy-test-roms, src/assemble.sh).
BLARGG_COMMIT=c240dd7d700e5c0b00a7bbba52b53e4ee67b5f15
WLA_DX_COMMIT=89a90a56be5c2b8cf19a9afa3e1b32384ddb1a97
MOONEYE_COMMIT=443f6e1f2a8d83ad9da051cbb960311c5aaaea66
# vibe-gb-tests ships built ROMs, so the release archive is pinned by its SHA-256.
VIBE_URL=https://github.com/vulcandth/vibe-gb-tests/releases/download/v1.0.0/vibe-gb-tests-verify.zip
VIBE_SHA256=9bb112fa138f39835c64f39055ad53c3ea74f5ace182c6a933e0a14ff9ea641f

fetch() {
  local dir="$CACHE/$1" url="$2" commit="$3"
  if [[ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" == "$commit" ]]; then return; fi
  rm -rf "$dir"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" fetch -q --depth 1 "$url" "$commit"
  git -C "$dir" checkout -q FETCH_HEAD
}

fetch blargg https://github.com/retrio/gb-test-roms "$BLARGG_COMMIT"
fetch wla-dx https://github.com/vhelin/wla-dx "$WLA_DX_COMMIT"
fetch mooneye https://github.com/Gekkio/mooneye-test-suite "$MOONEYE_COMMIT"
if [[ "$(cat "$CACHE/vibe/.sha256" 2>/dev/null)" != "$VIBE_SHA256" ]]; then
  rm -rf "$CACHE/vibe"
  mkdir -p "$CACHE/vibe"
  curl -fsSL -o "$CACHE/vibe.zip" "$VIBE_URL"
  echo "$VIBE_SHA256  $CACHE/vibe.zip" | sha256sum -c --quiet -
  python3 -I -m zipfile -e "$CACHE/vibe.zip" "$CACHE/vibe"
  echo "$VIBE_SHA256" >"$CACHE/vibe/.sha256"
fi

if [[ ! -x "$CACHE/wla-dx/binaries/wla-gb" ]]; then
  (cd "$CACHE/wla-dx" && cmake . >/dev/null && make wla-gb wlalink >/dev/null)
fi
if [[ ! -f "$CACHE/mooneye/build/acceptance/add_sp_e_timing.gb" ]]; then
  PATH="$CACHE/wla-dx/binaries:$PATH" make -C "$CACHE/mooneye" all >/dev/null
fi
if [[ ! -f "$BOOT_ROMS/dmg_boot.bin" || ! -f "$BOOT_ROMS/cgb_boot.bin" ]]; then
  "$ROOT_DIR/Scripts/generate-sameboy-bootroms.sh"
fi

rm -rf "$BUILD"
mkdir -p "$BUILD/obj"
objects=()
while IFS= read -r source; do
  object="$BUILD/obj/$(basename "${source%.c}").o"
  "$CC" -std=gnu11 -D_GNU_SOURCE -DGB_INTERNAL -DGB_VERSION='"1.0.5"' -DGB_COPYRIGHT_YEAR='"2026"' \
    -O2 -I"$SAMEBOY" -I"$SAMEBOY/Core" -c "$source" -o "$object"
  objects+=("$object")
done < <(find "$SAMEBOY/Core" -maxdepth 1 -name '*.c' -print | sort)
"$CC" -std=gnu11 -D_GNU_SOURCE -DGB_INTERNAL -DGB_VERSION='"1.0.5"' -DGB_COPYRIGHT_YEAR='"2026"' -O2 \
  -I"$SAMEBOY" -I"$SAMEBOY/Core" -I"$BRIDGE/include" \
  "$BRIDGE/SameBoyBridge.c" "$BRIDGE/SBGameBoyPrinter.c" "$ROOT_DIR/Scripts/tests/sameboy_test_roms.c" "${objects[@]}" -lm "${png_args[@]}" -o "$BUILD/run"

# One line per run: model, mode, emulated seconds (with the boot ROM's few), ROM relative to $CACHE.
{
  # Blargg's run times come from game-boy-test-roms' blargg.md. halt_bug, interrupt_time and the
  # sound tests report only on screen, so they wait for a screenshot check.
  for model in dmg cgb; do
    [[ $model == dmg ]] && cpu=58 || cpu=34
    echo "$model blargg $cpu blargg/cpu_instrs/cpu_instrs.gb"
    echo "$model blargg 4 blargg/instr_timing/instr_timing.gb"
    echo "$model blargg 6 blargg/mem_timing/mem_timing.gb"
    echo "$model blargg 7 blargg/mem_timing-2/mem_timing.gb"
  done
  echo "dmg blargg 24 blargg/oam_bug/oam_bug.gb"
  # The Mooneye tests that report a result, on both models. A test written for other hardware
  # (the -dmg0, -mgb, -sgb and -cgb suffixes) is expected to fail, and the expected results
  # record that.
  (cd "$CACHE" && find mooneye/build/acceptance mooneye/build/emulator-only mooneye/build/misc -name '*.gb' | sort) |
    while read -r rom; do
      echo "dmg mooneye 123 $rom"
      echo "cgb mooneye 123 $rom"
    done
  # vibe-gb-tests run in CGB mode only, for the time its manifest allows.
  python3 -I - "$CACHE/vibe/manifest.json" <<'PY'
import json, sys
for test in json.load(open(sys.argv[1]))["tests"]:
    if test["hardware_mode"] == "CGB":
        print(f"cgb line {test['timeout_seconds']} vibe/{test['rom']}")
PY
} > "$BUILD/runs.txt"

run_one() {
  local model="$1" mode="$2" seconds="$3" rom="$4" boot
  [[ $model == dmg ]] && boot="$BOOT_ROMS/dmg_boot.bin" || boot="$BOOT_ROMS/cgb_boot.bin"
  # SameBoy logs some test ROMs' odd hardware use to stdout; the harness's verdict is the last line.
  echo "$model $rom: $("$BUILD/run" "$model" "$boot" "$mode" "$seconds" "$CACHE/$rom" | tail -n 1)"
}
export -f run_one
export BUILD BOOT_ROMS CACHE
xargs -P "$(getconf _NPROCESSORS_ONLN)" -L 1 bash -c 'run_one "$@"' _ < "$BUILD/runs.txt" | sort > "$BUILD/results.txt"

# Compare CGB-E with the release's CGB references (measured on B/C/D).
# Keep the serial rows separate so a timing pass cannot hide a pixel failure.
python3 -I - "$BUILD" "$CACHE/vibe" "$BOOT_ROMS/cgb_boot.bin" > "$BUILD/frames.txt" <<'PY'
import hashlib
import json
import subprocess
import sys
from pathlib import Path

build, suite, boot = map(Path, sys.argv[1:])
ready = {
    "ppu/oam_dma_frame_start_and_obj_fetch_pixels/verify": "C300",
    "ppu/window_wx_trigger_timing/verify": "C200",
}
delta = build / "frames.rgb"
size = 160 * 144 * 3
for test in json.loads((suite / "manifest.json").read_text())["tests"]:
    if test["result"] != "serial-and-framebuffer":
        continue
    expected = test["expected"]["CGB"]
    pages = [expected, *expected.get("steps", [])]
    command = [build / "run", "cgb", boot, "frames", str(test["timeout_seconds"]),
               suite / test["rom"], ready[test["id"]], delta, suite / expected["framebuffer"]]
    for step in pages[1:]:
        command.extend([step["press"], suite / step["framebuffer"]])
    subprocess.run(command, check=True, stdout=subprocess.DEVNULL)
    data = delta.read_bytes()
    if len(data) != size * len(pages):
        raise SystemExit(f"Wrong framebuffer count for {test['id']}")
    for index, page in enumerate(pages):
        diff = data[index * size:(index + 1) * size]
        result = "pass"
        if any(diff):
            # Hash the entire RGB difference so moving a bar or changing its color also fails.
            count = sum(any(diff[i:i + 3]) for i in range(0, size, 3))
            result = f"fail: {count} pixels differ, RGB XOR sha256 {hashlib.sha256(diff).hexdigest()}"
        print(f"cgb-e vibe/{page['framebuffer']}: {result}")
PY
cat "$BUILD/frames.txt"
LC_ALL=C sort -o "$BUILD/results.txt" "$BUILD/results.txt" "$BUILD/frames.txt"

passed=$(grep -c ': pass$' "$BUILD/results.txt" || true)
total=$(wc -l < "$BUILD/results.txt")
echo "$passed of $total accuracy checks pass."

if [[ "${1:-}" == "--update" ]]; then
  cp "$BUILD/results.txt" "$EXPECTED"
  echo "Updated $EXPECTED"
elif ! diff -u "$EXPECTED" "$BUILD/results.txt"; then
  echo "Test ROM results changed. If the change is intended, as with a SameBoy update, run" >&2
  echo "Scripts/test-accuracy-roms.sh --update and commit the expected results with it." >&2
  exit 1
fi
