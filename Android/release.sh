#!/bin/bash
# Offers a signed app without games to everybody who has the app: release.sh app.apk version [branch] [remote]. Prints the commit.
set -euo pipefail
apk="$(realpath "$1")"; here="$(cd "$(dirname "$0")" && pwd)"; remote="${4:-$(git -C "$here" remote get-url origin)}"
if unzip -Z1 "$apk" | grep -vE '^assets/data/fan/cats/(index\.[a-z.]+|fight\.txt|licences\.txt)$' | grep -iE 'data\.win|\.ogg|\.pck|^assets/(art|data)/|update-url' >&2; then echo "not for everybody, not released" >&2; exit 1; fi
work="$(mktemp -d)"; cp "$apk" "$work/app.apk"
python3 - "$work" "$2" "$here/WHATSNEW.txt" <<'PY'
import hashlib, json, pathlib, sys
folder = pathlib.Path(sys.argv[1]); app = (folder / 'app.apk').read_bytes()
(folder / 'version.json').write_text(json.dumps(dict(version=int(sys.argv[2]), size=len(app), sha256=hashlib.sha256(app).hexdigest(), notes=pathlib.Path(sys.argv[3]).read_text().strip())))
PY
cd "$work"; git init -q -b release; git add -A
git -c user.name="Oliver Vernoum" -c user.email="oliververnoum@outlook.com" commit -qm "Android app 0.$2"
git push -qf "$remote" "release:${3:-android-app}" >&2
git rev-parse HEAD
