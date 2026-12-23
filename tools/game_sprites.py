"""Reads sprites and backgrounds out of a WAD 16 data.win. Needs Pillow."""
import io, struct
from PIL import Image

class Game:
    def __init__(self, path):
        self.d = open(path, 'rb').read(); self.chunks = {}; self.pages = {}; p = 8
        while p < len(self.d): self.chunks[self.d[p:p + 4].decode()] = p + 8; p += 8 + self.u(p + 4)
        self.sprites = {self.text(self.u(o)): o for o in self.listed(self.chunks['SPRT'])}
        self.backgrounds = {self.text(self.u(o)): o for o in self.listed(self.chunks['BGND'])}
    def u(self, o): return struct.unpack_from('<I', self.d, o)[0]
    def listed(self, o): return [self.u(o + 4 + 4 * i) for i in range(self.u(o))]
    def text(self, o): return self.d[o:self.d.index(b'\0', o)].decode()
    def region(self, o):
        x, y, w, h, tx, ty, _, _, bw, bh, page = struct.unpack_from('<11H', self.d, o)
        if page not in self.pages:
            self.pages[page] = Image.open(io.BytesIO(self.d[self.u(self.listed(self.chunks['TXTR'])[page] + 4):])).convert('RGBA')
        out = Image.new('RGBA', (bw, bh)); out.paste(self.pages[page].crop((x, y, x + w, y + h)), (tx, ty)); return out
    def sprite(self, name): return [self.region(o) for o in self.listed(self.sprites[name] + 56)]
    def background(self, name): return self.region(self.u(self.backgrounds[name] + 16))
