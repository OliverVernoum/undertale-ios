"""Rich Presence through the socket of the Discord app on this computer: frames of a kind, a length and JSON. As PC/Discord.cs."""
import json, os, re, socket, struct, threading, time, uuid

HANDSHAKE, FRAME, CLOSE, PING, PONG = range(5)


def sockets(runtime=None):
    """Discord's own package, Flatpak and Snap put it in different places."""
    runtime = runtime or os.environ.get('XDG_RUNTIME_DIR') or os.environ.get('TMPDIR') or '/tmp'
    folders = ['', 'app/com.discordapp.Discord', 'app/com.discordapp.DiscordCanary', '.flatpak/com.discordapp.Discord/xdg-run', '.flatpak/dev.vencord.Vesktop/xdg-run', 'snap.discord']
    return [path for folder in folders for i in range(10) if os.path.exists(path := os.path.join(runtime, folder, f'discord-ipc-{i}'))]


def is_id(id): return bool(re.fullmatch('[0-9]{17,20}', id or ''))
def fit(text): return text[:128] if len(text) >= 2 else text + '  ' # what Discord accepts


def write(to, kind, body):
    body = body if isinstance(body, bytes) else json.dumps(body).encode()
    to.sendall(struct.pack('<II', kind, len(body)) + body)


def exactly(peer, count):
    got = b''
    while len(got) < count:
        more = peer.recv(count - len(got))
        if not more: raise OSError('closed')
        got += more
    return got


def read(peer):
    kind, length = struct.unpack('<II', exactly(peer, 8))
    if length > 1 << 20: raise OSError('not Discord')
    return kind, exactly(peer, length)


class Discord:
    def __init__(self, tell, runtime=None):
        """`tell` gets "off", "none" (no ID), "waiting" (no Discord) or "on", on another thread."""
        self.tell, self.runtime, self.status = tell, runtime, None
        self.wanted, self.wake = (None, '', '', 0), threading.Event()
        threading.Thread(target=self.run, daemon=True).start()

    def show(self, id, details, state, start):
        self.wanted = (id, details, state, start)
        self.wake.set()

    def wait(self, seconds=None):
        self.wake.wait(seconds)
        self.wake.clear()

    def say(self, now):
        if now != self.status: self.status = now; self.tell(now)

    def run(self):
        while True:
            id = self.wanted[0]
            if not is_id(id): self.say('off' if id is None else 'none'); self.wait(); continue
            if self.connect(id): continue
            self.say('waiting')
            self.wait(15) # Discord may be started later

    def connect(self, id):
        """True when it was switched off or got another ID, False when there is no Discord (any more)."""
        for path in sockets(self.runtime):
            with socket.socket(socket.AF_UNIX) as peer:
                peer.settimeout(10)
                try:
                    peer.connect(path)
                    write(peer, HANDSHAKE, {'v': 1, 'client_id': id})
                    if read(peer)[0] != FRAME: continue # an unknown ID, for one
                    self.say('on')
                    self.talk(peer, id)
                    return True
                except OSError: pass # one that a crashed Discord left behind
        return False

    def talk(self, peer, mine):
        last = None
        while True:
            now = id, details, state, start = self.wanted
            activity = {'details': fit(details), 'timestamps': {'start': start}, **({'state': fit(state)} if state else {})} if id == mine and details else None
            if now != last:
                write(peer, FRAME, {'cmd': 'SET_ACTIVITY', 'nonce': str(uuid.uuid4()), 'args': {'pid': os.getpid(), 'activity': activity}})
                kind, body = read(peer)
                while kind == PING: write(peer, PONG, body); kind, body = read(peer)
                if kind == CLOSE: raise OSError('closed')
                last = now
            if activity is None: return # this connection has said so
            self.wait(4) # Discord takes five changes in 20 seconds
            time.sleep(0.25)
