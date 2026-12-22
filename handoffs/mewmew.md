# mewmew: ready (Linux only; never compiled with Xcode or run on iOS)

## Files
- `Engine/src/ios/extras_mewmew.c`: the fight, practice, the door, the record. `extras_mewmew_waves.h`: bullet positions. `extras_mewmew_pck.{c,h}`: pack reader.
- Hooks: `bs_bridge.c` (start, stop, step, draw, bs_mewmew_start), `runner.c` Runner_draw (3 lines, for the door), two lines in `sources.txt`.
- `Engine/linux-harness/mewmew.c`: bot, story run, pose sheet, fuzzer. `make OUT=/tmp/x /tmp/x/mewmew [SAN=1]`, usage at the top.

## Data folder (only read, may be in the app bundle)
- `mewmew.pck`: MMMP.exe or a bare pack, beside data.win. A pack cut out of the .exe by hand does not work: its offsets count from the start of the .exe.
- `mewmew_skin.png`: optional. Her standing pose at half size: 97x92, or 485x92 with the five tail pictures side by side. Anything else counts as no picture.
  **To ship: /tmp/w-mewmew/mewmew_skin.png (485x92).** Made from the user's picture: grid 7.14 px, median per cell, 14 colours, aligned at (-2,-3).
  Frame 1 is his picture. In frames 2-5 the tail is Color 1's, with his bow moved along; the rest is his.
- Written: only `extras_mewmew.ini` in savesPath (temporary file, then rename).

## Controls (app text may want this)
The port has two sets of keys, WASD = blue half, IJKL = red half. We have one set of arrows, so: arrows = both halves, hold Z = only blue, X = only red, C = red goes the opposite way. Shown on screen up to the first coloured wave.
WASD/IJKL sent through bs_key also work: a controller's right stick could send I J K L (73 74 75 76). C skips the intro and the ending talk.

## Fight
- From the scripts: difficulty Medium (index 1), all 14 waves, 3 staff attacks, texts, faces, timings (two 1/60 s frames per step), the two endings.
- **The port has no FIGHT/ACT/ITEM/MERCY menu**: the player strikes by himself after each attack and chooses Attack or Spare at the end. So AT and items are never used, and a kill gives no EXP or gold.
- The last three attacks (lines 53, 56, 59) come only if she has not hit you once, as in the port.
- Damage: 5 of 20 HP in the port. The same at LV 1 without armour; otherwise the game's own formula (scr_damagestandard with 7), so HP and DF count.

## Story
- Room room_dogshrine, consoleContent on, file present, plot >= 199 (set by the event after Mettaton EX). Door: lower wall, left corner; stand in the corner, look down, press Z. The back wall is hidden or out of reach once the shrine fills up.
- Won or spared: HP written back, door stays as an empty frame. Lost: scr_gameoverb.
- The record holds the playtime of the result. If the loaded game's playtime is earlier (older save, reset, true reset) it is deleted and the fight is back.

## Other deviations
- Text uses data.win's fonts (fnt_plain, fnt_main, fnt_curs) instead of the pack's font files: no font reader for an untrusted file.
- OUTRO_2, which the port skips through a counting slip, is shown. The doll always wears Color 1's dress. Low HP on entry does not count as "hit once".
- DETAILED: headless, staff and doll poses are Color 1 recoloured, so apron, armbands and bow are missing there.
- Practice death shows the port's game over; Escape held 20 steps leaves the fight.

## Merging
The volume of these sounds is set in applyVolumes from gMusicVolume/gEffectsVolume every step, because the engine cannot tell an encoded sound's kind. `extras_missing.c` is left alone.

## Evidence
- Bot with the keys above only: complete fights without a single hit, several seeds, so every wave can be passed with this control scheme. Every wave and staff attack played more than twice.
- Endings: spare, kill, practice death, Escape. Story: door locked at plot 198, open at 199, reached on foot with the shrine at levels 0, 7, 14, 15; fight; HP back, gold/EXP/position unchanged, can walk; scr_save afterwards writes a file with the same layout, only the expected values changed; death goes to room_gameover and then back to the save.
- Looks: every face and pose of WHITE, COLOUR_1, DETAILED checked by eye. Border around the fight: fine at 1280x720.
- Sound (PulseAudio null sink): silent while suspended, music goes on after resume and follows the new volume.
- ASan + UBSan: whole fight, story with death, 3000 damaged packs, 300 lying .exe trailers, 3000 damaged pictures: no report. Another Godot 3 pack, data.win and a text file are refused.
- Game folder set to read-only and unchanged afterwards. 0 GL errors.

## NOT tested
- iOS: compile, GL driver, touch feel of Z/X/C + arrows, whether people find the difficulty fair. The bot is not a person.
- The original program was never run: compared with its scripts and scene positions only.
- The shrine reached through real play (the test sets plot and jumps to the room), and a real reset through the game's menu (tested by shifting the recorded time).
