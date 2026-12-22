// Console extras: PS4 borders, console-only content, music/effect volumes and typed text. See handoffs/console.md.
#ifndef BS_EXTRAS_CONSOLE_H
#define BS_EXTRAS_CONSOLE_H
#include "data_win.h"

typedef struct Runner Runner;

extern float gMusicVolume;
extern float gEffectsVolume;

void ExtrasConsole_start(Runner* runner); // before the first room
void ExtrasConsole_stop(void);

// Around every event handler. The few events on the allowlist see a PS4 while the matching extra is on; what they create or trigger does not.
bool ExtrasConsole_enterEvent(Runner* runner, int32_t codeId); // returns what leaveEvent needs
void ExtrasConsole_leaveEvent(Runner* runner, bool previous);

void ExtrasConsole_beforeStep(Runner* runner); // furnishes the Dog Shrine, hands one typed character to the game
void ExtrasConsole_afterStep(Runner* runner);
bool ExtrasConsole_wantsText(Runner* runner);
void ExtrasConsole_queueText(uint32_t codepoint);

// Border on: the game draws itself into a 1920x1080 picture. Both leave w and h alone otherwise.
bool ExtrasConsole_borderOn(void);
void ExtrasConsole_beginPostDraw(Runner* runner); // only when borderOn
void ExtrasConsole_endPostDraw(Runner* runner);
void ExtrasConsole_postDrawSize(int32_t* w, int32_t* h); // the Post Draw pass
void ExtrasConsole_windowSize(int32_t* w, int32_t* h);   // what window_get_width/height report

float ExtrasConsole_soundVolume(const DataWin* dataWin, int32_t soundIndex);
#endif
