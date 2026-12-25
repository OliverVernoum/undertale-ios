#!/bin/bash
# build.sh out: makes the folder that players get, and out.tar.gz beside it
set -e
cd "$(dirname "$0")/.."
mkdir -p "$1"
python3 Android/tools/shared.py . PC/ui/data
bash PC/art.sh "$(realpath "$1")/art"
cp -r PC/ui Linux/{launcher,games,discord}.py Linux/icon.png Linux/README.txt "$1/"
cp LICENSE "$1/LICENSE.txt"
cp Bundled/licences.txt "$1/licences.txt"
tar -C "$(dirname "$1")" --owner=0 --group=0 -czf "$1.tar.gz" "$(basename "$1")"
