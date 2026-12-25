#!/usr/bin/python3
"""With made-up Steam folders, processes, a stand-in for Discord and a real page address; nothing of the player's is touched."""
import json, os, socket, sys, tempfile, threading, time, urllib.error, urllib.request, zipfile
from pathlib import Path

here = tempfile.TemporaryDirectory(prefix='launcher é ')
root = Path(here.name)
os.environ.update(HOME=str(root / 'home'), LAUNCHER_FOLDER=str(root / 'own'), PATH=str(root / 'bin') + ':' + os.environ['PATH'])
for name in ('XDG_DATA_HOME', 'XDG_CONFIG_HOME'): os.environ.pop(name, None)
import discord, games, launcher

HOME = root / 'home'


def put(path, text=''):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path

def same(a, b):
    if a != b: raise AssertionError(f'{a!r} instead of {b!r}')

def until(test, what):
    for _ in range(200):
        if test(): return
        time.sleep(0.05)
    raise AssertionError(what)

def steam(folder, *others):
    put(folder / 'steamapps/libraryfolders.vdf', '"libraryfolders"\n{\n' + ''.join(f'\t"{i}"\n\t{{\n\t\t"path"\t\t"{path}"\n\t}}\n' for i, path in enumerate((folder, *others))) + '}')

def install(library, game, name, *files):
    put(library / f'steamapps/appmanifest_{game.steam_id}.acf', f'"AppState"\n{{\n\t"appid"\t"{game.steam_id}"\n\t"installdir"\t\t"{name}"\n}}')
    for file in files: put(library / 'steamapps/common' / name / file, 'FORM')
    return library / 'steamapps/common' / name


def find():
    ut, dr = games.Game('undertale', 391540, 'UNDERTALE'), games.Game('deltarune', 1671210, 'DELTARUNE')
    # Each of the three Steams, one after the other
    for base, command in (('', 'steam'), ('.var/app/com.valvesoftware.Steam', 'flatpak'), ('snap/steam/common', 'snap')):
        home, card = root / f'home of {command}', root / f'card "{command}"'
        ut.home = dr.home = home
        ut.find(); same(ut.folder, None)
        main = home / base / '.local/share/Steam'
        steam(main, str(card).replace('"', '\\"'))
        native = install(main, ut, 'Undertale', 'runner', 'assets/game.unx', 'assets/mus_shop.ogg')
        other = install(card, dr, 'DELTARUNE', 'data.win', 'chapter1_windows/data.win', 'chapter5_windows/data.win', 'mus/a.ogg')
        ut.find(), dr.find()
        same((ut.folder, ut.command[0], ut.native, ut.data(0), ut.songs), (native, command, True, native / 'assets/game.unx', native / 'assets'))
        same((dr.folder, dr.command[0], dr.native, dr.chapters, dr.data(5)), (other, command, False, [1, 5], other / 'chapter5_windows/data.win'))
        # Saves: the native ones in the home that this Steam gives its games, those of Proton beside the game
        proton = lambda library, game: library / f'steamapps/compatdata/{game.steam_id}/pfx/drive_c/users/steamuser/AppData/Local' / game.name
        same(ut.saves(), {})
        put(proton(card, dr) / 'filech5_0', 'Kris'), put(proton(card, dr) / 'dr.ini', 'x'), put(proton(card, dr) / 'other.txt', 'x')
        same(dr.saves(), {'filech5_0': 'Kris', 'dr.ini': 'x'})
        put(proton(main, ut) / 'file0', 'proton')
        same(ut.saves(), {'file0': 'proton'}) # better than none
        put(home / base / '.config/UNDERTALE/file0', 'native')
        same(ut.saves(), {'file0': 'native'})
        old = put(home / base / '.config/UNDERTALE_linux_steamver/file0', 'older')
        os.utime(old, (1, 1))
        put(home / base / '.config/UNDERTALE_mod/file0', 'not ours')
        same(ut.saves(), {'file0': 'native'})
        (native / 'assets/game.unx').rename(native / 'data.win') # now it is forced to Proton
        ut.find()
        same((ut.native, ut.songs, ut.saves()), (False, native, {'file0': 'proton'}))
    same(ut.looks_right(other), False); same(dr.looks_right(native), False); same(dr.looks_right(other), True); same(ut.looks_right(None), False)
    for name in ('..', '../..', 'a/b', ''): # a name may not lead out of the folder
        put(main / 'steamapps/appmanifest_1.acf', f'"installdir"\t"{name}"')
        same(games.in_library(main, 1), None)
    same(games.libraries(main, cards=(str(card).replace('[', '[[]'),)), [main, card])

    # Is it running?
    def process(*words): (root / 'proc/7').mkdir(parents=True, exist_ok=True); (root / 'proc/7/cmdline').write_bytes(b'\0'.join(word.encode() for word in words) + b'\0')
    (root / 'proc/self').mkdir(parents=True)
    for words, runs in ((('/x/ubuntu12_32/reaper', 'SteamLaunch', 'AppId=1671210', '--', '/x/proton', 'waitforexitandrun', '/x/DELTARUNE.exe'), (False, True)), (('/x/reaper', 'SteamLaunch', 'AppId=391540', '--', '/x/runner'), (True, False)),
                        (('Z:\\games\\DELTARUNE.exe',), (False, True)), (('grep', 'AppId=391540'), (False, False)), (('',), (False, False))):
        process(*words)
        same((ut.running(root / 'proc'), dr.running(root / 'proc')), runs)

    # A backup
    name = dr.back_up(root / 'Backups')
    with zipfile.ZipFile(root / 'Backups' / name) as made: same((sorted(made.namelist()), made.read('filech5_0')), (['dr.ini', 'filech5_0', 'other.txt'], b'Kris'))
    same(dr.back_up(root / 'Backups') != name, True)
    same([path.suffix for path in (root / 'Backups').iterdir()], ['.zip'] * 2)


def stand_in(folder, said):
    """Discord: takes one visitor and answers as the real one does."""
    folder.mkdir(parents=True, exist_ok=True)
    left = socket.socket(socket.AF_UNIX); left.bind(str(folder / 'discord-ipc-0')); left.close() # one that nobody listens to any more
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(folder / 'discord-ipc-1')); server.listen()
    def talk():
        peer, _ = server.accept()
        peer.settimeout(20)
        said.append(discord.read(peer))
        discord.write(peer, discord.FRAME, {'evt': 'READY'})
        for turn in range(2):
            said.append(discord.read(peer))
            if turn == 0: discord.write(peer, discord.PING, b'"ping"'); said.append(discord.read(peer)) # answered with the same
            discord.write(peer, discord.FRAME, {})
        peer.close(); server.close()
    threading.Thread(target=talk, daemon=True).start()

def presence():
    same((discord.is_id('123'), discord.is_id('12345678901234567x'), discord.is_id('123456789012345678')), (False, False, True))
    for number, place in enumerate(('', 'app/com.discordapp.Discord', 'snap.discord')): # its own package, Flatpak, Snap
        with tempfile.TemporaryDirectory(prefix='ipc') as short: # the name of a socket has 108 letters at most
            said, statuses = [], []
            stand_in(Path(short) / place, said)
            client = discord.Discord(statuses.append, short)
            client.show('123456789012345678', 'DELTARUNE', 'Chapter 5, Garden, LV 1', 1700000000)
            until(lambda: len(said) == 3, 'no presence')
            same((said[0][0], json.loads(said[0][1])), (discord.HANDSHAKE, {'v': 1, 'client_id': '123456789012345678'}))
            shown = json.loads(said[1][1])
            same((shown['cmd'], shown['args']), ('SET_ACTIVITY', {'pid': os.getpid(), 'activity': {'details': 'DELTARUNE', 'state': 'Chapter 5, Garden, LV 1', 'timestamps': {'start': 1700000000}}}))
            same(said[2], (discord.PONG, b'"ping"'))
            client.show(None, '', '', 0) # switched off: Discord is told to show nothing
            until(lambda: len(said) == 4, 'still shown')
            same(json.loads(said[3][1])['args']['activity'], None)
            until(lambda: statuses[-1] == 'off', 'not off')
            same([status for status in statuses if status != 'waiting'][-2:], ['on', 'off'])


def page():
    """The program as the page sees it."""
    main = HOME / '.local/share/Steam'
    steam(main)
    ut, dr = games.BOTH
    install(main, ut, 'Undertale', 'runner', 'assets/game.unx', 'assets/mus_bgflamea.ogg')
    install(main, dr, 'DELTARUNE', 'data.win', 'chapter1_windows/data.win')
    put(root / 'secret.txt', 'secret')
    put(root / 'own/settings.json', '{"last": "deltarune"')
    calls = root / 'calls'
    for tool in ('steam', 'xdg-open', 'zenity', 'kdialog'):
        put(root / 'bin' / tool, f'#!/bin/sh\necho "{tool} $*" >> "{calls}"\n' + (f'echo "{main}/steamapps/common/DELTARUNE"\n' if tool in ('zenity', 'kdialog') else '')).chmod(0o755)
    here = launcher.Launcher()
    same((root / 'own/settings.json.broken').read_text(), '{"last": "deltarune"')
    def get(path, base=here.base, **headers):
        try:
            with urllib.request.urlopen(urllib.request.Request(base + path, headers=headers), timeout=10) as answer: return answer.status, answer.read()
        except urllib.error.HTTPError as error: return error.code, error.read()
    def tell(**message): urllib.request.urlopen(here.base + '/tell', json.dumps(message).encode(), timeout=10).close()

    same(b'https://' in get('/app/app.js')[1], False)
    index = get('/app/index.html')[1].decode()
    same((index.count('shim.js'), '.local' in index, here.origin in index), (1, False, True))
    same(get('/app/style.css')[0], 200)
    same(get('/ut/mus_bgflameA.ogg'), (200, b'FORM')) # Linux has the names in small letters
    same(get('/ut/mus_bgflameA.ogg', Range='bytes=1-2'), (206, b'OR'))
    same(get('/ut/mus_bgflameA.ogg', Range='bytes=-1'), (206, b'M'))
    same(get('/ut/mus_bgflameA.ogg', Range='bytes=9-')[0], 416)
    for path in ('/ut/../runner', '/ut/%2e%2e/runner', '/app/../launcher.py', '/ut//etc/passwd', '/ut/%2fetc/passwd', '/', '/x', '/art', '/look/x'): same(get(path)[0], 404)
    same(get('/app/index.html', here.origin + '/wrong')[0], 404)
    same(get('/app/index.html', here.origin)[0], 404)
    same(get('/app/index.html', Host='evil.example')[0], 404)

    heard = []
    def listen():
        for line in urllib.request.urlopen(here.base + '/news', timeout=60):
            if line.startswith(b'data: '): heard.append(json.loads(line[6:]))
    threading.Thread(target=listen, daemon=True).start()
    until(lambda: here.pages, 'no page')
    word = lambda key: next((news[key] for news in reversed(heard) if key in news), None)
    tell(command='ready')
    until(lambda: word('version'), 'not ready')
    first = next(news for news in heard if 'version' in news)
    same((first['settings'], first['builtInId'], first['games']['deltarune']['chapters'], first['games']['undertale']['folder']), ({}, False, [1], str(main / 'steamapps/common/Undertale')))
    save = put(HOME / '.config/UNDERTALE/file0', 'Chara') # it saves
    until(lambda: (word('saves') or {}).get('undertale') == {'file0': 'Chara'}, 'the save was not seen')
    for i in range(20): tell(command='set', key='last', value=i)
    tell(command='set', key='last', value='undertale')
    until(lambda: json.loads((root / 'own/settings.json').read_text()).get('last') == 'undertale', 'not kept')
    tell(command='backup', game='undertale')
    until(lambda: (word('toast') or '').startswith('Saved as UNDERTALE '), 'no backup')
    same(save.read_text(), 'Chara')
    tell(command='play', game='deltarune'); tell(command='show', what='backups'); tell(command='choose', game='undertale')
    until(lambda: (word('toast') or '').startswith('That does not look like UNDERTALE'), 'took a wrong folder')
    tell(command='choose', game='deltarune')
    until(lambda: 'folder.deltarune' in (word('settings') or {}), 'folder not taken')
    until(lambda: calls.read_text().count('\n') == 4, 'something was not started')
    said = calls.read_text()
    same(('steam steam://rungameid/1671210\n' in said, f'xdg-open {root}/own/Backups\n' in said), (True, True))
    tell(command='nonsense'); tell(command='set'); tell(command='icon', id='../../secret')
    until(lambda: word('icon') == 'icon', 'no icon')
    tell(command='extract', jobs=[{'chapter': None, 'sounds': 'x '}, {'chapter': 0, 'icons': '', 'sounds': 'a snd_a'}])
    until(lambda: word('made') == 1, 'no answer about the pictures')

    launcher.install()
    entry = (HOME / '.local/share/applications/undertale-deltarune-launcher.desktop').read_text()
    same(f'Exec=/usr/bin/python3 "{launcher.HERE}/launcher.py"\n' in entry, True)


for test in (find, presence, page): test(); print(test.__name__, 'fine')
