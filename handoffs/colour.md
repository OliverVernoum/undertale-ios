# colour: ready (Linux-verified; never compiled with Xcode or run on iOS)

## Files
- `Engine/src/ios/extras_pack.{c,h}`: both mods. `extras.h` as agreed. `bs_bridge.c`: four one-line calls plus a stub for gExtras / bs_set_extras (**the console branch has the real one**).
- `gl_renderer.c`: one hook at the top of `GLRenderer_ensureTextureLoaded`, for border pages. `sources.txt`: one line.
- `linux-harness`: `colour` and `border` commands, `EXTRAS`, `COLOURS_AT`; `make OUT=/tmp/x SAN=1 mods` checks and fuzzes the reader on made-up files.

## Order of calls (keep when merging)
- `ExtrasPack_start(dataWin, path)` right after DataWin_parse and **before Runner_create**: the renderer sizes its tables from the data.win. Any other start function (dojo, Mew Mew) needs it too.
- `ExtrasPack_beginStep()` before Runner_step. `ExtrasPack_stop()` after the renderer is destroyed, before DataWin_free.

## For the visual branch: where the tint must check
- `drawStyled()` in extras_visual.c already asks `ExtrasPack_covers(gTpagSprite[p.tpag])`. Drop its weak stub.
- **One line is missing.** The mod's pictures have their own TPAG numbers, and gTpagSprite is filled from the original ones, so a mod picture reads as "no sprite" and would be tinted if it is greyish. In VisualExtras_start, after the loop that fills gTpagSprite:
  `for (uint32_t i = 0; i < count; i++) if (0 > gTpagSprite[i]) gTpagSprite[i] = ExtrasPack_spriteOfTpag((int32_t) i);`
- Not tried together with that branch.

## For the console branch: borders
- Nothing to change. The mod's pictures are in `bgnd.backgrounds[i].tpagIndex` before ExtrasBorders_start runs, so the procedural ones step back by themselves. `ExtrasPack_hasBorder(i)` exists but is not needed.

## For the shell
- Names beside data.win: `colour_mod.win`, `border_mod.win`. The folder may be read-only.
- The colour verdicts are cached in `$TMPDIR/colour_mod.list`, written atomically, keyed by size and mtime of both files. Missing, stale or unwritable only costs the comparison again: 0.9 s here on an idle machine, not measured on a phone. Up to 128 MB of decoded pages while it runs. Calling bs_probe_colour_mod on the final paths fills the cache before the first start.
- `bs_probe_border_mod` decodes every border page, so a file with broken pictures returns 0.

## Colour mod: which sprites
Compared as seen on black, a pixel counts as changed above a difference of 16. Taken if name, size and frame count match and:
1. the original has no colour of its own where it changes (mean max-min <= 10), and
2. a tenth of the picture or more changed, or at least 8 pixels changed and they are vivid (mean gain >= 80), and
3. it is not an attack that turns blue, orange or green (10 % of the changed pixels).

- **Different from the brief:** rule 2 has no saturation test for large changes. Asgore's arms and legs, Muffet's hair and legs, the Dogi's axes and So Sorry's face are repainted in greys; with a saturation test those monsters stayed half white. With this pair of files it lets no version change through. Another mod built on a very different Undertale version could get some redrawn sprites.
- Result with the sample: **550 of 2466 comparable sprites**, on 11 texture pages, decoded when first drawn. I looked at contact sheets of all accepted and rejected ones.
- Rejected as version changes: all spr_mainchara* walk/fall/burnt/water, undertaletitle, heartgtfo, blookhat, spidertelegram (3 pixels), doodlearm, lessdog_table, lessdogsnow, sans_r_darkhand, scaffoldingplaceholder, face_asriel8, five face_toriel*, bgpipe, fa_stemunder, fa_seq_b, f_handknife, floweyfly_burst, fakeintro2.
- **Rejected because colour is a rule of the game:** spr_sorrytail_vert and spr_sorrytail_vsolid (white to orange, So Sorry's tail attack), spr_asriel_gunbolt (white to rainbow with blue and orange). The mod leaves every other attack alone.
- The attack list is fixed, taken from the 1.08 code: sprites of objects that collide with the heart or call the damage script. Sprites that code assigns from outside may be missing from it.
- 1.08 shrinks the first frame of 12 monsters to one pixel because their moving parts are drawn over it; the mod's 1.001 still has it in full. Those frames keep the game's version, otherwise a still body shows behind the moving one.

## Border mod
- The user's file: 28 pictures on 9 pages, by name. A mod with other names: large backgrounds (>= 1900 px) are logged, nothing is drawn from it.
- A page is decoded on its own thread and cut to the part used: 8 MB each, sepia 15 MB. Dropped 30 steps after its last draw, so one is kept, two during a fade. Decoding takes about 12 ms here; until it is done nothing is drawn. The upload is on the main thread and was not timed separately.

## Evidence (outputs in /tmp/w-colour)
- Off, or without the files: byte-identical to master with a fixed random seed: opening and Flowey (12 frames), Toriel, Papyrus, Undyne, Muffet, Mettaton EX, Asgore (4 each). Also after switching off in mid-scene.
- On, looked at: Flowey's intro and 111 forced battles, two or three frames each. 0 GL errors.
- With the console branch merged in a scratch clone and both mods present: all ten borders, sepia, Dynamic ruins -> snow -> water -> hotland -> castle, no black gap in the fade.
- ASan + UBSan: both mods with border changes, stop and restart: no error; the 192 leaked bytes come from a library loaded at run time. Fuzz: 40000 damaged made-up files, 60 damaged copies of the real mod: no report.
- `clang -target arm64-apple-ios17.0 -fsyntax-only` against the hand-written stubs: the three changed files pass.
- Read-only folder as a normal user, and TMPDIR missing: same result.

## NOT tested
- Xcode, iOS, a phone's speed and memory. Other colour mods. Merged with the visual branch.
- Battles past their first turns; sprites seen only on the contact sheets: death scenes, date scenes, credits.
