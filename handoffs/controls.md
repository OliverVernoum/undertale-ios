# controls: ready (never compiled)

## Files (App/Controls/)
KeyQueue.swift (GameKey, KeyQueue, DPadSectors; pure), InputHub.swift, TouchControlsView.swift,
ControlsSettings.swift, ControlsSettingsView.swift, ControllerManager.swift, Tests/KeyQueueTests.swift

## For shell / lead
- Exclude `Tests/` from the app target. Link GameController.framework (auto-linking should do it).
- Bridging header must import bs_bridge.h. Call `ControllerManager.shared.start()` at launch.
- Pin TouchControlsView to the FULL screen (not the safe area) above the picture; landscape defaults
  assume a centered 4:3 picture. Portrait defaults assume the picture is in the upper part.
- ControlsSettingsView is a `Section`: put it in a Form/List.
- "Edit layout": the view enters edit mode itself on `layoutDidRequestEdit`; the shell must dismiss any
  sheet covering it. Done posts `TouchControlsView.layoutDidEndEdit` (addition to the contract).
- Call `InputHub.shared.releaseAll()` on pause/background. It calls bs_release_all_keys, so only call it
  where the bridge is safe to call (main thread; engine should tolerate "not running").
- Additions: `InputHub.hold(_:source:)`, `ControllerManager.connectionDidChange`.
- Recommended: defer system edge gestures (preferredScreenEdgesDeferringSystemGestures).

## Decisions
- No separate battle layout (same keys). D-pad owns its finger until lift; Z/X/C are slide-on/slide-off.
- Cardinals 50 deg, diagonals 40 deg, 5 deg hysteresis. Controller D-pad overrides the stick.
- Escape is not mapped on keyboard (holding Esc quits Undertale); GameKey.escape exists.
- Key queue is capped at 4 pending edges per key.
- Where side bars are narrow (all iPads, iPhone SE) landscape controls overlap the picture's lower corners.

## Evidence
- `python -I parse.py App/Controls` (tree-sitter 0.7.4 grammar): all 7 files parse with no errors. Syntax only,
  no type checking.
- `python3 -I port.py`: "queue+sectors OK" (tap test, 3000-seed fuzz, sector widths 50/40),
  "layouts OK" (12 screen sizes: inside safe area, no control overlap at size 100%).
  This tests a PYTHON PORT, not the Swift code.
- No Swift toolchain: apt has no package here; download.swift.org is blocked by the proxy (403).

## Not tested
Compilation, type checking, XCTest, any device behaviour: touch, edit mode, VoiceOver, haptics,
controllers, keyboard. Size above 100% can make default controls overlap.
