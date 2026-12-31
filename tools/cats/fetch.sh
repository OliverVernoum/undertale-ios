#!/bin/bash
# fetch.sh macos|linux: builds the fight into ./cats from its creator's repository, with Godot's own releases
set -euo pipefail
v=4.7.2; from="https://github.com/godotengine/godot/releases/download/$v-stable"; work="$(mktemp -d)"
get() { curl -sfL --retry 5 --retry-all-errors -o "$work/$1" "$from/$1"; }
if [ "$1" = macos ]; then
  get "Godot_v$v-stable_macos.universal.zip"; unzip -q "$work/Godot_v$v-stable_macos.universal.zip" -d "$work"; godot="$work/Godot.app/Contents/MacOS/Godot"; templates="$HOME/Library/Application Support/Godot/export_templates/$v.stable"
else
  get "Godot_v$v-stable_linux.x86_64.zip"; unzip -q "$work/Godot_v$v-stable_linux.x86_64.zip" -d "$work"; godot="$work/Godot_v$v-stable_linux.x86_64"; templates="$HOME/.local/share/godot/export_templates/$v.stable"
fi
get "Godot_v$v-stable_export_templates.tpz"
mkdir -p "$templates"; unzip -qj "$work/Godot_v$v-stable_export_templates.tpz" 'templates/web_nothreads_*' templates/version.txt -d "$templates"; rm "$work"/*.tpz
git clone -q https://github.com/paledoptera/here-come-the-cats "$work/source"; git -C "$work/source" checkout -q f193dd0
curl -sfL --retry 5 --retry-all-errors -o "$work/licences.txt" "https://raw.githubusercontent.com/godotengine/godot/$v-stable/COPYRIGHT.txt"
bash "$(dirname "$0")/build.sh" "$godot" "$(dirname "$(find "$work/source" -name project.godot | head -1)")" cats
{ printf "HERE COME THE CATS by Paledoptera, with songs by Waitress, here with their permission.\nIt runs on Godot Engine:\n\n"; cat "$work/licences.txt"; } > cats/licences.txt
