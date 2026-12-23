#!/bin/bash
# Adds the files in Bundled/ to an app that was built without them: tools/fill_ipa.sh in.ipa out.ipa
set -euo pipefail
in="$(realpath "$1")"; out="$(realpath -m "$2")"; root="$(cd "$(dirname "$0")/.." && pwd)"
stage="$(mktemp -d)"
cd "$stage"
unzip -q "$in"
test -f "$root/Bundled/data.win"
# Recursive for Bundled/deltarune/; -L so that linked files are copied, not the links.
cp -RL "$root"/Bundled/. Payload/Undertale.app/Bundled/
if [ -f "$root/Bundled/game_cursor_heart.png" ]; then python3 "$root/tools/game_icon.py" Payload/Undertale.app; fi
zip -qry1 out.ipa Payload
mv -f out.ipa "$out"
ls -lh "$out"
