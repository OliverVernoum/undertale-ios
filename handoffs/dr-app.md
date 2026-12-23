# dr-app: two games in one app

Status: ready to compile. **Not compiled** (no Swift here). **Untested with the real game.**

## Done
- `App/Shell/Game.swift`: the two games (accepted WAD/name, folders, save names) and `DeltaruneTree` (folder scan, checks, free space). Foundation only.
- UNDERTALE folders, keys, saves and bundle ID unchanged. DELTARUNE: `Application Support/Game-deltarune`, `Bundled/deltarune/`, `Documents/Saves DELTARUNE` (one for all chapters), `Documents/Save Backups DELTARUNE`.
- Import: whole tree, one level above allowed, symlinks and hidden files skipped, exe/dll/pdb/zip/rar/7z skipped, staging + swap, space check, progress, cancel (between files), every chapter probed before the swap.
- Screens: chooser (only if DELTARUNE is present), DELTARUNE home, "Add DELTARUNE" / "Games" on UNDERTALE's home. Extras, mods, dojo, title song, area walls and text entry are off for DELTARUNE; the game is started with extras and fun value cleared.
- `-screen chooser`, `-screen deltarune-home` (also `-screen home`).
- `bundle_files.py --deltarune Folder` (alone or with `--game`); `fill_ipa.sh` copies recursively.
- Branch rebased on main (c1eb978).

## Tested here
- `python3 tools/make_xcodeproj.py`: "103 engine files, 24 Swift files".
- `bundle_files.py --deltarune <made-up tree>`: .exe left out; `git check-ignore -v Bundled/deltarune/data.win` -> `.gitignore:6:Bundled/*`.
- `fill_ipa.sh` on a made-up IPA: `Bundled/deltarune/**` in the output, linked file stored as a file.

## NOT tested
Swift compile, `App/Controls/Tests/GameTests.swift`, any screen, import on a device, anything with real DELTARUNE files.

## Lead
1. Compile; run the UndertaleTests target (GameTests is new).
2. Screenshots: `-screen chooser`, `-screen deltarune-home`; check UNDERTALE home differs only by "Add DELTARUNE".
3. Update over an installed build and check saves are still there.
4. Outside my files: I added `Game.swift` and `GameTests.swift` to the test list in `tools/make_xcodeproj.py`. After merging with the engine branches, rerun it rather than merging `project.pbxproj` by hand.

## For the engine side / open
- The app calls `bs_start(<root data.win>, <Saves DELTARUNE>)`. Chapter switching must happen inside the bridge; `BS_FRAME_EXIT` returns to DELTARUNE's home. A new frame result or call would need wiring in `GameViewController.tick`.
- ASSUMPTION: root and every chapter `data.win` have an internal name containing "DELTARUNE" (WAD 16/17). If not, import fails and shows the name found: fix `Game.accepts`.
- No button to delete an imported DELTARUNE. The space check assumes a full copy, even when APFS would clone.
