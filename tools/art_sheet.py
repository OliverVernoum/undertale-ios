"""Contact sheet of the art, at iPhone density (3 pixels to the point). Called by make_art.py."""
from PIL import Image, ImageDraw, ImageFont
import pathlib
A = pathlib.Path(__file__).resolve().parent.parent / 'App/Assets'
W, G, O, Y = 'white', (150, 150, 150), (255, 138, 31), (255, 214, 64)

def font(px): return ImageFont.truetype(str(A / 'PixelType.ttf'), px)
def art(name, k, tint=None):
    im = Image.open(A / f'Assets.xcassets/{name}.imageset/{name}.png').convert('RGBA')
    if tint: im.paste(Image.new('RGBA', im.size, tint), mask=im.getchannel('A'))
    return im.resize((im.width * k, im.height * k), Image.NEAREST)
def app_icon(kind, s):
    im = Image.open(A / f'Assets.xcassets/AppIcon.appiconset/icon-{kind}.png').convert('RGBA')
    m = Image.new('L', im.size); ImageDraw.Draw(m).rounded_rectangle((0, 0, 1023, 1023), 230, fill=255)
    im.putalpha(m); return im.resize((s, s), Image.LANCZOS)

def sheet(out):
    S = Image.new('RGB', (2700, 2700)); d = ImageDraw.Draw(S)
    def paste(im, x, y): S.paste(im, (x, y), im)
    def text(x, y, s, px, c=W): d.text((x, y), s, font=font(px), fill=c)
    # icons on two wallpapers
    d.rectangle((0, 0, 1349, 620), fill=(210, 224, 240)); d.rectangle((1350, 0, 2699, 620), fill=(26, 32, 56))
    for x0, kinds in ((40, ('light', 'tinted')), (1390, ('dark', 'light'))):
        paste(app_icon(kinds[0], 540), x0, 40)
        for i, s in enumerate((180, 120, 60)): paste(app_icon(kinds[0], s), x0 + 580 + (0, 210, 360)[i], 40)
        paste(app_icon(kinds[1], 270), x0 + 580, 300)
    # menu screen, 390 pt wide
    x, y = 60, 690
    d.rectangle((x, y, x + 1170, y + 1180), outline=W, width=12)
    for i, (ic, t, s) in enumerate((('play', 'Play', 'Continue from the last save'), ('dojo', 'Battle Dojo', 'Practise any fight'), ('extras', 'Extras', '3 on'),
                                 ('mods', 'Mods', 'Add your own files'), ('settings', 'Settings', 'Touch, sound, screen'), ('saves', 'Saves', '2 slots, 1 backup'))):
        yy = y + 60 + i * 185; on = i == 1
        if on: paste(art('cursor_heart', 6), x + 40, yy + 26)
        paste(art('icon_' + ic, 6, Y if on else W), x + 125, yy)
        text(x + 260, yy - 8, t, 72, Y if on else W); text(x + 260, yy + 72, s, 48, G)
    # controls at 3 px a point, art scale x2 and x3
    x = 1330
    paste(art('dpad', 9), x, 690)
    lit = art('dpad', 9); lit.alpha_composite(art('dpad_lit_up', 9)); lit.alpha_composite(art('dpad_lit_right', 9)); paste(lit, x + 460, 690)
    base = art('stick_ring', 6); paste(base, x + 940, 690); paste(art('stick_knob', 6), x + 940 + 96, 690 + 96)
    paste(art('stick_knob_pressed', 6), x + 940 + 96, 1040)
    for i, b in enumerate(('confirm', 'cancel', 'menu', 'pause', 'blank')):
        paste(art('button_' + b, 9), x + i * 260, 1210); paste(art(f'button_{b}_pressed', 9), x + i * 260, 1450)
    paste(art('sparkle', 9), x, 1710)
    paste(art('cursor_heart', 9), x + 190, 1746)
    text(x + 330, 1710, '0123456789', 108); text(x + 330, 1820, 'HP 20/20  LV 7  $ 143  88%', 60, Y)
    # type
    y = 1930
    for s in ('ABCDEFGHIJKLMNOPQRSTUVWXYZ  0123456789', 'abcdefghijklmnopqrstuvwxyz  !?.,:;\'"()[]{}<>/\\|', '*&%@#$£€+-=_~^` ←↑→↓▲▶▼◀ ♥★✦✓✕ “”‘’–—… ¿¡«»©®°',
              'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØŒÙÚÛÜÝŸ', 'àáâãäåæçèéêëìíîïñòóôõöøœùúûüýÿß'):
        text(60, y, s, 60); y += 84
    y += 10
    for s, px in (('* The quick brown fox jumps over the lazy dog, and nobody minds. 15 pt', 45), ('* Hold the button to skip. Your save is safe (I checked, twice). 17 pt', 51)):
        text(60, y, s, px, G if px == 45 else W); y += 76
    text(60, y, 'Settings 22 pt', 66); text(700, y - 30, 'Battle Dojo 34 pt', 102, O)
    for i, px in enumerate((15, 17, 22, 34)): text(1650 + (0, 220, 460, 0)[i], y + (0, 0, 0, 34)[i], 'Pack my box: jugs 1234', px)
    S.save(out)
