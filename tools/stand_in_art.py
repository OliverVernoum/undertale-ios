#!/usr/bin/env python3
"""Our own drawings under the names of tools/game_art.py's files, for test builds that cannot have the game's. Needs Pillow."""
import colorsys
import pathlib
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
for folder in (ROOT / 'App/Assets/Assets.xcassets').glob('*.imageset'):
    im = Image.open(next(folder.glob('*.png'))).convert('RGBA')
    if folder.stem.startswith('scene_'): im = im.crop((40, 0, 360, 240))
    im.save(ROOT / f'Bundled/game_{folder.stem}.png')
for area in range(1, 8):
    line, wall = ([tuple(int(v * 255) for v in colorsys.hsv_to_rgb(area / 7, .5, k)) for k in (.1, .25)])
    im = Image.new('RGB', (40, 20), wall); d = ImageDraw.Draw(im)
    d.line((0, 0, 39, 0), line); d.line((0, 10, 39, 10), line); d.line((0, 0, 0, 10), line); d.line((20, 10, 20, 19), line)
    im.save(ROOT / f'Bundled/game_wall_area{area}.png')
