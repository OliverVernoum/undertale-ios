"""licence.py LICENSES.chromium.html out.txt: ANGLE's own licence out of the list that comes with it"""
import html, re, sys
text = open(sys.argv[1], encoding='utf8').read()
start = re.search(r'Almost Native Graphics Layer Engine</span>', text).end()
found = html.unescape(re.sub('<[^>]+>', '', re.search(r'<pre[^>]*>(.*?)</pre>', text[start:], re.S).group(1))).strip()
assert 'ANGLE' in found or 'Redistribution' in found
open(sys.argv[2], 'w', encoding='utf8').write('libEGL.dll and libGLESv2.dll are ANGLE.\n\n' + found + '\n')
