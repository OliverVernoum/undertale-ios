"""Adds files to an app and signs it: apk.py in.apk out.apk key.pem cert.pem [--game Bundled] [--deltarune folder] [--icon heart.png]
Signature scheme v2 (Android 7 and later), written after source.android.com/docs/security/features/apksigning/v2."""
import argparse, hashlib, os, struct, zipfile
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

SKIP = {'exe', 'dll', 'pdb', 'zip', 'rar', '7z'}


def tree(folder):
    for base, dirs, names in os.walk(folder, followlinks=True):
        dirs.sort()
        for name in sorted(names):
            path = os.path.join(base, name)
            if not name.startswith('.') and name.rsplit('.', 1)[-1].lower() not in SKIP: yield path, os.path.relpath(path, folder).replace(os.sep, '/')


def add(out, name, path=None, data=None, store=True):
    info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
    info.compress_type = zipfile.ZIP_STORED if store else zipfile.ZIP_DEFLATED
    if store:  # Android wants these where they can be mapped: libraries at 16 KB, everything else at 4
        align = 16384 if name.endswith('.so') else 4
        start = out.fp.tell() + 30 + len(name.encode())
        pad = -(start + 6) % align
        info.extra = struct.pack('<HHH', 0xD935, pad + 2, align) + bytes(pad)
    if path:
        info.file_size = os.path.getsize(path)
        with out.open(info, 'w') as target, open(path, 'rb') as source:
            while block := source.read(1 << 22): target.write(block)
    else:
        info.file_size = len(data)
        out.writestr(info, data)


def build(args):
    listing = []
    with zipfile.ZipFile(args.input) as old, zipfile.ZipFile(args.output, 'w') as new:
        for item in old.infolist():
            if item.filename.startswith('META-INF/') or item.filename.startswith('lib/') and args.abis and item.filename.split('/')[1] not in args.abis: continue
            data = old.read(item)
            if args.icon and item.filename.startswith('res/') and 'icon' in item.filename and item.filename.endswith('.png'): data = icon(args.icon, data)
            add(new, item.filename, data=data, store=item.compress_type == 0)
        for path, name in tree(args.art) if args.art else ():
            if name.startswith('game_'): add(new, 'assets/art/' + name[5:], path)
        for game, folder in (('undertale', args.game), ('deltarune', args.deltarune), ('fan', args.fan)):
            for path, name in tree(folder) if folder else ():
                if name == 'README.txt' or name.startswith('icons/'): continue
                if game == 'undertale' and name.startswith('game_'):
                    add(new, 'assets/art/' + name[5:], path)
                    continue
                add(new, f'assets/data/{game}/{name}', path, store=not name.endswith('.wasm'))  # a third of its size
                listing.append(f'{os.path.getsize(path)} {new.getinfo(f"assets/data/{game}/{name}").CRC:08x} {game}/{name}')
        if args.url: add(new, 'assets/update-url.txt', data=args.url.encode())
        add(new, 'assets/files.txt', data='\n'.join(listing).encode())


def icon(heart, old):
    import io
    from PIL import Image
    size = Image.open(io.BytesIO(old)).size
    sprite = Image.open(heart).convert('RGBA')
    unit = max(1, int(min(size) * 0.62) // sprite.width)
    sprite = sprite.resize((sprite.width * unit, sprite.height * unit), Image.NEAREST)
    picture = Image.new('RGBA', size, (0, 0, 0, 255))
    picture.alpha_composite(sprite, ((size[0] - sprite.width) // 2, (size[1] - sprite.height) // 2))
    out = io.BytesIO(); picture.save(out, 'PNG')
    return out.getvalue()


def lp(*parts): return b''.join(struct.pack('<I', len(p)) + p for p in parts)


def sign(path, key_file, cert_file):
    key = serialization.load_pem_private_key(open(key_file, 'rb').read(), None)
    cert = x509.load_pem_x509_certificate(open(cert_file, 'rb').read()).public_bytes(serialization.Encoding.DER)
    public = key.public_key().public_bytes(serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo)
    algorithm = 0x0103  # RSA PKCS1 v1.5 with SHA-256, in 1 MB pieces
    size = os.path.getsize(path)
    with open(path, 'r+b') as f:
        f.seek(size - 22); end = f.read(22)
        assert end[:4] == b'PK\5\6', 'a zip comment, or zip64: too large'
        length, start = struct.unpack('<II', end[12:20])
        assert start + length == size - 22 and start < 0xFFFFFFFF
        f.seek(start); directory = f.read(length)
        pieces = []
        def digest(block): pieces.append(hashlib.sha256(b'\xa5' + struct.pack('<I', len(block)) + block).digest())
        f.seek(0); left = start
        while left:
            block = f.read(min(left, 1 << 20)); digest(block); left -= len(block)
        for i in range(0, len(directory), 1 << 20): digest(directory[i:i + (1 << 20)])
        digest(end)  # still says that the directory begins where the signature will
        top = hashlib.sha256(b'\x5a' + struct.pack('<I', len(pieces)) + b''.join(pieces)).digest()
        signed = lp(lp(struct.pack('<I', algorithm) + lp(top)), lp(cert), b'')
        signature = key.sign(signed, padding.PKCS1v15(), hashes.SHA256())
        value = lp(lp(lp(signed, lp(struct.pack('<I', algorithm) + lp(signature)), public)))
        pair = struct.pack('<QI', 4 + len(value), 0x7109871a) + value
        # Padded so that the directory after it starts at a multiple of 4096
        rest = -(start + 8 + len(pair) + 12 + 24) % 4096
        pair += struct.pack('<QI', 4 + rest, 0x42726577) + bytes(rest)
        block = struct.pack('<Q', len(pair) + 24) + pair + struct.pack('<Q', len(pair) + 24) + b'APK Sig Block 42'
        f.seek(start); f.write(block + directory + end[:16] + struct.pack('<I', start + len(block)) + end[20:])


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    for name in ('input', 'output', 'key', 'cert'): p.add_argument(name)
    for name in ('--game', '--deltarune', '--fan', '--icon'): p.add_argument(name)
    p.add_argument('--art', help='Bundled: only the look, for a small update that leaves the games on the phone')
    p.add_argument('--url', help='for the test: where this one looks for updates')
    p.add_argument('--abis', type=lambda s: s.split(','))
    args = p.parse_args()
    build(args); sign(args.output, args.key, args.cert)
    print(args.output, os.path.getsize(args.output) // 1000000, 'MB')
