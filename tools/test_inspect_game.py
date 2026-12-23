#!/usr/bin/env python3
"""Checks inspect_game.py on a made-up WAD 17 game, on damaged copies of it and, if given, against the engine's own parser.
    make -C Engine/linux-harness OUT=/tmp/x /tmp/x/builtins
    python3 tools/test_inspect_game.py [/tmp/x/builtins [a real data.win]]"""
import os, pathlib, random, struct, subprocess, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import inspect_game as tool

VERTEX = 'attribute vec3 in_Position;\nattribute vec4 in_Colour;\nattribute vec2 in_TextureCoord;\nuniform mat4 gm_Matrices[5];\nvarying vec2 v_uv;\nvoid main() { gl_Position = gm_Matrices[4] * vec4(in_Position, 1.0); v_uv = in_TextureCoord; }\n'
FRAGMENT = 'precision mediump float;\nvarying vec2 v_uv;\nuniform sampler2D gm_BaseTexture;\nvoid main() { gl_FragColor = texture2D(gm_BaseTexture, v_uv); }\n'
PNG = b'\x89PNG\r\n\x1a\n\0\0\0\rIHDR' + struct.pack('>II', 512, 256) + b'\x08\x06\0\0\0'

class Builder:
    """Chunks with absolute pointers. A string is written as ('s', text), a pointer to more data as ('p', items)."""
    def __init__(self, texts):
        self.out, self.names = bytearray(b'FORM\0\0\0\0'), {}
        body, at = struct.pack('<I', 0), len(self.out) + 8
        for text in dict.fromkeys(texts):
            body += struct.pack('<I', len(text.encode()))
            self.names[text] = at + len(body)
            body += text.encode() + b'\0'
        self.chunk('STRG', body + bytes(-len(body) % 4))
    def chunk(self, tag, body): self.out += tag.encode() + struct.pack('<I', len(body)) + body
    def items(self, tag, items, prefix=b''):
        start = len(self.out) + 8
        self.chunk(tag, prefix + self.lay(items, start + len(prefix)))
    def lay(self, items, at):
        head, later = b'', []
        for item in items:
            if isinstance(item, int): head += struct.pack('<I', item & 0xFFFFFFFF)
            elif isinstance(item, bytes): head += item
            elif item[0] == 's': head += struct.pack('<I', self.names[item[1]])
            else: later.append((len(head), item[1])); head += bytes(4)
        for place, more in later:
            body = self.lay(more, at + len(head))
            head = head[:place] + struct.pack('<I', at + len(head)) + head[place + 4:] + body
        return head
    def done(self):
        struct.pack_into('<I', self.out, 4, len(self.out) - 8)
        return bytes(self.out)

S = lambda text: ('s', text)
P = lambda *items: ('p', list(items))
FUNCTIONS = {'video_open': 2, 'video_draw': 1, 'draw_sprite': 50, 'made_up_function': 7, 'another_gap': 9, 'gml_Script_hello': 4, 'fx_create': 3, 'dll_call': 5, 'my_fmod_update': 6, 'never_called': 0, 'action_sound': 1}

def build():
    texts = ['-' * 0x1000, # the engine tells string pointers from counts by their size
             'DELTATEST', 'Made up\x1b[31m', 'cfg', 'file', 'gml_Script_hello', 'hello', 'audiogroup_default', 'audiogroup_music', 'Native', '1.0', 'cls', 'native.dll', 'helper.dll', 'dll_call_c', 'FMOD_Update',
             'default', 'dynamic', 'textures', '.yytex', '', 'shd_good', '../shd bad', 'shd_no_es', VERTEX, FRAGMENT, 'void main() { nonsense }', 'in_Position', 'in_Colour', 'in_TextureCoord', 'rm_a', 'rm_b', *FUNCTIONS]
    b = Builder(texts)
    gen8 = [bytes([0, 17, 0, 0]), S('file'), S('cfg'), 0, 0, 0, bytes(16), S('DELTATEST'), 2, 0, 0, 0, 640, 480, 0, 0, bytes(16), 0, 0, S('Made up\x1b[31m'), bytes(16), 0, 0, 0, bytes(8 * 5), struct.pack('<f', 30), 0, bytes(16)]
    b.items('GEN8', gen8)
    call = lambda name, symbol: P(S(name), 1, 11, 2, S(symbol), 0)
    file = lambda name, *calls: P(S(name), S(''), S(''), 1, len(calls), *calls)
    start = len(b.out) + 8
    # one extension in the 2023.4 layout: its files list must follow the header directly
    lists = b.lay([2, file('native.dll', call('dll_call', 'dll_call_c')), file('helper.dll', call('my_fmod_update', 'FMOD_Update'))], start + 8 + 24)
    header = b.lay([1, start + 8, S(''), S('Native'), S('1.0'), S('cls'), start + 8 + 24, start + 8 + 24 + len(lists)], start)
    b.chunk('EXTN', header + lists + bytes(4))
    b.items('AGRP', [2, P(S('audiogroup_default')), P(S('audiogroup_music'))])
    shader = lambda name, vertex, fragment: P(S(name), 0x80000001, S(vertex), S(fragment), *[S('')] * 4, 0, 0, 3, S('in_Position'), S('in_Colour'), S('in_TextureCoord'), 2, *[0] * 12)
    b.items('SHDR', [4, shader('shd_good', VERTEX, FRAGMENT), shader('../shd bad', VERTEX, 'void main() { nonsense }'), 0, shader('shd_no_es', '', '')])
    room = lambda name, w, h: P(S(name), S(''), w, h, bytes(80))
    b.items('ROOM', [3, room('rm_a', 640, 480), room('rm_b', 320, 240), room('rm_b', 320, 240)])
    b.items('TGIN', [1, 2, P(S('default'), S(''), S(''), 0, P(3, 0, 1, 2)), P(S('dynamic'), S('textures'), S('.yytex'), 1, P(2, 3, 4))])
    code = P(S('gml_Script_hello'), 4, 0, 8, 0, bytes(4))
    b.items('CODE', [1, code])
    b.items('SCPT', [1, P(S('hello'), 0)])
    body = b''.join(struct.pack('<III', b.names[name], count, 0xFFFFFFFF) for name, count in FUNCTIONS.items())
    b.chunk('FUNC', struct.pack('<I', len(FUNCTIONS)) + body + bytes(-(len(b.out) + 12 + len(body)) % 16))
    # five pages in the 2022.9 layout: PNG, QOI, BZ2+QOI and two in files of their own
    blobs = [PNG, b'fioq' + struct.pack('<HHI', 2048, 2048, 0), b'2zoq' + struct.pack('<HHI', 1024, 512, 0)]
    start = len(b.out) + 8
    entries, at = b'', start + 4 + 5 * 4
    data = at + 5 * 28
    for i in range(5):
        entries += struct.pack('<7I', 0, 0, 0, 128, 64, i, data + sum(map(len, blobs[:i])) if i < 3 else 0)
    b.chunk('TXTR', struct.pack('<6I', 5, *[at + 28 * i for i in range(5)]) + entries + b''.join(blobs))
    b.chunk('SEQN', bytes(-len(b.out) % 4) + struct.pack('<II', 1, 0))
    return b.done()

def engine(binary, *arguments):
    run = subprocess.run([binary, *map(str, arguments)], capture_output=True, text=True, errors='replace')
    assert run.returncode == 0, run.stderr[-500:]
    rows = {}
    for line in run.stdout.splitlines():
        if '|' in line: rows.setdefault(line.split('|')[0], []).append(line.split('|')[1:])
    return rows

def main():
    with tempfile.TemporaryDirectory() as temp:
        game = pathlib.Path(temp, 'game', 'chapter1_windows'); game.mkdir(parents=True)
        good, path = build(), game / 'data.win'
        path.write_bytes(good)
        (game / 'audiogroup1.dat').write_bytes(bytes(2**20))
        (game / 'textures').mkdir()
        (game / 'textures' / 'dynamic_0.yytex').write_bytes(b'fioq' + struct.pack('<HHI', 256, 256, 0))
        report, n = tool.inspect(path, pathlib.Path(temp, 'shaders'))
        print(report)
        assert n['problems'] == [] and n['wad'] == 17 and n['version'] == '2024.8.0.0', (n['problems'], n['version'])
        assert n['missing'] == {'another_gap': 9, 'made_up_function': 7, 'action_sound': 1} and report.index('another_gap') < report.index('made_up_function') # action_sound: only for games before GMS 2
        assert n['dll'] == {'dll_call': 5} and n['helped'] == {'my_fmod_update': 6} and n['stubs'] == {'fx_create': 3}
        assert n['kinds'] == {'PNG': 1, 'QOI': 1, 'BZ2+QOI': 1, 'external QOI': 1, 'external, file missing': 1}
        assert n['memory'] == 4 * (512 * 256 + 2048 * 2048 + 1024 * 512 + 256 * 256 + 128 * 64)
        assert '\x1b' not in report and 'audiogroup_music [1.0 MiB]' in report and '3 rooms, first rm_a 640x480, most often 320x240 (2)' in report and 'video_draw x1, video_open x2' in report
        assert 'WITHOUT: shd_no_es' in report and '1 of 2 compile' in report, 'needs cc, EGL and GLES'
        assert all(p.parent == pathlib.Path(temp, 'shaders') for p in pathlib.Path(temp).rglob('*.vert'))

        if len(sys.argv) > 1:
            rows = engine(sys.argv[1], 'parse', path)
            assert rows['game'] == [['DELTATEST', 'Made up\x1b[31m', '17', n['version'], '640', '480']], rows['game']
            assert rows['extension'] == [[name, file, *call] for name, files in n['extensions'] for file, _, calls in files for call in calls]
            assert [r[0] for r in rows['group']] == [name for name, _ in n['groups']]
            assert rows['shader'] == [[tool.clean(a), str(len(v)), str(len(f)), str(len(x))] for a, v, f, x in n['shaders']]
            assert rows['textures'] == [[name, str(len(pages))] for name, pages in n['texture_groups']]
            assert [r[0] for r in rows['page']] == ['\x89PNG'.encode('latin1').decode('utf8', 'replace'), 'fioq', '2zoq', 'none', 'none'] and rows['page'][3][1] == 'textures/dynamic_0.yytex'
            assert {a: int(c) for a, c in rows['function']} == n['functions']
            print("the engine's parser agrees")
        if len(sys.argv) > 2:
            _, real = tool.inspect(sys.argv[2])
            rows = engine(sys.argv[1], 'missing', sys.argv[2], temp)
            assert {a: int(c) for a, c in rows.get('missing', [])} == real['missing'] | real['dll'], rows
            print(f'the engine misses the same {len(rows.get("missing", []))} functions in {sys.argv[2]}')

        rng, damaged, broken = random.Random(1), game / 'damaged.win', 0
        odd = [0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFC, 0xFFFFFFFF, 0x10000, 0x3FFFFFFF]
        for round in range(4000):
            data = bytearray(good)
            if round % 8 == 0: data = data[:rng.randrange(len(data))]
            elif round % 8 == 1: data = bytearray(b'FORM' + rng.randbytes(rng.randrange(600)))
            elif round % 8 == 2: data = bytearray(rng.randbytes(rng.randrange(600)))
            else:
                for _ in range(rng.randrange(1, 12)):
                    at = rng.randrange(len(data) // 4) * 4
                    struct.pack_into('<I', data, min(at, len(data) - 4), rng.choice(odd) if rng.random() < .4 else rng.randrange(len(data)))
            damaged.write_bytes(data)
            _, numbers = tool.inspect(damaged) # must not raise
            broken += not numbers or bool(numbers['problems'])
        print(f'4000 damaged files: no crash, {broken} of them reported as damaged')

if __name__ == '__main__': main()
