// Visual extras and Battle Dojo: engine hooks. With every extra off none of them draws or changes anything.
#ifndef BS_EXTRAS_VISUAL_H
#define BS_EXTRAS_VISUAL_H
#include "runner.h"

void VisualExtras_start(Runner* runner, const char* dataWinPath, const char* savesPath); // after Runner_create, before the first room
void VisualExtras_stop(void);
void VisualExtras_beginFrame(Runner* runner);  // once per step, after Runner_step
void VisualExtras_drawBackdrop(Runner* runner); // before everything else in Runner_draw
void VisualExtras_beginInstance(Runner* runner, Instance* inst);
void VisualExtras_endInstance(Runner* runner);
bool VisualExtras_dojoFinished(Runner* runner); // end of a step, before the pending room change is handled
bool VisualExtras_dojoRuns(void);
int32_t VisualExtras_dojoWon(void);
bool VisualExtras_dojoWaiting(void);           // the battle has not been reached yet: do not show the frame
// The part of a texture page that belongs to a picture, RGBA, to be freed; null if it cannot be read. For any game.
uint8_t* VisualExtras_readPixels(Renderer* renderer, const TexturePageItem* tpag);
#endif
