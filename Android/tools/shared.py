"""What both apps have in common, taken out of the iOS app so that there is one list of each: shared.py repository assets-folder"""
import json, pathlib, re, shutil, sys
root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
for name in ('App/Assets/awards.json', 'App/Assets/phone.json', 'App/Assets/hosts.json', 'App/Assets/walkers.json', 'App/Assets/duets.json', 'App/Assets/moods.json', 'App/Assets/PixelType.ttf', 'Bundled/licences.txt'): shutil.copy(root / name, out)

wardrobe = (root / 'App/Shell/Wardrobe.swift').read_text()
found = re.findall(r'\.init\(\.(\w+), "(\w+)", "([^"]*)", "([^"]*)"(?:, "(\w+)")?\)', wardrobe)
assert len(found) == wardrobe.count('.init(.') > 40, 'one was not understood'
(out / 'wardrobe.json').write_text(json.dumps([dict(kind=k, id=i, name=n, value=v, award=a or None) for k, i, n, v, a in found]))
lines = re.search(r'static let lines = \[(.*?)\n    \]', wardrobe, re.S).group(1)
(out / 'lines.json').write_text(json.dumps(re.findall(r'"([^"]+)"', lines)))

# Room numbers and their places, for what a save says
saves = (root / 'App/Shell/SaveSummary.swift').read_text()
areas = {game: [[int(a), int(b), name] for a, b, name in re.findall(r'\((\d+)\.\.\.(\d+), "([^"]+)"\)', re.search(game + r'Areas: .*?= \[(.*?)\n    \]', saves, re.S).group(1))] for game in ('undertale', 'deltarune')}
assert len(areas['undertale']) > 15 and len(areas['deltarune']) > 60
(out / 'areas.json').write_text(json.dumps(areas))

own = out / 'own'  # our own pictures, for whoever has no game yet
own.mkdir(exist_ok=True)
for picture in (root / 'App/Assets/Assets.xcassets').glob('*.imageset/*.png'): shutil.copy(picture, own)
