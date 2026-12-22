# Undertale iOS port: contract
Goal: iOS 17+ iPhone/iPad app that runs the user's own unmodified data.win (Undertale 1.08) through the Butterscotch runner.
Personal use. NEVER copy game files (data.win, .ogg, sprites, screenshots) into this project. No network. No git push.

## Ownership (write ONLY in your own paths)
- engine: Engine/src/ios/*, Engine/include-ios/*, minimal edits elsewhere in Engine/, Engine/sources.txt, Engine/linux-harness/*
- shell: App/Shell/*, App/Info.plist
- controls: App/Controls/*
- qa: /home/claude/qa/* (own engine copy in /home/claude/qa/bs); deliver fixes as patches in handoffs/qa-*.patch
- lead: Undertale.xcodeproj, README, everything else

## C API
Engine/src/ios/bs_bridge.h is fixed. If it cannot work, say so in the handoff, do not change signatures.

## Swift seams (Swift 5 mode, no third-party packages, single app target "Undertale", bridging header imports bs_bridge.h)
Provided by controls, used by shell:
    final class InputHub { static let shared; func flush() }   // flush(): called by shell on main thread each game step right after bs_begin_frame; sends every queued key transition through bs_key. A tap shorter than one step must still give one down step and then an up.
        func releaseAll()                                       // on background / pause / controller disconnect
        func press(_ k: GameKey, source: String); func release(_ k: GameKey, source: String) // a key held by 2 sources is up only when both released
    enum GameKey: Int32 { case confirm = 90, cancel = 88, menu = 67, left = 37, up = 38, right = 39, down = 40, escape = 27 }
    final class TouchControlsView: UIView                       // overlay, hit-tests only its controls; property isEditing; hides itself while a controller is connected if the setting says so
    final class ControllerManager { static let shared; func start(); var isConnected: Bool }
    struct ControlsSettingsView: View                           // SwiftUI section: enable touch, opacity, size, hide with controller, edit layout, reset
    static let TouchControlsView.layoutDidRequestEdit: Notification.Name  // posted when user taps "Edit layout"
Provided by shell, used by controls: nothing.

## Handoff
Write handoffs/<you>.md: status (ready/blocked), files, evidence (exact commands run + result), what is NOT tested, open questions. Never claim iOS compilation: there is no Xcode here.

# Round 2: extras (bs_bridge.h section "v2" is fixed, see its comments)
- Every extra defaults OFF in the engine and is toggleable in the app. All off = original behaviour, pixel-identical frames.
- NOTHING is downloaded or copied from any fan mod (Undertale Plus, Bits and Pieces, Remastered...). Use only the art in the user's own data.win, at runtime, plus our own procedural code. No new drawings of game characters. No game art in this repo.
- data.win stays unmodified: extras are engine hooks, in Engine/src/ios/extras_*.c/.h with the smallest possible call sites elsewhere, compiled out unless BS_EXTRAS is defined.
- Object, room, sprite and script lookups go by NAME, never by index (the data.win of another 1.08 build may differ).
- Save files must stay valid for the PC game.

# Round 3: the user's own mod files
- He supplies them; the app imports them on the device. They, and anything extracted from them, never enter this repo.
- Colour mod sample: "/mnt/user-data/uploads/CSM.2/Colored Sprites Mod/PC/data.win" (WAD 15). Mew Mew sample: /tmp/mmmp/x/MMMP.exe, already unpacked in /tmp/mmmp/pck (Godot 3.2.2 pack at offset 33738240). NEVER execute the exe or its dlls.
- Without the files everything works as before.
