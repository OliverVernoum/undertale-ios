#!/bin/bash
# Builds the app without any game: Android/build.sh out.apk (unsigned). Needs the Android SDK and NDK, no Gradle.
set -euo pipefail
out="$(realpath -m "$1")"; here="$(cd "$(dirname "$0")" && pwd)"; root="$here/.."; engine="$root/Engine"
sdk="${ANDROID_HOME:?}"; ndk="${ANDROID_NDK_HOME:-$(ls -d "$sdk"/ndk/* | sort -V | tail -1)}"
tools="$(ls -d "$sdk"/build-tools/3[4-9]* | sort -V | tail -1)"; jar="$(ls "$sdk"/platforms/android-3[4-9]*/android.jar | sort -V | head -1)"
cc="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
work="$(mktemp -d)"; echo "$tools / $jar / $ndk"
section() { awk -v s="$1" '/^\[/{t=$0} !/^\[/&&NF&&t==s' "$engine/sources.txt"; }
cflags=(-std=gnu17 -O2 -g0 -fPIC -ffp-contract=off -fvisibility=hidden -Wall -Wno-unused-function)
for d in $(section '[include]'); do [ "$d" = include-ios ] || cflags+=("-I$engine/$d"); done
for d in $(section '[defines]'); do cflags+=("-D$d"); done
for abi in ${ABIS:-arm64-v8a:aarch64-linux-android24 armeabi-v7a:armv7a-linux-androideabi24 x86_64:x86_64-linux-android24}; do
  name="${abi%%:*}"; clang="$cc/${abi##*:}-clang"; mkdir -p "$work/apk/lib/$name" "$work/obj/$name"
  list="$(section '' | sed -e '/src\/ios\/video_ios.m/d' -e 's#src/ios/ma_audio_ios.m#src/audio/miniaudio/ma_audio_system.c#')"
  i=0; jobs=()
  for f in $list; do i=$((i + 1)); w=(); case "$f" in vendor/*) w=(-w);; esac; echo "$clang ${cflags[*]} ${w[*]:-} -c $engine/$f -o $work/obj/$name/$i.o"; done > "$work/$name.txt"
  for f in bs_android video_android; do echo "$clang ${cflags[*]} -c $here/jni/$f.c -o $work/obj/$name/$f.o" >> "$work/$name.txt"; done
  xargs -P "$(nproc)" -d '\n' -n 1 sh -c < "$work/$name.txt"
  # 16 KB pages: newer phones want them
  "$clang" -shared -o "$work/apk/lib/$name/libbutterscotch.so" "$work/obj/$name"/*.o -lEGL -lGLESv3 -lmediandk -llog -lm -ldl -Wl,--no-undefined -Wl,-z,max-page-size=16384 -s
done
mkdir -p "$work/classes" "$work/assets" "$work/dex"
cp "$root/App/Assets/awards.json" "$root/App/Assets/PixelType.ttf" "$work/assets/"
python3 "$here/tools/wardrobe.py" "$root/App/Shell/Wardrobe.swift" > "$work/assets/wardrobe.json"
javac -nowarn -source 8 -target 8 -bootclasspath "$jar:$tools/core-lambda-stubs.jar" -d "$work/classes" $(find "$here/src" -name '*.java')
"$tools/d8" --release --min-api 24 --lib "$jar" --output "$work/dex" $(find "$work/classes" -name '*.class')
"$tools/aapt2" compile --dir "$here/res" -o "$work/res.zip"
pack() { # version, file
  "$tools/aapt2" link -I "$jar" --manifest "$here/AndroidManifest.xml" --min-sdk-version 24 --target-sdk-version 34 \
    --version-code "$1" --version-name "0.$1" -A "$work/assets" -o "$2" "$work/res.zip"
  (cd "$work/dex" && zip -q "$2" classes.dex && cd "$work/apk" && zip -qr0 "$2" lib)
  ls -l "$2"
}
pack "${VERSION:-1}" "$out"
[ -z "${NEXT:-}" ] || pack "$((VERSION + 1))" "$(realpath -m "$NEXT")" # for the test of updating
