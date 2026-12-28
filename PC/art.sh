#!/bin/bash
# art.sh out [compiler prefix]: builds art.c with the parts of the engine it needs
set -e
cd "$(dirname "$0")/../Engine"
"${2:-}gcc" -std=gnu17 -O2 -w -ffunction-sections -fdata-sections -Wl,--gc-sections -static -DBS_EXTRAS -DENABLE_WAD14 -DENABLE_WAD16 -DENABLE_WAD17 -DUSE_WUFFS_IMGDEC \
    -Isrc -Isrc/ios -Isrc/image -Ivendor/stb/ds -Ivendor/stb/image -Ivendor/stb/vorbis -Ivendor/wuffs -Ivendor/bzip2 -Ivendor/md5 -Ivendor/base64 -Ivendor/miniaudio \
    ../PC/art.c src/ios/extras_icons.c src/data_win.c src/binary_reader.c src/log.c src/stb_ds.c src/image/image_decoder.c vendor/wuffs/*.c vendor/bzip2/*.c -o "$1" -lm
