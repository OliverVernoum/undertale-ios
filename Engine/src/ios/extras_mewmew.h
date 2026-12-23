// The Mad Mew Mew fight, from the user's own mewmew.pck. See handoffs/mewmew.md.
#ifndef BS_EXTRAS_MEWMEW_H
#define BS_EXTRAS_MEWMEW_H
#include <stdbool.h>
#include <stdint.h>

typedef struct Runner Runner;

void ExtrasMewmew_start(Runner* runner, const char* dataWinPath, const char* savesPath); // after the runner is ready
void ExtrasMewmew_stop(Runner* runner); // before the audio system and the renderer go
bool ExtrasMewmew_practice(int32_t level); // the next frames go straight into the practice fight; false without a usable file

// Instead of Runner_step while the fight is on: true = the game stands still this frame.
bool ExtrasMewmew_step(Runner* runner);
// Instead of Runner_drawViews while the fight is on: true = the game's picture is drawn.
bool ExtrasMewmew_draw(Runner* runner, int32_t gameW, int32_t gameH);
bool ExtrasMewmew_practising(void);
int32_t ExtrasMewmew_practiceWon(void);
bool ExtrasMewmew_wantsExit(void); // practice over, or Escape held

// Called before each thing in the room is drawn, deepest first (previousDepth starts at INT32_MAX): puts the door in the wall of the Dog Shrine.
void ExtrasMewmew_drawRoom(Runner* runner, int32_t previousDepth, int32_t depth);
#endif
