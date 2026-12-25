A launcher for your own copies of UNDERTALE and DELTARUNE on a Mac with macOS 12 or later (Apple chip or Intel).

Opening it the first time
Move "Undertale Launcher" to your Applications folder and open it. The Mac will refuse, and say that Apple could
not check it. That is true: the app is not notarised, because that needs a paid Apple developer account.
If you trust where you got it:
  1. Close that message with "Done" (not "Move to Bin").
  2. Open System Settings, Privacy & Security, and scroll down to Security.
  3. Beside "Undertale Launcher was blocked", click "Open Anyway", and confirm with your password or Touch ID.
This is needed once. On macOS 12 to 14 it is enough to right-click the app and choose Open.
If you would rather not, you can read the source and build it yourself: Mac/build.sh.

What it does
It finds the games that Steam has installed and starts them through Steam. If it does not find one, click it and
choose the game's app or its folder. It never changes the games or your saves; it only reads them for its pictures,
sounds, songs and achievements. What it makes is in Library/Application Support/UndertaleDeltaruneLauncher in your
home folder.

Discord shows what you play once there is an application ID (Settings, Discord). It can be switched off there.

Fan-made and free, not by Toby Fox or 8-4. The source is at https://github.com/OliverVernoum/undertale-ios (Mac folder).
