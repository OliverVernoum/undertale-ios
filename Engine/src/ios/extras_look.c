// The app's look from the player's own Undertale: buttons cut from its battle buttons, walls and backgrounds from its rooms, its dialogue font.
// The same pictures as tools/game_art.py and tools/game_fonts.py make on a computer; change both together.
#ifdef BS_EXTRAS
#include "extras_look.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <GLES3/gl3.h>

#include "bs_bridge.h"
#include "image_decoder.h"
#include "log.h"
#include "stb_ds.h"
#include "stb_image_write.h"
#include "utils.h"

typedef struct { uint8_t r, g, b, a; } Color;
typedef struct { int32_t w, h; Color* px; } Picture;
typedef struct { int32_t w, h; uint8_t* on; } Mask;

static const Color BLACK = { 0, 0, 0, 255 }, WHITE = { 255, 255, 255, 255 };

enum { SETTLE_FRAMES = 80, SHOT_AFTER = 5, FIRST_FRAME = 60, SHOT_W = 640, SHOT_H = 480, ROOM_W = SHOT_W / 2, ROOM_H = SHOT_H / 2 };

// ===[ Pictures ]===

static Picture blank(int32_t w, int32_t h) { return (Picture) { w, h, safeCalloc((size_t) w * h, sizeof(Color)) }; }
static Mask noMask(int32_t w, int32_t h) { return (Mask) { w, h, safeCalloc((size_t) w * h, 1) }; }
static Color* at(const Picture* p, int32_t x, int32_t y) { return &p->px[y * p->w + x]; }

static void fillRect(Picture* p, int32_t x0, int32_t y0, int32_t x1, int32_t y1, Color c) {
    for (int32_t y = y0; y < y1; y++) for (int32_t x = x0; x < x1; x++) *at(p, x, y) = c;
}

static void stamp(Picture* p, Mask m, int32_t x, int32_t y, Color c) {
    for (int32_t j = 0; j < m.h; j++) for (int32_t i = 0; i < m.w; i++) {
        if (m.on[j * m.w + i] && x + i >= 0 && x + i < p->w && y + j >= 0 && y + j < p->h) *at(p, x + i, y + j) = c;
    }
}

static void middle(Picture* p, Mask m, int32_t x, int32_t y, Color c) {
    stamp(p, m, (int32_t) lrint(x - m.w / 2.0), (int32_t) lrint(y - m.h / 2.0), c);
}

static void lay(Picture* p, const Picture* top, int32_t x, int32_t y) {
    for (int32_t j = 0; j < top->h; j++) for (int32_t i = 0; i < top->w; i++) {
        if (at(top, i, j)->a != 0 && x + i >= 0 && x + i < p->w && y + j >= 0 && y + j < p->h) *at(p, x + i, y + j) = *at(top, i, j);
    }
}

static Mask drawn(const char* rows) { // rows of # and . with spaces between
    int32_t w = (int32_t) strcspn(rows, " "), h = ((int32_t) strlen(rows) + 1) / (w + 1);
    Mask m = noMask(w, h);
    repeat(w * h, i) m.on[i] = rows[i / w * (w + 1) + i % w] == '#';
    return m;
}

static Mask twice(Mask m) {
    Mask out = noMask(m.w * 2, m.h * 2);
    repeat(out.w * out.h, i) out.on[i] = m.on[i / out.w / 2 * m.w + i % out.w / 2];
    free(m.on);
    return out;
}

static Mask cutMask(const Picture* p, int32_t x0, int32_t y0, int32_t x1, int32_t y1) { // the part that is not black, cut to its shape
    int32_t left = x1, right = x0 - 1, top = y1, bottom = y0 - 1;
    #define LIT(x, y) (at(p, x, y)->a > 0 && (at(p, x, y)->r > 60 || at(p, x, y)->g > 60 || at(p, x, y)->b > 60))
    for (int32_t y = y0; y < y1; y++) for (int32_t x = x0; x < x1; x++) if (LIT(x, y)) {
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
    }
    if (left > right) return noMask(1, 1);
    Mask m = noMask(right - left + 1, bottom - top + 1);
    repeat(m.w * m.h, i) m.on[i] = LIT(left + (int32_t) i % m.w, top + (int32_t) i / m.w);
    #undef LIT
    return m;
}

// ===[ Out of the game ]===

static struct {
    char* folder;
    char* dataWinPath;
    int32_t frame, shot;
    bool failed;
    uint8_t* page; // the last decoded texture page
    int32_t pageIndex, pageW, pageH;
} g;

static bool loadPage(DataWin* dw, int32_t index) {
    if (g.page != nullptr && g.pageIndex == index) return true;
    if (0 > index || (uint32_t) index >= dw->txtr.count) return false;
    const Texture* texture = &dw->txtr.textures[index];
    FILE* file = fopen(g.dataWinPath, "rb"); // the engine may have let go of its copy
    if (file == nullptr) return false;
    uint8_t* blob = texture->blobSize > 0 ? malloc(texture->blobSize) : nullptr;
    bool read = blob != nullptr && fseek(file, (long) texture->blobOffset, SEEK_SET) == 0 && fread(blob, texture->blobSize, 1, file) == 1;
    fclose(file);
    free(g.page);
    g.page = read ? ImageDecoder_decodeToRgba(blob, texture->blobSize, false, &g.pageW, &g.pageH) : nullptr;
    g.pageIndex = index;
    free(blob);
    return g.page != nullptr;
}

static const Color* pagePixel(int32_t x, int32_t y) {
    static const Color none;
    return x >= 0 && y >= 0 && x < g.pageW && y < g.pageH ? (const Color*) g.page + (size_t) y * g.pageW + x : &none;
}

static Picture sprite(DataWin* dw, const char* name, uint32_t frame, int32_t w, int32_t h) { // w x h is the size we know it to have
    Picture out = blank(w, h);
    repeat(dw->sprt.count, i) {
        const Sprite* s = &dw->sprt.sprites[i];
        if (s->name == nullptr || strcmp(s->name, name) != 0) continue;
        if (frame >= s->textureCount || 0 > s->tpagIndices[frame]) break;
        const TexturePageItem* item = &dw->tpag.items[s->tpagIndices[frame]];
        if (item->boundingWidth != w || item->boundingHeight != h || !loadPage(dw, item->texturePageId)) break;
        repeat((int32_t) (item->sourceHeight), y) repeat((int32_t) (item->sourceWidth), x) {
            int32_t tx = item->targetX + (int32_t) x, ty = item->targetY + (int32_t) y;
            if (tx < w && ty < h) *at(&out, tx, ty) = *pagePixel(item->sourceX + (int32_t) x, item->sourceY + (int32_t) y);
        }
        return out;
    }
    logWarn("Look: no usable %s[%u]\n", name, frame);
    g.failed = true;
    return out;
}

static void savePicture(const char* name, int32_t area, const Picture* p, bool opaque) {
    char path[1200], suffix[16] = "";
    if (area > 0) snprintf(suffix, sizeof(suffix), "_area%d", area);
    snprintf(path, sizeof(path), "%s/game_%s%s.png", g.folder, name, suffix);
    uint8_t* rgb = nullptr;
    if (opaque) {
        rgb = safeMalloc((size_t) p->w * p->h * 3);
        repeat((int32_t) (p->w * p->h), i) memcpy(rgb + i * 3, &p->px[i], 3);
    }
    if (!stbi_write_png(path, p->w, p->h, opaque ? 3 : 4, opaque ? (void*) rgb : p->px, p->w * (opaque ? 3 : 4))) g.failed = true;
    free(rgb);
}

// ===[ Buttons ]===

typedef struct { Color line, fill, heart; const char* room; int32_t box[4]; } Area;
// As in tools/game_art.py: line, fill and heart colours, a room, and the part of its 320x240 picture that shows only wall
static const Area AREAS[] = {
    { { 150, 92, 156, 255 }, { 16, 6, 20, 165 }, { 176, 34, 62, 255 }, "room_ruins6", { 20, 20, 100, 60 } },
    { { 104, 130, 178, 255 }, { 6, 10, 24, 165 }, { 186, 40, 66, 255 }, "room_tundra3", { 0, 0, 140, 80 } },
    { { 88, 98, 190, 255 }, { 4, 5, 26, 165 }, { 172, 36, 70, 255 }, "room_water_savepoint1", { 108, 24, 226, 64 } },
    { { 188, 84, 46, 255 }, { 20, 4, 4, 165 }, { 214, 46, 34, 255 }, "room_fire6", { 144, 158, 316, 196 } },
    { { 58, 132, 206, 255 }, { 2, 8, 30, 165 }, { 196, 40, 74, 255 }, "room_fire_core1", { 80, 88, 240, 160 } },
    { { 146, 146, 150, 255 }, { 12, 12, 14, 165 }, { 190, 40, 48, 255 }, "room_castle_elevatorout", { 4, 62, 114, 136 } },
    { { 74, 136, 124, 255 }, { 2, 12, 12, 165 }, { 160, 36, 52, 255 }, "room_truelab_hub", { 100, 82, 230, 150 } },
};
enum { AREA_COUNT = sizeof(AREAS) / sizeof(*AREAS) };
static const struct { const char* name; const char* room; } SCENES[] = {
    { "cave", "room_area1" }, { "snow", "room_tundra_town" }, { "marsh", "room_water_statue" }, { "forge", "room_fire_coreview2" }, { "ruins", "room_ruins1" },
};
enum { SCENE_COUNT = sizeof(SCENES) / sizeof(*SCENES), SHOT_COUNT = AREA_COUNT + SCENE_COUNT };

static void saveTinted(const char* name, const Picture* p) {
    repeat(AREA_COUNT, n) {
        Picture out = blank(p->w, p->h);
        repeat((int32_t) (p->w * p->h), i) {
            Color c = p->px[i];
            if (c.a == 0) { out.px[i] = c; continue; }
            bool red = c.r > 200 && c.g < 40, dark = c.r < 40 && c.g < 40 && c.b < 40;
            out.px[i] = red ? AREAS[n].heart : dark ? AREAS[n].fill : AREAS[n].line;
        }
        savePicture(name, (int32_t) n + 1, &out, false);
        free(out.px);
    }
}

// A round shape with eight chunky sides in steps of 2 pixels, and its inside: one step in, corners too
static void lowCircle(Picture* p, Color line) {
    int32_t size = p->w, n = size / 2;
    bool whole[64][64] = { 0 }; // one empty cell around it
    repeat(n, y) repeat(n, x) whole[y + 1][x + 1] = fabs((double) x + 0.5 - n / 2.0) + fabs((double) y + 0.5 - n / 2.0) < n * 0.72;
    repeat(n, y) repeat(n, x) {
        if (!whole[y + 1][x + 1]) continue;
        bool inside = true;
        for (int32_t dy = 0; dy < 3; dy++) for (int32_t dx = 0; dx < 3; dx++) inside = inside && whole[y + dy][x + dx];
        fillRect(p, (int32_t) x * 2, (int32_t) y * 2, (int32_t) x * 2 + 2, (int32_t) y * 2 + 2, inside ? BLACK : line);
    }
}

static void saveButton(const char* name, const Mask* icon, Mask letter, Color colour, Color chosen, const Picture* heart) {
    enum { SIZE = 60, M = SIZE / 2 };
    repeat(2, pressed) {
        Picture p = blank(SIZE, SIZE);
        Color c = pressed ? chosen : colour;
        lowCircle(&p, c);
        if (icon == nullptr) {
            middle(&p, letter, M, M, c);
        } else {
            if (pressed) lay(&p, heart, M - 19, M - 8);
            else middle(&p, *icon, M - 11, M, c);
            middle(&p, letter, M + 10, M, c);
        }
        char full[48];
        snprintf(full, sizeof(full), "button_%s%s", name, pressed ? "_pressed" : "");
        savePicture(full, 0, &p, false);
        if (!pressed) saveTinted(full, &p);
        free(p.px);
    }
}

static void plus(Picture* p, Color c, int32_t inset) {
    fillRect(p, 24 + inset, inset, 48 - inset, 72 - inset, c);
    fillRect(p, inset, 24 + inset, 72 - inset, 48 - inset, c);
}

static void saveIcon(const char* name, Mask m) {
    Picture p = blank(28, 28);
    middle(&p, m, 14, 14, WHITE);
    savePicture(name, 0, &p, false);
    free(p.px);
}

static Mask disc(double radius) {
    Mask m = noMask(16, 16);
    repeat(256, i) m.on[i] = hypot((double) (i % 16) - 7.5, (double) (i / 16) - 7.5) < radius;
    return twice(m);
}

// The lettering has no Z or X, so these two are ours, with its weight and its ticks
static const char Z_ROWS[] =
    "################# ################# ################# ################# ################# ###.........##### ##.........#####. #.........#####.. .........#####... ........#####.... .......#####..... .......#####..... ......#####...... "
    ".....#####....... ....#####........ ...#####......... ..#####.........# ..#####.........# .#####.........## #####.........### ####.........#### ################# ################# ################# ################# ################# #################";
static const char X_ROWS[] =
    "#####.......##### #####.......##### #####.......##### #####.......##### #####.......##### .####.......####. .#####.....#####. ..####.....####.. ..#####...#####.. ...####...####... ...#####.#####... ....#########.... .....#######..... "
    ".....#######..... ....#########.... ...#####.#####... ...####...####... ..#####...#####.. ..####.....####.. .#####.....#####. .####.......####. #####.......##### #####.......##### #####.......##### #####.......##### #####.......##### #####.......#####";

static void makeButtons(DataWin* dw) {
    Picture fight = sprite(dw, "spr_fightbt", 0, 110, 42), spare = sprite(dw, "spr_sparebt", 0, 110, 42), chosen = sprite(dw, "spr_sparebt", 1, 110, 42);
    Picture item = sprite(dw, "spr_itembt", 0, 110, 42), talk = sprite(dw, "spr_talkbt", 0, 110, 42), save = sprite(dw, "spr_savebt", 0, 110, 42);
    Picture heart = sprite(dw, "spr_heart", 0, 16, 16);
    Color orange = *at(&fight, 0, 0), yellow = *at(&chosen, 0, 0), grey = *at(&save, 0, 0);
    #define ICON_OF(picture) cutMask(&picture, 4, 4, 27, 38)
    Mask swords = ICON_OF(fight), cross = ICON_OF(spare), bag = ICON_OF(item), disk = ICON_OF(save);
    Mask z = drawn(Z_ROWS), x = drawn(X_ROWS), c = cutMask(&talk, 58, 4, 80, 38), bars = noMask(13, 27);
    repeat(13 * 27, i) bars.on[i] = i % 13 < 5 || i % 13 > 7;

    savePicture("cursor_heart", 0, &heart, false);
    saveButton("confirm", &swords, z, orange, yellow, &heart);
    saveButton("cancel", &cross, x, orange, yellow, &heart);
    saveButton("menu", &bag, c, orange, yellow, &heart);
    saveButton("pause", nullptr, bars, grey, yellow, &heart);
    saveIcon("icon_dojo", swords);
    saveIcon("icon_saves", disk);
    saveIcon("icon_mods", bag);

    static const struct { const char* name; const char* sprite; int32_t x, y, nudge; } ARMS[] = {
        { "up", "spr_uppbutton", 24, 0, 0 }, { "down", "spr_downpbutton", 24, 48, 0 }, { "left", "spr_leftpbutton", 0, 24, 1 }, { "right", "spr_rightpbutton", 48, 24, -1 },
    };
    Picture pad = blank(72, 72);
    plus(&pad, WHITE, 0);
    plus(&pad, BLACK, 2);
    repeat(4, i) {
        Picture lit = sprite(dw, ARMS[i].sprite, 1, ARMS[i].nudge != 0 ? 15 : 10, ARMS[i].nudge != 0 ? 10 : 15); // the lit frame: the arrow is its bright part
        Mask arrow = noMask(lit.w, lit.h);
        repeat(lit.w * lit.h, k) arrow.on[k] = lit.px[k].g > 180;
        arrow = twice(arrow);
        int32_t ax = ARMS[i].x, ay = ARMS[i].y;
        middle(&pad, arrow, ax + 12 + ARMS[i].nudge, ay + 12, WHITE);

        Picture whole = blank(72, 72), arm = blank(72, 72); // laid over the D-pad: this arm in the colour of a chosen button
        plus(&whole, yellow, 0);
        plus(&whole, BLACK, 2);
        for (int32_t y = ay; y < ay + 24; y++) memcpy(at(&arm, ax, y), at(&whole, ax, y), 24 * sizeof(Color));
        middle(&arm, arrow, ax + 12 + ARMS[i].nudge, ay + 12, yellow);
        char name[32];
        snprintf(name, sizeof(name), "dpad_lit_%s", ARMS[i].name);
        savePicture(name, 0, &arm, false);
        free(lit.px); free(arrow.on); free(whole.px); free(arm.px);
    }
    lay(&pad, &heart, 28, 28);
    savePicture("dpad", 0, &pad, false);
    saveTinted("dpad", &pad);

    Mask rim = disc(8), inside = disc(7);
    repeat(2, pressed) {
        Picture knob = blank(32, 32);
        stamp(&knob, rim, 0, 0, pressed ? yellow : WHITE);
        stamp(&knob, inside, 0, 0, BLACK);
        lay(&knob, &heart, 8, 9);
        savePicture(pressed ? "stick_knob_pressed" : "stick_knob", 0, &knob, false);
        if (!pressed) saveTinted("stick_knob", &knob);
        free(knob.px);
    }
    Picture ring = blank(72, 72);
    lowCircle(&ring, WHITE);
    savePicture("stick_ring", 0, &ring, false);
    saveTinted("stick_ring", &ring);

    Picture* pictures[] = { &fight, &spare, &chosen, &item, &talk, &save, &heart, &pad, &ring };
    repeat(sizeof(pictures) / sizeof(*pictures), i) free(pictures[i]->px);
    Mask masks[] = { swords, cross, bag, disk, z, x, c, bars, rim, inside };
    repeat(sizeof(masks) / sizeof(*masks), i) free(masks[i].on);
}

// ===[ The dialogue font, as TrueType ]===

static void be16(uint8_t** out, int32_t v) { arrput(*out, (uint8_t) (v >> 8)); arrput(*out, (uint8_t) v); }
static void be32(uint8_t** out, uint32_t v) { be16(out, (int32_t) (v >> 16)); be16(out, (int32_t) (v & 0xFFFF)); }
static void put16(uint8_t* p, int32_t v) { p[0] = (uint8_t) (v >> 8); p[1] = (uint8_t) v; }
static void put32(uint8_t* p, uint32_t v) { put16(p, (int32_t) (v >> 16)); put16(p + 2, (int32_t) (v & 0xFFFF)); }

enum { UNIT = 100, EM = 16, CELL = 64 }; // font units for one pixel; a letter fits in CELL x CELL

typedef struct { int32_t code, advance, w, h, left; bool on[CELL][CELL]; } Letter;
typedef struct { int32_t xMin, yMin, xMax, yMax, points, contours; } Bounds;

static int byCode(const void* a, const void* b) { return ((const Letter*) a)->code - ((const Letter*) b)->code; }

// Walks around the pixels, filled side on the right (clockwise with y up, as TrueType wants)
static Bounds outline(const Letter* letter, int32_t base, uint8_t** glyf) {
    static const int32_t DX[4] = { 1, 0, -1, 0 }, DY[4] = { 0, 1, 0, -1 }; // right, down, left, up
    #define ON(x, y) ((x) >= 0 && (y) >= 0 && (x) < letter->w && (y) < letter->h && letter->on[y][x])
    static bool edge[4][CELL + 1][CELL + 1]; // an edge starts at this corner in this direction
    memset(edge, 0, sizeof(edge));
    repeat((int32_t) (letter->h), y) repeat((int32_t) (letter->w), x) if (letter->on[y][x]) {
        int32_t px = (int32_t) x, py = (int32_t) y;
        if (!ON(px, py - 1)) edge[0][py][px] = true;
        if (!ON(px + 1, py)) edge[1][py][px + 1] = true;
        if (!ON(px, py + 1)) edge[2][py + 1][px + 1] = true;
        if (!ON(px - 1, py)) edge[3][py + 1][px] = true;
    }
    int32_t* xs = nullptr; int32_t* ys = nullptr; int32_t* ends = nullptr;
    repeat(letter->h + 1, sy) repeat(letter->w + 1, sx) while (edge[0][sy][sx]) {
        int32_t x = (int32_t) sx, y = (int32_t) sy, way = 0, last = -1;
        while (edge[way][y][x]) {
            edge[way][y][x] = false;
            if (way != last) { arrput(xs, (x + letter->left) * UNIT); arrput(ys, (base - y) * UNIT); }
            last = way;
            x += DX[way];
            y += DY[way];
            // where two pixels touch by a corner, turn right: they stay separate shapes
            if (edge[(last + 1) % 4][y][x]) way = (last + 1) % 4;
            else if (edge[(last + 3) % 4][y][x]) way = (last + 3) % 4;
        }
        arrput(ends, (int32_t) arrlen(xs) - 1);
    }
    #undef ON
    Bounds b = { 0 };
    b.points = (int32_t) arrlen(xs);
    b.contours = (int32_t) arrlen(ends);
    if (b.points > 0) {
        b.xMin = b.xMax = xs[0];
        b.yMin = b.yMax = ys[0];
        repeat(b.points, i) {
            if (xs[i] < b.xMin) b.xMin = xs[i];
            if (xs[i] > b.xMax) b.xMax = xs[i];
            if (ys[i] < b.yMin) b.yMin = ys[i];
            if (ys[i] > b.yMax) b.yMax = ys[i];
        }
        be16(glyf, b.contours); be16(glyf, b.xMin); be16(glyf, b.yMin); be16(glyf, b.xMax); be16(glyf, b.yMax);
        repeat(b.contours, i) be16(glyf, ends[i]);
        be16(glyf, 0); // no instructions
        repeat(b.points, i) arrput(*glyf, 1); // on the curve, both coordinates as 16 bits
        repeat(b.points, i) be16(glyf, xs[i] - (i > 0 ? xs[i - 1] : 0));
        repeat(b.points, i) be16(glyf, ys[i] - (i > 0 ? ys[i - 1] : 0));
        while (arrlen(*glyf) % 4 != 0) arrput(*glyf, 0);
    }
    arrfree(xs); arrfree(ys); arrfree(ends);
    return b;
}

// One of the game's fonts, and what the app calls it
typedef struct {
    const char* source, * name, * file;
    int32_t pixel;   // of the texture, for one of the letter's
    int32_t ascent, descent;
    int32_t step;    // from letter to letter, 0 = the font's own
    const char* wider[4], * tighter[7]; // letters with so many more or fewer: as the game's writer has it (obj_base_writer)
} Lettering;

static const Lettering LETTERINGS[] = {
    { "fnt_main", "GameMain", "game_main.ttf", 2, 13, 4 },
    { "fnt_papyrus", "GamePapyrus", "game_papyrus.ttf", 1, 14, 5, 11, { [1] = "DMCAHBG", [2] = "OW", [3] = "Q" }, { [1] = "LKTFJ", [2] = "PR", [3] = ".!?", [6] = "I'" } },
    { "fnt_comicsans", "GameSans", "game_sans.ttf", 1, 14, 5, 8, { [2] = "wm" }, { [1] = "sj", [2] = "il" } },
};

static int32_t advanceOf(const Lettering* kind, const FontGlyph* glyph) {
    if (kind->step == 0) return (glyph->shift + kind->pixel - 1) / kind->pixel;
    int32_t code = glyph->character, step = kind->step;
    if (code <= 0 || code > 127) return step;
    repeat(4, i) if (kind->wider[i] != nullptr && strchr(kind->wider[i], code) != nullptr) step += (int32_t) i;
    repeat(7, i) if (kind->tighter[i] != nullptr && strchr(kind->tighter[i], code) != nullptr) step -= (int32_t) i;
    return step;
}

static uint32_t checksum(const uint8_t* data, size_t size) {
    uint32_t sum = 0;
    repeat(size, i) sum += (uint32_t) data[i] << (24 - 8 * (i % 4));
    return sum;
}

static bool writeFont(const Lettering* kind, const Letter* letters, int32_t count, int32_t base) { // letters sorted by code
    enum { OS2, CMAP, GLYF, HEAD, HHEA, HMTX, LOCA, MAXP, NAME, POST, TABLES };
    static const char* const TAGS[TABLES] = { "OS/2", "cmap", "glyf", "head", "hhea", "hmtx", "loca", "maxp", "name", "post" };
    uint8_t* t[TABLES] = { nullptr };
    int32_t glyphs = count + 1, maxPoints = 0, maxContours = 0, widest = 0;
    Bounds all = { 0 };
    be16(&t[HMTX], 6 * UNIT); be16(&t[HMTX], 0); // .notdef is empty
    be32(&t[LOCA], 0); be32(&t[LOCA], 0);
    repeat(count, i) {
        Bounds b = outline(&letters[i], base, &t[GLYF]);
        be32(&t[LOCA], (uint32_t) arrlen(t[GLYF]));
        be16(&t[HMTX], letters[i].advance * UNIT); be16(&t[HMTX], b.xMin);
        if (b.xMin < all.xMin) all.xMin = b.xMin;
        if (b.yMin < all.yMin) all.yMin = b.yMin;
        if (b.xMax > all.xMax) all.xMax = b.xMax;
        if (b.yMax > all.yMax) all.yMax = b.yMax;
        if (b.points > maxPoints) maxPoints = b.points;
        if (b.contours > maxContours) maxContours = b.contours;
        if (letters[i].advance * UNIT > widest) widest = letters[i].advance * UNIT;
    }

    // Runs of codes that follow each other, and the closing one
    int32_t* first = nullptr;
    repeat(count, i) if (i == 0 || letters[i].code != letters[i - 1].code + 1) arrput(first, (int32_t) i);
    int32_t segments = (int32_t) arrlen(first) + 1, power = 1, exponent = 0;
    while (power * 2 <= segments) { power *= 2; exponent++; }
    #define LAST_OF(s) ((s) + 1 < arrlen(first) ? first[(s) + 1] - 1 : count - 1)
    be16(&t[CMAP], 0); be16(&t[CMAP], 1); be16(&t[CMAP], 3); be16(&t[CMAP], 1); be32(&t[CMAP], 12); // Windows, Unicode
    be16(&t[CMAP], 4); be16(&t[CMAP], 16 + 8 * segments); be16(&t[CMAP], 0);
    be16(&t[CMAP], segments * 2); be16(&t[CMAP], power * 2); be16(&t[CMAP], exponent); be16(&t[CMAP], (segments - power) * 2);
    repeat(segments - 1, s) be16(&t[CMAP], letters[LAST_OF((int32_t) s)].code);
    be16(&t[CMAP], 0xFFFF); be16(&t[CMAP], 0);
    repeat(segments - 1, s) be16(&t[CMAP], letters[first[s]].code);
    be16(&t[CMAP], 0xFFFF);
    repeat(segments - 1, s) be16(&t[CMAP], first[s] + 1 - letters[first[s]].code);
    be16(&t[CMAP], 1);
    repeat(segments, s) be16(&t[CMAP], 0);
    #undef LAST_OF

    be32(&t[HEAD], 0x00010000); be32(&t[HEAD], 0x00010000); be32(&t[HEAD], 0); be32(&t[HEAD], 0x5F0F3CF5); be16(&t[HEAD], 3); be16(&t[HEAD], EM * UNIT);
    repeat(4, i) be32(&t[HEAD], 0); // no dates
    be16(&t[HEAD], all.xMin); be16(&t[HEAD], all.yMin); be16(&t[HEAD], all.xMax); be16(&t[HEAD], all.yMax);
    be16(&t[HEAD], 0); be16(&t[HEAD], 8); be16(&t[HEAD], 2); be16(&t[HEAD], 1); be16(&t[HEAD], 0); // 1: long offsets

    be32(&t[HHEA], 0x00010000); be16(&t[HHEA], kind->ascent * UNIT); be16(&t[HHEA], -kind->descent * UNIT); be16(&t[HHEA], 0); be16(&t[HHEA], widest);
    be16(&t[HHEA], all.xMin); be16(&t[HHEA], 0); be16(&t[HHEA], all.xMax); be16(&t[HHEA], 1);
    repeat(7, i) be16(&t[HHEA], 0);
    be16(&t[HHEA], glyphs);

    be32(&t[MAXP], 0x00010000); be16(&t[MAXP], glyphs); be16(&t[MAXP], maxPoints); be16(&t[MAXP], maxContours); be16(&t[MAXP], 0); be16(&t[MAXP], 0); be16(&t[MAXP], 1);
    repeat(8, i) be16(&t[MAXP], 0);

    be16(&t[OS2], 4); be16(&t[OS2], 8 * UNIT); be16(&t[OS2], 400); be16(&t[OS2], 5); be16(&t[OS2], 0);
    repeat(11, i) be16(&t[OS2], 0); // sub- and superscript, strikeout, family class
    repeat(5, i) be16(&t[OS2], 0); // panose
    be32(&t[OS2], 1); be32(&t[OS2], 0); be32(&t[OS2], 0); be32(&t[OS2], 0); // Latin
    be32(&t[OS2], 0x20202020); be16(&t[OS2], 0x40); be16(&t[OS2], letters[0].code); be16(&t[OS2], letters[count - 1].code);
    be16(&t[OS2], kind->ascent * UNIT); be16(&t[OS2], -kind->descent * UNIT); be16(&t[OS2], 0); be16(&t[OS2], kind->ascent * UNIT); be16(&t[OS2], kind->descent * UNIT);
    be32(&t[OS2], 1); be32(&t[OS2], 0); be16(&t[OS2], 0); be16(&t[OS2], 0); be16(&t[OS2], 0); be16(&t[OS2], 32); be16(&t[OS2], 0);

    const char* const NAMES[] = { kind->name, "Regular", kind->name, kind->name, "Version 1.000", kind->name }; // name IDs 1 to 6
    be16(&t[NAME], 0); be16(&t[NAME], 6); be16(&t[NAME], 6 + 12 * 6);
    int32_t offset = 0;
    repeat(6, i) {
        int32_t length = (int32_t) strlen(NAMES[i]) * 2;
        be16(&t[NAME], 3); be16(&t[NAME], 1); be16(&t[NAME], 0x409); be16(&t[NAME], (int32_t) i + 1); be16(&t[NAME], length); be16(&t[NAME], offset);
        offset += length;
    }
    repeat(6, i) for (const char* c = NAMES[i]; *c != '\0'; c++) be16(&t[NAME], *c);

    be32(&t[POST], 0x00030000); // no glyph names
    repeat(7, i) be32(&t[POST], 0);

    uint8_t* file = nullptr;
    be32(&file, 0x00010000); be16(&file, TABLES); be16(&file, 128); be16(&file, 3); be16(&file, TABLES * 16 - 128);
    uint32_t place = 12 + 16 * TABLES, headAt = 0;
    repeat(TABLES, i) {
        uint32_t size = (uint32_t) arrlen(t[i]);
        repeat(4, k) arrput(file, (uint8_t) TAGS[i][k]);
        be32(&file, checksum(t[i], size)); be32(&file, place); be32(&file, size);
        if (i == HEAD) headAt = place;
        place += (size + 3) & ~3u;
    }
    repeat(TABLES, i) {
        repeat(arrlen(t[i]), k) arrput(file, t[i][k]);
        while (arrlen(file) % 4 != 0) arrput(file, 0);
        arrfree(t[i]);
    }
    put32(file + headAt + 8, 0xB1B0AFBA - checksum(file, (size_t) arrlen(file)));
    arrfree(first);

    char path[1200];
    snprintf(path, sizeof(path), "%s/%s", g.folder, kind->file);
    FILE* out = fopen(path, "wb");
    bool good = out != nullptr && fwrite(file, (size_t) arrlen(file), 1, out) == 1;
    if (out != nullptr && fclose(out) != 0) good = false;
    arrfree(file);
    return good;
}

static bool makeFont(DataWin* dw, const Lettering* kind) {
    const Font* font = nullptr;
    repeat(dw->font.count, i) if (dw->font.fonts[i].name != nullptr && strcmp(dw->font.fonts[i].name, kind->source) == 0) font = &dw->font.fonts[i];
    if (font == nullptr || 0 > font->tpagIndex) return false;
    const TexturePageItem* item = &dw->tpag.items[font->tpagIndex];
    if (!loadPage(dw, item->texturePageId)) return false;
    Letter* letters = nullptr;
    repeat((int32_t) (font->glyphCount), i) {
        const FontGlyph* glyph = &font->glyphs[i];
        int32_t w = (glyph->sourceWidth + kind->pixel - 1) / kind->pixel, h = (glyph->sourceHeight + kind->pixel - 1) / kind->pixel;
        if (glyph->character >= 0x3000 || w > CELL || h > CELL) continue; // the Japanese placeholders
        Letter letter = { .code = glyph->character, .advance = advanceOf(kind, glyph), .w = w, .h = h, .left = glyph->offset >> (kind->pixel - 1) };
        repeat(h, y) repeat(w, x) letter.on[y][x] = pagePixel(item->sourceX + glyph->sourceX + (int32_t) x * kind->pixel, item->sourceY + glyph->sourceY + (int32_t) y * kind->pixel)->a > 127;
        arrput(letters, letter);
    }
    int32_t count = (int32_t) arrlen(letters), base = 0;
    if (count == 0) return false;
    qsort(letters, (size_t) count, sizeof(*letters), byCode);
    repeat(count, i) if (letters[i].code == 'A') repeat(letters[i].h, y) repeat(letters[i].w, x) if (letters[i].on[y][x]) base = (int32_t) y + 1;
    bool good = base > 0 && writeFont(kind, letters, count, base);
    arrfree(letters);
    return good;
}

// The dog on the start screen: asleep in two pictures, then awake
static void makeDog(DataWin* dw) {
    static const struct { const char* name, * sprite; uint32_t frame; } dogs[] = { { "dog1", "spr_sleepdog", 0 }, { "dog2", "spr_sleepdog", 1 }, { "dog3", "spr_wakedog", 0 } };
    repeat(3, i) {
        Picture dog = sprite(dw, dogs[i].sprite, dogs[i].frame, 29, 15);
        savePicture(dogs[i].name, 0, &dog, false);
        free(dog.px);
    }
}

// ===[ Rooms ]===

// The length after which it repeats with the least visible seam, along x or y
static int32_t period(const Picture* p, bool alongX, int32_t low) {
    int32_t n = alongX ? p->w : p->h, other = alongX ? p->h : p->w, best = low, high = n * 2 / 3 > low + 1 ? n * 2 / 3 : low + 1;
    double bestCost = 1e9;
    for (int32_t step = low; step < high; step++) {
        int64_t sum = 0;
        for (int32_t i = step; i < n; i++) repeat(other, j) {
            const Color* a = alongX ? at(p, i, (int32_t) j) : at(p, (int32_t) j, i);
            const Color* b = alongX ? at(p, i - step, (int32_t) j) : at(p, (int32_t) j, i - step);
            sum += abs(a->r - b->r) + abs(a->g - b->g) + abs(a->b - b->b);
        }
        double cost = rint((double) sum / ((double) (n - step) * other * 3) * 10) / 10;
        if (cost < bestCost) { bestCost = cost; best = step; }
    }
    return best;
}

static void saveRoom(uint32_t framebuffer) {
    uint8_t* shot = safeMalloc((size_t) SHOT_W * SHOT_H * 4);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, SHOT_W, SHOT_H, GL_RGBA, GL_UNSIGNED_BYTE, shot);
    Picture room = blank(ROOM_W, ROOM_H); // the game's pixels are 2x2, and OpenGL's first row is the lowest
    repeat(ROOM_H, y) repeat(ROOM_W, x) {
        memcpy(at(&room, (int32_t) x, (int32_t) y), shot + ((size_t) (SHOT_H - 2 - 2 * y) * SHOT_W + 2 * x + 1) * 4, 3);
        at(&room, (int32_t) x, (int32_t) y)->a = 255;
    }
    free(shot);
    if (g.shot >= AREA_COUNT) {
        char name[32];
        snprintf(name, sizeof(name), "scene_%s", SCENES[g.shot - AREA_COUNT].name);
        savePicture(name, 0, &room, true);
    } else {
        const int32_t* box = AREAS[g.shot].box;
        Picture wall = blank(box[2] - box[0], box[3] - box[1]);
        repeat(wall.h, y) memcpy(at(&wall, 0, (int32_t) y), at(&room, box[0], box[1] + (int32_t) y), (size_t) wall.w * sizeof(Color));
        Picture tile = blank(period(&wall, true, 16), period(&wall, false, 16));
        int32_t percent = g.shot == 1 ? 30 : 42; // the snow is bright
        repeat(tile.h, y) repeat(tile.w, x) {
            Color c = *at(&wall, (int32_t) x, (int32_t) y);
            *at(&tile, (int32_t) x, (int32_t) y) = (Color) { (uint8_t) (c.r * percent / 100), (uint8_t) (c.g * percent / 100), (uint8_t) (c.b * percent / 100), 255 };
        }
        savePicture("wall", g.shot + 1, &tile, true);
        free(wall.px);
        free(tile.px);
    }
    free(room.px);
}

static int32_t frameInShot(void) { return (g.frame - FIRST_FRAME) % (SETTLE_FRAMES + SHOT_AFTER + 1); }

void Look_beforeFrame(Runner* runner) {
    if (g.frame < FIRST_FRAME) return;
    if (frameInShot() == 0) {
        const char* wanted = g.shot < AREA_COUNT ? AREAS[g.shot].room : SCENES[g.shot - AREA_COUNT].room;
        int32_t found = -1;
        repeat(runner->dataWin->room.count, i) if (strcmp(runner->dataWin->room.rooms[i].name, wanted) == 0) found = (int32_t) i;
        if (0 > found) g.failed = true;
        else runner->pendingRoom = found;
    } else if (frameInShot() == SETTLE_FRAMES) {
        // Everyone in it, and boxes of text
        static const char* const HIDDEN[] = { "obj_mainchara", "obj_savepoint", "obj_dialoguer", "OBJ_WRITER", "obj_toroverworld1", "obj_toroverworld2", "obj_toroverworld3", "obj_toriel" };
        repeat(sizeof(HIDDEN) / sizeof(*HIDDEN), i) {
            ptrdiff_t slot = shgeti(runner->assetsByName, (char*) HIDDEN[i]);
            if (0 > slot) continue;
            int32_t object = runner->assetsByName[slot].value;
            repeat(arrlen(runner->instancesByObject[object]), k) runner->instancesByObject[object][k]->visible = false;
        }
    }
}

int32_t Look_afterFrame(uint32_t framebuffer) {
    if (g.frame >= FIRST_FRAME && frameInShot() == SETTLE_FRAMES + SHOT_AFTER) {
        saveRoom(framebuffer);
        g.shot++;
    }
    g.frame++;
    return g.shot == SHOT_COUNT ? 100 : g.frame * 99 / (FIRST_FRAME + SHOT_COUNT * (SETTLE_FRAMES + SHOT_AFTER + 1));
}

bool Look_failed(void) { return g.failed; }

bool Look_start(Runner* runner, const char* dataWinPath, const char* outFolder) {
    Look_stop();
    g.folder = safeStrdup(outFolder);
    g.dataWinPath = safeStrdup(dataWinPath);
    makeButtons(runner->dataWin);
    makeDog(runner->dataWin);
    if (!makeFont(runner->dataWin, &LETTERINGS[0])) { logWarn("Look: no usable font\n"); g.failed = true; }
    repeat(2, i) if (!makeFont(runner->dataWin, &LETTERINGS[i + 1])) logWarn("Look: no %s\n", LETTERINGS[i + 1].source); // the main one does too
    free(g.page);
    g.page = nullptr;
    return !g.failed;
}

void Look_stop(void) {
    free(g.folder);
    free(g.dataWinPath);
    free(g.page);
    memset(&g, 0, sizeof(g));
}
#endif
