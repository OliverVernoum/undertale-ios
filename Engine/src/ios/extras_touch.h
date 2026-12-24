// Menus by touch, in every game: a tap steers the game's own cursor to what was tapped and confirms it.
#ifndef BS_EXTRAS_TOUCH_H
#define BS_EXTRAS_TOUCH_H
#include <stdbool.h>
#include <stdint.h>

typedef struct Runner Runner;

void Touch_start(Runner* runner); // after anything else that hooks the renderer
void Touch_stop(void);            // before them, and before the renderer is destroyed
bool Touch_hurries(void);         // a tap is on its way to what it chooses
void Touch_beforeStep(void);      // presses the keys of a tap
void Touch_key(int32_t vk, bool down); // a key the player presses
void Touch_skipText(bool on);
void Touch_beginFrame(void);      // before drawing
#endif
