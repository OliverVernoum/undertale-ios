# shell: ready (never compiled)

## Files
App/Shell/: UndertaleApp.swift, GameLibrary.swift, SaveStore.swift, GameViewController.swift,
GameView.swift, AudioSession.swift, SettingsView.swift, Undertale-Bridging-Header.h; App/Info.plist

## For lead
- SWIFT_OBJC_BRIDGING_HEADER = App/Shell/Undertale-Bridging-Header.h; HEADER_SEARCH_PATHS must include Engine/src/ios.
- INFOPLIST_FILE = App/Info.plist (GENERATE_INFOPLIST_FILE = NO). Info.plist must not be in Copy Bundle Resources.
- Deployment target 17.0. Frameworks: OpenGLES, QuartzCore, AVFAudio, GameController. Exclude App/Controls/Tests.
- No app icon / asset catalog here.

## Decisions
- The view is sized to exact 4:3, so the engine's letterboxing is a no-op. Framebuffer id is stable; only the
  renderbuffer is reallocated. No depth/stencil on the host framebuffer (same as the Android frontend's blit target,
  assumed, not checked).
- Audio: .soloAmbient by default (respects silent switch), setting switches to .playback. Category is re-applied
  after bs_start in case miniaudio changes it. Interruption, headphone unplug, media reset: open pause menu.
- Save import merges the picked files over current saves after a timestamped backup; restore replaces exactly.
- Edit layout uses the controls view's own Done button and layoutDidEndEdit.
- Added "Re-import game folder" on home.

## Evidence
- tree-sitter 0.7.4 (tree-sitter-swift, pip) parse of App/Shell/*.swift: "7 files, 0 errors". Syntax only.
- plistlib loads App/Info.plist: OK.
- pictureRect assert values checked with a Python port (not the Swift code). The Swift assert runs at app launch
  in Debug builds.

## Not tested
Compilation, type checking, all device behaviour: GL present, resize/rotation, game loop pacing, lifecycle,
audio interruptions and media reset (miniaudio's own handling may interact), folder/save import including iCloud
files, restore, share sheet, layout editing.

## Known limits / open
- Rotating while paused shows black behind the pause menu until resume.
- .ogg files keep their PC filename case; iOS is case-sensitive, so a case mismatch with the game's references
  would lose that sound unless the engine resolves it (not checked).
- Whether miniaudio's iOS backend restarts cleanly after a media services reset is unknown.
