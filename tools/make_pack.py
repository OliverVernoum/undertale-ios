#!/usr/bin/env python3
"""Makes an update file that the app opens: python3 tools/make_pack.py folder out.utpack "Name" version ["What is new"] [min build]

The folder may hold: pictures of the app under their names in App/Assets (cursor_heart.png, button_menu_area3.png), marks.txt (readMarks in
Engine/src/ios/extras_visual.c), lists.json (UpdatePack.Lists), awards.json
(as App/Assets/awards.json, test it with check_awards.py), and mods (colour_mod.win, border_mod.win, mewmew.pck, mewmew_skin.png).
A pack with game or mod files is for its owner only: never publish it."""
import json, pathlib, plistlib, re, sys

folder, out, name, version, *more = sys.argv[1:]
files = {p.name: p.read_bytes() for p in sorted(pathlib.Path(folder).iterdir()) if not p.name.startswith('.')}
mods = {'colour_mod.win', 'border_mod.win', 'mewmew.pck'}
wrong = [f for f in files if f not in mods | {'marks.txt', 'lists.json', 'awards.json'} and not re.fullmatch(r'[a-z0-9_]{1,60}\.png', f)]
assert files and not wrong, f'not for a pack: {wrong}'
if 'lists.json' in files: json.loads(files['lists.json'])
pack = {'format': 1, 'name': name, 'version': int(version), 'files': files}
if more: pack['notes'] = more[0]
if more[1:]: pack['minBuild'] = int(more[1])
pathlib.Path(out).write_bytes(plistlib.dumps(pack, fmt=plistlib.FMT_BINARY))
print(out, pathlib.Path(out).stat().st_size, 'bytes:', ', '.join(files))
