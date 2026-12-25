A launcher for your own copies of UNDERTALE and DELTARUNE on Linux and the Steam Deck.

Unpack it anywhere, open a terminal in its folder and type:
    ./launcher.py              opens it
    ./launcher.py --install    puts it into the menu of programs
On a Steam Deck do this in desktop mode. Then right-click it in the menu, "Add to Steam", and it is in game mode too.

It needs Python 3, which is there already, and one of these to show the menus:
    Ubuntu, Debian, Mint:  sudo apt install python3-gi gir1.2-webkit2-4.1 gstreamer1.0-plugins-good
    Fedora:                sudo dnf install python3-gobject webkit2gtk4.1
    Arch:                  sudo pacman -S python-gobject webkit2gtk-4.1 gst-plugins-good
    Steam Deck:            Google Chrome or Chromium from Discover (its system cannot be added to)
Chrome, Chromium, Brave or Edge will do everywhere. With any other browser the menus are a page in it.

It finds the games in Steam (its own package, Flatpak and Snap, memory cards too) and starts them through Steam.
It never changes them or your saves; it only reads them for its pictures, sounds, songs and achievements.
What it makes, with your backups, is in ~/.local/share/undertale-deltarune-launcher. The program is for 64-bit PCs.

Discord shows what you play once there is an application ID (Settings, Discord). It can be switched off there.

Fan-made and free, not by Toby Fox or 8-4. The source is at https://github.com/OliverVernoum/undertale-ios (Linux folder).
