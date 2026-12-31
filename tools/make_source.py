#!/usr/bin/env python3
"""Writes source.json, which the app, AltStore and SideStore read to find updates: python3 tools/make_source.py App.ipa source.json"""
import datetime, json, pathlib, plistlib, sys, zipfile

ipa, out = map(pathlib.Path, sys.argv[1:])
with zipfile.ZipFile(ipa) as z:
    info = plistlib.loads(z.read('Payload/Undertale.app/Info.plist'))
raw = 'https://raw.githubusercontent.com/OliverVernoum/undertale-ios'
version, build = info['CFBundleShortVersionString'], info['CFBundleVersion']
notes = (pathlib.Path(__file__).resolve().parent.parent / 'WHATSNEW.txt').read_text().strip()
source = {
    'name': 'Undertale and DELTARUNE port', 'identifier': 'com.oliververnoum.undertaleport.source',
    'apps': [{
        'name': 'Undertale port', 'bundleIdentifier': info['CFBundleIdentifier'], 'developerName': 'Oliver Vernoum',
        'subtitle': 'Runs your own copies of the games.',
        'localizedDescription': 'An unofficial app without the files of Undertale or DELTARUNE. You need your own copies of Undertale 1.08 or DELTARUNE.',
        'iconURL': f'{raw}/main/App/Assets/Assets.xcassets/AppIcon.appiconset/icon-light.png',
        'appPermissions': {'entitlements': [], 'privacy': {k: v for k, v in info.items() if k.endswith('UsageDescription')}},
        'versions': [{
            'version': version, 'buildVersion': build, 'date': datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds'),
            'localizedDescription': notes, 'size': ipa.stat().st_size, 'minOSVersion': info['MinimumOSVersion'],
            # The number only keeps caches from handing out the build before.
            'downloadURL': f'{raw}/ipa/Undertale.ipa?build={build}',
        }],
    }],
}
assert int(build) > 0 and notes
out.write_text(json.dumps(source, indent=1))
print(version, build, ipa.stat().st_size)
