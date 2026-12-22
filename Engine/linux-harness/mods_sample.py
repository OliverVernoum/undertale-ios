"""Writes game.win and mod.win: tiny made-up files with the chunks extras_pack.c reads. mods_sample.py folder"""
import struct, sys, zlib

SIDE = 128
def png(pixels):
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    rows = b''.join(b'\0' + bytes(pixels[y * SIDE * 4:(y + 1) * SIDE * 4]) for y in range(SIDE))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', SIDE, SIDE, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b'')

W, R, B, O, P, HIDDEN = (255, 255, 255, 255), (255, 0, 0, 255), (0, 0, 255, 255), (255, 160, 0, 255), (160, 0, 200, 255), (255, 0, 0, 0)
# name: (colour in the game, colour in the mod, changed pixels, width in the mod)
SPRITES = {
    'spr_painted': (W, R, 256, 16),      # taken
    'spr_bulletmd': (W, P, 256, 16),     # an attack, but purple means nothing: taken
    'spr_xbullet': (W, O, 256, 16),      # an attack that would turn orange: kept
    'spr_same': (W, W, 0, 16),
    'spr_coloured': (B, R, 256, 16),     # has its own colour already
    'spr_loose': (W, (0, 0, 0, 255), 3, 16), # another version of the drawing
    'spr_invisible': (HIDDEN, (0, 0, 0, 0), 256, 16),
    'spr_resized': (W, R, 256, 15),
}
def build(mod):
    pixels = bytearray(SIDE * SIDE * 4); tpag = []
    for i, (game, new, count, width) in enumerate(SPRITES.values()):
        for k in range(256):
            at = ((k // 16) * SIDE + i * 16 + k % 16) * 4
            pixels[at:at + 4] = bytes(new if mod and k < count else game)
        w = width if mod else 16
        tpag.append(struct.pack('<11H', i * 16, 0, w, 16, 0, 0, w, 16, w, 16, 0))
    tpag.append(struct.pack('<11H', 0, 32, 100, 90, 0, 0, 100, 90, 100, 90, 0)) # the border
    out = bytearray(b'FORM\0\0\0\0'); names = {}
    def chunk(tag, body):
        out.extend(tag + struct.pack('<I', len(body)) + body); return len(out) - len(body)
    chunk(b'GEN8', b'\0\x10' + bytes(126))
    at = len(out) + 8; body = b''
    for n in list(SPRITES) + ['bg_border_ruins_1080', 'bg_border_fire_1080']:
        names[n] = at + len(body) + 4; body += struct.pack('<I', len(n)) + n.encode() + b'\0'
    chunk(b'STRG', body)
    first = chunk(b'TPAG', b''.join(tpag))
    def pointers(tag, items):
        base = len(out) + 8 + 4 + 4 * len(items); table = b''; body = b''
        for item in items: table += struct.pack('<I', base + len(body)); body += item
        chunk(tag, struct.pack('<I', len(items)) + table + body)
    pointers(b'SPRT', [struct.pack('<16I', names[n], v[3] if mod else 16, 16, *[0] * 11, 1, first + i * 22) for i, (n, v) in enumerate(SPRITES.items())])
    pointers(b'BGND', [struct.pack('<5I', names['bg_border_ruins_1080'], 0, 0, 0, first + 22 * len(SPRITES) if mod else 0), struct.pack('<5I', names['bg_border_fire_1080'], 0, 0, 0, 0)])
    image = png(pixels)
    chunk(b'TXTR', struct.pack('<II', 1, len(out) + 16) + struct.pack('<III', 0, 0, len(out) + 28) + image)
    chunk(b'AUDO', bytes(200))
    struct.pack_into('<I', out, 4, len(out) - 8)
    return out

for name, mod in (('game', False), ('mod', True)): open(f'{sys.argv[1]}/{name}.win', 'wb').write(build(mod))
