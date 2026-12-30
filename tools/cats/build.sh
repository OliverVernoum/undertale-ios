#!/bin/bash
# HERE COME THE CATS by Paledoptera (https://github.com/paledoptera/here-come-the-cats), who invites ports, as a page for the apps.
# build.sh godot source out [test]   godot: 4.7.2 with its web templates; source: a clone of the above at its folder with project.godot. Nothing of the game is in this repository
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; work="$(mktemp -d)"; mkdir -p "$3"; out="$(cd "$3" && pwd)"
cp -r "$2/." "$work/"
python3 - "$work" "$here/shell.html" "${4:-}" "$here/probe.gd" <<'PY'
import pathlib, re, shutil, sys
work = pathlib.Path(sys.argv[1]); shutil.copy(sys.argv[2], work / 'shell.html')
p = work / 'export_presets.cfg'; text = p.read_text()
head, web = text[:text.index('[preset.3]')], text[text.index('[preset.3]'):]
web = web.replace('html/custom_html_shell=""', 'html/custom_html_shell="res://shell.html"').replace('vram_texture_compression/for_mobile=false', 'vram_texture_compression/for_mobile=true')
p.write_text(head + web)
p = work / 'project.godot'; text = p.read_text()
if 'textures/vram_compression/import_etc2_astc' not in text: text = text.replace('[rendering]\n', '[rendering]\n\ntextures/vram_compression/import_etc2_astc=true\n')
# A browser asks for sound in between two pictures, 33 ms apart: with Godot's 50 ms it ran dry, and the song, which leads the first phase, fell behind
text = text.replace('[audio]\n', '[audio]\n\ndriver/output_latency.web=100\n'); assert 'latency.web' in text
if sys.argv[3]: shutil.copy(sys.argv[4], work / 'probe.gd'); text = text.replace('OverlayMenu=', 'Probe="*res://probe.gd"\nOverlayMenu=')
p.write_text(text)
PY
"$1" --headless --path "$work" --import > "$work/import.log" 2>&1 || true
"$1" --headless --path "$work" --import > "$work/import.log" 2>&1 || true
"$1" --headless --path "$work" --export-release Web "$out/index.html" > "$work/export.log" 2>&1 || { tail -30 "$work/export.log"; exit 1; }
grep -E 'ERROR|SCRIPT' "$work/export.log" | sort -u | head || true
rm -f "$out"/*.png; echo cats > "$out/fight.txt"
ls -la "$out"
