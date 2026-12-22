#!/usr/bin/env python3
"""Copies your own game and mod files into Bundled/, so they are built into the app.

python3 tools/bundle_files.py --game UndertaleFolder [--colour data.win] [--border data.win] [--mewmew MMMP.exe] [--mewmew-skin picture.png]
"""
import argparse, pathlib, shutil

OUT = pathlib.Path(__file__).resolve().parent.parent / 'Bundled'

def copy(src, name, magic):
    with open(src, 'rb') as f:
        assert f.read(len(magic)) == magic, f'{src} is not the expected kind of file'
    shutil.copyfile(src, OUT / name)
    print(name, src.stat().st_size // 1_000_000, 'MB')

a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
a.add_argument('--game', type=pathlib.Path, required=True)
for mod in ('colour', 'border', 'mewmew'): a.add_argument('--' + mod, type=pathlib.Path)
a.add_argument('--mewmew-skin', type=pathlib.Path)
a = a.parse_args()
data = next((a.game / n for n in ('data.win', 'game.ios', 'game.unx') if (a.game / n).is_file()), None)
assert data, f'no data.win in {a.game}'
copy(data, 'data.win', b'FORM')
oggs = [p for p in a.game.iterdir() if p.suffix.lower() == '.ogg']
for p in oggs: shutil.copyfile(p, OUT / p.name)
print(len(oggs), 'music files' + ('' if len(oggs) > 100 else ': WARNING, a full install has about 210'))
for n in ('options.ini', 'credits.txt', 'splash.png'):
    if (a.game / n).is_file(): shutil.copyfile(a.game / n, OUT / n)
if a.colour: copy(a.colour, 'colour_mod.win', b'FORM')
if a.border: copy(a.border, 'border_mod.win', b'FORM')
if a.mewmew: copy(a.mewmew, 'mewmew.pck', b'GDPC' if a.mewmew.suffix.lower() == '.pck' else b'MZ')
if a.mewmew_skin: copy(a.mewmew_skin, 'mewmew_skin.png', b'\x89PNG')
