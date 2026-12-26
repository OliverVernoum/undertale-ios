#!/usr/bin/env python3
"""Makes the menu fonts from your own files, into Bundled/ (kept out of git). Needs Pillow, numpy and fontTools.

python3 tools/game_fonts.py [--title picture.jpg]   the game's dialogue font, and the lettering in the picture
                                                    (game_papyrus.ttf and game_sans.ttf: harness look, as on a phone)
python3 tools/game_fonts.py --stand-in              our own letters in the same sizes, for test builds
"""
import argparse, io, pathlib, struct, sys
import numpy as np
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from PIL import Image
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from make_art import contours, pixels, read_glyphs

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / 'Bundled'
PX = 100

def save(file, ps, glyphs, em, base, ascent, descent):
    """glyphs: character -> (pixels with y down, advance). `base` is the baseline's row."""
    glyphs = {'.notdef': (set(), 6), **glyphs}
    names = {c: c if c == '.notdef' else f'uni{ord(c):04X}' for c in glyphs}
    outlines, metrics = {}, {}
    for c, (px, advance) in glyphs.items():
        pen = TTGlyphPen(None)
        for loop in contours(px):
            points = [(round(x * PX), round((base - y) * PX)) for x, y in loop]
            pen.moveTo(points[0]); [pen.lineTo(p) for p in points[1:]]; pen.closePath()
        outlines[names[c]] = pen.glyph()
        metrics[names[c]] = (advance * PX, min((x for x, _ in px), default=0) * PX)
    fb = FontBuilder(em * PX, isTTF=True)
    fb.setupGlyphOrder(list(outlines))
    fb.setupCharacterMap({ord(c): n for c, n in names.items() if c != '.notdef'})
    fb.setupGlyf(outlines); fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=ascent * PX, descent=-descent * PX, lineGap=0)
    fb.setupNameTable({'familyName': ps, 'styleName': 'Regular', 'uniqueFontIdentifier': ps, 'fullName': ps, 'psName': ps, 'version': 'Version 1.000'})
    fb.setupOS2(sTypoAscender=ascent * PX, sTypoDescender=-descent * PX, usWinAscent=ascent * PX, usWinDescent=descent * PX)
    fb.setupPost()
    fb.save(file)
    print(file.name, len(glyphs) - 1, 'characters')

def dialogue(data):
    """fnt_main, whose pixels are 2x2 in the game's texture."""
    u32 = lambda o: struct.unpack_from('<I', data, o)[0]
    chunks, p = {}, 8
    while p < len(data):
        chunks[data[p:p + 4]] = p + 8; p += 8 + u32(p + 4)
    listed = lambda o: [u32(o + 4 + 4 * i) for i in range(u32(o))]
    name = lambda o: data[o:data.index(b'\0', o)]
    font = next(f for f in listed(chunks[b'FONT']) if name(u32(f)) == b'fnt_main')
    page = struct.unpack_from('<11H', data, u32(font + 28))
    png = u32(listed(chunks[b'TXTR'])[page[10]] + 4)
    sheet = np.array(Image.open(io.BytesIO(data[png:])).convert('RGBA'))[page[1]:, page[0]:, 3] > 127
    glyphs = {}
    for g in listed(font + 40):
        code, x, y, w, h, shift, offset = struct.unpack_from('<5H2h', data, g)
        if 0x3000 <= code: continue # the Japanese placeholders
        cell = sheet[y:y + h, x:x + w][::2, ::2]
        assert (np.repeat(np.repeat(cell, 2, 0), 2, 1)[:h, :w] == sheet[y:y + h, x:x + w]).all(), chr(code)
        rows, columns = np.nonzero(cell)
        glyphs[chr(code)] = ({(int(c) + offset // 2, int(r)) for c, r in zip(columns, rows)}, (shift + 1) // 2)
    base = 1 + max(y for _, y in glyphs['A'][0])
    return glyphs, base

LINES = ['ABCDEF', 'GHIJKL', 'MNOPQ', 'RSTUVW', 'XYZ', 'abcdef', 'ghijkl', 'mnopq', 'rstuvw', 'xyz', '1234567890', '!@ $    ']

def lettering(picture):
    """Reads the picture's letters off their grid. Capitals have the hearts, small letters are the plain capitals."""
    dark = np.array(Image.open(picture).convert('L')) < 128
    dark = dark[:int(dark.shape[0] * 0.93)] # below is the site's name
    def runs(line):
        edges = np.flatnonzero(np.diff(np.r_[0, line.astype(int), 0]))
        return list(zip(edges[::2], edges[1::2]))
    glyphs = {}
    lines = runs(dark.any(1))
    assert len(lines) == len(LINES), len(lines)
    ux, uy = 7.46, 7.67 # one letter pixel in this picture
    for (top, bottom), letters in zip(lines, LINES):
        for (left, right), c in zip(runs(dark[top:bottom].any(0)), letters, strict=True):
            if c == ' ': continue
            size = round((right - left) / ux), round((bottom - top) / uy)
            px = {(x, y) for x in range(size[0]) for y in range(size[1])
                  if top + (y + .5) * uy < dark.shape[0] and dark[int(top + (y + .5) * uy), int(left + (x + .5) * ux)]}
            glyphs[c] = (px, size[0] + 1)
    if '$' in glyphs: # the only line whose first row is above the letters
        for c in '!@$': glyphs[c] = ({(x, y - 1) for x, y in glyphs[c][0]}, glyphs[c][1])
    glyphs[' '] = (set(), 6)
    return glyphs

if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('--title', type=pathlib.Path); a.add_argument('--stand-in', action='store_true')
    a = a.parse_args()
    if a.stand_in:
        ours = {c: pixels(rows) for c, rows in read_glyphs().items()}
        top = min(y for _, y in ours['A']); base = 1 + max(y for _, y in ours['A'])
        save(OUT / 'game_main.ttf', 'GameMain', {**{c: (px, 7) for c, px in ours.items()}, ' ': (set(), 7)}, 16, base, 13, 4)
        for who in 'papyrus', 'sans': # leaning, to be told apart
            save(OUT / f'game_{who}.ttf', 'Game' + who.capitalize(), {**{c: ({(x + (base - y) // 3, y) for x, y in px}, 10) for c, px in ours.items()}, ' ': (set(), 10)}, 16, base, 13, 4)
        wide = {c: ({(x * 2 + i, y) for x, y in px for i in (0, 1)}, 11) for c, px in ours.items() if c.isascii()}
        save(OUT / 'game_title.ttf', 'GameTitle', {**wide, ' ': (set(), 6)}, 12, base, 11, 3)
    else:
        glyphs, base = dialogue((OUT / 'data.win').read_bytes())
        save(OUT / 'game_main.ttf', 'GameMain', glyphs, 16, base, 13, 4)
        if a.title: save(OUT / 'game_title.ttf', 'GameTitle', lettering(a.title), 12, 9, 11, 3)
