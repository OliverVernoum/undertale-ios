#!/bin/bash
# The stand-in for the Discord app: discord.sh out.apk key.pem cert.pem
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; work="$(mktemp -d)"
tools="$(ls -d "$ANDROID_HOME"/build-tools/3[4-9]* | sort -V | tail -1)"; jar="$(ls "$ANDROID_HOME"/platforms/android-3[4-9]*/android.jar | sort -V | head -1)"
javac -nowarn -source 8 -target 8 -bootclasspath "$jar:$tools/core-lambda-stubs.jar" -d "$work" "$here/standin/Standin.java"
"$tools/d8" --release --min-api 24 --lib "$jar" --output "$work" $(find "$work" -name '*.class')
"$tools/aapt2" link -I "$jar" --manifest "$here/standin/AndroidManifest.xml" --min-sdk-version 24 --target-sdk-version 34 -o "$work/a.apk"
(cd "$work" && zip -q a.apk classes.dex)
openssl pkcs8 -topk8 -nocrypt -inform PEM -outform DER -in "$2" -out "$work/key.pk8"
"$tools/zipalign" -f 4 "$work/a.apk" "$work/b.apk" && "$tools/apksigner" sign --key "$work/key.pk8" --cert "$3" --out "$1" "$work/b.apk"
