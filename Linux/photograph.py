#!/usr/bin/python3
"""For the build server, under xvfb: photograph.py launcher-folder pictures-folder gtk|browser page...
Shows the pages one after the other, takes a picture of the screen of each, then closes the window as a player would."""
import subprocess, sys, threading, time
from pathlib import Path

folder, pictures, kind, *pages = sys.argv[1:]
sys.path.insert(0, folder)
import launcher
sys.argv = ['launcher.py']
launcher.SHIM = launcher.SHIM.replace('const data = JSON.parse(event.data);', 'const data = JSON.parse(event.data);\n        if (data.photograph) return open(data.photograph);')
assert 'photograph' in launcher.SHIM
if kind == 'browser':
    def missing(launcher): raise ImportError
    launcher.GtkWindow = missing
Path(pictures).mkdir(parents=True, exist_ok=True)
made = []

class Watched(launcher.Launcher):
    def __init__(self):
        super().__init__()
        made.append(self)
launcher.Launcher = Watched

def work():
    while not (made and made[0].pages): time.sleep(0.5)
    until = time.time() + 150
    while not made[0].made and time.time() < until: time.sleep(0.5) # the pictures of the games
    time.sleep(3)
    for page in pages:
        made[0].post({'photograph': page})
        time.sleep(3)
        subprocess.run(['import', '-window', 'root', f'{pictures}/{kind}-{page}.png'], check=True)
    print(kind, 'window:', bool(made[0].window), 'pictures from the games:', len(launcher.have()), flush=True)
    subprocess.run(['xdotool', 'key', 'alt+F4'], check=True)

threading.Thread(target=work, daemon=True).start()
launcher.main()
print(kind, 'closed', flush=True)
