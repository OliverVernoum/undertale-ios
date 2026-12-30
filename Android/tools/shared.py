"""What both apps have in common, taken out of the iOS app so that there is one list of each: shared.py repository assets-folder"""
import json, pathlib, re, shutil, sys
root, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
for name in ('App/Assets/awards.json', 'App/Assets/phone.json', 'App/Assets/hosts.json', 'App/Assets/walkers.json', 'App/Assets/duets.json', 'App/Assets/moods.json', 'App/Assets/PixelType.ttf', 'Bundled/licences.txt'): shutil.copy(root / name, out)

wardrobe = (root / 'App/Shell/Wardrobe.swift').read_text()
found = re.findall(r'\.init\(\.(\w+), "(\w+)", "([^"]*)", "([^"]*)"(?:, "([\w|]+)")?\)', wardrobe)
assert len(found) == wardrobe.count('.init(.') > 40, 'one was not understood'
order = ['icon', 'soul', 'backdrop', 'song', 'darkSong', 'sounds']
(out / 'wardrobe.json').write_text(json.dumps([dict(kind=k, id=i, name=n, value=v, award=a or None, code=str(8001 + (order.index(k) + 1) * 100 + [f for f in found if f[0] == k].index((k, i, n, v, a)))) for k, i, n, v, a in found]))
(out / 'workshop.txt').write_text(re.search(r'static let secret = "(\w{64})"', wardrobe).group(1))
lines = re.search(r'static let lines = \[(.*?)\n    \]', wardrobe, re.S).group(1)
(out / 'lines.json').write_text(json.dumps(re.findall(r'"([^"]+)"', lines)))

# Room numbers and their places, for what a save says
saves = (root / 'App/Shell/SaveSummary.swift').read_text()
areas = {game: [[int(a), int(b), name] for a, b, name in re.findall(r'\((\d+)\.\.\.(\d+), "([^"]+)"\)', re.search(game + r'Areas: .*?= \[(.*?)\n    \]', saves, re.S).group(1))] for game in ('undertale', 'deltarune')}
assert len(areas['undertale']) > 15 and len(areas['deltarune']) > 60
(out / 'areas.json').write_text(json.dumps(areas))

# What the start page says on some days, and the fan fights, for the launchers on a computer; the phone apps have them in their code
surprises, java = (root / 'Android/src/com/oliververnoum/undertaleport/Surprises.java').read_text(), r'"((?:[^"\\]|\\.)*)"'
days = {day: [json.loads('"' + text + '"') for text in re.findall(java, said)] for cases, said in re.findall(r'((?:case \d+: ?)+)return (.*?);', surprises) for day in re.findall(r'\d+', cases)}
ring, late = (json.loads(re.search(start + java, surprises).group(1).join('""')) for start in ('RING = ', r'HOUR_OF_DAY\) < 5\) return '))
assert len(days) == 7 and all(len(texts) in (1, 2) for texts in days.values())
(out / 'days.json').write_text(json.dumps(dict(days=days, ring=ring, late=late))) # two texts: the first is DELTARUNE's
fights = re.findall(r'new FanFight\("(.*?)", "(.*?)", "(.*?)", "(.*?)"\)', (root / 'Android/src/com/oliververnoum/undertaleport/FanFight.java').read_text())
assert len(fights) >= 2
(out / 'fights.json').write_text(json.dumps([dict(id=i, name=n, detail=d, internalName=x) for i, n, d, x in fights]))

own = out / 'own'  # our own pictures, for whoever has no game yet
own.mkdir(exist_ok=True)
for picture in (root / 'App/Assets/Assets.xcassets').glob('*.imageset/*.png'): shutil.copy(picture, own)
