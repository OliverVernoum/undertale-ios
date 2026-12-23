#!/usr/bin/env python3
"""Draws the menu backgrounds and the handheld's buttons into the asset catalog. All original. Needs Pillow, numpy and fontTools.
Run: python3 tools/make_scenes.py [preview.png]

Scenes are 400x440. A tall phone shows the middle 200 columns, a wide one the lower half, so the interest is there.
They stay dark: menu text sits on them."""
import sys
import numpy as np
from PIL import Image
from make_art import CAT, INFO, ORANGE, YELLOW, WHITE, canvas, disc, put, rows, write_json

W, H = 400, 440
Y, X = np.mgrid[0:H, 0:W]
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]])[Y % 4, X % 4] / 16

def ramp(value, colours):
    """value 0...1 to a few flat colours, with ordered dither between neighbours."""
    v = np.clip(value, 0, 1) * (len(colours) - 1)
    return np.array(colours, np.uint8)[np.clip((v + BAYER * .999).astype(int), 0, len(colours) - 1)]

def noise(rng, n, step):
    """Smooth 1-D noise, -1...1."""
    k = rng.uniform(-1, 1, n // step + 3); t = np.arange(n) / step; i = t.astype(int); f = t - i; f = f * f * (3 - 2 * f)
    return k[i] * (1 - f) + k[i + 1] * f

def rough(rng, n): return noise(rng, n, 60) * .55 + noise(rng, n, 17) * .3 + noise(rng, n, 5) * .15

class Scene:
    def __init__(self, seed, sky, colours):
        self.rng = np.random.default_rng(seed); self.a = ramp(sky, colours)
    def fill(self, mask, c): self.a[mask] = c
    def dot(self, x, y, c):
        if 0 <= x < W and 0 <= y < H: self.a[int(y), int(x)] = c
    def art(self, x, y, picture, colours):
        for j, r in enumerate(picture.split()):
            for i, ch in enumerate(r):
                if ch != '.': self.dot(x + i, y + j, colours[ch])
    def mass(self, mask, body, rim, dark, grain=.05):
        """A rock-like shape: lit upper edges, speckled inside, darker lower edges."""
        self.fill(mask, body)
        self.fill(mask & (self.rng.random((H, W)) < grain), dark)
        up = np.zeros_like(mask); up[1:] = mask[:-1]; down = np.zeros_like(mask); down[:-1] = mask[1:]
        self.fill(mask & ~up, rim); self.fill(mask & ~down, dark)
        left = np.zeros_like(mask); left[:, 1:] = mask[:, :-1]; right = np.zeros_like(mask); right[:, :-1] = mask[:, 1:]
        self.fill(mask & (~left | ~right) & (BAYER < .5), rim)
    def walls(self, inset, wobble, body, rim, dark):
        l, r = inset + rough(self.rng, H) * wobble, inset + rough(self.rng, H) * wobble
        self.mass((X < l[:, None]) | (W - 1 - X < r[:, None]), body, rim, dark)
        for _ in range(170): # cracks and ledges
            side = self.rng.random() < .5; y = self.rng.integers(4, H - 4); lim = (l if side else r)[y] - 8
            if lim < 8: continue
            x = int(self.rng.integers(2, int(lim))); n = int(self.rng.integers(4, 13))
            for i in range(n):
                px = x + i; yy = y + (i > n * .6)
                self.dot(px if side else W - 1 - px, yy, dark); self.dot(px if side else W - 1 - px, yy + 1, rim if i % 3 == 0 else body)
    def ceiling(self, depth, wobble, body, rim, dark, spikes=0):
        d = depth + rough(self.rng, W) * wobble
        for _ in range(spikes):
            c, h, w = self.rng.integers(0, W), self.rng.integers(14, 58), self.rng.integers(3, 9)
            d = np.maximum(d, depth + h * (1 - np.abs(np.arange(W) - c) / w))
        self.mass(Y < d[None], body, rim, dark)

def column(s, x, top, w, c, broken=True):
    body, rim, dark, deep = c
    m = (X >= x) & (X < x + w) & (Y >= top + (rough(s.rng, W)[None] * 7 if broken else 0)) & (Y < 414)
    s.fill(m, body)
    for i in range(3, w - 2, 5): s.fill(m & (X == x + i), dark); s.fill(m & (X == x + i + 1), rim)
    s.fill(m & (X >= x + w - 3), deep)
    for y in range(top + 26, 414, 31): s.fill(m & (Y == y), deep); s.fill(m & (Y == y + 1), rim)
    s.fill((X >= x - 4) & (X < x + w + 4) & (Y >= 408) & (Y < 420), body); s.fill((X >= x - 4) & (X < x + w + 4) & (Y == 408), rim)

def cave():
    glow = np.exp(-((X - 200) / 90.) ** 2) * (.25 + .75 * Y / H)
    s = Scene(3, glow * .8, [(8, 5, 16), (15, 10, 28), (24, 17, 42), (35, 26, 56)])
    for depth, c in ((70, ((18, 13, 34), (34, 26, 60), (12, 8, 24))),): # a far wall with arches
        for x0 in (104, 262): column(s, x0, 210, 26, ((25, 19, 44), (38, 30, 64), (17, 12, 32), (11, 8, 22)), broken=False)
        s.mass((np.abs(X - 200) < 104) & (Y > 196) & (Y < 212) , *c)
    # light from the hole
    for half0, half1, k in ((78, 132, 13), (56, 98, 15), (34, 62, 18), (15, 28, 20)):
        edge = half0 + (half1 - half0) * Y / H; sway = noise(s.rng, H, 80)[:, None] * 3
        m = (np.abs(X - 200 - sway) < edge) & ((BAYER < .5) | (np.abs(X - 200) < edge - 5))
        s.a[m] = np.minimum(s.a[m] + np.array([1, .9, .62]) * k, 200).astype(np.uint8)
    s.ceiling(24, 16, (22, 15, 40), (52, 40, 84), (13, 9, 26), 26)
    hole = np.abs(X - 200) < 40 - 15 * (Y / 40.) ** 2 + rough(s.rng, H)[:, None] * 9 # to the sky
    hole &= Y < 40 + rough(s.rng, W)[None] * 7
    s.a[hole] = ramp(.25 + Y / 60. + np.exp(-((X - 200) / 22.) ** 2) * .4, [(88, 84, 92), (128, 122, 118), (178, 168, 142), (222, 208, 166)])[hole]
    s.walls(96, 26, (18, 12, 34), (44, 33, 74), (10, 7, 21))
    s.walls(52, 24, (11, 8, 22), (28, 21, 50), (6, 4, 13))
    for _ in range(22): # vines
        x, n = int(s.rng.integers(90, 310)), int(s.rng.integers(18, 74)); y0 = 18
        if abs(x - 200) < 46: continue
        for i in range(n):
            dx = round(np.sin(i / 7 + x) * 1.4); s.dot(x + dx, y0 + i, (30, 58, 40))
            if i % 5 == 2: s.dot(x + dx + 1, y0 + i, (48, 88, 52)); s.dot(x + dx - 1, y0 + i + 1, (22, 44, 32))
    column(s, 112, 322, 24, ((52, 44, 74), (82, 72, 106), (36, 29, 56), (24, 18, 40)))
    column(s, 270, 356, 24, ((52, 44, 74), (82, 72, 106), (36, 29, 56), (24, 18, 40)))
    ground = 412 + rough(s.rng, W) * 5
    s.mass(Y > ground[None], (20, 14, 34), (46, 36, 70), (12, 8, 22))
    mound = 432 - np.sqrt(np.clip(1 - ((np.arange(W) - 200) / 96.) ** 2, 0, 1)) * 44 + rough(s.rng, W) * 3
    lit = np.clip(1 - np.abs(X - 200) / 100., 0, 1)
    m = (Y > mound[None]) & (np.abs(X - 200) < 96); s.a[m] = ramp(lit * .8 + (Y < mound[None] + 5) * .25, [(14, 30, 24), (24, 52, 32), (40, 80, 38), (66, 112, 44)])[m]
    for _ in range(260):
        x = int(s.rng.normal(200, 45)); 
        if abs(x - 200) > 92: continue
        y = int(mound[x] + abs(s.rng.normal(0, 12)))
        for i in range(int(s.rng.integers(2, 6))): s.dot(x, y - i, (70, 122, 48) if i else (30, 62, 34))
    for _ in range(74): # golden flowers
        x = int(s.rng.normal(200, 42)); 
        if abs(x - 200) > 88: continue
        y = int(mound[x] + s.rng.integers(-3, 32)); k = 1 - abs(x - 200) / 150
        g = lambda r, gg, b: tuple(int(v * k) for v in (r, gg, b))
        for i in range(4): s.dot(x + 2, y + 5 + i, (38, 84, 38))
        s.art(x, y, '.a.a. aabaa .bcb. aabaa .a.a.', {'a': g(232, 178, 40), 'b': g(255, 224, 96), 'c': g(168, 96, 24)})
    return s.a

PINE = 90
def pine(s, x, base, h, c):
    body, rim, dark, snow = c
    m = np.zeros((H, W), bool); caps = np.zeros((H, W), bool); tiers = max(3, h // 16)
    for t in range(tiers):
        y0, y1 = base - h + t * h * .8 / tiers, base - h + (t + 1.7) * h * .8 / tiers
        half = (Y - y0) / max(1, y1 - y0) * (h * .1 + h * .22 * (t + 1) / tiers)
        inside = (Y >= y0) & (Y < y1) & (np.abs(X - x) <= half + (X * 7 + Y * 3) % 3)
        m |= inside; caps |= inside & (Y > y1 - 2 - 4 * s.rng.random(W)[None]) & (np.repeat(s.rng.random(W // 3 + 1), 3)[:W][None] < .55); caps |= inside & (np.abs(X - x) > half - 2.5) & (X < x)
    s.fill((np.abs(X - x) < 3) & (Y > base - h * .25) & (Y < base + 3), dark)
    s.fill(m, body); s.fill(m & (X > x) & (BAYER < .45), dark); s.fill(m & caps, snow); s.fill(m & caps & (X > x), rim)

def snow():
    s = Scene(11, Y / H * 1.1, [(5, 7, 20), (8, 13, 32), (13, 21, 46), (20, 32, 62), (30, 46, 78)])
    for _ in range(130): s.dot(int(s.rng.integers(0, W)), int(s.rng.integers(0, 230)), [(60, 76, 112), (96, 112, 146), (150, 162, 186)][int(s.rng.integers(0, 3))])
    far = 268 + rough(s.rng, W) * 26; s.mass(Y > far[None], (15, 24, 48), (34, 50, 84), (12, 19, 40), .02)
    order = lambda n, lo, hi: sorted(s.rng.integers(lo, hi, n))
    for x in range(-6, W + 10, 15): pine(s, x + int(s.rng.integers(-5, 6)), 330 + int(s.rng.integers(-5, 6)), int(s.rng.integers(60, 112)), ((13, 22, 44), (26, 40, 70), (9, 16, 34), (38, 54, 86)))
    bank = 334 + rough(s.rng, W) * 9; s.mass(Y > bank[None], (34, 48, 82), (70, 90, 128), (26, 38, 68), .03)
    for x in (112, 146, 262, 296, 60, 30, 340, 376): pine(s, x, 368 + int(s.rng.integers(-6, 8)), int(s.rng.integers(112, 196)), ((12, 26, 40), (56, 78, 112), (8, 17, 29), (104, 126, 160)))
    front = 388 + rough(s.rng, W) * 7; s.mass(Y > front[None], (58, 76, 116), (128, 148, 184), (46, 62, 98), .02)
    path = np.abs(X - 200 - np.sin((Y - 388) / 17.) * 12) < (Y - 384) * .7 + 5; p = path & (Y > front[None] + 1); s.fill(p, (44, 60, 96)); s.fill(p & (BAYER < .2), (36, 50, 84))
    # a lamp in the snow, with its light
    d = np.hypot(X - 239, (Y - 318) * 1.05)
    for r, k in ((58, 1.12), (40, 1.18), (24, 1.3), (13, 1.45)):
        m = (d < r) & ((BAYER < .5) | (d < r - 6)); s.a[m] = np.minimum(s.a[m] * k + np.array([15, 9, 1]), 205).astype(np.uint8)
    s.fill((np.abs(X - 239) < 2) & (Y > 324) & (Y < 398), (20, 18, 28)); s.fill((X == 238) & (Y > 324) & (Y < 398), (82, 72, 74))
    s.art(232, 306, '......kk....... ....kkkkkk..... ...kkkkkkkk.... ....kyyyyk..... ....kywwyk..... ....kywwyk..... ....kywwyk..... ....kyyyyk..... ....kyyyyk..... ...kkkkkkkk.... .....kkkk......', {'k': (22, 19, 29), 'y': (255, 186, 72), 'w': (255, 240, 178)})
    s.fill((np.abs(X - 239) < 9) & (np.abs(Y - 398) < 3), (128, 148, 184))
    # signpost
    s.fill((np.abs(X - 160) < 2) & (Y > 372) & (Y < 404), (56, 38, 34)); s.fill((np.abs(X - 160) < 13) & (np.abs(Y - 374) < 6), (84, 58, 46)); s.fill((np.abs(X - 160) < 13) & (Y == 368), (170, 184, 208)); s.fill((np.abs(X - 160) < 9) & ((Y == 372) | (Y == 376)) & (X % 5 != 0), (48, 32, 30))
    return s.a

def marsh():
    s = Scene(23, np.clip((Y - 90) / 330., 0, 1) * .9, [(3, 6, 20), (5, 12, 34), (7, 21, 50), (9, 34, 66), (12, 48, 80)])
    for _ in range(150):
        x, y = int(s.rng.integers(0, W)), int(s.rng.integers(0, 260)); c = [(34, 76, 116), (60, 130, 160), (130, 210, 220)][int(s.rng.choice(3, p=[.6, .3, .1]))]; s.dot(x, y, c)
        if c[0] == 130: [s.dot(x + a, y + b, (44, 104, 140)) for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1))]
    for x0, w in ((150, 26), (236, 17), (196, 8)): # falls
        m = (np.abs(X - x0 - w / 2 + 0.) < w / 2) & (Y > 20) & (Y < 352); s.a[m] = ramp(.45 + .5 * np.sin(X * 1.9 + x0) * np.sin(Y / 19. + X * .9), [(12, 44, 82), (22, 74, 116), (40, 110, 150), (84, 162, 190)])[m]
        for _ in range(w * 5): s.dot(int(s.rng.normal(x0 + w / 2, w * .7)), int(350 - abs(s.rng.normal(0, 7))), (110, 180, 200))
    s.ceiling(52, 22, (7, 13, 34), (22, 42, 78), (4, 8, 22), 34)
    s.walls(92, 24, (8, 15, 38), (24, 50, 86), (5, 9, 25)); s.walls(48, 22, (4, 8, 23), (14, 30, 58), (2, 5, 15))
    water = Y > 350; ripple = np.sin(X / 9. + np.sin(Y / 3.) * 2) * np.sin(Y / 2.6) ; s.a[water] = ramp(np.clip(.25 + ripple * .28 + np.exp(-((X - 200) / 80.) ** 2) * .4, 0, 1), [(5, 22, 48), (8, 38, 70), (16, 62, 96), (38, 102, 130)])[water]
    s.fill(Y == 350, (70, 140, 160))
    def shroom(x, y, k):
        cap = ((X - x) / (9. * k)) ** 2 + ((Y - y) / (6. * k)) ** 2 < 1; d = np.hypot(X - x, Y - y); g = (d < 26 * k) & ((BAYER < .4) | (d < 17 * k)); s.a[g] = np.minimum(s.a[g] * 1.25 + np.array([2, 12, 14]), 200).astype(np.uint8)
        s.fill((np.abs(X - x) < 2 * k) & (Y >= y) & (Y < y + 17 * k), (62, 104, 128)); s.fill((np.abs(X - x) < 1) & (Y >= y) & (Y < y + 17 * k), (120, 176, 186))
        c = cap & (Y <= y + 1); s.fill(c, (44, 154, 176)); s.fill(c & (Y < y - 3 * k), (118, 226, 226)); s.fill(c & (Y >= y), (22, 88, 118))
        for a, b in ((-4, -2), (1, -4), (4, -1)): s.dot(x + a * k, y + b * k, (216, 252, 244))
    bank = lambda sgn: Y > (376 + ((X - 200) * sgn) * -.42 + (rough(s.rng, W) * 5)[None])
    for sgn in (-1, 1): s.mass(bank(sgn) & ((X - 200) * sgn > 34), (9, 20, 42), (32, 72, 100), (5, 12, 28))
    for x, y, k in ((116, 330, 1.5), (134, 346, 1), (288, 326, 1.7), (268, 348, 1.1), (304, 352, .9), (72, 318, 1.6), (336, 316, 1.4)): shroom(x, y, k)
    for x in list(range(104, 158, 6)) + list(range(246, 304, 6)): # reeds
        n = int(s.rng.integers(12, 34)); y0 = 424 - abs(x - 200) // 5
        for i in range(n): s.dot(x + round((i / 14) ** 2), y0 - i, (18, 62, 74) if i < n - 4 else (74, 170, 170))
    for x, y in ((186, 394), (218, 416), (170, 426), (236, 392)): s.art(x, y, '.gggggg. gggpgggg .ggggggg ...dddd.', {'g': (30, 98, 90), 'p': (214, 150, 206), 'd': (9, 42, 58)})
    return s.a

def forge():
    s = Scene(31, np.clip((Y - 120) / 320., 0, 1), [(12, 5, 12), (24, 8, 16), (42, 13, 18), (68, 22, 18), (104, 38, 18)])
    for k, (x0, w, top) in enumerate(((96, 30, 150), (138, 20, 210), (172, 34, 124), (218, 24, 190), (252, 38, 142), (300, 26, 220), (52, 36, 190), (336, 34, 160))): # far works
        m = (X >= x0) & (X < x0 + w) & (Y > top); s.fill(m, (26, 10, 18)); s.fill(m & (X == x0), (58, 24, 26)); s.fill(m & (Y == top + 1), (74, 32, 28)); s.fill(m & ((X - x0) % 9 == 8), (18, 7, 13))
        s.fill(m & ((X - x0) % 9 > 3) & ((X - x0) % 9 < 6) & ((Y - top) % 18 > 7) & ((Y - top) % 18 < 12) & (((X - x0) // 9 * 5 + (Y - top) // 18 * 3 + k) % 4 < 2), (196, 92, 30))
        if k % 2 == 0: s.fill((np.abs(X - x0 - w // 2) < 4) & (Y > top - 40) & (Y <= top), (22, 8, 15)); s.fill((np.abs(X - x0 - w // 2) < 6) & (np.abs(Y - top + 40) < 2), (64, 28, 26))
    def pipe(y, r, x0, x1):
        m = (np.abs(Y - y) < r) & (X >= x0) & (X < x1); s.a[m] = ramp(.5 - (Y - y) / (2. * r), [(16, 9, 18), (38, 22, 34), (70, 44, 52), (112, 78, 74)])[m]
        for x in range(x0 + 14, x1, 46): j = (np.abs(X - x) < 4) & (np.abs(Y - y) < r + 2); s.a[j] = ramp(.6 - (Y - y) / (2. * r + 4), [(20, 11, 20), (52, 31, 42), (96, 64, 64), (140, 100, 86)])[j]
    pipe(34, 9, 0, W); pipe(62, 5, 0, W); pipe(292, 7, 0, 142); pipe(316, 5, 262, W)
    s.walls(66, 14, (20, 9, 17), (62, 28, 30), (12, 5, 11))
    lava = Y > 372 + (noise(s.rng, W, 14) * 1.5)[None]; f = np.sin(X / 13. + np.sin(Y / 5.) * 1.7) * .5 + np.sin(X / 5. - Y / 4.) * .25; s.a[lava] = ramp(np.clip(.45 + f * .5 + (Y < 377) * .5, 0, 1), [(96, 22, 12), (158, 44, 14), (214, 86, 20), (246, 148, 40)])[lava]
    deck = (Y > 406) & (Y < 428); s.fill(deck, (36, 22, 32)); s.fill(Y == 407, (150, 104, 82)); s.fill(Y == 408, (88, 58, 58)); s.fill(deck & (Y > 411) & ((X + Y) % 12 < 2), (22, 12, 21)); s.fill(deck & (Y == 424) & (X % 16 < 2), (150, 104, 82)); s.fill(Y >= 428, (14, 7, 13))
    for x in range(6, W, 34): s.fill((np.abs(X - x) < 2) & (Y > 384) & (Y < 407), (54, 34, 42)); s.dot(x - 1, 386, (150, 104, 82))
    s.fill((np.abs(Y - 386) < 2), (70, 45, 50)); s.fill(Y == 385, (140, 96, 80))
    def gear(cx, cy, r, n):
        d = np.hypot(X - cx, Y - cy); t = np.arctan2(Y - cy, X - cx); m = (d < r + 4 * (np.cos(t * n) > 0)) & (d > r * .32); s.fill(m, (46, 26, 34)); s.fill(m & (d > r - 3), (70, 42, 46)); s.fill(m & (np.abs(d - r * .62) < 1.5), (28, 15, 24)); s.fill(m & (np.abs(d - r * .36) < 1.3), (112, 74, 66))
    gear(118, 226, 24, 10); gear(154, 250, 13, 7); gear(286, 246, 28, 11)
    return s.a

# ---------- handheld buttons: solid, lit from above ----------
SMALL = {'M': '#...# ##.## #.#.# #...# #...#', 'E': '### #.. ##. #.. ###', 'N': '#..# ##.# #.## #..# #..#', 'U': '#.# #.# #.# #.# ###', 'P': '### #.# ### #.. #..', 'A': '### #.# ### #.# #.#', 'S': '### #.. ### ..# ###'}
LETTER = {'confirm': '###### ....## ...##. ..##.. .##... ##.... ######', 'cancel': '##..## ##..## .####. ..##.. .####. ##..## ##..##'}

def rgb(*c): return (*c, 255)

def round_button(name, down):
    im = canvas(40); shade = canvas(40)
    disc(shade, 18, rgb(34, 8, 18)); im.alpha_composite(shade, (0, 1))
    top = canvas(36); disc(top, 17, rgb(150, 20, 44)); face = canvas(36); disc(face, 15, rgb(222, 38, 66) if not down else rgb(255, 196, 64)); top.alpha_composite(face)
    if not down:
        for x, y in ((11, 7), (12, 6), (13, 6), (14, 5), (15, 5), (10, 8), (9, 9), (9, 10)): top.putpixel((x, y), rgb(255, 138, 148))
    put(top, rows(LETTER[name]), 15, 15, rgb(120, 60, 10) if down else rgb(255, 226, 220))
    im.alpha_composite(top, (2, 1 if not down else 3)); return im

def pill(text, down):
    im = canvas(48); w, h = 40, 15; x0, y0 = 4, 16 + down
    for y in range(h):
        cut = [4, 2, 1, 1, 0][min(y, h - 1 - y, 4)]
        for x in range(cut, w - cut):
            edge = y >= h - 2 or min(y, h - 1 - y) == 0 or x in (cut, w - cut - 1)
            im.putpixel((x0 + x, y0 + y), rgb(18, 16, 26) if edge else (rgb(250, 190, 62) if down else (rgb(104, 100, 122) if y == 1 else rgb(70, 66, 88))))
    wide = lambda ch: SMALL[ch].index(' ') + 1; x = 24 - (sum(map(wide, text)) - 1) // 2
    for ch in text: put(im, rows(SMALL[ch]), x, y0 + 5, rgb(60, 34, 8) if down else rgb(238, 236, 246)); x += wide(ch)
    return im

def cross():
    im = canvas(48); px = im.load()
    inside = lambda x, y: 0 <= x < 48 and 0 <= y < 48 and ((16 <= x < 32) or (16 <= y < 32)) and not ((x, y) in corners)
    corners = {(16, 0), (31, 0), (16, 47), (31, 47), (0, 16), (0, 31), (47, 16), (47, 31)}
    for y in range(48):
        for x in range(48):
            if not inside(x, y): continue
            if not inside(x, y - 1) or not inside(x - 1, y): c = rgb(112, 108, 128)
            elif not inside(x, y + 1) or not inside(x, y + 2) or not inside(x + 1, y): c = rgb(16, 14, 24)
            else: c = rgb(52, 49, 66)
            px[x, y] = c
    m = canvas(16); disc(m, 6, rgb(36, 33, 48)); disc(m, 5, rgb(44, 41, 57)); im.alpha_composite(m, (16, 16))
    for turn in (None, Image.ROTATE_90, Image.ROTATE_180, Image.ROTATE_270):
        t = canvas(48); put(t, rows('...##... ..####.. .######.'), 20, 6, rgb(146, 142, 164)); im.alpha_composite(t if turn is None else t.transpose(turn))
    return im

def save(name, im):
    out = CAT / f'{name}.imageset'; out.mkdir(exist_ok=True); im.save(out / f'{name}.png', optimize=True)
    write_json(out, {'images': [{'filename': f'{name}.png', 'idiom': 'universal', 'scale': '1x'}], 'info': INFO})

if __name__ == '__main__':
    scenes = {'scene_cave': cave(), 'scene_snow': snow(), 'scene_marsh': marsh(), 'scene_forge': forge()}
    art = {n: Image.fromarray(a) for n, a in scenes.items()}
    art |= {f'hand_{n}{"_pressed" * d}': round_button(n, d) for n in LETTER for d in (0, 1)}
    art |= {f'hand_{n.lower()}{"_pressed" * d}': pill(n, d) for n in ('MENU', 'PAUSE') for d in (0, 1)}
    art['hand_dpad'] = cross()
    for n, im in art.items(): save(n, im)
    if len(sys.argv) > 1:
        sheet = Image.new('RGB', (1640, 1400), (74, 58, 110)); 
        for i, n in enumerate(scenes): sheet.paste(art[n], (i * 410, 0))
        sheet.paste(art['scene_cave'].crop((98, 0, 302, 440)).resize((408, 880), 0), (0, 460))
        for i, n in enumerate([k for k in art if k.startswith('hand')]):
            b = art[n].resize((art[n].width * 5, art[n].height * 5), 0); sheet.paste(b, (430 + i % 5 * 240, 480 + i // 5 * 260), b)
        sheet.save(sys.argv[1])
