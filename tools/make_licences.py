#!/usr/bin/env python3
"""Writes Bundled/licences.txt, the text of the app's About page: python3 tools/make_licences.py"""
import pathlib, re

ROOT = pathlib.Path(__file__).resolve().parent.parent
V, RAW = ROOT / 'Engine/vendor', ROOT / 'Engine/src/android/frontend/app/src/main/res/raw'
read = lambda p: p.read_text(errors='replace').strip()
head = lambda p: re.search(r'/\*(.*?)\*/\s*/\*(.*?)\*/', read(p), re.S)

PARTS = [
    ('Butterscotch (game engine), changed for this app', read(ROOT / 'Engine/LICENSE')),
    ('Box2D', read(V / 'box2d/LICENSE')),
    ('miniz', read(V / 'miniz/LICENSE')),
    ('bzip2, Copyright (C) 1996-2019 Julian Seward', read(RAW / 'license_bzip2.txt')),
    ('Wuffs, used under Apache 2.0', read(RAW / 'license_apache_2_0.txt')),
    ('RSA Data Security, Inc. MD5 Message-Digest Algorithm', head(V / 'md5/md5.c').group(2).strip()),
    ('Vorbis setup data', read(ROOT / 'Engine/src/fmod/VORBIS_SETUP_LICENSE.txt')),
    ('JetBrains Mono (font), Copyright 2020 The JetBrains Mono Project Authors', read(ROOT / 'tools/OFL.txt')),
    ('Mad Mew Mew fight', 'Adapted from "Mad Mew Mew Port" by DeadDuck (2020), with permission.'),
    ('miniaudio, stb, base64 and sha1', 'These are in the public domain.'),
]
text = '\n\n\n'.join(f'{name}\n{"=" * len(name)}\n\n{body}' for name, body in PARTS) + '\n'
(ROOT / 'Bundled/licences.txt').write_text(text)
print(len(text), 'characters')
