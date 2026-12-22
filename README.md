# Undertale iOS port (personal use)

Runs your own copy of Undertale 1.08 on iPhone and iPad (iOS 17+). The app contains no game files: you import them on the device.
The engine is [Butterscotch](https://github.com/ButterscotchRunner/Butterscotch) (AGPL-3.0, see `Engine/LICENSE`). If you share the app, share this source too, and never share builds or folders that contain Undertale's files.

**Status: not yet compiled in Xcode or run on a device.** The engine and bridge were tested on Linux with OpenGL ES 3.0.

## Build
1. Open `Undertale.xcodeproj` in Xcode 16 or newer.
2. Click the Undertale project, target **Undertale**, then **Signing & Capabilities**, and choose your team. If Xcode says the bundle identifier is taken, change it.
3. Plug in the device, turn on Developer Mode (Settings, Privacy & Security), select it at the top and press **Cmd+R**.
4. First launch only: Settings, General, VPN & Device Management, trust your certificate.

## Play
1. Copy the whole Steam `Undertale` folder to the device (AirDrop or iCloud Drive, then Files).
2. In the app tap **Import** and pick that folder.

Saves are in Files, On My iPhone, Undertale, Saves.

## Layout
- `App/Shell`: app, import, saves, game loop, audio session
- `App/Controls`: touch, controller, keyboard
- `Engine/src/ios`: C bridge between the app and the engine
- `Engine/sources.txt`: engine files compiled for iOS
- `tools/make_xcodeproj.py`: regenerates the project after adding files (this resets signing)

## Known gaps
- Text typing (the Mettaton essay) is not connected. The essay has a timer, so it should not block progress.
- Rotating while paused shows black behind the menu until you resume.
- After a rare iOS media services reset, sound stays off until you quit to the home screen and play again.
