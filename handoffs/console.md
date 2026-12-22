# console: ready

## Border pictures
- His data.win names 52 `bg_border_*` backgrounds but holds no picture for any of them (null texture pointers, no unreferenced TPAG item, no such page). The code is there, the art is not.
- Order: data.win's own picture, then a border pack (to be merged), then our own from `extras_borders.c`.
- **Merge point for the pack: `ExtrasBorders_want()`**, plus `ExtrasBorders_has()`, which decides whether a border counts as on. `want` runs for every background whose size the game asks for, so also for the 18 sepia overlays, which we do not draw. A pack may also set `bgnd.backgrounds[i].tpagIndex` itself: ours then steps back, and only ever frees what it made.
- Ours: nine 480x270 patterns drawn in code (one pixel = one pixel of the game's art, nearest scaling), no characters, not modelled on the PS4 art. Made when first drawn, freed the first frame they are not: 0.5 MB each, at most two during a fade. Sepia has no idle animation in ours.
- `bg_border_water2_1080` is never asked for: border 6 and Dynamic draw water1. The pack not having it does not matter.

## Files
- `Engine/src/ios/extras_console.{c,h}`: everything below. `Engine/src/ios/extras.h`: the shared declaration.
- `Engine/src/ios/extras_borders.{c,h}`: our border pictures and when they are made. `gl_renderer`: GLRenderer_createPicture/deletePicture. `vm_builtins.c`: one call in background_get_width and background_get_height.
- `bs_bridge.c`: `gExtras`, bs_set_extras, bs_text, bs_wants_text, the two volumes, border hooks around the draw, Z/X/C key-downs ignored while text is wanted.
- `runner.c`: hook around each event handler, size of the Post Draw pass, qsort guard. `opword.h`: shift on the unsigned value.
- `gl_renderer.c`: `sprite_create_from_surface` left its surface bound. Harmless on PC, but the lab camera room (room_fire_lab1) was black with a border.
- `ma_audio_system.{c,h}`: user volumes, new device on resume. `sources.txt`: one line.
- `linux-harness`: `--wrap=Runner_step` and environment options (EXTRAS, POKE, PEEK, TEXT, VOLUMES, WHILE_SUSPENDED), described at the top of main.c.

## How it works
A short list of events, found by name, sees os_type 14 and global.osflavor 4 while it runs, if the matching extra is on. Scripts it calls see the same; events it triggers do not. Everything else stays PC: saves, buttons, controls, config.ini.

## Borders
| BSBorder | Game id | Name in the game | Background |
|---|---|---|---|
| SIMPLE 1 | 1 | Simple | bg_border_line_1080 |
| SEPIA 2 | 2 | Sepia | bg_border_sepia_1080 + 18 overlays |
| DYNAMIC 3 | 3 | Dynamic | by room: ruins, tundra, water1, fire, castle, truelab, or black |
| TRUELAB 4 | 9 | True Lab | bg_border_truelab_1080 |
| CASTLE 5 | 8 | Castle | bg_border_castle_1080 |
| FIRE 6 | 7 | Hotland | bg_border_fire_1080 |
| WATER 7 | 6 | Waterfall | bg_border_water1_1080 |
| TUNDRA 8 | 5 | Snowdin | bg_border_tundra_1080 |
| RUINS 9 | 4 | Ruins | bg_border_ruins_1080 |
| RAD 10 | 10 | Beauty | bg_border_rad_1080 |

- 1920x1080 logic, game at 2x in the middle, fitted into any size (nearest filter).
- global.screen_border_id is swapped only during Post Draw, so the settings menu never saves our choice. The in-game BORDER entry stays hidden: it comes with the console button menu.
- global.screen_border_active is set to 1 once obj_time has started, also with the border off (nothing on PC reads it except to turn itself off), so switching in mid-game follows the scene.

## Console content
Every osflavor/os_type gate in dis.txt:
| Code | Verdict | Why |
|---|---|---|
| obj_kitchenchecker Create, Alarm_2 | enabled | door in the sink. Also sets flag 82 if the date is over (flag 88 >= 4), as the PS4 date does; otherwise such PC saves are locked out |
| obj_dogshrine Create | enabled | **the PC room_dogshrine is empty**: the object is in the file but was never placed. We create it on entry; it positions itself |
| obj_papdate Create | enabled | sets flag 82 |
| obj_npc_room Create (room 113) | enabled | shrine donation box in the dump, genocide route only |
| obj_smallfrog Alarm_0, obj_readable_room1 Alarm_0 | enabled | the Borders frog, the two frogs in the crack. The frog mentions borders in "Settings" |
| obj_mettatonex Alarm_6 | enabled | "on-screen keyboard" line before the essay |
| obj_time Draw_76, Draw_77, and the scripts they call | border only | see above |
| obj_time Create, Step_1, Step_2, Draw_75; control_update; ossafe_*; obj_intromenu Create | leave | saves, controls, pause and quit must stay PC |
| obj_settingsmenu | leave | gamepad button setup |
| scr_getbuttonsprite, scr_replace_buttons_pc, scr_namingscreen, obj_titleimage, obj_pressZ, obj_controlspear, obj_papdate Step, obj_piano, obj_paino, obj_heart*, KeyPress_27 | leave | button prompts and input |
| obj_essaystuff | leave | console path needs the system text dialog; we use the PC path |
| scr_torcall, obj_credits_short, scr_loadcredits, version text | leave | other wording or credits, no content |
| obj_asgore_lastcutscene, obj_flowey_master, obj_vsflowey_heartdefeated, obj_gameshake, obj_truechara, obj_nothingness_event | leave | game_end, window and exe tricks |
| obj_labcamera, obj_cogsmall, obj_rainbowbolt_realgen, obj_sansb, obj_fakeborderdraw, obj_vaporacquirer | leave | speed or drawing workarounds (fakeborderdraw: without a screen copy) |
| trophies | ignored | trophy_unlock is empty in this file |

## Sound: which volume
- Music: files next to data.win (not embedded in AUDO), and audio_create_stream.
- Effects: everything embedded (so also mus_sfx_*, the piano notes, mus_f_laugh), plus external `snd_*` (not snd_mushroomdance, a song), external `mus_sfx_*`, names with `laugh`, and churchbell, cymbal, doorclose, dooropen, harpnoise, intronoise, mett_applause, mett_cheer, rimshot, smallshock, snowwalk, sticksnap, whoopee.
- Background noise (rain, wind, crickets) counts as music.
- Multiplied in after the game's own gain, so fades and audio_sound_get_gain are untouched.

## For the shell
- Text: ASCII 32-126 and 8. Turn smart quotes and autocorrect off. Queued, one character per step. X and Z can be typed although the prompt says no.
- Media services reset: suspend, activate the session, then bs_audio_resume, which is what the shell already does. If the device does not start it is remade and sounds go on where they were. If iOS reports a successful start on a dead device, we cannot tell: restart the engine then.

## Evidence (Linux harness, outputs in /tmp/w-console, nothing from the game is in the repo)
- **Everything off = master:** with a fixed clock, 78 of 78 frames (2000-frame opening, 1179x900) and 59 of 59 (Papyrus's house, 2556x1179) are byte-identical, saves too. Without the fixed clock master does not even match itself.
- **Real pictures** (the borders mod's data.win run directly, read-only), looked at: the game sits exactly in the opening of all ten, the sepia flowers turn when idle and line up with the background, Dynamic fades ruins -> snow -> water -> hotland -> castle, a battle and GAME OVER keep the border, output sizes 960x540, 1334x750, 2556x1179, 1179x2556, 2732x2048.
- **Our pictures** with his own data.win: same list except sepia idle and the extra sizes. 0.3-2 ms to draw on this machine. Contact sheet: /tmp/w-console/show/own-borders.png.
- Earlier, with placeholder pictures: Sans and Omega Flowey keep the border, Asgore (100) and Asriel (255) turn it off; switching borders in mid-game and off again leaves later frames and saves identical.
- **Dog Shrine:** hand-made save, walked in through the sink, gave 2G, walked out, saved at the castle elevator. Reloaded with consoleContent off: right room, frames identical to master's build on the same save, and the sink is a dead end. On again: fairy lights. Flag 294 set to 15: all decorations. Sink also opens for a save with the date done and flag 82 = 0.
- Both frog texts differ on/off as expected; the box in the dump appears only with it on.
- **Essay:** reached by playing Mettaton EX's turn. A 35-character burst with 5 backspaces and x X z Z c C arrived exactly, while Z was pressed every 20 frames; Mettaton answered "legs"; the fight went on. bs_wants_text true only during typing.
- **Volumes** (RMS, null sink, intro): both on 3350, music off 0-617 (text blips), effects off 3320, both off 0, music 0.25 while playing 863. Kept over stop/start.
- **Dead device:** sound server killed and restarted during a suspend: device remade, music went on, master volume 0.5 still applied (1683 before, 1675 after).
- ASan + UBSan over the shrine run, the essay with border changes, and lab camera + Asgore: no reports; the two old UBSan ones are gone. `probe` passes.
- clang -fsyntax-only for arm64-apple-ios17.0 against hand-written stubs: all changed files pass.

## NOT tested
- Xcode, iOS, a real media services reset, a real on-screen or hardware keyboard.
- Loading hitch and memory of the pack's full-size pictures on a phone; ours on a phone.
- Borders in the cutscenes that switch them (flowey_wilt, asrielappear, barrier rooms, Napstablook, the ending): only read in the code. Forced battle jumps skip the code that turns the border back on, so that was not seen either.
- Shrine donations past level 1 by playing, its music (those .ogg files were not in the test folder), talking to the box in the dump, the PS4 date itself, the Japanese essay.
- A volume change during a game fade (same formula, not measured).
