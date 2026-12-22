// Our own pixel-art borders, for a data.win that has the console border code but not its pictures (the PC one).
#ifndef BS_EXTRAS_BORDERS_H
#define BS_EXTRAS_BORDERS_H
#include "data_win.h"

typedef struct Runner Runner;

#define BORDER_PICTURE_W 480
#define BORDER_PICTURE_H 270

void ExtrasBorders_start(Runner* runner);
void ExtrasBorders_stop(void);
bool ExtrasBorders_has(Runner* runner, int32_t backgroundIndex); // has a picture, or gets one when wanted

void ExtrasBorders_want(Runner* runner, int32_t backgroundIndex); // the game is about to draw this background
void ExtrasBorders_endFrame(Runner* runner);                      // drops the pictures that were not wanted since the last call

// style: index into the list in extras_borders.c. rgba: BORDER_PICTURE_W * BORDER_PICTURE_H * 4 bytes.
void ExtrasBorders_paint(int32_t style, uint8_t* rgba);
#endif
