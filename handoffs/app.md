# app (rounds 2-3): ready (never compiled)

## Lead must do
- Run `python3 tools/make_xcodeproj.py`: new files App/Controls/TouchLayout.swift, App/Shell/{TextEntryView,ExtrasView,DojoView,ModsView}.swift.
- The app calls every v2 function in bs_bridge.h, so it links only once the engine side is merged.

## Done
- Rotate/resize while paused: GameView is `frozen` while stopped; no renderbuffer reallocation, the layer aspect-fits
  the last frame. No snapshot kept.
- Media services reset: session is re-activated first, then pause menu; Resume does activate then bs_audio_resume.
- Touch layout: TouchLayout (pure) shrinks pad/buttons until clear of each other and the picture, down to 96 / 44 pt.
  Larger sizes also widen the side bars (landscape) or the space below the picture (portrait). Moved controls are not fitted.
- Text entry: TextEntryView (UIKeyInput), flushed after bs_begin_frame; Return = confirm; GameController keyboard
  Z/X/C/Shift/Ctrl/Return ignored during entry; picture moves above a docked keyboard; touch controls hide under it.
- Settings: music/effects sliders, Extras screen (all default off), "Original game". Applied before start and on any change.
- Border: 16:9 picture in landscape, BS_BORDER_OFF in portrait.
- Battle Dojo: list by area, boss tag, LV 1-20, spoiler alert until accepted, Restart / Quit to Dojo, fresh
  tmp/Dojo-<uuid> per start, removed on stop and at launch. Dojo mode never passes the saves folder to the engine.

## Round 3: mods
- Settings > Mods (App/Shell/ModsView.swift). Copy to staging off main, probe the copy, atomic install as
  Game/colour_mod.win or Game/mewmew.pck; staging removed on success and failure; full disk has its own message.
- Game re-import copies installed mods into the new folder before the swap.
- Disabled while a game runs. Colour import turns Colored sprites on. The sprite count is cached at import.
- Dojo shows Mad Mew Mew when mewmew.pck exists (battle -1, bs_mewmew_start).
- Probes run on the main thread (bridge contract), so a slow probe would stall the UI.
- Not tested: compilation, picking .exe/.pck in Files, probes with real mods, low disk space, re-import keeping mods.

- Third mod, "Border mod": Game/border_mod.win, checked with bs_probe_border_mod; a successful import sets the border
  to Dynamic if it was Off. Kept across re-import like the others. Not tested with a real mod.

## Built-in game
- Active folder: Application Support/Game if it has data.win, else Bundle.main/Bundled. Writes only ever go to the
  former. Bundled files are read in place.
- Settings > Game: source, import another folder, "Use the built-in game" (deletes the imported folder and its mods).
- Bundled mods switch their setting on once each (mods.bundledDefault.<file>).
- An imported game does not see the built-in mods (they are never copied); mods must be imported for it.
- Not tested: a real bundle with these files, the Settings import flow.

## Mad Mew Mew look
- Extras picker, shown when mewmew.pck is in the active folder; Detailed only with mewmew_skin.png. Default Detailed
  with the picture, else Random; "Original game" stores Original (white). bs_set_mewmew_skin goes with bs_set_extras.
- Imported folders: Mods can add/remove the PNG; kept across re-import. Not tested on device.

## Assumptions to check against the engine
- The game inside a border picture is the centred 2/3 width x 8/9 height (1280x960 in 1920x1080). If the engine draws
  it elsewhere, change GameViewController.gameRect(inBorder:) and the integer unit (60).
- Locked-title hints ("Save in Snowdin", "Reach New Home", ...) are guesses at the engine's unlock rules (ExtrasView).
- bs_release_all_keys is safe with no runner (Restart battle reaches it).

## Evidence
- tree-sitter-swift parse of App/: "18 files 0 with errors". Syntax only.
- Python port of TouchLayout + pictureRect, 16 screen shapes, sizes 60-150 % step 5, border and integer scaling on/off:
  1216 cases, no control-control overlap, no control over the game picture, all inside the safe area. A port, not the Swift.

## Not tested
Compilation and type checking; all device behaviour: frozen layer on rotation, keyboard show/hide and hardware
typing, media reset, border live switching, Dojo start/restart/exit, VoiceOver.

## Theme round (branch theme): never compiled

### Lead must do
- Run make_xcodeproj.py after adding: App/Shell/{Theme,MenuMusic,PauseMenu}.swift.
- Add as app resources (branch art): App/Assets/Assets.xcassets and App/Assets/PixelType.ttf (copied to the bundle
  root; Info.plist UIAppFonts already lists it). Set ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon.

### Done
- Theme.swift: PixelBox/Button/Toggle/Slider/Picker/Screen, pixelDialog, Typewriter, heart. All menus, dialogs and the
  pause menu use them; no Form/List/alerts left. Art and font are used when present, drawn/system font otherwise.
- Extras: "Mods" switches on top (colour, borders + picker, Mad Mew Mew + look), from pause too. "Mod files" separate.
- Controller: d-pad/left stick move the heart, left/right adjust, A/B choose/back, options button pauses; keyboard
  arrows/Z/X too. Touch only: system file pickers, share button, layout editor.
- Touch controls: art d-pad and buttons; D-pad / Joystick / Floating joystick. Hit areas unchanged.
- Right stick -> I J K L (73-76), muted during text entry. Checked over this data.win's disassembly (control flow with
  global.debug = 0): the only live reads are the title screen's L egg and the essay's any-key check.
- MenuMusic (mus_shop.ogg, fade in). DEBUG: -screen home|extras|settings|controls|dojo|mods|pause.

### Evidence / not tested
- tree-sitter: 22 files, 0 errors. Layout port: 1216 cases, no overlaps, picture never covered.
- Not tested: compilation, any rendering (font sizes are guesses), VoiceOver, Dynamic Type, controller navigation,
  whether SwiftUI fires onDisappear as the focus stack expects, menu music, joystick feel.

### Menu sounds (after merging main and art)
- MenuMusic also loads the two blips once per data.win and plays MOVE/SELECT from the menu components' user actions
  only; master x effects; "Menu sounds" switch, default on. Silent in the pause menu (engine refuses in a game).
- Starting a game (Play, Dojo Start) probably cuts its own SELECT blip: the menu device closes at once.
- UIAppFonts lists PixelType.ttf; art names match. Font sizes follow the 4 pt (3x) / 6 pt (2x) grid before Dynamic Type.
