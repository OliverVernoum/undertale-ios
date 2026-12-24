// Pictures out of the user's own mods beside data.win: colour_mod.win replaces sprites, border_mod.win fills the empty bg_border_* backgrounds.
#ifndef BS_EXTRAS_PACK_H
#define BS_EXTRAS_PACK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "data_win.h"

// After DataWin_parse and before the renderer is initialised: it sizes its texture tables from the data.win.
void ExtrasPack_start(DataWin* dataWin, const char* dataWinPath);
void ExtrasPack_beginStep(void); // follows gExtras.coloredSprites, drops borders no longer drawn
void ExtrasPack_stop(void);      // after the renderer is gone, before DataWin_free

// True while this sprite is drawn with the mod's picture.
bool ExtrasPack_covers(int32_t spriteIndex);
// The sprite a mod picture belongs to, -1 if this texture page item is not one of the mod's.
int32_t ExtrasPack_spriteOfTpag(int32_t tpagIndex);

// True if border_mod.win gave this background its picture (its tpagIndex is set from the start).
bool ExtrasPack_hasBorder(int32_t backgroundIndex);
// For the renderer: false if the page is not a border's. Otherwise it is used now, and drawable once its texture has a width.
typedef struct GLRenderer GLRenderer;
bool ExtrasPack_borderPage(GLRenderer* gl, uint32_t pageId);

// Where a file the user may supply is: in the folder of update packs if it is there, else beside data.win. False if the path is too long.
bool ExtrasPack_path(char* path, size_t size, const char* dataWinPath, const char* name);
#endif
