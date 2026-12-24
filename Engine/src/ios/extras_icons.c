// Small pictures for the menus out of a data.win of the player's own, without starting it.
#ifdef BS_EXTRAS
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "bs_bridge.h"
#include "data_win.h"
#include "image_decoder.h"
#include "stb_image_write.h"
#include "utils.h"

typedef struct { uint8_t* px; int32_t w, h, index; } Page;

static const Sprite* named(const DataWin* dw, const char* name) {
    for (uint32_t i = 0; i < dw->sprt.count; i++) if (dw->sprt.sprites[i].name != nullptr && strcmp(dw->sprt.sprites[i].name, name) == 0) return &dw->sprt.sprites[i];
    return nullptr;
}

// The top of a figure, as wide as it is, or all of what is not taller than wide
static bool saveIcon(DataWin* dw, Page* page, const char* name, uint32_t frame, const char* path) {
    const Sprite* s = named(dw, name);
    if (s == nullptr || frame >= s->textureCount || 0 > s->tpagIndices[frame] || (uint32_t) s->tpagIndices[frame] >= dw->tpag.count) return false;
    const TexturePageItem* item = &dw->tpag.items[s->tpagIndices[frame]];
    if (0 > item->texturePageId || (uint32_t) item->texturePageId >= dw->txtr.count) return false;
    if (page->px == nullptr || page->index != item->texturePageId) {
        const Texture* texture = &dw->txtr.textures[item->texturePageId];
        free(page->px);
        page->px = nullptr;
        // Which of the two layouts it is shows in chunks that are not read here, so the other one is tried too
        bool newer = DataWin_isVersionAtLeast(dw, 2022, 5, 0, 0);
        if (texture->blobData != nullptr) page->px = ImageDecoder_decodeToRgba(texture->blobData, texture->blobSize, newer, &page->w, &page->h);
        if (texture->blobData != nullptr && page->px == nullptr) page->px = ImageDecoder_decodeToRgba(texture->blobData, texture->blobSize, !newer, &page->w, &page->h);
        page->index = item->texturePageId;
        if (page->px == nullptr) return false;
    }
    int32_t left = item->sourceWidth, right = -1, top = item->sourceHeight, bottom = -1;
    if (item->sourceX + left > page->w || item->sourceY + top > page->h) return false;
    #define PIXEL(x, y) (page->px + ((size_t) (item->sourceY + (y)) * page->w + item->sourceX + (x)) * 4)
    for (int32_t y = 0; y < item->sourceHeight; y++) for (int32_t x = 0; x < item->sourceWidth; x++) if (PIXEL(x, y)[3] > 0) {
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
    }
    if (left > right) return false;
    int32_t w = right - left + 1, h = bottom - top + 1, side = w > 16 ? w : 16; // thin things stay whole a little longer
    if (h > side) h = side;
    int32_t size = w > h ? w : h;
    uint8_t* out = safeCalloc((size_t) size * size, 4);
    for (int32_t y = 0; y < h; y++) memcpy(out + ((size_t) ((size - h) / 2 + (int32_t) y) * size + (size - w) / 2) * 4, PIXEL(left, top + (int32_t) y), (size_t) w * 4);
    #undef PIXEL
    bool good = stbi_write_png(path, size, size, 4, out, size * 4) != 0;
    free(out);
    return good;
}

int32_t bs_make_icons(const char* list, const char* dataWinPath, const char* outFolder) {
    if (list == nullptr || bs_probe(dataWinPath, nullptr, 0) == 0) return -1;
    DataWin* dw = DataWin_parse(dataWinPath, (DataWinParserOptions) {
        .parseGen8 = true, .parseSprt = true, .parseTpag = true, .parseTxtr = true, .parseStrg = true,
        .skipLoadingPreciseMasksForNonPreciseSprites = true, .loadType = DATAWINLOADTYPE_MAP_FILE });
    if (dw == nullptr) return -1;
    Page page = { 0 };
    int32_t made = 0;
    char id[64], sprite[64], path[1200];
    uint32_t frame;
    int used;
    for (; sscanf(list, " %63[a-z0-9_] %63[A-Za-z0-9_] %u%n", id, sprite, &frame, &used) == 3; ) {
        list += used;
        snprintf(path, sizeof(path), "%s/%s.png", outFolder, id);
        if (saveIcon(dw, &page, sprite, frame, path)) made++;
    }
    free(page.px);
    DataWin_free(dw);
    return made;
}
#endif
