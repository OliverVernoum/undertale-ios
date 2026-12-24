// The colour of the player's red soul in the battle dojos. The souls that change the rules (blue, green, purple, yellow) stay as they are.
#ifndef BS_EXTRAS_SOUL_H
#define BS_EXTRAS_SOUL_H
#include <stdbool.h>
#include "renderer.h"

typedef struct Runner Runner;

void Soul_start(Runner* runner);
void Soul_stop(void);
void Soul_beginFrame(bool dojo);
// Draws the sprite if it is that soul. False: draw it the normal way.
bool Soul_draw(Renderer* r, const RendererVtable* real, int32_t tpag, float x, float y, float originX, float originY, float xscale, float yscale, float angle, uint32_t blend, float alpha);
#endif
