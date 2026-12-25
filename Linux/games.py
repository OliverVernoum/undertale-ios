"""The two games as Steam on Linux has installed them. Their folders and saves are only read: as PC/Games.cs."""
import glob, os, re, shutil, subprocess, time, zipfile
from pathlib import Path

HOME = Path.home()
KNOWN = re.compile(r'(file\d+|undertale\.ini|system_information_\d+|filech\d+_\d+|dr\.ini)', re.I)


def steam_folders(home=HOME):
    """Every Steam of this player with the command that talks to it: its own package, Flatpak, Snap."""
    flatpak, snap = home / '.var/app/com.valvesoftware.Steam', home / 'snap/steam/common'
    found = {}
    for base, command in ((home, ['steam']), (flatpak, ['flatpak', 'run', 'com.valvesoftware.Steam']), (snap, ['snap', 'run', 'steam'])):
        for name in ('.steam/root', '.steam/steam', '.local/share/Steam', '.steam/debian-installation', 'data/Steam'):
            if (base / name / 'steamapps').is_dir(): found.setdefault((base / name).resolve(), command)
    data = os.environ.get('XDG_DATA_HOME')
    if data and home == HOME and (Path(data) / 'Steam/steamapps').is_dir(): found.setdefault((Path(data) / 'Steam').resolve(), ['steam'])
    return found


def values(file, key):
    """Steam's own lists are text: "key"  "value" """
    try: text = Path(file).read_text('utf-8', 'surrogateescape')
    except OSError: return []
    return [re.sub(r'\\(.)', r'\1', value) for value in re.findall(rf'"{key}"\s+"((?:[^"\\]|\\.)*)"', text, re.I)]


def libraries(steam, cards=('/run/media/*', '/run/media/*/*')):
    """Its own folder, those on its list, and memory cards that the list may not have yet."""
    named = [value for file in ('steamapps/libraryfolders.vdf', 'config/libraryfolders.vdf') for value in values(Path(steam) / file, 'path')]
    mounted = [path for card in cards for end in ('', '/SteamLibrary') for path in sorted(glob.glob(card + end)) if os.path.isdir(path + '/steamapps')]
    return list(dict.fromkeys(Path(os.path.realpath(path)) for path in [steam, *named, *mounted]))


def in_library(library, steam_id):
    name = next(iter(values(Path(library) / f'steamapps/appmanifest_{steam_id}.acf', 'installdir')), '')
    return Path(library) / 'steamapps/common' / name if name not in ('', '.', '..') and '/' not in name else None


class Game:
    def __init__(self, id, steam_id, name):
        self.id, self.steam_id, self.name = id, steam_id, name
        self.folder, self.command, self.home = None, None, HOME

    def data_file(self, folder):
        """UNDERTALE for Linux keeps the same data as assets/game.unx, with its songs beside it."""
        return next((path for path in (Path(folder) / 'data.win', Path(folder) / 'assets/game.unx') if path.is_file()), None)

    def looks_right(self, folder):
        return bool(folder) and self.data_file(folder) is not None and (self.id == 'undertale') != (Path(folder) / 'chapter1_windows').is_dir()

    def find(self, chosen=None):
        """`chosen` by the player, or else where Steam says it is."""
        self.folder = self.command = None
        for steam, command in steam_folders(self.home).items():
            for library in libraries(steam):
                folder = in_library(library, self.steam_id)
                if self.folder is None and self.looks_right(folder): self.folder, self.command = folder, command
        if self.looks_right(chosen): self.folder = Path(chosen)

    @property
    def native(self):
        data = self.folder and self.data_file(self.folder)
        return bool(data) and data.name == 'game.unx'

    def data(self, chapter):
        if self.folder is None: return None
        path = self.folder / f'chapter{chapter}_windows/data.win' if chapter else self.data_file(self.folder)
        return path if path and path.is_file() else None

    @property
    def chapters(self): return [chapter for chapter in range(1, 10) if self.id == 'deltarune' and self.data(chapter)]

    @property
    def songs(self):
        """The folder that the menus take songs from."""
        return self.data(0).parent if self.id == 'undertale' and self.data(0) else self.folder

    # ===[ Is it running? ]===

    def running(self, processes='/proc'):
        for entry in os.scandir(processes):
            if not entry.name.isdigit(): continue
            try:
                with open(entry.path + '/cmdline', 'rb') as file: words = file.read(20000).decode('utf-8', 'surrogateescape').split('\0')
            except OSError: continue
            # Steam starts every game, native or Proton, as: reaper SteamLaunch AppId=391540 -- ...
            if 'SteamLaunch' in words[:3] and f'AppId={self.steam_id}' in words[:4]: return True
            if re.split(r'[\\/]', words[0])[-1].lower() == self.name.lower() + '.exe': return True # Wine without Steam
            if self.native and words[0] == str(self.folder / 'runner'): return True
        return False

    # ===[ Saves ]===

    def save_folders(self):
        """Every place where it can have saves, the likeliest first."""
        proton, own = [], []
        for steam in steam_folders(self.home):
            for library in libraries(steam): proton.append(library / f'steamapps/compatdata/{self.steam_id}/pfx/drive_c/users/steamuser/AppData/Local' / self.name)
        if self.id == 'undertale': # its name differs from version to version: UNDERTALE, UNDERTALE_linux, UNDERTALE_linux_steamver
            configs = [self.home / '.config', self.home / '.var/app/com.valvesoftware.Steam/.config', self.home / '.var/app/com.valvesoftware.Steam/config', self.home / 'snap/steam/common/.config']
            if self.home == HOME and os.environ.get('XDG_CONFIG_HOME'): configs.append(Path(os.environ['XDG_CONFIG_HOME']))
            own = [path for config in configs for path in config.glob('UNDERTALE*') if path.name in ('UNDERTALE', 'UNDERTALE_linux', 'UNDERTALE_linux_steamver')]
        def newest(folder): return max((file.stat().st_mtime for file in folder.iterdir() if KNOWN.fullmatch(file.name)), default=0)
        def with_saves(folders): return sorted((folder for folder in folders if folder.is_dir() and newest(folder)), key=newest, reverse=True)
        # UNDERTALE can be forced to Proton, and the two kinds do not share saves: those of the installed kind count
        return with_saves(own) + with_saves(proton) if self.native else with_saves(proton) + with_saves(own)

    @property
    def saves_folder(self):
        try: return next(iter(self.save_folders()), None)
        except OSError: return None # a file went away meanwhile

    def save_files(self):
        folder = self.saves_folder
        return sorted(file for file in folder.iterdir() if file.is_file()) if folder else []

    def saves(self):
        found = {}
        for file in self.save_files():
            try:
                if KNOWN.fullmatch(file.name) and file.stat().st_size <= 1000000: found[file.name.lower()] = file.read_bytes().decode('utf-8', 'replace')
            except OSError: pass
        return found

    def stamp(self): return [(str(file), file.stat().st_mtime_ns) for file in self.save_files()]

    def back_up(self, backups):
        """A zip with a copy of every save. Returns its name."""
        files = self.save_files()
        if not files: raise OSError('There are no saves yet.')
        backups.mkdir(parents=True, exist_ok=True)
        name = self.name + time.strftime(' %Y-%m-%d %H-%M-%S')
        path, count = backups / f'{name}.zip', 1
        while path.exists(): count += 1; path = backups / f'{name} ({count}).zip'
        part = path.with_suffix('.part')
        with zipfile.ZipFile(part, 'w', zipfile.ZIP_DEFLATED, strict_timestamps=False) as to:
            for file in files: to.write(file, file.name)
        part.rename(path)
        return path.name

    def play(self):
        """Through Steam, so that its overlay, cloud and hours work as always."""
        command = self.command if self.command and shutil.which(self.command[0]) else ['xdg-open']
        start([*command, f'steam://rungameid/{self.steam_id}'])


def start(command): return subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


UNDERTALE, DELTARUNE = BOTH = Game('undertale', 391540, 'UNDERTALE'), Game('deltarune', 1671210, 'DELTARUNE')
