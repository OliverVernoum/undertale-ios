#!/usr/bin/env python3
"""Makes the touch buttons, D-pad, menu icons, portrait walls and menu backgrounds from Bundled/data.win, into
Bundled/game_*.png (kept out of git). Without these files the app uses its own art.
Run: make -C Engine/linux-harness OUT=/tmp/harness && python3 tools/game_art.py /tmp/harness/harness"""
import os
import pathlib
import subprocess
import sys
import tempfile
import numpy as np
from PIL import Image
from game_sprites import Game

OUT = pathlib.Path(__file__).resolve().parent.parent / 'Bundled'
g = Game(OUT / 'data.win')
BLACK, WHITE, CLEAR = (0, 0, 0, 255), (255, 255, 255, 255), (0, 0, 0, 0)

def mask(im, box=None):
    """The non-black part of a battle button's sprite, cut to its shape."""
    a = np.array(im.crop(box) if box else im); m = (a[..., 3] > 0) & (a[..., :3].max(2) > 60)
    ys, xs = np.nonzero(m); return m[ys.min():ys.max() + 1, xs.min():xs.max() + 1]

def stamp(im, m, x, y, c): im.paste(c, (x, y), Image.fromarray((m * 255).astype(np.uint8)))
def middle(im, m, x, y, c): stamp(im, m, round(x - m.shape[1] / 2), round(y - m.shape[0] / 2), c)
def drawn(s): return np.array([[ch == '#' for ch in r] for r in s.split()])
def twice(m): return np.repeat(np.repeat(m, 2, 0), 2, 1)

fight, spare, item, talk, save = (g.sprite(f'spr_{n}bt') for n in ('fight', 'spare', 'item', 'talk', 'save'))
ORANGE, YELLOW, GREY = fight[0].getpixel((0, 0)), spare[1].getpixel((0, 0)), save[0].getpixel((0, 0))
ICON = (4, 4, 27, 38)
heart, small = g.sprite('spr_heart')[0], g.sprite('spr_heartsmall')[0]
# The lettering has no Z or X, so these two are ours, with its weight and its ticks.
Z = drawn('''################# ################# ################# ################# ###.........##### ##.........#####. #.........#####.. .........#####...
........#####.... .......#####..... ......#####...... .....#####....... ....#####........ ...#####......... ..#####.........# .#####.........## #####.........### ####.........####
################# ################# ################# ################# #################'''.replace('\n', ' '))
X = drawn('''#####.......##### #####.......##### #####.......##### .####.......####. .#####.....#####. ..####.....####.. ..#####...#####.. ...####...####... ...#####.#####...
....#########.... .....#######..... .....#######..... ....#########.... ...#####.#####... ...####...####... ..#####...#####.. ..####.....####.. .#####.....#####.
.####.......####. #####.......##### #####.......##### #####.......##### #####.......#####'''.replace('\n', ' '))
def taller(m, rows): return np.insert(m, rows, m[rows], 0)
Z, X = taller(Z, [2, 9, 14, 21]), taller(X, [1, 2, 20, 21])
C = mask(talk[0], (58, 4, 80, 38))
BARS = drawn(' '.join(['#####...#####'] * 27))

def low_circle(size, unit=2):
    """A round shape with eight chunky sides in steps of `unit` pixels, and its inside: one step in, corners too."""
    n = size // unit; yy, xx = np.mgrid[0:n, 0:n]; dx, dy = abs(xx + .5 - n / 2), abs(yy + .5 - n / 2)
    whole = np.pad(dx + dy < n * .72, 1)
    inside = np.min([np.roll(whole, (a, b), (0, 1)) for a in (-1, 0, 1) for b in (-1, 0, 1)], 0)
    return [np.repeat(np.repeat(m[1:-1, 1:-1], unit, 0), unit, 1) for m in (whole, inside)]

def button(icon, letter, colour, pressed, size=60):
    """A battle button cut round: icon and letter, or when pressed the soul and the letter, as in the game."""
    im = Image.new('RGBA', (size, size), CLEAR); c = YELLOW if pressed else colour; m = size // 2
    whole, inside = low_circle(size); stamp(im, whole, 0, 0, c); stamp(im, inside, 0, 0, BLACK)
    if icon is None: middle(im, letter, m, m, c)
    else:
        if pressed: im.alpha_composite(heart, (m - 19, m - 8))
        else: middle(im, icon, m - 11, m, c)
        middle(im, letter, m + 10, m, c)
    return im

ARROWS = {'up': 'spr_uppbutton', 'down': 'spr_downpbutton', 'left': 'spr_leftpbutton', 'right': 'spr_rightpbutton'}
def arrow(way):
    a = np.array(g.sprite(ARROWS[way])[1])[..., :3].astype(int) # the lit frame: the arrow is its bright part
    return twice(a[..., 1] > 180)
ARM = {'up': (24, 0), 'down': (24, 48), 'left': (0, 24), 'right': (48, 24)}

def plus(c, inset, size=72, arm=24):
    im = Image.new('RGBA', (size, size), CLEAR); m = (size - arm) // 2
    im.paste(c, (m + inset, inset, m + arm - inset, size - inset)); im.paste(c, (inset, m + inset, size - inset, m + arm - inset)); return im

def dpad():
    im = plus(WHITE, 0); im.alpha_composite(plus(BLACK, 2))
    for w, (x, y) in ARM.items(): middle(im, arrow(w), x + 12 + (w == 'left') * 1 - (w == 'right') * 1, y + 12, WHITE)
    im.alpha_composite(heart, (28, 28)); return im

def lit(way):
    """Laid over the D-pad: this arm in the colour of a chosen button."""
    im = plus(YELLOW, 0); im.alpha_composite(plus(BLACK, 2)); out = Image.new('RGBA', im.size, CLEAR)
    x, y = ARM[way]; box = {'up': (24, 0, 48, 24), 'down': (24, 48, 48, 72), 'left': (0, 24, 24, 48), 'right': (48, 24, 72, 48)}[way]
    out.paste(im.crop(box), box[:2]); middle(out, arrow(way), x + 12 + (way == 'left') - (way == 'right'), y + 12, YELLOW); return out

def icon(m): # white; the app colours it
    im = Image.new('RGBA', (28, 28), CLEAR); middle(im, m, 14, 14, WHITE); return im

def knob(c):
    # the round tile of the game's puzzles, at twice the size
    im = Image.new('RGBA', (32, 32), CLEAR); yy, xx = np.mgrid[0:16, 0:16]; d = np.hypot(xx - 7.5, yy - 7.5)
    stamp(im, twice(d < 8), 0, 0, c); stamp(im, twice(d < 7), 0, 0, BLACK); im.alpha_composite(heart, (8, 9)); return im

def ring(c, size=72):
    im = Image.new('RGBA', (size, size), CLEAR); whole, inside = low_circle(size); stamp(im, whole, 0, 0, c); stamp(im, inside, 0, 0, BLACK); return im

# ---------- the portrait look: one wall and one set of colours for each area ----------
# BSTitle number: line (also in HandheldView.swift), fill, heart, room, part of its 320x240 picture that shows only wall
AREAS = {
    1: ((150, 92, 156), (16, 6, 20), (176, 34, 62), 'room_ruins6', (20, 20, 100, 60)),
    2: ((104, 130, 178), (6, 10, 24), (186, 40, 66), 'room_tundra3', (0, 0, 140, 80)),
    3: ((88, 98, 190), (4, 5, 26), (172, 36, 70), 'room_water_savepoint1', (108, 24, 226, 64)),
    4: ((188, 84, 46), (20, 4, 4), (214, 46, 34), 'room_fire6', (144, 158, 316, 196)),
    5: ((58, 132, 206), (2, 8, 30), (196, 40, 74), 'room_fire_core1', (80, 88, 240, 160)),
    6: ((146, 146, 150), (12, 12, 14), (190, 40, 48), 'room_castle_elevatorout', (4, 62, 114, 136)),
    7: ((74, 136, 124), (2, 12, 12), (160, 36, 52), 'room_truelab_hub', (100, 82, 230, 150)),
}
# Menu backgrounds. Theme.swift says which column a tall phone puts in the middle.
SCENES = {'cave': 'room_castle_throneroom', 'snow': 'room_tundra_town', 'marsh': 'room_water_statue', 'forge': 'room_fire_coreview2', 'ruins': 'room_ruins1'}
HIDDEN = ['obj_mainchara', 'obj_savepoint', 'obj_dialoguer', 'OBJ_WRITER', 'obj_toroverworld1', 'obj_toroverworld2', 'obj_toroverworld3', 'obj_toriel']

def room(harness, name):
    """The game's own picture of a room, without anyone in it."""
    with tempfile.TemporaryDirectory() as saves, tempfile.TemporaryDirectory() as shots:
        poke = f'60:room={name},' + ','.join(f'140:hide={o}' for o in HIDDEN)
        subprocess.run([harness, 'run', OUT / 'data.win', saves, shots, '640x480', '150', '', '145'], check=True, env={**os.environ, 'POKE': poke}, capture_output=True)
        return Image.open(next(pathlib.Path(shots).glob('*.png'))).convert('RGB').resize((320, 240), 0)

def tile(im):
    """The part of it that repeats with the least visible seam."""
    a = np.array(im).astype(int)
    def period(a, low):
        n = a.shape[0]; cost = lambda p: np.abs(a[p:] - a[:-p]).mean()
        return min(range(low, max(low + 1, n * 2 // 3)), key=lambda p: (round(cost(p), 1), p))
    w, h = period(a.swapaxes(0, 1), 16), period(a, 16); return im.crop((0, 0, w, h))

def tint(im, line, fill, heart):
    a = np.array(im); rgb = a[..., :3].astype(int); there = a[..., 3] > 0
    red = there & (rgb[..., 0] > 200) & (rgb[..., 1] < 40); dark = there & (rgb.max(2) < 40)
    a[there & ~red & ~dark] = (*line, 255); a[dark] = (*fill, 165); a[red] = (*heart, 255); return Image.fromarray(a)

def main(harness=None):
    for old in OUT.glob('game_*.png'): old.unlink()
    art = {'dpad': dpad(), 'cursor_heart': heart, 'stick_knob': knob(WHITE), 'stick_knob_pressed': knob(YELLOW)}
    art |= {f'dpad_lit_{w}': lit(w) for w in ARM}
    for name, i, letter, colour in (('confirm', mask(fight[0], ICON), Z, ORANGE), ('cancel', mask(spare[0], ICON), X, ORANGE),
                                    ('menu', mask(item[0], ICON), C, ORANGE), ('pause', None, BARS, GREY)):
        art[f'button_{name}'], art[f'button_{name}_pressed'] = button(i, letter, colour, False), button(i, letter, colour, True)
    art |= {f'dog{i + 1}': g.sprite(n)[f] for i, (n, f) in enumerate((('spr_sleepdog', 0), ('spr_sleepdog', 1), ('spr_wakedog', 0)))}
    art |= {'icon_dojo': icon(mask(fight[0], ICON)), 'icon_saves': icon(mask(save[0], ICON)), 'icon_mods': icon(mask(item[0], ICON))}
    art['stick_ring'] = ring(WHITE)
    if harness:
        for n, (line, fill, heart_colour, name, box) in AREAS.items():
            for k in ('dpad', 'button_confirm', 'button_cancel', 'button_menu', 'button_pause', 'stick_ring', 'stick_knob'):
                art[f'{k}_area{n}'] = tint(art[k], line, fill, heart_colour)
            art[f'wall_area{n}'] = tile(room(harness, name).crop(box)).point(lambda v: v * (30 if n == 2 else 42) // 100) # the snow is bright
        for n, name in SCENES.items(): art[f'scene_{n}'] = room(harness, name)
    for name, im in art.items(): im.save(OUT / f'game_{name}.png')
    print(len(art), 'pictures'); return art

if __name__ == '__main__': main(sys.argv[1] if len(sys.argv) > 1 else None)
