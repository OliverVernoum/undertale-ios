#!/bin/bash
# stand-in.sh: for the test on a build server only. A made-up Steam folder in this account, with a sound of our own,
# a "game" that does nothing, and that opens for steam:// as Steam would open the game.
set -e
support="$HOME/Library/Application Support" steam="$HOME/Library/Application Support/Steam/steamapps" work="$(mktemp -d)"
[ -e "$support/Steam" ] && { echo "there is a real Steam here"; exit 1; }
ut="$steam/common/Undertale/UNDERTALE.app/Contents" dr="$steam/common/DELTARUNE/DELTARUNE.app/Contents/Resources"
mkdir -p "$ut/MacOS" "$ut/Resources" "$dr/chapter1_mac" "$dr/mus" "$support/com.tobyfox.undertale"
echo '"installdir" "Undertale"' > "$steam/appmanifest_391540.acf"
echo '"installdir" "DELTARUNE"' > "$steam/appmanifest_1671210.acf"
python3 - "$work" "$support/com.tobyfox.undertale/file0" <<'P'
import math, struct, sys, wave
for name, seconds in (('long', 20), ('short', 0.3)):
    with wave.open(f'{sys.argv[1]}/{name}.wav', 'wb') as w:
        w.setparams((2, 2, 44100, 0, 'NONE', ''))
        w.writeframes(b''.join(struct.pack('<2h', *[int(3000 * math.sin(i * 0.06))] * 2) for i in range(int(44100 * seconds))))
l = ['0'] * 549; l[0] = 'Chara'; l[1] = '3'; l[547] = '137'; l[548] = '117000'
open(sys.argv[2], 'w').write('\n'.join(l))
P
oggenc -Q "$work/long.wav" -o "$ut/Resources/mus_shop.ogg"
oggenc -Q "$work/short.wav" -o "$work/short.ogg"
cp "$ut/Resources/mus_shop.ogg" "$dr/mus/"
python3 - "$ut/Resources" "$dr" "$work/short.ogg" <<'P'
import pathlib, struct, sys
# As PC/sample.py, with the names of the menus' own sounds
ut, dr, tone = map(pathlib.Path, sys.argv[1:])
sound = tone.read_bytes()
names = [b'snd_squeak\0', b'snd_select\0']
def chunk(tag, body): return tag + struct.pack('<I', len(body)) + body
at = 16; table = 4 + 4 * len(names); texts = at + table + 36 * len(names); entries = pointers = text = b''
for i, name in enumerate(names):
    pointers += struct.pack('<I', at + table + 36 * i)
    entries += struct.pack('<9I', texts + len(text), 0, 0, 0, 0, 0, 0, 0, 0)
    text += name
sond = struct.pack('<I', len(names)) + pointers + entries + text
audo = struct.pack('<2I', 1, at + len(sond) + 16) + struct.pack('<I', len(sound)) + sound
whole = chunk(b'FORM', chunk(b'SOND', sond) + chunk(b'AUDO', audo))
for file in (ut / 'game.ios', dr / 'game.ios', dr / 'chapter1_mac/game.ios'): file.write_bytes(whole)
P
cat > "$ut/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>test.stand-in</string><key>CFBundleName</key><string>UNDERTALE</string>
<key>CFBundleExecutable</key><string>Mac_Runner</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>steam</string><key>CFBundleURLSchemes</key><array><string>steam</string></array></dict></array>
</dict></plist>
P
echo 'import AppKit
class Heard: NSObject, NSApplicationDelegate { func application(_ a: NSApplication, open urls: [URL]) { try! "\(urls)\n".write(toFile: "/tmp/steam-asked.txt", atomically: true, encoding: .utf8) } }
let heard = Heard(); NSApplication.shared.delegate = heard; NSApplication.shared.run()' > "$work/main.swift"
xcrun swiftc "$work/main.swift" -o "$ut/MacOS/Mac_Runner"
codesign --force --sign - "$steam/common/Undertale/UNDERTALE.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$steam/common/Undertale/UNDERTALE.app"
