"""A made-up data.win with one sound, for the test of art.exe: sample.py folder"""
import pathlib, struct, sys
out = pathlib.Path(sys.argv[1]); out.mkdir(exist_ok=True)
sound, name = b'RIFF' + bytes(range(200)), b'snd_one\0'
def chunk(tag, body): return tag + struct.pack('<I', len(body)) + body
at = 8 + 8                                                  # where SOND's body begins
entry, text = at + 8, at + 8 + 36
sond = struct.pack('<2I', 1, entry) + struct.pack('<9I', text, 0, 0, 0, 0, 0, 0, 0, 0) + name
audo_at = at + len(sond) + 8
audo = struct.pack('<2I', 1, audo_at + 8) + struct.pack('<I', len(sound)) + sound
(out / 'data.win').write_bytes(chunk(b'FORM', chunk(b'SOND', sond) + chunk(b'AUDO', audo)))
(out / 'list.txt').write_text('one snd_one\nnone snd_none')
(out / 'expected').write_bytes(sound)
