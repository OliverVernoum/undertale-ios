#!/usr/bin/env python3
"""Copies your own game and mod files into Bundled/, so they are built into the app.

python3 tools/bundle_files.py --game UndertaleFolder [--colour data.win] [--border data.win] [--mewmew MMMP.exe] [--mewmew-skin picture.png] [--deltarune DeltaruneFolder]

--deltarune alone is enough to add DELTARUNE to Bundled/deltarune/.
"""
import argparse, pathlib, shutil

OUT = pathlib.Path(__file__).resolve().parent.parent / 'Bundled'

def copy(src, name, magic):
    with open(src, 'rb') as f:
        assert f.read(len(magic)) == magic, f'{src} is not the expected kind of file'
    shutil.copyfile(src, OUT / name)
    print(name, src.stat().st_size // 1_000_000, 'MB')

a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
a.add_argument('--game', type=pathlib.Path)
a.add_argument('--deltarune', type=pathlib.Path)
for mod in ('colour', 'border', 'mewmew'): a.add_argument('--' + mod, type=pathlib.Path)
a.add_argument('--mewmew-skin', type=pathlib.Path)
p, a = a, a.parse_args()
if not (a.game or a.deltarune): p.error('give --game or --deltarune')
if a.deltarune:
    assert (a.deltarune / 'data.win').is_file() and list(a.deltarune.glob('chapter*_windows/data.win')), \
        f'{a.deltarune} is not the Windows DELTARUNE folder'
    shutil.rmtree(OUT / 'deltarune', ignore_errors=True)
    skip = ('.exe', '.dll', '.pdb', '.zip', '.rar', '.7z')
    shutil.copytree(a.deltarune, OUT / 'deltarune',
                    ignore=lambda d, names: [n for n in names if n.startswith('.') or n.lower().endswith(skip)
                                             or pathlib.Path(d, n).is_symlink()])
    print('deltarune', sum(f.stat().st_size for f in (OUT / 'deltarune').rglob('*') if f.is_file()) // 1_000_000, 'MB')
if not a.game:
    if a.colour or a.border or a.mewmew or a.mewmew_skin: p.error('mods need --game')
    raise SystemExit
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
