#ifdef BS_EXTRAS
#include "extras_soul.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "bs_bridge.h"
#include "data_win.h"
#include "extras_visual.h"
#include "runner.h"
#include "stb_ds.h"
#include "utils.h"

static int32_t gColour; // 0xRRGGBB, 0 = the game's own, -1 = all of them in turn

void bs_set_soul_colour(int32_t colour) { gColour = colour; }

// Rows of the picture in one shade: the flashing after a hit is a darker red
typedef struct { uint8_t x, y, w, red; } Run;
static struct {
    Runner* runner;
    uint8_t* kinds; // by texture page item: 1 a red soul, 2 found not to be red
    struct { int32_t key; Run* value; }* runs;
    uint32_t count, tick;
    bool on;
} g;

void Soul_start(Runner* runner) {
    static const char* const names[] = { "spr_heart", "spr_heartsmall", "spr_heart_battle_pl", "spr_heartred_center", "spr_heart_centered", "spr_heartsmall_centered", "spr_heart_harrows",
                                         "spr_dodgeheart", "spr_dodgeheart_smaller_1px", "spr_dodgeheart_smaller_2px", "spr_dodgeheart_small", "spr_dodgeheart_long" };
    memset(&g, 0, sizeof(g));
    g.runner = runner;
    const DataWin* data = runner->dataWin;
    g.count = data->tpag.count;
    g.kinds = safeCalloc(g.count, 1);
    repeat((uint32_t) data->sprt.count, i) {
        const Sprite* sprite = &data->sprt.sprites[i];
        repeat(sizeof(names) / sizeof(*names), n) {
            if (sprite->name == nullptr || strcmp(sprite->name, names[n]) != 0) continue;
            repeat((uint32_t) sprite->textureCount, f) if (sprite->tpagIndices[f] >= 0 && (uint32_t) sprite->tpagIndices[f] < g.count) g.kinds[sprite->tpagIndices[f]] = 1;
        }
    }
}

void Soul_stop(void) {
    repeat(hmlen(g.runs), i) arrfree(g.runs[i].value);
    hmfree(g.runs);
    free(g.kinds);
    memset(&g, 0, sizeof(g));
}

void Soul_beginFrame(bool dojo) {
    g.on = dojo && gColour != 0;
    g.tick++;
}

static Run* runsOf(int32_t tpagIndex) {
    ptrdiff_t slot = hmgeti(g.runs, tpagIndex);
    if (slot >= 0) return g.runs[slot].value;
    Run* runs = nullptr;
    const TexturePageItem* tpag = &g.runner->dataWin->tpag.items[tpagIndex];
    uint8_t* pixels = 64 >= tpag->sourceWidth && 64 >= tpag->sourceHeight ? VisualExtras_readPixels(g.runner->renderer, tpag) : nullptr;
    if (pixels == nullptr) return nullptr; // perhaps next time
    bool red = true, any = false; // DELTARUNE's have a black edge
    repeat((int32_t) tpag->sourceHeight, y) {
        for (int32_t x = 0; x < tpag->sourceWidth;) {
            const uint8_t* p = pixels + ((int32_t) y * tpag->sourceWidth + x) * 4;
            int32_t from = x;
            while (x < tpag->sourceWidth && memcmp(pixels + ((int32_t) y * tpag->sourceWidth + x) * 4, p, 4) == 0) x++;
            if (p[3] < 128) continue;
            if (p[1] > 40 || p[2] > 40) red = false;
            if (p[0] > 60) any = true;
            Run run = { (uint8_t) from, (uint8_t) y, (uint8_t) (x - from), p[0] };
            arrput(runs, run);
        }
    }
    free(pixels);
    if (!red || !any) { arrfree(runs); runs = nullptr; g.kinds[tpagIndex] = 2; } // a mod's
    hmput(g.runs, tpagIndex, runs);
    return runs;
}

static uint32_t rainbow(uint32_t tick) {
    float hue = (float) (tick % 90) / 15; // 0...6
    float c[3] = { fabsf(hue - 3) - 1, 2 - fabsf(hue - 2), 2 - fabsf(hue - 4) };
    uint32_t colour = 0;
    repeat(3, i) colour = colour << 8 | (uint32_t) (255 * (c[i] < 0 ? 0 : c[i] > 1 ? 1 : c[i]));
    return colour;
}

bool Soul_draw(Renderer* r, const RendererVtable* real, int32_t tpagIndex, float x, float y, float originX, float originY, float xscale, float yscale, float angle, uint32_t blend, float alpha) {
    if (!g.on || (blend & 0xFFFFFF) != 0xFFFFFF || 0 > tpagIndex || (uint32_t) tpagIndex >= g.count || g.kinds[tpagIndex] != 1 || angle != 0) return false;
    const Run* runs = runsOf(tpagIndex);
    if (runs == nullptr) return false;
    const TexturePageItem* tpag = &g.runner->dataWin->tpag.items[tpagIndex];
    uint32_t colour = gColour < 0 ? rainbow(g.tick) : (uint32_t) gColour;
    float left = x + ((float) tpag->targetX - originX) * xscale, top = y + ((float) tpag->targetY - originY) * yscale;
    repeat(arrlen(runs), i) {
        const Run* run = &runs[i];
        uint32_t red = (colour >> 16 & 255) * run->red / 255, green = (colour >> 8 & 255) * run->red / 255, blue = (colour & 255) * run->red / 255;
        real->drawRectangle(r, left + run->x * xscale, top + run->y * yscale, left + (run->x + run->w) * xscale, top + (run->y + 1) * yscale, blue << 16 | green << 8 | red, alpha, false);
    }
    return true;
}
#endif
