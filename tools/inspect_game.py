#!/usr/bin/env python3
"""One-page report on a GameMaker game, to see what our engine would miss before running it.
    python3 -I tools/inspect_game.py data.win | game folder with chapterN_windows subfolders [--shaders folder]
Reads only. --shaders writes the GLSL ES sources there and compiles them with the local OpenGL ES 3 driver (needs cc, EGL and GLES).
The formats follow Engine/src/data_win.c, the list of built-ins comes from Engine/src/vm_builtins.c."""
import argparse, collections, contextlib, mmap, os, pathlib, re, struct, subprocess, sys, tempfile

HERE = pathlib.Path(__file__).resolve().parent
BUILTINS = HERE.parent / 'Engine/src/vm_builtins.c'
class Bad(Exception): pass

def clean(text): return ''.join(c if c.isprintable() else '?' for c in text) # names come from the file: no escape codes in the terminal
def mib(size): return f'{size / 2**20:.1f} MiB'
def wrap(items, indent='    ', width=150):
    lines, line = [], indent
    for item in items:
        if len(line) + len(item) > width and line.strip(): lines.append(line.rstrip()); line = indent
        line += item + '  '
    return '\n'.join(lines + [line.rstrip()])

def engine_builtins(gms2):
    """(registered names, names that only log, FMOD symbols the engine plays itself). gms2: some names exist only before or only from GMS 2."""
    text = BUILTINS.read_text()
    start = text.index('void VMBuiltins_registerAll(')
    names, gate, previous = set(), None, None # gate: the block for one kind of game we are in; previous: the one that just ended, for its else
    for line in text[start:].splitlines():
        if re.match(r'    if ?\((!?)isGMS2\) \{', line): gate = '!isGMS2' not in line
        elif re.match(r'    else \{', line) and gate is None and previous is not None: gate = not previous
        elif line.startswith('    }'): previous, gate = gate, None; continue
        for name in re.findall(r'VM_registerBuiltin\(ctx, ?"([^"]+)"', line):
            if gate is None or gate == gms2: names.add(name)
        if line.strip(): previous = None
    fmod = dict(re.findall(r'\{"(fmod_\w+)", "(FMOD_\w+)", builtin_', text))
    stubs = set(re.findall(r'^STUB_RETURN_\w+\((\w+)', text, re.M)) | set(re.findall(r'log(?:Semi)?StubbedFunction\(ctx, "(\w+)"\)', text))
    assert len(names) > 1000 and fmod, 'the registration code in vm_builtins.c looks different now'
    return names | set(fmod) | set(fmod.values()), stubs, set(fmod.values())

class Win:
    def __init__(self, data):
        self.data, self.size = data, len(data)
        self.problems, self.budget = [], 2_000_000 # reads of list entries, so that a damaged file cannot keep us busy for hours
        if self.size < 16 or data[:4] != b'FORM': raise Bad('not a data.win (no FORM header)')
        self.chunks, at = {}, 8
        while at + 8 <= self.size:
            tag, length = data[at:at + 4].decode('latin1'), self.u32(at + 4)
            if at + 8 + length > self.size: self.problems.append(f'chunk {clean(tag)} runs past the end of the file'); break
            self.chunks[tag] = (at + 8, at + 8 + length)
            at += 8 + length
        if 'GEN8' not in self.chunks: raise Bad('no GEN8 chunk')
        self.version = (0, 0, 0, 0)

    def u32(self, at):
        if at < 0 or at + 4 > self.size: raise Bad(f'offset {at:#x} is outside the file')
        return struct.unpack_from('<I', self.data, at)[0]
    def u16(self, at):
        if at < 0 or at + 2 > self.size: raise Bad(f'offset {at:#x} is outside the file')
        return struct.unpack_from('<H', self.data, at)[0]
    def raw(self, at):
        """The text a string pointer leads to, None for a null pointer."""
        pointer = self.u32(at)
        if pointer == 0: return None
        if pointer >= self.size: raise Bad(f'string pointer {pointer:#x} is outside the file')
        end = self.data.find(b'\0', pointer)
        return self.data[pointer:end if end >= 0 else self.size].decode('utf8', 'replace')
    def text(self, at): return clean(self.raw(at) or '')
    def spend(self, count):
        self.budget -= count
        if self.budget < 0: raise Bad('more list entries than any real game has')
    def pointers(self, at, end=None):
        count = self.u32(at)
        if at + 4 + count * 4 > (end or self.size): raise Bad(f'a list of {count} entries does not fit')
        self.spend(count)
        return list(struct.unpack_from(f'<{count}I', self.data, at + 4))
    def table(self, tag): return self.pointers(*self.chunks[tag]) if tag in self.chunks and self.chunks[tag][1] - self.chunks[tag][0] >= 4 else []
    def atleast(self, *version): self.version = max(self.version, version + (0,) * (4 - len(version)))

    @contextlib.contextmanager
    def section(self, name):
        try: yield
        except (Bad, struct.error, OverflowError) as error: self.problems.append(f'{name}: {error}')

    def general(self):
        at, _ = self.chunks['GEN8']
        self.wad = self.data[at + 1] if at + 1 < self.size else 0
        self.name = self.display = self.gen8 = '?'; self.window = (0, 0)
        with self.section('GEN8'):
            if self.wad < 10: raise Bad(f'WAD {self.wad} has another layout')
            self.name = self.text(at + 40)
            self.gen8 = tuple(self.u32(at + 44 + 4 * i) for i in range(4))
            self.version = self.gen8
            self.window = self.u32(at + 60), self.u32(at + 64)
            self.display = self.text(at + 100)
        for tags, version in (('ACRV SEQN TAGS', (2, 3)), ('FEDS', (2, 3, 6)), ('FEAT', (2022, 8)), ('PSEM PSYS', (2023, 2)), ('UILR', (2024, 13))):
            if any(tag in self.chunks for tag in tags.split()): self.atleast(*version)

    def functions(self):
        """{name: number of references in the bytecode}"""
        found = collections.Counter()
        if 'FUNC' not in self.chunks: return found
        at, end = self.chunks['FUNC']
        count = (end - at) // 12
        if self.wad > 14:
            count, at = self.u32(at) if end > at else 0, at + 4
            after = at + count * 12
            # From 2024.8 on the local variables are gone from this chunk: nothing but padding is left
            if after <= end and end - after < 16 and not any(self.data[after:end]) and (end - after < 4 or self.table('CODE')): self.atleast(2024, 8)
        if at + count * 12 > end: raise Bad(f'{count} functions do not fit')
        self.spend(count)
        for i in range(count): found[self.text(at + i * 12)] += self.u32(at + i * 12 + 4)
        return found

    def scripts(self):
        """Every name that leads to code of the game itself."""
        names = set()
        for pointer in self.table('CODE'):
            if pointer: names.add(self.text(pointer))
        for pointer in self.table('SCPT'):
            if pointer and self.u32(pointer + 4) < 0x80000000: names.add(self.text(pointer))
        return names

    def rooms(self):
        sizes = collections.Counter()
        first = None
        for pointer in self.table('ROOM'):
            if not pointer: continue
            size = self.u32(pointer + 8), self.u32(pointer + 12)
            first = first or (self.text(pointer), size)
            sizes[size] += 1
        return first, sizes

    def extensions(self):
        """[(name, [(file, kind, [(function, symbol)])])]"""
        pointers, strings, result = self.table('EXTN'), 0, []
        if pointers and self.wad >= 17: # as in parseEXTN
            first = pointers[0]
            if self.u32(first + 12) == first + 20: strings = 3; self.atleast(2022, 6)
            elif self.u32(first + 16) == first + 24 and self.u32(first + 12) >= 0x1000: strings = 4; self.atleast(2023, 4)
        for pointer in pointers:
            files = []
            at = pointer + 12
            if strings: at = self.u32(pointer + 4 * strings)
            for file in self.pointers(at):
                calls = [(self.text(f), self.text(f + 16)) for f in self.pointers(file + 16)]
                files.append((self.text(file), self.u32(file + 12), calls))
            result.append((self.text(pointer + 4), files))
        return result

    def audio_groups(self):
        pointers = self.table('AGRP')
        if self.version >= (2024, 13, 0, 0) and len(pointers) >= 2 and pointers[1] - pointers[0] >= 8: self.atleast(2024, 14)
        return [(self.text(p), self.text(p + 4) if self.version >= (2024, 14, 0, 0) else '') if p else ('(empty)', '') for p in pointers]

    def shaders(self):
        """[(name, vertex source, fragment source, attributes)] with the GLSL ES sources"""
        result = []
        for p in self.table('SHDR'):
            if not p: continue
            count = self.u32(p + 40)
            self.spend(count)
            if count > 64: raise Bad(f'{count} vertex attributes')
            result.append((self.text(p), self.raw(p + 8) or '', self.raw(p + 12) or '', [self.text(p + 44 + 4 * i) for i in range(count)]))
        return result

    def pages(self, folder):
        """[(format, width, height, stored bytes)], and the groups [(name, page numbers)]"""
        groups, outside = [], {}
        with self.section('TGIN'):
            at, end = self.chunks.get('TGIN', (0, 0))
            for p in self.pointers(at + 4, end) if end - at >= 8 and self.u32(at) == 1 else []:
                if not p: continue
                name, directory, pages = self.text(p), self.text(p + 4), self.u32(p + 16)
                pages = self.pointers(pages) if pages else []
                groups.append((name, pages))
                for i, page in enumerate(pages): outside[page] = f'{directory}/{name}_{i}.yytex'
        pointers = self.table('TXTR')
        gms2 = self.version >= (2,)
        if len(pointers) >= 2 and gms2 and pointers[0] and pointers[1]:
            gap = pointers[1] - pointers[0]
            if gap == 28: self.atleast(2022, 9)
            elif gap == 16: self.atleast(2022, 3)
        fields = 1 + gms2 + (self.version >= (2022, 3)) + 3 * (self.version >= (2022, 9))
        offsets = [self.u32(p + 4 * fields) if p else None for p in pointers]
        end, result = self.chunks.get('TXTR', (0, 0))[1], []
        for i, (p, offset) in enumerate(zip(pointers, offsets)):
            if p is None or offset is None: result.append(('missing', 0, 0, 0)); continue
            if offset:
                following = offsets[i + 1] if i + 1 < len(offsets) and offsets[i + 1] else end
                result.append((*self.picture(self.data[offset:offset + 24]), max(0, following - offset)))
                continue
            with self.section(f'texture page {i}'):
                kind, width, height, size = 'external, file missing', 0, 0, 0
                path = os.path.normpath(os.path.join(folder, outside.get(i, '?').replace('\\', '/')))
                if os.path.commonpath([os.path.abspath(folder), os.path.abspath(path)]) == os.path.abspath(folder) and os.path.isfile(path):
                    with open(path, 'rb') as file: kind, width, height = self.picture(file.read(24))
                    kind, size = 'external ' + kind, os.path.getsize(path)
                elif self.version >= (2022, 9): width, height = self.u32(p + 12), self.u32(p + 16)
                result.append((kind, width, height, size))
        return result, groups

    @staticmethod
    def picture(head):
        kind, width, height = 'unknown format', 0, 0
        if head[:8] == b'\x89PNG\r\n\x1a\n' and len(head) >= 24: kind = 'PNG'; width, height = struct.unpack_from('>II', head, 16)
        elif head[:4] in (b'fioq', b'2zoq') and len(head) >= 8:
            kind = 'QOI' if head[:4] == b'fioq' else 'BZ2+QOI'; width, height = struct.unpack_from('<HH', head, 4)
        return (kind, width, height) if width <= 16384 and height <= 16384 else (kind + ', damaged', 0, 0)

def compile_shaders(shaders, folder):
    folder.mkdir(parents=True, exist_ok=True)
    listing = []
    for i, (name, vertex, fragment, attributes) in enumerate(shaders):
        base = f'{i:03}_' + (re.sub(r'\W', '_', name, flags=re.A)[:80] or 'shader')
        for ending, source in (('.vert', vertex), ('.frag', fragment)): (folder / (base + ending)).write_text(source, 'utf8')
        (folder / (base + '.attributes')).write_text('\n'.join(attributes) + '\n', 'utf8')
        if vertex and fragment: listing.append(str(folder / base))
    if not listing: return 'none has GLSL ES sources'
    with tempfile.TemporaryDirectory() as temp:
        tool = os.path.join(temp, 'shader_check')
        try:
            subprocess.run(['cc', '-o', tool, str(HERE / 'shader_check.c'), '-lEGL', '-lGLESv2'], check=True, capture_output=True, text=True)
            run = subprocess.run([tool, *listing], capture_output=True, text=True, errors='replace', timeout=600)
        except (OSError, subprocess.SubprocessError) as error:
            return f'written to {folder}, not compiled: {clean(str(getattr(error, "stderr", None) or error))[:300]}'
    lines = [clean(line) for line in run.stdout.splitlines()]
    if run.returncode not in (0, 1): lines.append(f'the compiler stopped with code {run.returncode}: {clean(run.stderr)[-300:]}')
    return f'written to {folder}\n' + '\n'.join('    ' + line for line in lines)

def inspect(path, shader_folder=None):
    """(report, dict of the main numbers)"""
    out = [f'== {clean(str(path))}  ({mib(os.path.getsize(path))})']
    if os.path.getsize(path) == 0: return out[0] + '\nNot usable: empty file', {}
    with open(path, 'rb') as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
        try: win = Win(data)
        except Bad as error: return out[0] + f'\nNot usable: {error}', {}
        win.general()
        folder = os.path.dirname(os.path.abspath(path))
        found = dict.fromkeys(('groups', 'extensions', 'shaders'), []) | {'rooms': (None, {}), 'pages': ([], []), 'functions': {}, 'scripts': set()}
        for key, read in (('rooms', win.rooms), ('groups', win.audio_groups), ('extensions', win.extensions), ('shaders', win.shaders),
                          ('pages', lambda: win.pages(folder)), ('functions', win.functions), ('scripts', win.scripts)):
            with win.section(key): found[key] = read()

        version = '.'.join(map(str, win.gen8))
        detected = '.'.join(map(str, win.version))
        out.append(f'Game      {win.name} ("{win.display}"), WAD {win.wad}, GameMaker {version}' + (f', the chunks say at least {detected}' if win.version != win.gen8 else ''))
        if not 10 <= win.wad <= 17: out.append('          THE ENGINE READS WAD 10 TO 17 ONLY')
        code = win.chunks.get('CODE', (0, 0))
        if code[1] == code[0]: out.append('          NO BYTECODE: a YYC build, which the engine cannot run')
        first, sizes = found['rooms']
        common = sorted(sizes.items(), key=lambda item: -item[1])[:4]
        out.append(f'Window    {win.window[0]}x{win.window[1]}. {sum(sizes.values())} rooms' + (f', first {first[0]} {first[1][0]}x{first[1][1]}, most often ' + ', '.join(f'{w}x{h} ({n})' for (w, h), n in common) if first else ''))

        pages, texture_groups = found['pages']
        memory = sum(w * h * 4 for _, w, h, _ in pages)
        kinds = collections.Counter(kind for kind, *_ in pages)
        page_sizes = collections.Counter((w, h) for _, w, h, _ in pages)
        out.append(f'Textures  {len(pages)} pages, {mib(memory)} if all are loaded ({mib(sum(p[3] for p in pages))} stored): ' + (', '.join(f'{n} {kind}' for kind, n in kinds.most_common()) or 'none'))
        if pages: out.append('          sizes ' + ', '.join(f'{w}x{h} ({n})' for (w, h), n in page_sizes.most_common(6)))
        if texture_groups: out.append(f'          {len(texture_groups)} texture groups: ' + ', '.join(f'{name} ({len(p)})' for name, p in texture_groups[:12]) + (' ...' if len(texture_groups) > 12 else ''))

        groups = []
        for i, (name, stored) in enumerate(found['groups']):
            size = next((os.path.getsize(p) for p in [os.path.join(folder, f'audiogroup{i}.dat')] if i and os.path.isfile(p)), None)
            groups.append(name + ('' if i == 0 else f' [{mib(size)}]' if size is not None else ' [FILE MISSING]'))
        out.append(f'Audio     {len(groups)} groups: ' + (', '.join(groups[:20]) + (' ...' if len(groups) > 20 else '') if groups else 'none'))

        builtins, stubs, fmod = engine_builtins(win.version >= (2,))
        functions, own = found['functions'], found['scripts']
        native = {}
        out.append(f'Extensions {len(found["extensions"])}' + (':' if found['extensions'] else ''))
        for name, files in found['extensions'][:40]:
            out.append(f'    {name}: ' + (', '.join(f'{file or "(no file)"} ({len(calls)} functions)' for file, _, calls in files) or 'no files'))
            for file, _, calls in files:
                for function, symbol in calls: native[function] = (file, symbol)

        shaders = found['shaders']
        lacking = [name for name, vertex, fragment, _ in shaders if not (vertex.strip() and fragment.strip())]
        es3 = sum('#version 300 es' in vertex + fragment for _, vertex, fragment, _ in shaders)
        out.append(f'Shaders   {len(shaders)}, {len(shaders) - len(lacking)} with GLSL ES sources ({es3} of them ES 3.00)' + (', WITHOUT: ' + ', '.join(lacking) if lacking else ''))
        if shaders: out.append(wrap(name for name, *_ in shaders[:60]))
        if shader_folder is not None and shaders: out.append('    ' + compile_shaders(shaders, shader_folder))

        called = {name: count for name, count in functions.items() if count > 0}
        video = {n: c for n, c in called.items() if n.startswith('video_') or n == 'game_change'}
        out.append('Video     ' + (', '.join(f'{n} x{c}' for n, c in sorted(video.items())) or 'no video functions, no game_change'))

        dll, missing, helped = {}, {}, {}
        for name, count in called.items():
            if name in own or name in builtins: continue
            if name in native: (helped if native[name][1] in fmod else dll)[name] = count
            else: missing[name] = count
        only_logged = {n: c for n, c in called.items() if n in stubs and n in builtins and n not in own}
        order = lambda table: [f'{n} x{c}' for n, c in sorted(table.items(), key=lambda item: (-item[1], item[0]))]
        out.append(f'Functions {len(called)} used: {sum(n in own for n in called)} scripts, {sum(n in builtins and n not in own for n in called)} built-ins we have' + (f', {len(helped)} FMOD functions the engine plays itself' if helped else ''))
        out.append(f'NOT IN OUR ENGINE: {len(missing)} built-ins (name x places in the code)' + ('\n' + wrap(order(missing)) if missing else ''))
        if dll: out.append(f'NATIVE EXTENSION FUNCTIONS, they do nothing here: {len(dll)}\n' + wrap(order(dll)))
        if only_logged: out.append(f'Partly or not at all done, they log "Stubbed": {len(only_logged)}\n' + wrap(order(only_logged)))
        if win.problems: out.append(f'PROBLEMS WITH THE FILE: {len(win.problems)}\n' + '\n'.join('    ' + p for p in win.problems[:15]))
        return '\n'.join(out), {'wad': win.wad, 'version': detected, 'pages': len(pages), 'memory': memory, 'missing': missing, 'dll': dll, 'stubs': only_logged, 'helped': helped, 'problems': win.problems,
                                'kinds': dict(kinds), 'extensions': found['extensions'], 'groups': found['groups'], 'shaders': shaders, 'functions': dict(functions), 'texture_groups': texture_groups}

def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('path', type=pathlib.Path)
    parser.add_argument('--shaders', type=pathlib.Path, metavar='FOLDER', help='write the GLSL ES sources here and compile them')
    options = parser.parse_args()
    if options.path.is_dir():
        files, extras = [], collections.defaultdict(list)
        for folder, folders, names in os.walk(options.path):
            folders.sort()
            for name in sorted(names):
                full = pathlib.Path(folder, name)
                if name.lower() in ('data.win', 'game.unx', 'game.ios', 'game.droid'): files.append(full)
                elif full.suffix.lower() in ('.mp4', '.webm', '.ogv', '.mov', '.avi', '.bank', '.dll', '.yytex'): extras[full.suffix.lower()].append(f'{clean(str(full.relative_to(options.path)))} ({mib(full.lstat().st_size)})')
    else: files, extras = [options.path], {}
    if not files or not options.path.exists(): sys.exit(f'no data.win in {options.path}')
    results = []
    for i, file in enumerate(files):
        shaders = options.shaders / (f'{i}_' + re.sub(r'\W', '_', file.parent.name) if len(files) > 1 else '') if options.shaders else None
        report, numbers = inspect(file, shaders)
        results.append((file, numbers))
        print(report + '\n')
    for ending, names in sorted(extras.items()): print(f'{len(names)} {ending} files: ' + ', '.join(names[:12]) + (' ...' if len(names) > 12 else ''))
    if len(files) > 1:
        print(f'\n{"file":40} {"WAD":>3} {"version":>14} {"pages":>5} {"all pages":>11} {"missing":>7} {"native":>6}')
        for file, n in results:
            if n: print(f'{clean(str(file.relative_to(options.path))):40} {n["wad"]:>3} {n["version"]:>14} {n["pages"]:>5} {mib(n["memory"]):>11} {len(n["missing"]):>7} {len(n["dll"]):>6}')

if __name__ == '__main__': main()
