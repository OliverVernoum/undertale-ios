# dr-engine: chapter switching, memory, extras only for Undertale. Untested with the real DELTARUNE.
API: section v4 of bs_bridge.h. Finished by the lead after the agent was stopped.

Tested on Linux (Engine/linux-harness, commands at the top of main.c):
- `harness change folder/ scratch/ 20`: 100 switches between copies of the game, one of them not Undertale; same saves, keys released, 427 MB resident from round 1 to 19; 13 bad requests refused with a message. Same with ASan/UBSan (3 rounds): no errors, only leaks inside Mesa's loader and the test itself.
- `builtins`: video closed by a change of game and by a stop, also under ASan/UBSan.
- 11 frames over 5 rooms: not mapped, mapped, BUDGET=20000000 (9 pages unloaded) and WARN: pixel-identical. Undertale, old and new build: identical. Undertale never unloads.

The app (GameViewController) turns on mapped loading and a budget of 1/8 of the phone's memory for DELTARUNE only, passes memory warnings on, and shows bs_last_error.
Not tested: any of it on a device; how large DELTARUNE's pages are; loading time of a chapter.
