#!/bin/bash
# build.sh out.exe folder-with-libEGL.dll-and-libGLESv2.dll [compiler prefix]: the engine of the phone apps as a Windows program; "" = on Windows itself
set -euo pipefail
out="$(realpath -m "$1")"; dlls="$(realpath "$2")"; prefix="${3:-}"
here="$(cd "$(dirname "$0")" && pwd)"; cd "$here/../../Engine"
objects="${OBJECTS:-$(mktemp -d)}"; mkdir -p "$objects"
section() { awk -v s="$1" '{sub(/\r$/, "")} /^\[/{t=$0} !/^\[/&&NF&&t==s' sources.txt; }
flags=(-std=gnu17 -O2 -ffp-contract=off -Wall -Wno-unused-function -Wno-parentheses -DWINVER=0x0A00 -D_WIN32_WINNT=0x0A00 -include "$here/posix.h" "-I$here" "-I$here/include")
for folder in $(section '[include]'); do [ "$folder" = include-ios ] || flags+=("-I$folder"); done
for define in $(section '[defines]'); do flags+=("-D$define"); done
{
    section '' | sed -e '/src\/ios\/video_ios.m/d' -e 's#src/ios/ma_audio_ios.m#src/audio/miniaudio/ma_audio_system.c#'
    echo src/video/null_video.c; echo "$here/main.c"
} | while read -r file; do
    object="$objects/$(echo "${file#"$here"/}" | tr '/' '_').o"
    [ "$object" -nt "$file" ] && [ "$object" -nt "$here/posix.h" ] && continue
    quiet=; case "$file" in vendor/*) quiet=-w;; esac
    printf '%s\0' "${prefix}gcc ${flags[*]} $quiet -c $file -o $object"
done | xargs -0 -r -P "$(nproc)" -n 1 bash -c
(cd "$here/.." && "${prefix}windres" dojo/dojo.rc -o "$objects/resources.o")
"${prefix}gcc" -static -mwindows "$objects"/*.o "$dlls/libEGL.dll" "$dlls/libGLESv2.dll" -lwinmm -lgdi32 -lole32 -lpthread -lm -s -o "$out"
