#!/usr/bin/env bash
# Builds the web player into WebPlayer/dist. Needs Emscripten (emcc), RGBDS, git, python3 and zip.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"
version="$(<"$here/VERSION")"
app="$(<"$here/APP_COMMIT")"
submodule="Packages/EmulatorKit/Dependencies/SameBoy"
bridge="Packages/EmulatorKit/Sources/SameBoyBridge"
build="$here/build"
dist="$here/dist"

for tool in emcc rgbasm python3 zip; do
  command -v "$tool" >/dev/null || { echo "$tool is required to build the web player." >&2; exit 2; }
done

rm -rf "$build" "$dist"
mkdir -p "$build/bridge" "$build/SameBoy" "$dist"

# The emulator comes from the app version APP_COMMIT names, whatever is checked out.
cd "$root"
[[ -e "$submodule/.git" ]] || git submodule update --init "$submodule"
# extract <repository> <commit> <folder> <where> <path components to drop>
extract() {
  git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$1" fetch --quiet --depth 1 origin "$2"
  git -C "$1" archive "$2" "$3" | tar -x -C "$4" --strip-components="$5"
}
extract . "$app" "$bridge" "$build/bridge" 4
extract "$submodule" "$(git rev-parse "$app:$submodule")" . "$build/SameBoy" 0
sameboy="$build/SameBoy"

make -C "$sameboy" CONF=release build/bin/BootROMs/{mgb_boot,sgb2_boot,cgb_boot_fast}.bin >"$build/bootroms.log" 2>&1 ||
  { cat "$build/bootroms.log" >&2; exit 1; }
python3 - "$sameboy/build/bin/BootROMs" >"$build/boot_roms.h" <<'PY'
import pathlib, sys
print("#include <stdint.h>")
for name in ("mgb_boot", "sgb2_boot", "cgb_boot_fast"):
    data = pathlib.Path(sys.argv[1], f"{name}.bin").read_bytes()
    print(f"static const uint8_t {name}[] = {{{','.join(map(str, data))}}};")
PY

# SameBoy's own builds leave these files out when the features they hold are off.
sources=()
for source in "$sameboy"/Core/*.c; do
  case "$(basename "$source")" in
    debugger.c | sm83_disassembler.c | symbol_hash.c | rewind.c | cheat_search.c) ;;
    *) sources+=("$source") ;;
  esac
done

player="$build/press-any"
mkdir -p "$player"
emcc -std=gnu11 -D_GNU_SOURCE -DGB_INTERNAL -DGB_DISABLE_DEBUGGER -DGB_DISABLE_REWIND -DGB_DISABLE_CHEAT_SEARCH \
  -DGB_VERSION='"1.0.5"' -DGB_COPYRIGHT_YEAR='"2026"' -Wno-pointer-sign \
  -O3 -flto -I"$sameboy" -I"$sameboy/Core" -I"$build" -I"$build/bridge" -I"$build/bridge/include" \
  "${sources[@]}" "$build/bridge/SBGameBoyPrinter.c" "$here/src/web_bridge.c" \
  -sMODULARIZE -sEXPORT_ES6 -sENVIRONMENT=web -sFILESYSTEM=0 -sALLOW_MEMORY_GROWTH -sINITIAL_MEMORY=32MB \
  -sEXPORTED_FUNCTIONS=_malloc,_free -sEXPORTED_RUNTIME_METHODS=HEAPU8,HEAP16 \
  -o "$player/emulator.js"

cp "$here"/src/*.js "$player/"
section() { printf '\n\n%s\n%s\n\n' "$1" "$(printf '%*s' "${#1}" '' | tr ' ' '-')"; cat "$2"; }
emscripten="$(cd "$(dirname "$(readlink -f "$(command -v emcc)")")" && pwd)"
{
  echo "Press Any web player $version"
  echo "Source: https://github.com/thisjustin816/press-any/tree/main/WebPlayer"
  echo "The Press Any name and logo identify this player. The licenses below don't cover their use for anything else."
  section "Press Any" LICENSE
  section "SameBoy, the emulator, by Lior Halphon" "$sameboy/LICENSE"
  section "Corporatus, the logo's lettering, used as artwork" App/Acknowledgements/Corporatus-LICENSE.txt
  section "Emscripten, the compiler's runtime" "$emscripten/LICENSE"
  section "musl, the C library Emscripten includes" "$emscripten/system/lib/libc/musl/COPYRIGHT"
} >"$player/licenses.txt"

# The website that opens a visitor's own ROM. Only it has the file picker.
site="$build/press-any-site"
mkdir -p "$site"
cp -R "$player" "$here"/site/* "$site/"

# One ZIP for a page that plays one game, and one to unpack into a GB Studio project's plugins folder.
package() {
  local folder="$build/$1"
  (cd "$folder" && find . -type f | LC_ALL=C sort | zip -q -X "$dist/$1-$version.zip" -@)
}
any="$build/press-any-web-player"
mkdir -p "$any"
cp -R "$player" "$here/page/index.html" "$here/README.md" "$any/"
package press-any-web-player

studio="$build/press-any-gb-studio-plugin"
template="$studio/press-any-player/assets/web/press-any"
mkdir -p "$template"
cp -R "$player" "$here"/gbstudio/* "$template/"
package press-any-gb-studio-plugin

(cd "$dist" && sha256sum ./*.zip)
