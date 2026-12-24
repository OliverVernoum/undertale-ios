#!/usr/bin/env python3
"""Gives an unpacked app the heart from your own game as its icon: tools/game_icon.py Undertale.app
Needs Bundled/game_cursor_heart.png (tools/game_art.py). For your own devices only."""
import pathlib, plistlib, sys
from PIL import Image

app = pathlib.Path(sys.argv[1])
bundled = pathlib.Path(__file__).resolve().parent.parent / 'Bundled'
# The heart, and the choices of the wardrobe from Bundled/icons (harness icons); the same as Updater.gameIcons
icons = {'GameIcon': bundled / 'game_cursor_heart.png'} | {'Icon-' + p.stem[5:]: p for p in sorted((bundled / 'icons').glob('icon_*.png'))}
for name, path in icons.items():
    sprite = Image.open(path).convert('RGBA')
    for size, px in (('60x60@2x', 120), ('60x60@3x', 180), ('76x76@2x~ipad', 152)):
        part = px * (7 if name == 'GameIcon' else 8) // 10
        side = part // sprite.width * sprite.width or part  # whole pixels stay square
        im = Image.new('RGBA', (px, px), (0, 0, 0, 255))
        im.alpha_composite(sprite.resize((side, side), Image.NEAREST), ((px - side) // 2,) * 2)
        im.convert('RGB').save(app / f'{name}{size}.png')
plist = app / 'Info.plist'
info = plistlib.loads(plist.read_bytes())
# Without CFBundleIconName iOS takes these files instead of the icon in the asset catalog
for key, sizes in (('CFBundleIcons', ['60x60']), ('CFBundleIcons~ipad', ['60x60', '76x76'])):
    files = {name: {'CFBundleIconFiles': [name + size for size in sizes]} for name in icons}
    info[key] = {'CFBundlePrimaryIcon': files.pop('GameIcon'), 'CFBundleAlternateIcons': {name[5:]: value for name, value in files.items()}}
info.pop('CFBundleIconName', None)
plist.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
