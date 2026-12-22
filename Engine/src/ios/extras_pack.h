// Colour mod: pictures out of the user's own colour_mod.win in place of the sprites of the same name.
#ifndef BS_EXTRAS_PACK_H
#define BS_EXTRAS_PACK_H
#include <stdbool.h>
#include <stdint.h>
#include "data_win.h"

// After DataWin_parse and before the renderer is initialised: it sizes its texture tables from the data.win.
void ExtrasPack_start(DataWin* dataWin, const char* dataWinPath);
void ExtrasPack_beginStep(void); // follows gExtras.coloredSprites
void ExtrasPack_stop(void);      // after the renderer is gone, before DataWin_free

// True while this sprite is drawn with the mod's picture.
bool ExtrasPack_covers(int32_t spriteIndex);
// The sprite a mod picture belongs to, -1 if this texture page item is not one of the mod's.
int32_t ExtrasPack_spriteOfTpag(int32_t tpagIndex);
#endif
