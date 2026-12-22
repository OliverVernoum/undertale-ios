# iOS review (reading only: no Swift compiler, no Apple SDK, no device)

Run for this review: save-write failure test (M1) and layout geometry (M3), both on Linux. All else is by reading.

## Blockers

### B1. App/Shell/GameLibrary.swift:17: does not compile. Confidence: high (95%)
`guard let result` redeclares `var result` (line 12) in the same scope: "invalid redeclaration of 'result'".
(`if let coordinationError` on line 16 is fine: it opens a new scope.)
```swift
    guard let outcome = result else { throw ShellError("Could not read \(url.lastPathComponent).") }
    return try outcome.get()
```

## Majors

### M1. Engine/src/overlay_file_system.c, overlayWriteFileText: a failed save write destroys the old save. Confidence: high (reproduced)
`fopen(path, "wb")` truncates file0 / undertale.ini before the new bytes are written. If the phone is full, or the app
dies there, the only save is lost. The game ignores the false result. Reproduced on Linux with a file size limit: old
content lost with the current code, kept with the code below. The trigger is rare, the loss is total.
Normal suspend or swipe-kill is safe: the loop stops on the main thread at willResignActive and each write is synchronous.
Replace the function (POSIX rename; Windows would need its own replace call):
```c
static bool overlayWriteFileText(FileSystem* fs, const char* relativePath, const char* contents) {
    char* fullPath = resolveForWrite((OverlayFileSystem*) fs, relativePath);
    ensureParentDir(fullPath);
    // Temp file then rename: a full disk or a crash must not leave a truncated save.
    size_t pathLen = strlen(fullPath);
    char* tempPath = (char *)safeMalloc(pathLen + 5);
    memcpy(tempPath, fullPath, pathLen);
    memcpy(tempPath + pathLen, ".tmp", 5);
    size_t len = strlen(contents);
    FILE* f = fopen(tempPath, "wb");
    bool ok = f != nullptr;
    if (ok) {
        ok = fwrite(contents, 1, len, f) == len;
        if (fclose(f) != 0) ok = false;
        ok = ok && rename(tempPath, fullPath) == 0;
        if (!ok) remove(tempPath);
    }
    free(tempPath);
    free(fullPath);
    return ok;
}
```

### M2. App/Shell/GameViewController.swift:109 (used at 92 and 100): infinite frame at zero size. Confidence: medium
If a layout pass runs while the view is 0 wide, `insetBy(dx: 48)` returns CGRect.null, whose origin is infinite, so
`gameView.frame` and `loadingLabel.center` become infinite. Core Animation can raise CALayerInvalidGeometry.
Not certain: whether SwiftUI ever lays this controller out at zero size, and whether CA rejects infinity as it does NaN.
The M3 change fixes this too: the inset can never exceed a quarter of the width.

### M3. App/Shell/GameViewController.swift:92-109: landscape controls cover the picture. Confidence: high (computed)
Overlap at 100% size, in points, now and with the fix. Negative = clear gap.

| Screen | D-pad now | Buttons now | Picture now | D-pad / buttons fixed | Picture fixed |
|---|---|---|---|---|---|
| iPhone SE 667x375 | 35 | 17 | 500x375 | -2 / -20 | 426x320 |
| iPhone 852x393 | 0 | -14 | 496x372 | -2 / -15 | 493x370 |
| iPad mini 1133x744 | 56 | 31 | 932x699 | -6 / -31 | 808x606 |
| iPad 11 1194x834 | 85 | 60 | 1052x789 | -6 / -31 | 870x652 |
| iPad 13 1376x1032 | 108 | 83 | 1280x960 | -6 / -31 | 1052x789 |

It hides the lower corners, where the FIGHT and MERCY buttons are. Smallest fix: reserve wider sides only while the
touch controls are visible. TouchControlsView needs no change.
```swift
// viewDidLayoutSubviews, replaces the gameView.frame statement
let sideInset: CGFloat = controls.isHidden ? size + 4 : (traitCollection.userInterfaceIdiom == .pad ? 162 : 120)
gameView.frame = Self.pictureRect(safe: safe, scale: max(1, traitCollection.displayScale),
                                  integer: UserDefaults.standard.bool(forKey: AppSettings.integerScale),
                                  sideInset: sideInset)

// signature, and the landscape branch
static func pictureRect(safe: CGRect, scale: CGFloat, integer: Bool, sideInset: CGFloat = 48) -> CGRect {
    ...
        : safe.insetBy(dx: min(sideInset, safe.width / 4), dy: 0)

// subscribe(): relayout when a controller hides or shows the controls
center.publisher(for: ControllerManager.connectionDidChange)
    .sink { [weak self] _ in self?.view.setNeedsLayout() }
    .store(in: &cancellables)
```
The "..." is the unchanged body. pictureRectSelfCheck still holds. A control size above 100% or a custom layout can still
overlap. The pause button does not overlap the default controls on the screens above.

## Minors

- m1. GameViewController.swift:176: input made while paused is replayed on resume. Controller, keyboard, or a finger still
  on a control queues up to 4 edges per key, so Resume can give a ghost Z. High confidence.
  Fix: `InputHub.shared.releaseAll()` as the first line of `if shouldRun {`. Keys still held must then be pressed again.
- m2. AudioSession.swift:38: after a media services reset the audio unit is dead and Resume only restarts it, so the game
  stays silent until Quit + Play. miniaudio's stop also waits on an event from that unit, which might hang (guess).
  No one-line fix; note it as a known limit.
- m3. GameLibrary.swift:1: uses ObservableObject and @Published without importing Combine. Foundation normally makes them
  visible, so this probably builds. Fix that cannot hurt: `import Combine`.
- m4. ma_audio_ios.m:4: miniaudio includes AudioToolbox.h after stb_vorbis has defined L, C and R. AVFoundation may not
  have pulled in all of it. It probably builds. Fix that cannot hurt: `#import <AudioToolbox/AudioToolbox.h>` after line 4.
- m5. UndertaleApp.swift:47: auto-hiding the home indicator can cancel edge-swipe deferral, so a swipe up near the
  D-pad may leave the game. Medium-low confidence. If seen on a device, remove `.persistentSystemOverlays(.hidden)`.
- m6. GameLibrary.swift:83: the import warns only at 0 .ogg files. The uploaded copy has 13, while data.win names 284
  `mus_*.ogg` files, so a partial folder is reported as a success. Fix: `message = oggCount < 100` and reword the text
  to "only \(oggCount) music files were found, so music may be missing".

## Checked, no defect found

- Swift: the other files, including C enum, String and pointer interop, memberwise initialisers with private wrapped
  properties, trailing closures, actor isolation in Swift 5 mode, and every shell/controls call. No duplicate types.
- Import and restore: staged copy, then replace; saves are backed up first; existing backups are never overwritten;
  security-scoped access covers the whole copy.
- GL: stable FBO id across resize, no resize in the background, glFinish before suspend, start/stop/start uses a new FBO.
- Loop: quitting inside a step stops the link and returns before any more engine calls. The link's retain cycle is broken in
  shutdown. 30 Hz stepping is right at 30, 60 and 120 Hz callbacks.
- Audio: session is activated before start and resume; an interruption opens the pause menu.
- Layout editing from home and from the pause menu returns to the right screen.
- Engine diff: the 8 guards and the miniaudio context change are consistent. No duplicate source basenames. The ObjC class
  sits in an object file that is already referenced, so -ObjC is not needed. No .ogg name differs only by case.
