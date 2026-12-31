#!/usr/bin/env python3
"""Refuses to release anything that holds game or mod files.

python3 tools/check_public.py [App.ipa]     checks everything ever committed on this branch, and the app
"""
import pathlib, re, subprocess, sys, zipfile

ALLOWED = {'README.txt', 'licences.txt'}  # in Bundled/
# In a finished app only, never in the repository: the fight that its makers let us give away. tools/cats/fetch.sh gets it from them
CATS = re.compile(r'(Payload/Undertale\.app/Bundled|assets/data)/fan/cats/(|fight\.txt|licences\.txt|index(\.[a-z.]+)?\.(html|js|wasm|pck))')
KINDS = {b'FORM': 'GameMaker data', b'OggS': 'Ogg sound', b'GDPC': 'Godot pack', b'MZ\x90\x00': 'Windows program'}

def problem(name, start):
    kind = next((what for magic, what in KINDS.items() if start.startswith(magic)), None)
    if start[8:12] == b'WAVE': kind = 'wave sound'
    if kind: return f'{name}: {kind}'
    if 'Bundled/' in name and not name.endswith('/') and name.split('Bundled/')[1] not in ALLOWED: return f'{name}: not allowed in Bundled/'

def in_history():
    lines = subprocess.run(['git', 'rev-list', '--objects', 'HEAD'], check=True, capture_output=True, text=True).stdout.splitlines()
    named = dict(line.split(' ', 1) for line in lines if ' ' in line)
    with subprocess.Popen(['git', 'cat-file', '--batch'], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as git:
        for sha, name in named.items():
            git.stdin.write(sha.encode() + b'\n'); git.stdin.flush()
            _, kind, size = git.stdout.readline().split()
            body = git.stdout.read(int(size) + 1)
            if kind == b'blob': yield name, body[:12]
        git.stdin.close()

def in_app(path):
    with zipfile.ZipFile(path) as z:
        for name in z.namelist():
            if CATS.fullmatch(name) or name == 'Payload/Undertale.app/Bundled/fan/': continue
            with z.open(name) as f: yield name, f.read(12)

assert problem('a', b'FORM') and problem('x/Bundled/data.txt', b'') and not problem('x/Bundled/README.txt', b'') and not problem('App/a.png', b'\x89PNG')
assert CATS.fullmatch('assets/data/fan/cats/index.pck') and not CATS.fullmatch('assets/data/fan/cats/data.win') and not CATS.fullmatch('assets/data/fan/scampton/index.pck')
found = [p for source in ([in_history()] + [in_app(pathlib.Path(a)) for a in sys.argv[1:]]) for p in (problem(*f) for f in source) if p]
print('\n'.join(found[:30]) or 'No game or mod files.')
sys.exit(bool(found))
