# Undertale and DELTARUNE on iPhone, iPad and Android

An unofficial app that runs your own copies of Undertale 1.08 and DELTARUNE (chapters 1 to 5, Windows version) on iOS 17 and newer, and on Android 7 and newer.

**The app comes without Undertale's or DELTARUNE's files.** You need to own the games and import your own folders. Not made or endorsed by Toby Fox; please buy the games at [undertale.com](https://undertale.com) and [deltarune.com](https://deltarune.com).

## Status
A test version. What is known to work, and what is not tested yet, is in [RELEASING.md](RELEASING.md).

## Install
There is no App Store version. Install the `.ipa` with a sideloading tool that signs it with your own Apple ID, such as AltStore or SideStore. With a free Apple ID it has to be refreshed every 7 days.

**Android:** open [app.apk](https://raw.githubusercontent.com/OliverVernoum/undertale-ios/android-app/app.apk) on the phone and allow the installation. The app finds later versions itself. Add your games from zip files of their folders. It has the same pages as the iPhone app.

**Fire TV (a test, not tried on a real one yet):** the same file works on sticks with Fire OS 6 to 8, with the remote or a controller. Newer sticks with Vega OS cannot install it.

## Updates
The app looks for a new version when it starts, and in Settings. It hands it to SideStore or AltStore, which installs it over the old one. Never delete the app to update: that also deletes saves and imported games. You can also add this source to either of them: `https://raw.githubusercontent.com/OliverVernoum/undertale-ios/ipa/source.json` Smaller changes (pictures, colours, damage marks, dojo rushes, achievements, mods) can also come as a `.utpack` file: open it with the app, or in Settings. `tools/make_pack.py` makes one.

## Add your games
1. Copy the game folder from Steam on a Windows PC to the Files app on the device. In Steam: right-click the game, Manage, Browse local files.
2. **Undertale:** tap Import and pick the `Undertale` folder.
3. **DELTARUNE:** tap Add DELTARUNE, then Import game folder, and pick the `DELTARUNE` folder. It needs about 850 MB.

Saves are in Files, On My iPhone, in the app's folder. Copy your PC saves there to continue on the phone.

## Fan fights
*Here Come the Cats* by Paledoptera, with songs by Waitress, is in the app with their permission: add UNDERTALE or DELTARUNE, then open Fan Fights. It has flashing lights and disturbing pictures. *Disbelief Papyrus* and *Scampton the Great* can be added from your own copies. The files of the fight are not in this repository: `tools/cats/fetch.sh` builds it from [its creator's source](https://github.com/paledoptera/here-come-the-cats).

## Extras
Tap the games' own menus, or use touch controls with a D-pad or a joystick, controller and keyboard support, a portrait layout, save backups, and a Battle Dojo for single fights and boss rushes in both games. Mods are not included; some can be imported. Achievements for both games, kept on the device. They unlock soul colours, backdrops, songs and sounds for the menus. Optional: assist settings (less damage, longer mercy, skipping text), battle damage on Undertale's enemies, what each item does in battle, and stripes that tell blue and orange attacks apart.

## Build it yourself
Open `Undertale.xcodeproj` in Xcode 16 or newer, choose your team under Signing & Capabilities, and press Cmd+R. `bash tools/build_ipa.sh` makes an unsigned `.ipa`.

- `App/`: the app. `Engine/src/ios`: the bridge between the app and the engine. `Engine/sources.txt`: engine files compiled for iOS.
- `Android/`: the Android app, built by `Android/build.sh` with the Android SDK and NDK.
- `tools/make_xcodeproj.py` regenerates the project after adding files (this resets signing).
- `Engine/linux-harness` runs a game without the app, for tests on Linux.

## Credits
Undertale and DELTARUNE are by Toby Fox and Temmie Chang. The optional Mad Mew Mew fight is adapted from "Mad Mew Mew Port" by DeadDuck (2020), with permission; it needs your own copy of that program.

## Licence
GNU AGPL 3, see [LICENSE](LICENSE). The engine is a changed copy of [Butterscotch](https://github.com/ButterscotchRunner/Butterscotch). If you share a build, share its source too. The other parts and their licences are in `Bundled/licences.txt`, which the app shows under Settings, About and licences.

Never share a build or folder that contains files of the games or of other people's mods. `tools/check_public.py` looks for them.
