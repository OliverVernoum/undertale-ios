#!/usr/bin/env python3
"""Draws all app art (icon, control pieces, section icons, Pixel Type font) from the code and text below. Needs Pillow and fontTools.
Run: python3 tools/make_art.py [contact-sheet.png]"""
import json, pathlib, shutil, sys, unicodedata
from PIL import Image, ImageDraw, ImageFont
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

HERE = pathlib.Path(__file__).resolve().parent
ASSETS = HERE.parent / 'App/Assets'
CAT = ASSETS / 'Assets.xcassets'
FONT = ASSETS / 'PixelType.ttf'

BLACK, WHITE, CLEAR = (0, 0, 0, 255), (255, 255, 255, 255), (0, 0, 0, 0)
ORANGE, YELLOW, RED = (255, 138, 31, 255), (255, 214, 64, 255), (240, 24, 56, 255)
CREAM, PINK, DIM = (255, 246, 190, 255), (255, 128, 140, 255), (120, 120, 120, 255)
INFO = {'author': 'xcode', 'version': 1}

# ---------- helpers ----------
def canvas(w, h=None, bg=CLEAR): return Image.new('RGBA', (w, h or w), bg)

def put(im, rows, x, y, c):
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch != '.': im.putpixel((x + i, y + j), c)

def frame(im, box, t, c, fill=BLACK):
    ImageDraw.Draw(im).rectangle(box, fill=fill, outline=c, width=t)

SPARKLE = [1, 1, 1, 2, 2, 3, 5, 8]   # half widths, from the tip to the middle

def spark(im, x, y):
    """16x16 four-point sparkle, pale in the middle."""
    for j, w in enumerate(SPARKLE + SPARKLE[::-1]):
        for i in range(8 - w, 8 + w): im.putpixel((x + i, y + j), YELLOW)
    put(im, rows('.##. #### #### .##.'), x + 6, y + 6, CREAM)

def disc(im, r, c):
    m = im.width / 2
    for y in range(im.height):
        for x in range(im.width):
            if (x + .5 - m) ** 2 + (y + .5 - m) ** 2 <= r * r: im.putpixel((x, y), c)

def rows(s): return s.split()

HEART = rows('.##..##. ######## ######## ######## .######. ..####.. ...##...')

# ---------- app icon: a heart ----------
BIG_HEART = [half + half[::-1] for half in rows('..####.. .######. #######. ######## ######## ######## ######## .####### ..###### ...##### ....#### .....### ......## .......#')]

def icon(heart=RED):
    big = canvas(16, 14)
    put(big, BIG_HEART, 0, 0, heart)
    im = canvas(1024, bg=BLACK)
    im.alpha_composite(big.resize((16 * 44, 14 * 44), Image.NEAREST), ((1024 - 16 * 44) // 2, (1024 - 14 * 44) // 2 + 12))
    return im

def make_icon():
    out = CAT / 'AppIcon.appiconset'
    out.mkdir()
    images = []
    for name, im in (('light', icon()), ('dark', icon()), ('tinted', icon(WHITE).convert('L'))):
        im.convert('RGB').save(out / f'icon-{name}.png', optimize=True)
        e = {'filename': f'icon-{name}.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}
        if name != 'light': e['appearances'] = [{'appearance': 'luminosity', 'value': name}]
        images.append(e)
    write_json(out, {'images': images, 'info': INFO})

# ---------- controls ----------
ICONS = {  # 16x16, one colour (template)
'icon_play': '''................ ..###........... ..#####......... ..######........ ..########...... ..#########..... ..###########... ..#############.
..#############. ..###########... ..#########..... ..########...... ..######........ ..#####......... ..###........... ................''',
'icon_dojo': '''##............## ###..........### .###........###. ..###......###.. ...###....###... ....###..###.... .....##.###..... .......###......
..##..###...##.. ..######.#####.. ...####..####... ...####..####... ..######.#####.. ####..##.#..#### ###..........### ###..........###''',
'icon_extras': '''.....##......#.. .....##.....###. .....##......#.. .....##......... ....####........ ...######....... ##############.. ##############..
...######....... ....####........ .....##......... .....##......##. .....##......##. .....##......... ................ ................''',
'icon_mods': '''.....####....... ....######...... ....######...... .....####....... ############.... ############.... ############.... ############.##.
################ ################ ############.##. ############.... ####....####.... ###......###.... ###......###.... ####....####....''',
'icon_settings': '''......####...... ......####...... ..##.######.##.. .##############. .##############. ..####....####.. .####......####. #####......#####
#####......##### .####......####. ..####....####.. .##############. .##############. ..##.######.##.. ......####...... ......####......''',
'icon_saves': '''#############... ####.....#####.. ####.....##.###. ####.....##.#### ####.....####### ################ ################ ################
###..........### ###..........### ###..######..### ###..........### ###..######..### ###..........### ###..........### ################''',
'icon_flower': '''................ ......####...... .....######..... ..###.####.###.. .#####.##.#####. .#####.##.#####. .####.#..#.####. ..###.#..#.###.. .....######..... ...####..####... ..#####..#####.. ..####.##.####.. ...##..##..##... .......##....... .......##....... ................''',
'icon_awards': '''................ ..############.. ..############.. ####.######.#### #..#.######.#..# #..#.######.#..# ##.#.######.#.## .###.######.###.
....########.... .....######..... ......####...... .......##....... .......##....... .....######..... ....########.... ....########....''',
'icon_wardrobe': '''......####...... .....##..##..... .....##..##..... .........##..... ........##...... .......##....... .......##....... ......####......
....##....##.... ...##......##... ..##........##.. .##..........##. ##............## ################ ################ ................''',
'icon_lock': '''................ .....######..... ....###..###.... ...###....###... ...##......##... ...##......##... ...##......##... ..############..
..############.. ..#####..#####.. ..#####..#####.. ..#####..#####.. ..#####..#####.. ..############.. ..############.. ................''',
'icon_note': '''.....########### .....########### .....########### .....##.......## .....##.......## .....##.......## .....##.......## .....##.......##
.....##.......## .....##.......## ..#####....##### .######...###### .######...###### .#####....#####. ..###......###.. ................''',
'icon_sound': '''................ .......#........ ......##.....#.. .....###......#. ....####..#...#. #######...#...## #######...#....# #######...##...#
#######...##...# #######...#....# #######...#...## ....####..#...#. .....###......#. ......##.....#.. .......#........ ................''',
}
GLYPH12 = {  # 12x12, for the framed buttons
'confirm': '''............ ..........## .........### ........###. .......###.. ##....###... ###..###.... .######..... ..####...... ...##....... ............ ............''',
'cancel': '''............ .##......##. .###....###. ..###..###.. ...######... ....####.... ....####.... ...######... ..###..###.. .###....###. .##......##. ............''',
'menu': '''############ #..........# #.#.######.# #..........# #..........# #.#.######.# #..........# #..........# #.#.######.# #..........# ############ ............''',
'pause': '''............ .####..####. .####..####. .####..####. .####..####. .####..####. .####..####. .####..####. .####..####. .####..####. .####..####. ............''',
}
ARROW = {'up': rows('...##... ..####.. .######. ########')}   # the other three are turned from this one

def dpad():
    im = canvas(48)
    d = ImageDraw.Draw(im)
    for c, i in ((WHITE, 0), (BLACK, 2)):
        d.rectangle((16 + i, i, 31 - i, 47 - i), fill=c)
        d.rectangle((i, 16 + i, 47 - i, 31 - i), fill=c)
    return im

def arm(c, fill=None):
    """The top arm: its arrow, and when lit its fill."""
    im = canvas(48)
    if fill: ImageDraw.Draw(im).rectangle((18, 2, 29, 17), fill=fill)
    put(im, ARROW['up'], 20, 7, c)
    return im

TURNS = {'up': None, 'left': Image.ROTATE_90, 'down': Image.ROTATE_180, 'right': Image.ROTATE_270}
def turned(im, way): return im.transpose(TURNS[way]) if TURNS[way] is not None else im

def button(glyph, c):
    im = canvas(24)
    frame(im, (0, 0, 23, 23), 2, c)
    if glyph:
        g = rows(GLYPH12[glyph])
        put(im, g, 6, 6, c)
        if glyph == 'confirm': put(im, ['.#.', '###', '.#.'], 6, 5, c)  # the little spark by the tick
    return im

def ring():
    im = canvas(56)
    disc(im, 28, WHITE); disc(im, 26, BLACK)
    for w in TURNS:
        tick = canvas(56); put(tick, rows('.##. ####'), 26, 5, DIM)
        im.alpha_composite(turned(tick, w))
    return im

def knob(c):
    im = canvas(24)
    disc(im, 12, c); disc(im, 10, BLACK)
    put(im, HEART, 8, 9, RED)
    return im

def cursor():
    im = canvas(8); put(im, HEART, 0, 0, RED); return im

def controls():
    base = dpad()
    for w in TURNS: base.alpha_composite(turned(arm(WHITE), w))
    yield 'dpad', base, False
    for w in TURNS: yield f'dpad_lit_{w}', turned(arm(BLACK, YELLOW), w), False
    yield 'stick_ring', ring(), False
    yield 'stick_knob', knob(WHITE), False
    yield 'stick_knob_pressed', knob(YELLOW), False
    for g in (*GLYPH12, None):
        yield f'button_{g or "blank"}', button(g, ORANGE), False
        yield f'button_{g or "blank"}_pressed', button(g, YELLOW), False
    yield 'cursor_heart', cursor(), False
    sp = canvas(16); spark(sp, 0, 0)
    yield 'sparkle', sp, False
    for name, art in ICONS.items():
        im = canvas(16); put(im, rows(art), 0, 0, WHITE); yield name, im, True

def write_json(folder, data): (folder / 'Contents.json').write_text(json.dumps(data, indent=2) + '\n')

def make_controls():
    for name, im, template in controls():
        out = CAT / f'{name}.imageset'
        out.mkdir()
        im.save(out / f'{name}.png', optimize=True)
        write_json(out, {'images': [{'filename': f'{name}.png', 'idiom': 'universal', 'scale': '1x'}], 'info': INFO,
                         'properties': {'preserves-vector-representation': False, 'template-rendering-intent': 'template' if template else 'original'}})

# ---------- font ----------
UPM, PX, BASE = 1200, 100, 8   # 12 px to the em; row 8 stands on the baseline
MARKS = {  # combining mark: rows, the last one ends 1 px above the letter
    '\u0300': ['##..', '.##.'], '\u0301': ['..##', '.##.'], '\u0302': ['.##.', '#..#'], '\u0303': ['.##.#', '#.##.'],
    '\u0308': ['##.##'], '\u030a': ['.##.', '#..#', '.##.'], '\u030c': ['#..#', '.##.']}

def read_glyphs():
    out, names = {}, None
    for line in (HERE / 'pixel_glyphs.txt').read_text().splitlines():
        if line.startswith('= '):
            names = [chr(int(n[2:], 16)) if n.startswith('U+') else n for n in line[2:].split()]
            for n in names:
                assert n not in out, f'{n!r} drawn twice'
                out[n] = []
        elif line and not line.startswith('# '):
            cols = line.split()
            assert len(cols) == len(names), (names, line)
            for n, c in zip(names, cols):
                assert not out[n] or len(out[n][0]) == len(c), (n, line)
                out[n].append(c)
    return out

def pixels(art, top=0): return {(x, top + y) for y, r in enumerate(art) for x, ch in enumerate(r) if ch != '.'}

def contours(px):
    """Outlines of a pixel set, y down, filled side on the right (clockwise on screen, as TrueType wants)."""
    nxt = {}
    for x, y in px:
        for (dx, dy), a, b in (((0, -1), (x, y), (x + 1, y)), ((1, 0), (x + 1, y), (x + 1, y + 1)),
                               ((0, 1), (x + 1, y + 1), (x, y + 1)), ((-1, 0), (x, y + 1), (x, y))):
            if (x + dx, y + dy) not in px: nxt.setdefault(a, []).append(b)
    while nxt:
        start = min(nxt); loop, at, d = [], start, None
        while True:
            opts = nxt[at]
            # where two pixels touch by a corner, turn right: they stay separate shapes
            b = next((o for o in opts if d and (o[0] - at[0], o[1] - at[1]) == (-d[1], d[0])), opts[0])
            opts.remove(b)
            if not opts: del nxt[at]
            nd = (b[0] - at[0], b[1] - at[1])
            if nd != d: loop.append(at)
            at, d = b, nd
            if at == start and (at not in nxt or len(loop) > 3): break
        yield loop

def make_font():
    art = read_glyphs()
    width = {c: len(r[0]) for c, r in art.items()}
    pix = {c: pixels(r) for c, r in art.items()}
    for cp in (*range(0xC0, 0x180), 0x1E9E):
        c = chr(cp); d = unicodedata.normalize('NFD', c)
        if c in pix or len(d) != 2 or d[0] not in pix: continue
        base = {'i': '\u0131', 'j': '\u0237'}.get(d[0], d[0])
        w = width[base]
        if d[1] == '\u0327': extra = pixels(['..##', '.##.'], 8)
        elif d[1] in MARKS:
            m = MARKS[d[1]]
            top = min(y for _, y in pix[base]) - 1 - len(m)
            # the ring sits on the letter: at three rows it would leave the line
            if d[1] == '\u030a': top += 1
            mw = len(m[0]); shift = (w - mw + (base == '\u0131')) // 2
            extra = {(x + shift, y) for x, y in pixels(m, top)}
        else: continue
        if d[1] == '\u0327': extra = {(x + (w - 4) // 2, y) for x, y in extra}
        left = min(0, min(x for x, _ in extra))
        pix[c] = {(x - left, y) for x, y in pix[base] | extra}
        width[c] = max(w - left, 1 + max(x for x, _ in pix[c]))
    pix[' '] = pix['\u00a0'] = set(); width[' '] = width['\u00a0'] = 3
    pix['\u2212'], width['\u2212'] = pix['–'], width['–']

    names = {c: f'uni{ord(c):04X}' for c in sorted(pix)}
    glyphs, metrics = {}, {}
    def build(name, px, w):
        pen = TTGlyphPen(None)
        for loop in contours(px):
            pts = [(x * PX, (BASE - y) * PX) for x, y in loop]
            pen.moveTo(pts[0]); [pen.lineTo(p) for p in pts[1:]]; pen.closePath()
        glyphs[name] = pen.glyph()
        metrics[name] = ((w + 1) * PX, min((x for x, _ in px), default=0) * PX)
    build('.notdef', pixels(['######'] + ['#....#'] * 6 + ['######']), 6)
    for c, n in names.items(): build(n, pix[c], width[c])

    fb = FontBuilder(UPM, isTTF=True)
    fb.setupGlyphOrder(list(glyphs)); fb.setupCharacterMap({ord(c): n for c, n in names.items()})
    fb.setupGlyf(glyphs); fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=1100, descent=-300, lineGap=0)
    fb.setupNameTable({'familyName': 'Pixel Type', 'styleName': 'Regular', 'uniqueFontIdentifier': 'PixelType 1.0', 'fullName': 'Pixel Type',
                       'psName': 'PixelType', 'version': 'Version 1.000'})
    fb.setupOS2(sTypoAscender=1100, sTypoDescender=-300, sTypoLineGap=0, usWinAscent=1200, usWinDescent=300, sxHeight=600, sCapHeight=800,
                fsSelection=0x40 | 0x80, usWeightClass=400, usWidthClass=5, version=4)
    fb.setupPost(underlinePosition=-150, underlineThickness=100)
    fb.font['head'].created = fb.font['head'].modified = 3849984000   # fixed date, so that the file is the same each run
    fb.font.recalcTimestamp = False
    fb.save(FONT)
    # self-check: every outline fills exactly its own pixels
    f = ImageFont.truetype(str(FONT), 120)   # large, so that hinting moves nothing
    for c, px in pix.items():
        im = Image.new('L', (120, 160)); ImageDraw.Draw(im).text((0, 10 * (4 + BASE)), c, font=f, fill=255, anchor='ls')
        got = {(x, y - 4) for x in range(12) for y in range(16) if im.getpixel((x * 10 + 5, y * 10 + 5)) > 127}
        assert got == px, (c, got ^ px)
    return pix

if __name__ == '__main__':
    shutil.rmtree(CAT, ignore_errors=True)
    CAT.mkdir(parents=True)
    write_json(CAT, {'info': INFO})
    make_icon(); make_controls(); n = make_font()
    print(len(list(CAT.glob('*.imageset'))), 'image sets,', len(n), 'characters')
    if len(sys.argv) > 1:
        sys.path.insert(0, str(HERE))
        from art_sheet import sheet
        sheet(sys.argv[1])
