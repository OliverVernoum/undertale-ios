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

// All of a face or a thing, of a tall figure the top
static bool saveIcon(DataWin* dw, Page* page, const char* name, uint32_t frame, const char* id, const char* path) {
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
    if (h * 5 <= w * 8) side = h; // a face with its chin
    if (h > side) h = side;
    int32_t size = w > h ? w : h, x0 = (size - w) / 2, y0 = (size - h) / 2;
    if (strncmp(id, "walk_", 5) == 0 || strncmp(id, "talk_", 5) == 0) { // who walks or talks in the menus is whole, and in its place among all the frames so that no step jumps
        int32_t x1 = item->targetX, y1 = item->targetY, x2 = x1 + item->sourceWidth, y2 = y1 + item->sourceHeight;
        for (uint32_t i = 0; i < s->textureCount; i++) if (s->tpagIndices[i] >= 0 && (uint32_t) s->tpagIndices[i] < dw->tpag.count) {
            const TexturePageItem* other = &dw->tpag.items[s->tpagIndices[i]];
            if (other->targetX < x1) x1 = other->targetX;
            if (other->targetY < y1) y1 = other->targetY;
            if (other->targetX + other->sourceWidth > x2) x2 = other->targetX + other->sourceWidth;
            if (other->targetY + other->sourceHeight > y2) y2 = other->targetY + other->sourceHeight;
        }
        int32_t fullW = x2 - x1, fullH = y2 - y1;
        h = bottom - top + 1;
        size = fullW > fullH ? fullW : fullH;
        x0 = (size - fullW) / 2 + item->targetX - x1 + left;
        y0 = size - fullH + item->targetY - y1 + top;
        if (0 > x0 || 0 > y0 || x0 + w > size || y0 + h > size) return false;
    }
    uint8_t* out = safeCalloc((size_t) size * size, 4);
    for (int32_t y = 0; y < h; y++) memcpy(out + ((size_t) (y0 + y) * size + x0) * 4, PIXEL(left, top + y), (size_t) w * 4);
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
        if (saveIcon(dw, &page, sprite, frame, id, path)) made++;
    }
    free(page.px);
    DataWin_free(dw);
    return made;
}
#endif
