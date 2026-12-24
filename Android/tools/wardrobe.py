"""The wardrobe of the iOS app as JSON, so that there is one list: wardrobe.py App/Shell/Wardrobe.swift"""
import json, re, sys
found = re.findall(r'\.init\(\.(\w+), "(\w+)", "([^"]*)", "([^"]*)"(?:, "(\w+)")?\)', open(sys.argv[1]).read())
assert len(found) == open(sys.argv[1]).read().count('.init(.'), 'one was not understood'
print(json.dumps([dict(kind=k, id=i, name=n, value=v, award=a or None) for k, i, n, v, a in found]))
