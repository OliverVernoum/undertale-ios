#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "runner.h"

bool Look_start(Runner* runner, const char* dataWinPath, const char* outFolder); // buttons, icons and the font; false = nothing usable
bool Look_failed(void);
void Look_beforeFrame(Runner* runner);
int32_t Look_afterFrame(uint32_t framebuffer); // 0...100, 100 = all pictures are written
void Look_stop(void);
