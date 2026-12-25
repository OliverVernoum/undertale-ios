#!/bin/bash
# build.sh out: makes "out/Undertale Launcher.app" with Apple's command line tools, no Xcode project
set -e
cd "$(dirname "$0")/.."
mkdir -p "$1"
out="$(cd "$1" && pwd)" app="$out/Undertale Launcher.app" work="$(mktemp -d)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Mac/Info.plist "$app/Contents/"
cp Mac/Launcher.icns Mac/shim.js "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp Bundled/licences.txt "$app/Contents/Resources/"

# The page of the PC launcher. A web view gives an app no say in https addresses, so the made-up ones get a scheme of their own (Files.swift)
cp -R PC/ui "$app/Contents/Resources/ui"
python3 Android/tools/shared.py . "$app/Contents/Resources/ui/data"
find "$app/Contents/Resources/ui" -maxdepth 1 -type f -exec sed -i '' -E 's#https://([a-z]+\.local)#launcher://\1#g' {} +
if grep -rnI 'https://[a-z]*\.local' "$app/Contents/Resources/ui"; then echo "an address is left"; exit 1; fi

both=(-arch arm64 -arch x86_64 -mmacosx-version-min=12.0 -O2 -w)
clang "${both[@]}" -IEngine/vendor/stb/vorbis -c Mac/wav.c -o "$work/wav.o"
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -parse-as-library -target $arch-apple-macos12.0 -import-objc-header Mac/wav.h Mac/*.swift "$work/wav.o" -o "$work/$arch"
done
lipo -create "$work/arm64" "$work/x86_64" -output "$app/Contents/MacOS/Launcher"

cd Engine # as PC/art.sh
clang "${both[@]}" -std=gnu17 -Wl,-dead_strip -DBS_EXTRAS -DENABLE_WAD14 -DENABLE_WAD16 -DENABLE_WAD17 -DUSE_WUFFS_IMGDEC \
    -Isrc -Isrc/ios -Isrc/image -Ivendor/stb/ds -Ivendor/stb/image -Ivendor/stb/vorbis -Ivendor/wuffs -Ivendor/bzip2 -Ivendor/md5 -Ivendor/base64 -Ivendor/miniaudio \
    ../PC/art.c src/ios/extras_icons.c src/data_win.c src/binary_reader.c src/log.c src/stb_ds.c src/image/image_decoder.c vendor/wuffs/*.c vendor/bzip2/*.c -o "$app/Contents/MacOS/art"

# Ad hoc: a Mac with an Apple chip runs nothing unsigned. It is not Apple's approval.
codesign --force --sign - "$app/Contents/MacOS/art"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
rm -rf "$work"
