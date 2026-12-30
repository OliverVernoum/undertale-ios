#!/usr/bin/env python3
"""Checks App/Assets/awards.json (or a pack's): python3 tools/check_awards.py [awards.json] [folder with rooms.txt and dr/rooms1.txt ... of the user's games]"""
import json, pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'App/Assets/awards.json'
awards = json.loads(path.read_text())
ids = [a['id'] for a in awards]
assert len(ids) == len(set(ids)) and all(re.fullmatch('[a-z0-9_]{1,60}', i) for i in ids)
fights = {'undertale': (root / 'Engine/src/ios/extras_visual.c').read_text(), 'deltarune': (root / 'Engine/src/ios/extras_dr_dojo.c').read_text()}
rushes = re.findall(r'Rush\(id: "([^"\\]+)"', (root / 'App/Shell/DojoView.swift').read_text())
known = {}
if len(sys.argv) > 2:
    data = pathlib.Path(sys.argv[2])
    text = {'undertale': (data / 'rooms.txt').read_text(errors='replace'), 'deltarune': '\n'.join((data / f'dr/rooms{c}.txt').read_text(errors='replace') for c in range(1, 6))}
    known = {g: (set(re.findall(r'^\[\d+\] (\S+)', t, re.M)), set(re.findall(r'\b(?:obj|DEVICE)_\w+', t))) for g, t in text.items()}
for a in awards:
    assert a['game'] in fights and a['title'] and a['text'] and sum(k in a for k in ('when', 'dojo', 'wins', 'daily', 'secret')) == 1, a
    if 'dojo' in a: assert a['dojo'] in rushes or f'"{a["dojo"]}"' in fights[a['game']], a
    for term in a.get('when', '').split('&'):
        name, value = (re.split('[=<>]+', term, maxsplit=1) + [''])[:2]
        if name == 'beat':
            for n in value.split('|'): assert re.search(rf'\b(REGULAR|MINI|MAIN|SECRET|GENOCIDE)( \}})?, {n}, ', fights[a['game']]), a
        if known and name in ('room', 'object', 'fades'):
            for n in value.split('|'): assert n in known[a['game']][name != 'room'], (n, a)
if path == root / 'App/Assets/awards.json':
    assert json.loads((root / 'App/Assets/icons.json').read_text()) == dict(re.findall(r'\.init\(\.icon, "(\w+)", "[^"]*", "([^"]+)"', (root / 'App/Shell/Wardrobe.swift').read_text())), 'run tools/make_xcodeproj.py'
    for award in re.findall(r'\.init\(\.\w+, "\w+", "[^"]*", "[^"]*", "([\w|]+)"\)', (root / 'App/Shell/Wardrobe.swift').read_text()): assert set(award.split('|')) <= set(ids), award
    assert not any(n.startswith('8') for n in json.loads((root / 'App/Assets/phone.json').read_text())) # those are of the workshop
    for name, host in json.loads((root / 'App/Assets/hosts.json').read_text()).items():
        assert len(host['faces']) == len(host['lines']) and all(re.fullmatch(r'[0-7] [A-Za-z0-9_]+( [0-9]+)+', f) for f in host['faces'] + host.get('reactFaces', []) + host.get('stand', []) + host.get('scenery', [])), name
        for lines, clips in (('lines', 'clips'), ('react', 'reactClips'), ('react', 'reactFaces')): assert clips not in host or len(host[lines]) == len(host[clips]), name
        for clip in host.get('clips', []) + host.get('reactClips', []): assert not clip or re.fullmatch(r'[0-7] [A-Za-z0-9_]+', clip), (name, clip)
        assert host.get('font', 'sans') in ('sans', 'papyrus') and re.fullmatch('#[0-9A-F]{6}', host.get('colour', '#FFFFFF')), name
        assert all(len(set(host[k])) > 1 for k in ('lines', 'react') if k in host), name
    moods = json.loads((root / 'App/Assets/moods.json').read_text())
    assert len({m['text'] for m in moods}) == len(moods) # they are remembered by their text
    for m in moods: assert (m['page'] == 'home' or m['page'] in json.loads((root / 'App/Assets/hosts.json').read_text())) and all(len(r) == 2 and r[0] <= r[1] for r in m['when'].values()) and m['rest'] > 0, m
    said = [line['text'] for duet in json.loads((root / 'App/Assets/duets.json').read_text()) for line in duet]
    assert len(said) == len(set(said)) # the menus find a line again by its text
    for duet in json.loads((root / 'App/Assets/duets.json').read_text()):
        assert len({line['who'] for line in duet}) == 2, duet
        hosts = json.loads((root / 'App/Assets/hosts.json').read_text())
        for line in duet: assert line['face'] in hosts['garden.' + line['who']]['faces'] and line['text'] not in hosts['garden.' + line['who']]['lines'], line
    sprite = r'[0-7] [A-Za-z0-9_]+'
    for host in json.loads((root / 'App/Assets/hosts.json').read_text()).values(): assert re.fullmatch(sprite, host['voice']), host
    for walker in json.loads((root / 'App/Assets/walkers.json').read_text()):
        assert walker['game'] in fights and re.fullmatch('[a-z]+', walker['id']) and re.fullmatch(sprite, walker['sprite']) and 1 <= walker['frames'] <= 8 and walker['speed'] > 0, walker
print(len(awards), 'achievements are fine', '(with the games)' if known else '')
