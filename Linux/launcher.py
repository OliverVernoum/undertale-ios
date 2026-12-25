#!/usr/bin/python3
"""The launcher for Linux. The menus are the page in ui/, the same as on Windows; here is what a page cannot do: files, Steam, Discord.

The page is served on 127.0.0.1 under a random address and shown by WebKitGTK, or by a browser where that is missing (SteamOS).
    launcher.py             opens it
    launcher.py --install   puts it into the menu of programs
"""
import fcntl, hmac, json, mimetypes, os, queue, re, secrets, shutil, subprocess, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote
from discord import Discord
from games import BOTH, HOME, UNDERTALE, DELTARUNE, start

VERSION = '0.1'
DISCORD_ID = '' # of the app registered at discord.com/developers. It is public. Empty = the player types one in the settings
TITLE, NAME = 'UNDERTALE and DELTARUNE', 'undertale-deltarune-launcher'
HERE = Path(__file__).resolve().parent
OWN = Path(os.environ.get('LAUNCHER_FOLDER') or Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share') / NAME)
ART, LOOK, SETTINGS, BACKUPS = OWN / 'art', HERE / 'look', OWN / 'settings.json', OWN / 'Backups'
mimetypes.add_type('font/ttf', '.ttf')

# What WebView2 is for the page on Windows
SHIM = '''"use strict";
{
    const news = new EventSource("../news"), listeners = [];
    let last = new Promise(done => news.onopen = done); // one after the other, as they were said
    (window.chrome ??= {}).webview = {
        postMessage: message => { last = last.then(() => fetch("../tell", { method: "POST", body: JSON.stringify(message) })).catch(() => {}); },
        addEventListener: (kind, listener) => listeners.push(listener),
    };
    news.onmessage = event => {
        const data = JSON.parse(event.data);
        if (!("icon" in data)) return listeners.forEach(listener => listener({ data }));
        document.querySelector("link[rel=icon]")?.remove();
        document.head.append(Object.assign(document.createElement("link"), { rel: "icon", href: "../icon?" + data.icon }));
    };
    // Some browsers play nothing before the first key or click
    for (const kind of ["keydown", "pointerdown"]) addEventListener(kind, () => { audio.resume(); if (music.src && music.paused) music.play().catch(() => {}); }, { once: true });
}
'''


class Launcher:
    """Everything is done by one thread that takes one thing after the other from `todo`, and looks at the games in between."""

    def __init__(self):
        self.todo, self.pages, self.window = queue.Queue(), [], None
        self.last_games = self.last_saves = self.wanted_art = None
        self.discord_status, self.extracting, self.made, self.icon = 'off', False, 0, HERE / 'icon.png'
        ART.mkdir(parents=True, exist_ok=True)
        self.settings = {}
        try:
            read = json.loads(SETTINGS.read_text('utf-8'))
            if not isinstance(read, dict): raise ValueError
            self.settings = read
        except FileNotFoundError: pass
        except ValueError: shutil.copy(SETTINGS, f'{SETTINGS}.broken') # begins anew, keeps the old one
        for game in BOTH: game.find(self.settings.get('folder.' + game.id))
        self.discord = Discord(lambda now: self.todo.put(lambda: self.discord_says(now)))
        self.token, launcher = secrets.token_urlsafe(32), self
        class Asked(Page): owner = launcher
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), Asked)
        self.server.handle_error = lambda *who: isinstance(sys.exc_info()[1], ConnectionError) or sys.excepthook(*sys.exc_info()) # a page may hang up
        self.origin = f'http://127.0.0.1:{self.server.server_port}'
        self.base = f'{self.origin}/{self.token}'
        self.address = self.base + '/app/index.html'
        for work in (self.server.serve_forever, self.run): threading.Thread(target=work, daemon=True).start()

    def run(self):
        look = 0
        while True:
            try: job = self.todo.get(timeout=max(0, look - time.monotonic()))
            except queue.Empty: job, look = self.watch, time.monotonic() + 2
            try: job()
            except (OSError, ValueError, KeyError, TypeError) as error:
                if job != self.watch: self.toast(f'That did not work: {error}') # a folder that went away: the next look

    def post(self, news):
        for page in list(self.pages): page.put(news)

    def toast(self, text): self.post({'toast': text})

    def discord_says(self, now):
        self.discord_status = now
        self.post({'discord': now})

    # ===[ What the page asks for ]===

    def asked(self, message):
        command, game = message.get('command'), next((game for game in BOTH if game.id == message.get('game')), None)
        if command == 'ready':
            self.last_games = self.last_saves = None
            self.post({'version': VERSION, 'settings': self.settings, 'have': have(), 'discord': self.discord_status, 'builtInId': DISCORD_ID != '',
                       'look': [path.name for path in LOOK.glob('game_*')], 'games': games(), 'saves': saves()})
        elif command == 'set':
            self.settings[message['key']] = message['value']
            self.keep()
        elif command == 'play' and game: game.play()
        elif command == 'choose' and game: self.choose(game)
        elif command == 'backup' and game: self.toast('Saved as ' + game.back_up(BACKUPS))
        elif command == 'show': self.show(message.get('what'))
        elif command == 'extract': self.extract(message['jobs'])
        elif command == 'presence':
            id = (DISCORD_ID or self.settings.get('discordId') or '') if self.settings.get('discord') is not False else None
            self.discord.show(id, str(message['details']), str(message['state']), int(message['start']))
        elif command == 'icon': self.window_icon(message.get('id') or '')

    def keep(self):
        new = Path(f'{SETTINGS}.new')
        new.write_text(json.dumps(self.settings), 'utf-8')
        new.replace(SETTINGS)

    def show(self, what):
        folder = BACKUPS if what == 'backups' else next((game.saves_folder for game in BOTH if game.id == what), None)
        if folder == BACKUPS: BACKUPS.mkdir(parents=True, exist_ok=True)
        if folder and folder.is_dir(): start(['xdg-open', str(folder)])
        else: self.toast('There is no such folder yet.')

    # ===[ The games ]===

    def watch(self):
        """Every two seconds: is a game running, did it save?"""
        now = games()
        if now != self.last_games: self.last_games = now; self.post({'games': now})
        stamp = [game.stamp() for game in BOTH]
        if stamp != self.last_saves: self.last_saves = stamp; self.post({'saves': saves()})

    def choose(self, game):
        prompt, before = f'The folder of {game.name}, with its data.win or assets in it', str(game.folder or HOME)
        def chosen(path):
            if not path: return
            if not game.looks_right(path): return self.toast(f'That does not look like {game.name}: its data is not in there.')
            game.find(path)
            self.settings['folder.' + game.id] = path
            self.keep()
            self.post({'settings': self.settings})
            self.watch()
        answer = lambda path: self.todo.put(lambda: chosen(path))
        if self.window: return self.window.choose(prompt, before, answer)
        tool = next((tool for tool in (['kdialog', '--title', prompt, '--getexistingdirectory', before], ['zenity', '--file-selection', '--directory', '--title', prompt, '--filename', before + '/']) if shutil.which(tool[0])), None)
        if not tool: return self.toast('There is no program here to choose a folder with. Install zenity or kdialog.')
        threading.Thread(target=lambda: answer(subprocess.run(tool, stdout=subprocess.PIPE, text=True).stdout.rstrip('\n')), daemon=True).start()

    # ===[ Pictures and sounds, once for each version of the games ]===

    def extract(self, jobs):
        self.wanted_art = jobs # another folder was chosen meanwhile: that comes next
        if self.extracting: return
        self.extracting = True
        def work():
            try:
                while (now := self.wanted_art) is not None:
                    self.wanted_art = None
                    for job in now:
                        if job['chapter'] is not None: extract(int(job['chapter']), job) # null = names without a chapter: the phone apps' own sounds
            except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error: self.toast(f'The pictures could not be made: {error}')
            finally: self.todo.put(done)
        def done():
            self.extracting, self.made = False, self.made + 1
            self.post({'have': have(), 'made': self.made})
            if self.wanted_art is not None: self.extract(self.wanted_art)
        threading.Thread(target=work, daemon=True).start()

    def window_icon(self, id):
        path = ART / f'{id}.png'
        self.icon = path if re.fullmatch(r'\w+', id) and path.is_file() else HERE / 'icon.png'
        if self.window: self.window.icon(self.icon)
        else: self.post({'icon': self.icon.stem})


def games(): return {game.id: {'folder': str(game.folder) if game.folder else None, 'running': game.running(), 'chapters': game.chapters} for game in BOTH}
def saves(): return {game.id: game.saves() for game in BOTH}
def have(): return [path.stem for path in ART.iterdir()]


def extract(chapter, job):
    data = (DELTARUNE if chapter else UNDERTALE).data(chapter)
    if data is None: return
    for kind in ('icons', 'sounds'):
        wanted = job.get(kind)
        if not wanted: continue
        done, mark, names = OWN / f'made-{chapter}-{kind}.txt', f'1 {data.stat().st_size}\n{wanted}', OWN / 'list.txt'
        if done.exists() and done.read_text('utf-8') == mark: continue
        names.write_text(wanted, 'utf-8')
        subprocess.run([HERE / 'art', kind, names, data, ART], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, timeout=120)
        done.write_text(mark, 'utf-8') # also when some are missing: not at every start


# ===[ The page's own server ]===

def inside(folder, path):
    """`path` in `folder`, never outside. In any case: the games are made for Windows, and their Linux version has names in small letters."""
    for name in path.split('/'):
        if name in ('', '.', '..') or folder is None: return None
        if not (folder / name).exists():
            name = next((other for other in os.listdir(folder) if other.lower() == name.lower()), None) if folder.is_dir() else None
            if name is None: return None
        folder = folder / name
    return folder if folder.is_file() else None


class Page(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    owner = None

    def log_message(self, *what): pass

    def path_asked(self):
        """What comes after the secret, or None. The Host is checked too, so that no web page can reach this under a name of its own."""
        _, token, *rest = self.path.split('?')[0].split('/', 2) + ['']
        if self.headers.get('Host') == self.owner.origin[7:] and hmac.compare_digest(token.encode(), self.owner.token.encode()): return unquote(rest[0])
        self.answer(404)

    def answer(self, code, body=b'', kind='text/plain', **more):
        self.send_response(code)
        for name, value in {'Content-Type': kind, 'Content-Length': len(body), 'Cache-Control': 'no-cache', 'Referrer-Policy': 'no-referrer', 'X-Content-Type-Options': 'nosniff', **more}.items(): self.send_header(name.replace('_', '-'), str(value))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        length = int(self.headers.get('Content-Length') or 0)
        if not 0 < length < 5000000: self.close_connection = True; return self.answer(400)
        body = self.rfile.read(length)
        if (path := self.path_asked()) is None: return
        try: message = json.loads(body)
        except ValueError: message = None
        if path != 'tell' or not isinstance(message, dict): return self.answer(400)
        self.owner.todo.put(lambda: self.owner.asked(message))
        self.answer(200)

    def do_GET(self):
        if (path := self.path_asked()) is None: return
        owner, (place, _, rest) = self.owner, path.partition('/')
        if path == 'news': return self.news()
        if path == 'shim.js': return self.answer(200, SHIM.encode(), 'text/javascript')
        file = owner.icon if path == 'icon' else inside({'app': HERE / 'ui', 'art': ART, 'look': LOOK, 'ut': UNDERTALE.songs, 'dr': DELTARUNE.folder}.get(place), rest)
        if file is None: return self.answer(404)
        kind = mimetypes.guess_type(file.name)[0] or 'application/octet-stream'
        if place != 'app' or file.suffix not in ('.html', '.js', '.css'): return self.send(file, kind)
        # On Windows each folder has a name of its own, https://art.local; here they are all under one address
        text = file.read_text('utf-8')
        if file.name == 'index.html': text = re.sub(r'https://\w+\.local', owner.origin, text).replace('<script src="app.js">', '<script src="../shim.js"></script>\n<script src="app.js">')
        else: text = re.sub(r'https://(\w+)\.local', owner.base + r'/\1', text)
        self.answer(200, text.encode(), kind)

    def send(self, file, kind):
        """Players of songs ask for parts."""
        with open(file, 'rb') as source:
            size = os.fstat(source.fileno()).st_size
            asked = re.fullmatch(r'bytes=(\d*)-(\d*)', self.headers.get('Range') or '')
            first, last = 0, size - 1
            if asked and asked[1]: first, last = int(asked[1]), min(int(asked[2] or last), last)
            elif asked and asked[2]: first = max(0, size - int(asked[2]))
            else: asked = None
            if asked and first > last: return self.answer(416, Content_Range=f'bytes */{size}')
            source.seek(first)
            body = source.read(last - first + 1)
        self.answer(206 if asked else 200, body, kind, Accept_Ranges='bytes', **({'Content_Range': f'bytes {first}-{last}/{size}'} if asked else {}))

    def news(self):
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.close_connection = True
        mine = queue.Queue()
        self.owner.pages.append(mine)
        try:
            while True:
                try: line = b'data: ' + json.dumps(mine.get(timeout=1)).encode() + b'\n\n'
                except queue.Empty: line = b':\n\n' # notices when the page is gone
                self.wfile.write(line)
                self.wfile.flush()
        except OSError: pass
        finally: self.owner.pages.remove(mine)


# ===[ The window ]===

class GtkWindow:
    """WebKitGTK of the distribution. Raises when it is not there."""

    def __init__(self, launcher):
        import gi
        os.environ.setdefault('WEBKIT_DISABLE_DMABUF_RENDERER', '1') # stays white with some graphics drivers
        gi.require_version('Gtk', '3.0')
        try: gi.require_version('WebKit2', '4.1')
        except ValueError: gi.require_version('WebKit2', '4.0')
        from gi.repository import GLib, Gtk, WebKit2
        self.GLib, self.Gtk = GLib, Gtk
        GLib.set_prgname(NAME) # so that the desktop knows its menu entry
        if not Gtk.init_check(None)[0]: raise RuntimeError('no screen')
        view = WebKit2.WebView(web_context=WebKit2.WebContext.new_ephemeral(), website_policies=WebKit2.WebsitePolicies(autoplay=WebKit2.AutoplayPolicy.ALLOW))
        view.get_settings().set_property('media-playback-requires-user-gesture', False)
        from gi.repository import Gdk
        view.set_background_color(Gdk.RGBA(0, 0, 0, 1))
        def decide(view, decision, kind):
            """Nothing but its own page."""
            if kind == WebKit2.PolicyDecisionType.RESPONSE or kind == WebKit2.PolicyDecisionType.NAVIGATION_ACTION and decision.get_navigation_action().get_request().get_uri().startswith(launcher.base + '/'): return False
            decision.ignore()
            return True
        view.connect('decide-policy', decide)
        view.connect('web-process-terminated', lambda view, why: view.reload())
        self.window = Gtk.Window(title=TITLE)
        self.window.set_default_size(1100, 760)
        self.window.set_icon_from_file(str(HERE / 'icon.png'))
        self.window.connect('destroy', lambda window: Gtk.main_quit())
        self.window.add(view)
        self.window.show_all()
        view.grab_focus()
        launcher.window = self
        view.load_uri(launcher.address)

    def run(self): self.Gtk.main()

    def icon(self, path):
        def change():
            from gi.repository import GdkPixbuf
            self.window.set_icon(GdkPixbuf.Pixbuf.new_from_file(str(path)).scale_simple(64, 64, GdkPixbuf.InterpType.NEAREST))
        self.GLib.idle_add(change)

    def choose(self, prompt, before, answer):
        def ask():
            dialog = self.Gtk.FileChooserNative(title=prompt, transient_for=self.window, action=self.Gtk.FileChooserAction.SELECT_FOLDER)
            dialog.set_current_folder(before)
            answer(dialog.get_filename() if dialog.run() == self.Gtk.ResponseType.ACCEPT else None)
            dialog.destroy()
        self.GLib.idle_add(ask)


def browsers(address):
    """The commands that show `address`, the best first: a window without a browser around it, or a page in the usual browser."""
    # shortcut: other people who are logged in to this computer can read the address in the list of processes; a cookie once somebody shares one
    options = [f'--app={address}', '--no-first-run', '--no-default-browser-check', '--disable-background-mode', '--autoplay-policy=no-user-gesture-required', '--window-size=1100,760', f'--class={NAME}']
    for name in ('google-chrome-stable', 'google-chrome', 'chromium', 'chromium-browser', 'brave-browser', 'microsoft-edge-stable'):
        path = shutil.which(name)
        if not path: continue
        # Snaps cannot see hidden folders
        snap = Path('/snap/bin/chromium').exists() and name.startswith('chromium')
        yield [path, f'--user-data-dir={HOME / "snap/chromium/common" / NAME if snap else OWN / "browser"}', *options]
    if shutil.which('flatpak'):
        there = subprocess.run(['flatpak', 'list', '--app', '--columns=application'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout.split()
        for id in ('com.google.Chrome', 'org.chromium.Chromium', 'com.brave.Browser', 'com.microsoft.Edge'):
            # Chrome sees no controller without /run/udev, which Steam's own entry for it gives it too
            if id in there: yield ['flatpak', 'run', '--filesystem=/run/udev:ro', id, f'--user-data-dir={HOME / ".var/app" / id / "data" / NAME}', *options]
    if shutil.which('xdg-open'): yield ['xdg-open', address]


def in_browser(launcher):
    """Stays for as long as the page is open. False when nothing could show it."""
    for command in browsers(launcher.address):
        shown, idle, process = False, 0, start(command)
        while True:
            time.sleep(1)
            shown, idle = (True, 0) if launcher.pages else (shown, idle + 1)
            ended = process.poll() is not None
            if shown and idle > (5 if ended else 20): break # a page that is loaded again comes back sooner
            if not shown and (process.returncode or idle > 60): break
        if not ended: process.terminate()
        if shown: return True
    return False


def install():
    """An entry in the menu of programs; on a Steam Deck it can be added to Steam from there."""
    def quoted(path): return '"' + re.sub(r'(["`$\\])', r'\\\1', str(path)).replace('\\', '\\\\').replace('%', '%%') + '"' # escaped as an argument, then as a value
    entry = Path(os.environ.get('XDG_DATA_HOME') or HOME / '.local/share') / 'applications' / f'{NAME}.desktop'
    entry.parent.mkdir(parents=True, exist_ok=True)
    entry.write_text(f'[Desktop Entry]\nType=Application\nName={TITLE}\nComment=A launcher for your own copies of the games\nExec=/usr/bin/python3 {quoted(HERE / "launcher.py")}\nIcon={HERE / "icon.png"}\nCategories=Game;\nTerminal=false\nStartupWMClass={NAME}\n', 'utf-8')
    print('It is in the menu of programs now. To take it out again, delete', entry)


def main():
    if '--install' in sys.argv: return install()
    OWN.mkdir(parents=True, exist_ok=True)
    only = open(OWN / 'open', 'w')
    try: fcntl.flock(only, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError: return print('It is open already.')
    launcher = Launcher()
    try: window = GtkWindow(launcher)
    except (ImportError, ValueError, RuntimeError): window = None
    if window: window.run()
    elif not in_browser(launcher): sys.exit('There is nothing here to show the menus with. See README.txt: install WebKitGTK or a browser.')


if __name__ == '__main__': main()
