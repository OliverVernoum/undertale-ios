# qa: ready (Linux desktop build, software GL under xvfb; NOT iOS)

No official-runner reference was available, so "OK" means: no crash or warning, and the screenshots looked right to me. It does not mean frame-exact.

## Files
- `handoffs/qa-atomic-save.patch`: `Engine/src/overlay_file_system.c`, write to `.tmp` then rename. Dry run applied cleanly at 18:48; Engine/ already contains it since 19:10 (not applied by me, identical to my copy), so do not apply twice.
- `/home/claude/qa/test_atomic_save.c`: kills a save mid-write with a file size limit. PASS with the patch, FAIL with `-DOLD` (old write path). Build line is in the file header.
- Tools in `/home/claude/qa`: `q.py` (scripted run), `mk.py` (hand-made save), `sweep.py`/`sweep2.py` (rooms), `bg.py` (any battle), `long.py`.
- `/home/claude/qa/bs/src/loop.c` has a QA-only hook (`QA_BG=frame:group` jumps into a battle, a negative group into a room). It is not in the patch; do not ship it.

## Results
| Area | Result | Evidence | Severity |
|---|---|---|---|
| Save at first SAVE point | OK: file0, file9, undertale.ini; name, LV, room 6 correct | runs/sv | - |
| Restart + Continue | OK: room_ruins1, name and stats kept, files unchanged by loading | runs/cont | - |
| **Kill during save** | **Engine bug: save files were written in place (`fopen "wb"`), so a kill truncates them.** A truncated or empty file0 loads room_of_dog. Fixed by patch | test_atomic_save.c, runs/int_trunc, int_empty | **Medium** (iOS kills background apps) |
| Missing file0 | No crash, new game (room_area1) | runs/int_nofile0, int_onlyini | - |
| Hand-made file0 | Works. Line 548 = room, 543 = plot, 13 = first item, 31+ = flags. The game itself redirects many room ids (78-80, 239+) to room_of_dog on load | mk.py | - |
| Ruins random encounter | OK: FIGHT timing bar and damage, ACT (Check, Compliment), ITEM (candy heals), MERCY/Spare, enemy turns, gold, return to overworld | runs/fight, fight2, spare2 | - |
| C menu | OK: ITEM list, STAT | runs/spare2 | - |
| Room sweep, ids 4-335 (332 rooms) | No crash, no timeout. Save-jump pass, then a direct-jump pass for the 75 redirected rooms. Only warning besides startup ones: `sprite_replace` (room 294) | sweep/, sweep2/ results.jsonl; contact sheets c1-c3.png | - |
| ASan+UBSan | 12 boss battles, 52 rooms (every 5th, 4-259), save, spare flow: no ASan errors. Two UBSan reports in every run: `runner.c:2482` qsort(NULL,0), `opword.h:35` left shift of a negative value (same two the engine agent saw) | asanbg/, asansweep/, runs/asan_* | Low, benign in practice |
| Boss battles start and render | OK: Toriel 22, Papyrus 27 (blue soul gravity seen), Mettaton quiz 48 / yellow soul 80 / EX 81 / NEO 94, Muffet 56 (purple), Undyne 58, Undying 92 (green soul + shield), Sans 95, Asgore 100/101, Asriel 255, final 256 (numbers = global.battlegroup) | bg/, bg2/, long/ | - |
| Omega Flowey (room_floweyx) | OK: intro, photographic sprites, bullets, game over sequence, using the collision-mask patch | long/floweyx | - |
| Game over then Continue | OK, back to the save | long/udying | - |

## The 9 missing functions: none needs implementing for the PC code path
| Function | Caller | Reachable with os_type=Windows | Effect of no-op | Verdict |
|---|---|---|---|---|
| sprite_prefetch | scr_preload_textures | yes, startup | none (preload hint) | leave |
| sprite_replace (65 calls) | obj_flowey_master_Create | yes | `external/*.png/.gif` are not in the game folder I had; the sprites already in data.win render correctly | leave. Assumes a full PC install has no `external/` folder either (not checked; official missing-file behaviour not verified) |
| get_string_async | obj_essaystuff_Create | **no**: only when osflavor > 2 (console). PC reads `keyboard_lastchar` | - | leave. See open item 1 |
| draw_getpixel | obj_vaporacquirer, obj_vaporized_old | no `instance_create` or room placement found for either (dev tools) | - | leave |
| buffer_async_group_option | ossafe_savedata_save/load | no: skipped when osflavor <= 2 | - | leave |
| steam_file_delete, steam_file_write_file | GAMESTART, gameshake, nothingness_event, time KeyPress_114 | no: need steam_file_exists or global.steam_int=1, both false here | - | leave |
| texture_set_interpolation(0) | obj_time_Draw_77 | yes, every frame | asks for nearest filtering, which the sheets already show | leave |
| extension_stubfunc_real | obj_mettatonex_Alarm_6 | no: os_type 14 only | - | leave |

## Likely script artefacts, not proven either way
- Empty dialogue box after jumping into rooms 8 (also 11, 189 look similar). In room 8 the writer holds the full text but was created at x=88 before the camera moved to the spawn point, so it is probably off screen. A normal door entry was not tested there.
- room_f_phrase (295) shows "undefined": a Flowey attack object entered without its creator.
- HP above max and odd HP text in boss shots come from the hand-made save.

## Not tested
- Finishing any boss fight; Photoshop Flowey's six soul phases; Asriel's SAVE phase; scripted entry into bosses (battles were forced); pacifist/genocide progression; dates, shops buying, phone calls, puzzles, endings.
- Full playthrough past the first save; normal door-to-door transitions outside the opening; save points other than room_ruins1.
- Audio, frame rate, memory growth over long play, gamepad, anything on iOS or GLES.
- Comparison with the official runner; save-file byte compatibility with a real PC save.

## Open questions for lead
1. `bs_bridge.c` has no character input (`RunnerKeyboard_onCharacter` is never called), so on iOS the Mettaton essay cannot be typed (Z/X still append z/x per the game code; untested). The essay has a timer, so it should not block progress. Accept, or add a text field later (needs a new bridge function, and the header is fixed).
