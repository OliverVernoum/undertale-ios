# visual: ready (Linux harness only; never compiled with Xcode or run on iOS)

## Files
- `Engine/src/ios/extras_visual.c/.h`: everything. `extras.h`: the agreed shared lines. `sources.txt`: one line added (add the .c to the Xcode project too).
- `bs_bridge.c`: gExtras + bs_set_extras (keep one copy at the merge), VisualExtras_start / _stop / _beginFrame, and dojoFinished / dojoWaiting at the end of bs_step_and_draw.
- `runner.c`, all inside `#ifdef BS_EXTRAS`: begin/endInstance in Runner_drawInstance, drawBackdrop in Runner_draw after the room backgrounds.
- `linux-harness/main.c`: `EXTRAS=title,colours,backdrops,damage`, `DOJO=index:level`, modes `dojo` and `titles saves/`.
- gl_renderer.c and vm_builtins.c are untouched: the renderer's vtable is copied at start and only drawSprite / drawSpritePart are replaced (restored at stop, before destroy).

## For the merge with "colour"
- `ExtrasPack_covers(spriteIndex)` has a weak stub returning false, marked MERGE NOTE: drop it when extras_pack.c is in. A covered sprite gets no tint; wear is still drawn on it.
- `drawStyled` is the single place where an enemy sprite gets its look. For a tinted or worn sprite it calls the renderer's own drawSpritePartColor with the same tpag index, so a replacement made inside the renderer (by tpag) is picked up. A replacement made by swapping vtable entries must cover drawSpritePartColor too, or worn sprites fall back to the white original. Not tested together.
- `clearSurround`: Papyrus, Gyftrot, Endogeny and Snowdrake's Mother are painted on opaque black rectangles, which show in front of a backdrop. It flood-fills that black to see-through on the loaded texture page, once per picture, only while a backdrop is on. It skips covered sprites: if the replacement pictures have a black rectangle too, it will show.

## How it works
- Tint: table PALETTES, object name prefix + optional sprite name part -> two colours, top to bottom. Bubbles, blasts and shots drawn by enemies are excluded; pictures with more than 5 % saturated pixels are left alone (read back once per picture). Multiplied with the game's own colour and alpha. Dust uses the colour the sprite last had. Asgore, Sans and Asriel are tinted too; the Lost Souls are not.
- Backdrops: area from the NAME of global.currentroom. Painted before everything, 240 px high, fading to black above the box. The green grid (spr_battlebg) is hidden while one is on. Untouched: Asriel, Sans, Asgore, Lost Souls, first Undyne fight (own moving grid), and every fight outside room_battle (Flowey, Omega Flowey).
- New Home has no ordinary battles, so its backdrop is practically never seen in the game.
- Wear: global.monsterhp / monstermaxhp per slot, for the monster and its mypart1...4. Two stages, 66 % and 33 %: cuts, chips, greyer, and a 1 px shiver at the second. Skipped (NO_WEAR): Napstablook, Mad Dummy, all Mettatons, Monster Kid, Lost Souls, amalgamates, So Sorry, bombs, Undying, Sans, Asriel.
- Titles: tiles and backgrounds of room_ruins1, room_tundra_town, room_water_waterfall3, room_fire_prelab, room_fire_precore, room_lastruins_corridor, room_truelab_hall1. The logo is added onto the scene; the prompt and the sound are the game's.
- Unlocks: room of file0 / file9 (line 548) and undertale.ini General/Room, plus Won, F7 and EndF. These use 1.08's room NUMBERS, the one exception to "by name": the function has no data.win. Being in the True Lab without ever saving there does not count. `extras_titles.ini` is written by temp file + rename; a damaged one is ignored.
- Dojo: boots, runs the game's SCR_GAMESTART, sets name, LV, EXP, HP, AT, DF, area kit and items, goes to room_battle. Frames before the battle return SKIP_PRESENT. EXIT as soon as the battle queues any other room.

## Dojo: 66 entries
Left out, and why: Glad Dummy (only lets you go), Snowdrake's Mother (her attacks miss on purpose and FIGHT did nothing in 9000 frames, only her ACT ends it), Undyne at her house (scripted, part of the date), Mettaton news/bombs 57 and 69-75, Monster Kid 91, Asgore intro 100, Lost Souls 87-90, final Asriel 256 (story context), 1 / 3 / 19 / 21 (test or scripted copies), repeated line-ups. Mad Mew Mew: handled elsewhere.

## Evidence (scratch in /tmp/w-visual)
- All off against a build of master, clocks faked so that runs repeat (`cmp.sh`): 145 frames over 3000 steps from a Ruins save (title, walking, Whimsun and Froggit battles, game over, continue) and 100 frames of a new game: 0 differ, and the save files are equal.
- Every listed battle was started and played by a script that mashes Z (`fight.sh`, LV 20, 6000 steps). All ended by themselves except Papyrus, Mad Dummy, Undyne, Muffet and the two Mettatons, which were still going; those ended in a defeat at LV 1, the quiz at LV 15 after an answer to its last question, which has no time limit. 11 others were also run at LV 1 and ended. Flee (Froggit) and spare (one of Whimsun / Dummy) end the battle too. These runs used builds from during the work; later changes touched only tint, wear and the entry list.
- Unlock mask from hand-made saves in 10 rooms, after a reset, with the saves gone, with a damaged marker and an empty file0: as expected.
- ASan/UBSan: battle with 3 enemies twice in one process, Papyrus, shuffled title: only the two known UBSan reports and the known 96 byte leak. Before the last tint edit and list cuts.
- 0 GL errors in every run. `clang -target arm64-apple-ios17.0 -fsyntax-only` with the engine agent's stubs passes for the three C files.
- Frame cost was not measured properly: the machine was shared and draws in software (29 ms against 36 ms average with everything on, very noisy). A backdrop is at most a few hundred flat quads.
- Looked at by eye: the first menu frame of every battle, all titles, wear on Froggit, Loox, Vegetoid, Pyrope.

## NOT tested
- iOS, Apple's GL driver, real device speed; the read-back stalls the GPU once per new enemy picture.
- Spare and flee in the other battles; ACT routes; dojo levels in between.
- True Lab and boss wear beyond the frames looked at; Japanese.
- The backdrop during Muffet's giant spider attack: the game paints black strips beside the box, and they are visible.
- Toggling extras in the middle of a battle.
