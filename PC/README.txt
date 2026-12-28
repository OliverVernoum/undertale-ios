A launcher for your own copies of UNDERTALE and DELTARUNE on Windows 10 and 11. Launcher.exe is all there is: put it
anywhere and start it. It finds the games that Steam has installed.
Windows may say that it does not know the app, because it is not signed: "More info", then "Run anyway".

To add something, drop its zip anywhere on the window, or click "Add a zip" under Games or Settings. The launcher finds
out what it is:
- a game that you do not have in Steam
- a fan fight (Fan Fights). It runs in the launcher itself, from its data.win; programs in the zip are left out. The first
  time, saves of the fight's own program are copied over
- Mad Mew Mew for the Battle Dojo: MMMP.exe of the "Mad Mew Mew Port" by DeadDuck, zipped or as it is. It is only read,
  never started
- a backup of saves. It asks first, and backs up the saves you have before it replaces them. Steam Cloud may bring its own
  copy back: keep the files on this PC if Steam asks

The games are started through Steam and never changed. The launcher reads them for its pictures, sounds, songs and
achievements. Everything of its own is in %LOCALAPPDATA%\UndertaleDeltaruneLauncher; to remove the launcher, delete that
folder and Launcher.exe.

The Battle Dojo runs single fights and boss rushes out of your own copy of the game, without starting the game and without
touching its saves. Arrows, Z, X and C or a controller; Esc pauses, Tab is fast-forward, F4 fills the screen. Against Mad
Mew Mew, W A S D moves the blue half of the soul, I J K L or the right stick the red half, the arrows both.

Time played counts while a game runs and the launcher is open.
Discord shows what you play once there is an application ID (Settings, Discord). It can be switched off there.

Fan-made and free, not by Toby Fox or 8-4. The source is at https://github.com/OliverVernoum/undertale-ios (PC folder).
The dojo's engine is Butterscotch (AGPL), drawn through ANGLE. Settings, Licences opens the licence texts.
