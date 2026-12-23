#!/usr/bin/env python3
"""Gives an unpacked app the heart from your own game as its icon: tools/game_icon.py Undertale.app
Needs Bundled/game_cursor_heart.png (tools/game_art.py). For your own devices only."""
import pathlib, plistlib, sys
from PIL import Image

app = pathlib.Path(sys.argv[1])
heart = Image.open(pathlib.Path(__file__).resolve().parent.parent / 'Bundled/game_cursor_heart.png').convert('RGBA')
for name, px in (('GameIcon60x60@2x', 120), ('GameIcon60x60@3x', 180), ('GameIcon76x76@2x~ipad', 152)):
    scale = px * 7 // 10 // 16  # whole pixels stay square
    im = Image.new('RGBA', (px, px), (0, 0, 0, 255))
    im.alpha_composite(heart.resize((16 * scale,) * 2, Image.NEAREST), ((px - 16 * scale) // 2,) * 2)
    im.convert('RGB').save(app / f'{name}.png')
plist = app / 'Info.plist'
info = plistlib.loads(plist.read_bytes())
# Without CFBundleIconName iOS takes these files instead of the icon in the asset catalog
info['CFBundleIcons'] = {'CFBundlePrimaryIcon': {'CFBundleIconFiles': ['GameIcon60x60']}}
info['CFBundleIcons~ipad'] = {'CFBundlePrimaryIcon': {'CFBundleIconFiles': ['GameIcon60x60', 'GameIcon76x76']}}
info.pop('CFBundleIconName', None)
plist.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
