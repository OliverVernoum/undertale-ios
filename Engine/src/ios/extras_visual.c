#include "extras.h"
#include "extras_visual.h"
#include "extras_pack.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "gettime.h"
#include "gl/gl_renderer.h"
#include "ini.h"
#include "log.h"
#include "stb_ds.h"
#include "string_compat.h"
#include "utils.h"
#include "vm.h"

// Areas share their numbering with BSTitle (BS_TITLE_RUINS = 1 ...), 0 = none.
#define AREA_NONE 0

static Runner* gRun = nullptr;
static RendererVtable gVtable;       // copy of the renderer's, with the sprite calls replaced
static RendererVtable* gReal;        // the renderer's own
static uint32_t gTick;               // steps since the start; the extras never touch the game's random numbers
static char* gSavesPath = nullptr;

// ===[ Small helpers ]===

static uint32_t hash32(uint32_t v) {
    v ^= v >> 16; v *= 0x7FEB352Du; v ^= v >> 15; v *= 0x846CA68Bu; return v ^ (v >> 16);
}
static float hashUnit(uint32_t v) { return (float) (hash32(v) & 0xFFFF) / 65536.0f; }
static uint32_t gInfoDrawn;           // the step that last showed what an item does
static bool startsWith(const char* s, const char* prefix) { return strncmp(s, prefix, strlen(prefix)) == 0; }

// 0xRRGGBB, scaled by k -> the renderer's BGR
static uint32_t bgr(uint32_t rgb, float k) {
    uint32_t r = (uint32_t) ((float) (rgb >> 16 & 255) * k), g = (uint32_t) ((float) (rgb >> 8 & 255) * k), b = (uint32_t) ((float) (rgb & 255) * k);
    return b << 16 | g << 8 | r;
}
static uint32_t mulColor(uint32_t a, uint32_t b) {
    return ((a & 255) * (b & 255) / 255) | ((a >> 8 & 255) * (b >> 8 & 255) / 255) << 8 | ((a >> 16 & 255) * (b >> 16 & 255) / 255) << 16;
}
static uint32_t mixColor(uint32_t a, uint32_t b, float t) {
    uint32_t out = 0;
    for (int shift = 0; shift < 24; shift += 8) {
        float x = (float) (a >> shift & 255), y = (float) (b >> shift & 255);
        out |= (uint32_t) (x + (y - x) * t + 0.5f) << shift;
    }
    return out;
}

static double readVariable(Instance* inst, int32_t varId, int32_t index, double missing) {
    if (0 > varId) return missing;
    RValue value = Instance_getSelfVar(inst, varId);
    if (index >= 0) value = GMLArray_getOnArrayRef(&value, index);
    return value.type == RVALUE_UNDEFINED || value.type == RVALUE_STRING || value.type == RVALUE_ARRAY ? missing : RValue_toReal(value);
}
static double selfReal(Instance* inst, const char* name, double missing) {
    ptrdiff_t slot = shgeti(gRun->vmContext->varNameMap, (char*) name);
    return readVariable(inst, 0 > slot ? -1 : gRun->vmContext->varNameMap[slot].value, -1, missing);
}

// The VM's own name map mixes scopes: a global that shares its name with an instance variable has another id.
static struct { char* key; int32_t value; }* gGlobals;
static void mapGlobals(void) {
    shdefault(gGlobals, -1);
    for (uint32_t i = 0; i < gRun->dataWin->vari.variableCount; i++) {
        const Variable* variable = &gRun->dataWin->vari.variables[i];
        if (variable->instanceType == INSTANCE_GLOBAL && variable->varID >= 0) shput(gGlobals, (char*) variable->name, variable->varID);
    }
}
static double globalReal(const char* name, int32_t index) {
    return readVariable(gRun->vmContext->globalScopeInstance, shget(gGlobals, (char*) name), index, 0);
}
static void setGlobal(const char* name, int32_t index, RValue value) {
    int32_t varId = shget(gGlobals, (char*) name);
    if (0 > varId) return;
    Instance* globals = gRun->vmContext->globalScopeInstance;
    if (0 > index) { Instance_setSelfVar(globals, varId, value); return; }
    RValue array = Instance_getSelfVar(globals, varId);
    if (array.type == RVALUE_ARRAY) { RValue* cell = GMLArray_slot(array.array, index); if (cell != nullptr) { RValue_free(cell); *cell = value; } }
}

static int32_t assetId(const char* name) {
    ptrdiff_t slot = shgeti(gRun->assetsByName, (char*) name);
    return 0 > slot ? -1 : gRun->assetsByName[slot].value;
}

static Instance* firstInstance(const char* objectName) {
    int32_t object = assetId(objectName);
    if (0 > object) return nullptr;
    Instance** list = gRun->instancesByObject[object];
    repeat(arrlen(list), i) if (list[i]->active && !list[i]->destroyed) return list[i];
    return nullptr;
}
static bool inRoom(const char* name) { return gRun->currentRoom != nullptr && strcmp(gRun->currentRoom->name, name) == 0; }

static int32_t areaOfRoom(const char* room) {
    static const struct { const char* prefix; int32_t area; } prefixes[] = {
        { "room_truelab", BS_TITLE_TRUE_LAB },
        { "room_castle", BS_TITLE_NEW_HOME }, { "room_asghouse", BS_TITLE_NEW_HOME }, { "room_asgoreroom", BS_TITLE_NEW_HOME },
        { "room_lastruins", BS_TITLE_NEW_HOME }, { "room_sanscorridor", BS_TITLE_NEW_HOME },
        { "room_fire_coreview", BS_TITLE_HOTLAND }, { "room_fire_core", BS_TITLE_CORE }, { "room_fire_precore", BS_TITLE_CORE }, { "room_fire_shootguy_5", BS_TITLE_CORE },
        { "room_fire", BS_TITLE_HOTLAND }, { "room_water", BS_TITLE_WATERFALL }, { "room_tundra", BS_TITLE_SNOWDIN }, { "room_fogroom", BS_TITLE_SNOWDIN }, { "room_ice", BS_TITLE_SNOWDIN },
        { "room_ruins", BS_TITLE_RUINS }, { "room_area1", BS_TITLE_RUINS }, { "room_torhouse", BS_TITLE_RUINS }, { "room_torielroom", BS_TITLE_RUINS },
        { "room_asrielroom", BS_TITLE_RUINS }, { "room_kitchen", BS_TITLE_RUINS }, { "room_basement", BS_TITLE_RUINS },
    };
    size_t length = strlen(room);
    if (length > 6 && strcmp(room + length - 6, "_final") == 0 && !startsWith(room, "room_fire")) return BS_TITLE_NEW_HOME; // the grey copies of Toriel's house
    repeat(sizeof(prefixes) / sizeof(*prefixes), i) if (startsWith(room, prefixes[i].prefix)) return prefixes[i].area;
    return AREA_NONE;
}

// ===[ Battle backdrops ]===

#define BACKDROP_H 240
static void box(float x, float y, float w, float h, uint32_t color, float alpha) {
    if (y >= BACKDROP_H || w <= 0 || h <= 0 || alpha <= 0) return;
    if (y + h > BACKDROP_H) h = BACKDROP_H - y;
    gReal->drawRectangle(gRun->renderer, x, y, x + w - 1, y + h - 1, color, alpha, false);
}
static void shade(float x, float y, float w, float h, uint32_t top, uint32_t bottom, float alpha) {
    gReal->drawRectangleColor(gRun->renderer, x, y, x + w - 1, y + h - 1, top, top, bottom, bottom, alpha, false);
}
static float snap(float v) { return floorf(v / 2) * 2; } // battles are drawn on a 2 pixel grid

static void paintBackdrop(int32_t area, float t) {
    switch (area) {
    case BS_TITLE_RUINS: // old bricks that breathe slowly, a few red leaves
        repeat(13, row) repeat(12, col) {
            float x = (float) col * 60 - (row & 1 ? 30 : 0), y = (float) row * 20;
            uint32_t id = (uint32_t) (row * 64 + col);
            float glow = 0.5f + 0.5f * sinf(t * 0.012f + hashUnit(id) * 6.28f);
            box(x + 2, y + 2, 56, 16, bgr(0x3A2350, 0.40f + 0.25f * glow), 1);
            box(x + 2, y + 2, 56, 2, bgr(0x4A2F62, 0.40f + 0.25f * glow), 1);
        }
        repeat(14, i) {
            float life = fmodf(t * (0.35f + 0.25f * hashUnit(i + 50)) + hashUnit(i) * 300, 280);
            float x = hashUnit(i + 20) * 660 - 10 + 16 * sinf(t * 0.03f + (float) i);
            box(snap(x), snap(life - 20), 6, 4, bgr(0x8A2B33, 0.8f), 0.8f);
        }
        break;
    case BS_TITLE_SNOWDIN: // night firs and falling snow
        shade(0, 0, 640, BACKDROP_H, bgr(0x060A18, 1), bgr(0x1C2C4A, 1), 1);
        repeat(2, layer) repeat(layer ? 9 : 14, i) {
            float gap = layer ? 84 : 52, scroll = fmodf(t * (layer ? 0.10f : 0.05f), gap * (layer ? 9.0f : 14.0f));
            float x = (float) i * gap - scroll;
            if (x < -80) x += gap * (layer ? 9.0f : 14.0f);
            float height = (layer ? 130 : 92) + 34 * hashUnit((uint32_t) (i + layer * 40));
            uint32_t color = layer ? bgr(0x0E1A2C, 1) : bgr(0x22385A, 1);
            repeat(16, k) { // a fir: four tiers, each widening downwards
                float w = 4 + (float) (k / 4) * (layer ? 10.0f : 7.0f) + (float) (k % 4) * (layer ? 10.0f : 7.0f), h = height / 16;
                box(snap(x + 40) - snap(w / 2), snap(BACKDROP_H - height + (float) k * h), snap(w / 2) * 2, h + 2, color, 1);
            }
        }
        repeat(70, i) {
            float depth = 0.4f + 0.6f * hashUnit(i + 7), size = depth > 0.75f ? 4 : 2;
            float y = fmodf(hashUnit(i) * 260 + t * 0.7f * depth, 260) - 10, x = fmodf(hashUnit(i + 300) * 660 + t * 0.25f * depth + 14 * sinf(t * 0.013f + (float) i), 660) - 10;
            box(snap(x), snap(y), size, size, bgr(0x9FB6D8, 0.35f + 0.35f * depth), 1);
        }
        break;
    case BS_TITLE_WATERFALL: // falling water, crystals that glint
        shade(0, 0, 640, BACKDROP_H, bgr(0x04081C, 1), bgr(0x0A2440, 1), 1);
        repeat(54, col) {
            float x = (float) col * 12, speed = 0.7f + 0.8f * hashUnit(col), wide = 2 + 2 * (float) (hash32(col + 9) % 4);
            repeat(2, k) {
                float length = 50 + 70 * hashUnit((uint32_t) (col + k * 100)), y = fmodf(t * speed + hashUnit((uint32_t) (col * 3 + k)) * 360, 360) - 120;
                float top = y < 0 ? 0 : y;
                if (y + length > top) box(x, snap(top), wide, snap(y + length - top), bgr(k ? 0x15507A : 0x103A66, 0.75f), 0.55f);
            }
        }
        repeat(26, i) {
            float glint = sinf(t * 0.025f + hashUnit(i) * 6.28f);
            if (glint < 0) continue;
            float x = snap(hashUnit(i + 60) * 632), y = snap(hashUnit(i + 90) * 200);
            box(x, y, 2, 2, bgr(0x7FD8E8, 0.75f), glint);
            if (glint > 0.7f) { box(x - 2, y, 6, 2, bgr(0x3E9DB8, 0.6f), glint - 0.5f); box(x, y - 2, 2, 6, bgr(0x3E9DB8, 0.6f), glint - 0.5f); }
        }
        break;
    case BS_TITLE_HOTLAND: // layers of heat above the lava, embers
        shade(0, 0, 640, BACKDROP_H, bgr(0x120404, 1), bgr(0x3E1008, 1), 1);
        repeat(4, layer) repeat(40, col) {
            float x = (float) col * 16, phase = t * (0.012f + 0.004f * (float) layer);
            float h = 118 - (float) layer * 26 + 9 * sinf(x * 0.017f + phase + (float) layer * 1.9f) + 5 * sinf(x * 0.041f - phase * 1.4f);
            static const uint32_t heat[4] = { 0x3A0F0A, 0x4B150B, 0x5E1E0C, 0x74290D };
            box(x, snap(BACKDROP_H - h), 16, h, bgr(heat[layer], 0.8f), 1);
        }
        repeat(34, i) {
            float life = fmodf(t * (0.5f + 0.5f * hashUnit(i)) + hashUnit(i + 11) * 250, 250);
            float x = hashUnit(i + 40) * 640 + 10 * sinf(t * 0.03f + (float) i * 2);
            box(snap(x), snap(BACKDROP_H - life), i % 3 ? 2 : 4, i % 3 ? 2 : 4, bgr(0xE07A2A, 0.7f), 1 - life / 250);
        }
        break;
    case BS_TITLE_CORE: // conduits with slow pulses
        shade(0, 0, 640, BACKDROP_H, bgr(0x060A1C, 1), bgr(0x141034, 1), 1);
        repeat(8, i) {
            float y = 12 + (float) i * 30;
            box(0, y, 640, 2, bgr(0x1D3C66, 0.8f), 1);
            repeat(6, k) { // links between two lines
                float x = snap(hashUnit((uint32_t) (i * 16 + k)) * 636);
                box(x, y, 2, 30, bgr(0x1A3056, 0.8f), 1);
                box(x - 2, y - 2, 6, 6, bgr(0x2A5A86, 0.7f), 1);
            }
        }
        repeat(16, i) {
            int32_t row = i % 8;
            float dir = row & 1 ? -1 : 1, x = fmodf(t * (0.8f + 0.5f * hashUnit(i)) + hashUnit(i + 70) * 760, 760) - 60;
            if (dir < 0) x = 640 - x;
            repeat(5, k) box(snap(x - dir * (float) k * 8), 12 + (float) row * 30, 8, 2, bgr(i % 3 ? 0x3FA9C9 : 0xB04A9C, 0.85f), 1 - (float) k * 0.19f);
        }
        break;
    case BS_TITLE_NEW_HOME: // grey hall, golden light through tall windows
        repeat(8, row) repeat(12, col) box((float) col * 60 - (row & 1 ? 30 : 0) + 2, (float) row * 32 + 2, 56, 28, bgr(0x26262E, 0.62f + 0.12f * hashUnit((uint32_t) (row * 32 + col))), 1);
        repeat(5, i) {
            float x = 46 + (float) i * 128, glow = 0.7f + 0.3f * sinf(t * 0.01f + (float) i * 1.3f);
            box(x, 34, 36, 116, bgr(0x5E4A1C, glow), 1);
            box(x + 4, 26, 28, 8, bgr(0x5E4A1C, glow), 1);
            box(x + 10, 20, 16, 6, bgr(0x5E4A1C, glow), 1);
            box(x + 16, 20, 4, 130, bgr(0x26262E, 0.6f), 1);
            box(x, 80, 36, 4, bgr(0x26262E, 0.6f), 1);
            repeat(23, k) box(x + 8 + (float) k * 4, 150 + (float) k * 4, 40, 4, bgr(0x6B5522, 0.8f), 0.34f * glow * (1 - (float) k / 23)); // its beam on the floor
        }
        repeat(30, i) {
            float x = fmodf(hashUnit(i) * 640 + t * 0.12f, 640), y = hashUnit(i + 30) * 220 + 8 * sinf(t * 0.015f + (float) i);
            box(snap(x), snap(y), 2, 2, bgr(0xB99B4A, 0.7f), 0.35f + 0.3f * sinf(t * 0.02f + (float) i * 2));
        }
        break;
    case BS_TITLE_TRUE_LAB: // dirty tiles, slow drips, a scan line
        repeat(6, row) repeat(16, col) {
            uint32_t id = (uint32_t) (row * 32 + col);
            box((float) col * 40 + 2, (float) row * 40 + 2, 36, 36, bgr(0x1B2A26, 0.55f + 0.3f * hashUnit(id) + 0.12f * sinf(t * 0.008f + hashUnit(id + 500) * 6.28f)), 1);
        }
        repeat(11, i) {
            float x = snap(hashUnit(i + 3) * 630), length = 30 + 90 * hashUnit(i + 13) + 14 * sinf(t * 0.007f + (float) i);
            box(x, 0, 6, snap(length), bgr(0x46544F, 0.55f), 1);
            box(x - 2, snap(length) - 2, 10, 8, bgr(0x46544F, 0.55f), 1);
            float drop = fmodf(t * 0.9f + hashUnit(i + 23) * 500, 500);
            if (drop < 200) box(x, snap(length + drop), 6, 8, bgr(0x46544F, 0.55f), 1 - drop / 200);
        }
        repeat(6, k) box(0, snap(fmodf(t * 0.35f, 300) - 30) + (float) k * 4, 640, 4, bgr(0x4E8A78, 0.5f), 0.05f * (float) (k + 1));
        break;
    }
    // Down to black before the bullet box and the texts below it
    repeat(18, i) box(0, BACKDROP_H - 72 + (float) i * 4, 640, 4, 0, (float) (i + 1) / 18);
}

// Fights that bring a scene of their own
static bool hasOwnBackdrop(void) {
    static const char* const objects[] = { "obj_asrielb", "obj_asrielfinal", "obj_sansb", "obj_asgoreb", "obj_asgore_finalintro", "obj_strangetangle", "obj_boxsiner" };
    repeat(sizeof(objects) / sizeof(*objects), i) if (firstInstance(objects[i]) != nullptr) return true;
    return false;
}

// ===[ Title screens ]===

typedef struct { const char* room; int16_t x, y, panX, panY; uint8_t dim; } TitleScene;
static const TitleScene TITLES[BS_TITLE_COUNT] = {
    [BS_TITLE_RUINS] = { "room_ruins1", 0, 10, 0, 60, 55 },
    [BS_TITLE_SNOWDIN] = { "room_tundra_town", 380, 0, 640, 0, 50 },
    [BS_TITLE_WATERFALL] = { "room_water_waterfall3", 250, 0, 160, 0, 90 },
    [BS_TITLE_HOTLAND] = { "room_fire_prelab", 60, 0, 220, 0, 50 },
    [BS_TITLE_CORE] = { "room_fire_precore", 0, 0, 0, 70, 70 },
    [BS_TITLE_NEW_HOME] = { "room_lastruins_corridor", 220, 0, 700, 0, 50 },
    [BS_TITLE_TRUE_LAB] = { "room_truelab_hall1", 0, 0, 380, 0, 100 },
};
static int32_t gTitleArea = AREA_NONE; // the scene shown right now
static bool gOnTitle;
static uint32_t gTitleStart;
static bool gBackdrop; // this frame has one of our battle backdrops

static char* readSave(const char* dir, const char* name) {
    char path[1024];
    if (snprintf(path, sizeof(path), "%s/%s", dir, name) >= (int) sizeof(path)) return nullptr;
    FILE* file = fopen(path, "rb");
    if (file == nullptr) return nullptr;
    char* text = safeMalloc(1 << 16); // file0 is about 2 KB
    size_t length = fread(text, 1, (1 << 16) - 1, file);
    text[length] = '\0';
    fclose(file);
    return text;
}

static double iniReal(const IniFile* ini, const char* section, const char* key) {
    const char* value = Ini_getString(ini, section, key);
    return value != nullptr ? atof(value) : 0;
}

// Every area up to the one of this room. Saves hold Undertale 1.08's room numbers, and no data.win is at hand here.
static uint32_t titlesUpToRoom(int32_t room) {
    static const struct { int32_t last, area; } ranges[] = {
        { 3, AREA_NONE }, { 43, BS_TITLE_RUINS }, { 81, BS_TITLE_SNOWDIN }, { 136, BS_TITLE_WATERFALL }, { 187, BS_TITLE_HOTLAND }, { 215, BS_TITLE_CORE },
        { 241, BS_TITLE_NEW_HOME }, { 263, BS_TITLE_TRUE_LAB },
    };
    repeat(sizeof(ranges) / sizeof(*ranges), i) {
        if (room > ranges[i].last) continue;
        // The True Lab is entered from Hotland after the CORE, and New Home only ever with the elevator behind it
        if (ranges[i].area == BS_TITLE_TRUE_LAB) return ((2u << BS_TITLE_NEW_HOME) - 1) | 1u << BS_TITLE_TRUE_LAB;
        return (2u << ranges[i].area) - 1;
    }
    return 1;
}

uint32_t bs_unlocked_titles(const char* savesPath) {
    uint32_t unlocked = 1, before = 0;
    if (savesPath == nullptr) return unlocked;

    char* text = readSave(savesPath, "extras_titles.ini");
    if (text != nullptr) {
        IniFile* ini = Ini_parse(text);
        before = (uint32_t) iniReal(ini, "Titles", "Unlocked") & ((1u << BS_TITLE_COUNT) - 1);
        Ini_free(ini);
        free(text);
    }
    text = readSave(savesPath, "undertale.ini");
    if (text != nullptr) {
        IniFile* ini = Ini_parse(text);
        unlocked |= titlesUpToRoom((int32_t) iniReal(ini, "General", "Room"));
        if (iniReal(ini, "General", "Won") > 0 || iniReal(ini, "F7", "F7") > 0) unlocked |= (2u << BS_TITLE_NEW_HOME) - 1; // finished once
        if (iniReal(ini, "EndF", "EndF") > 0) unlocked |= (2u << BS_TITLE_TRUE_LAB) - 1; // only the true ending sets it
        Ini_free(ini);
        free(text);
    }
    static const char* const files[] = { "file0", "file9" };
    repeat(2, i) {
        text = readSave(savesPath, files[i]);
        if (text == nullptr) continue;
        const char* line = text;
        for (int32_t n = 1; line != nullptr && n < 548; n++) { line = strchr(line, '\n'); if (line != nullptr) line++; }
        if (line != nullptr) unlocked |= titlesUpToRoom(atoi(line));
        free(text);
    }
    unlocked |= before | 1;

    if (unlocked != before && unlocked != 1) { // a reset may take the save back, not the titles
        char path[1024], temporary[1040];
        if (snprintf(path, sizeof(path), "%s/extras_titles.ini", savesPath) < (int) sizeof(path)) {
            snprintf(temporary, sizeof(temporary), "%s.tmp", path);
            FILE* file = fopen(temporary, "wb");
            if (file != nullptr) {
                bool written = fprintf(file, "[Titles]\nUnlocked=\"%u\"\n", unlocked) > 0;
                written = fclose(file) == 0 && written;
                if (!written || rename(temporary, path) != 0) remove(temporary);
            }
        }
    }
    return unlocked;
}

static int32_t pickTitle(void) {
    uint32_t unlocked = bs_unlocked_titles(gSavesPath);
    int32_t wanted = gExtras.title;
    if (wanted == BS_TITLE_SHUFFLE) {
        int32_t choices[BS_TITLE_COUNT], count = 0;
        for (int32_t i = BS_TITLE_ORIGINAL; i < BS_TITLE_COUNT; i++) if (unlocked >> i & 1) choices[count++] = i;
        return choices[hash32((uint32_t) nowNanos() ^ (uint32_t) (nowNanos() >> 32)) % (uint32_t) count];
    }
    return wanted > BS_TITLE_ORIGINAL && wanted < BS_TITLE_COUNT && (unlocked >> wanted & 1) ? wanted : BS_TITLE_ORIGINAL;
}

// Moving bits in front of a title scene, 320x240
static void paintTitleWeather(int32_t area, float t) {
    #define DOT(x, y, w, h, rgb, a) gReal->drawRectangle(gRun->renderer, floorf(x), floorf(y), floorf(x) + (w) - 1, floorf(y) + (h) - 1, bgr(rgb, 1), a, false)
    repeat(60, i) {
        float a = hashUnit(i), b = hashUnit(i + 200), c = hashUnit(i + 400), phase = a * 6.28f;
        switch (area) {
        case BS_TITLE_RUINS: // red leaves
            if (i < 18) DOT(fmodf(a * 340 + t * 0.15f + 12 * sinf(t * 0.02f + phase), 340) - 10, fmodf(b * 250 + t * (0.25f + 0.2f * c), 250) - 5, 3, 2, 0xB03A3A, 0.8f);
            break;
        case BS_TITLE_SNOWDIN:
            DOT(fmodf(a * 340 + t * 0.2f * c + 8 * sinf(t * 0.015f + phase), 340) - 10, fmodf(b * 250 + t * (0.3f + 0.4f * c), 250) - 5, c > 0.7f ? 2 : 1, c > 0.7f ? 2 : 1, 0xFFFFFF, 0.4f + 0.5f * c);
            break;
        case BS_TITLE_WATERFALL: // glints
            if (sinf(t * 0.03f + phase) > 0 && i < 40) DOT(b * 318, c * 238, i % 4 ? 1 : 2, i % 4 ? 1 : 2, 0x9BE8F5, sinf(t * 0.03f + phase) * 0.8f);
            break;
        case BS_TITLE_HOTLAND: case BS_TITLE_CORE: { // embers, sparks
            float life = fmodf(b * 250 + t * (0.3f + 0.4f * c), 250);
            if (i < 40) DOT(a * 320 + 6 * sinf(t * 0.03f + phase), 245 - life, i % 3 ? 1 : 2, i % 3 ? 1 : 2, area == BS_TITLE_CORE ? 0x6FD0F0 : 0xF08A30, 0.9f * (1 - life / 250));
            break;
        }
        case BS_TITLE_NEW_HOME: // dust in the light
            if (i < 40) DOT(fmodf(a * 330 + t * 0.08f, 330) - 5, b * 230 + 5 * sinf(t * 0.015f + phase), 1, 1, 0xE8CF7A, 0.4f + 0.3f * sinf(t * 0.02f + phase * 3));
            break;
        case BS_TITLE_TRUE_LAB: // drizzle of pale specks
            if (i < 26) DOT(a * 320, fmodf(b * 250 + t * (0.5f + 0.3f * c), 250) - 5, 1, 4, 0xA8C8BC, 0.35f);
            break;
        }
    }
    #undef DOT
}

static void paintTitle(void) {
    const TitleScene* scene = &TITLES[gTitleArea];
    int32_t index = assetId(scene->room);
    if (0 > index) return;
    const DataWin* dw = gRun->dataWin;
    const Room* room = &dw->room.rooms[index];
    if (!room->payloadLoaded) return;
    float t = (float) (gTick - gTitleStart), swing = 0.5f - 0.5f * cosf(t * 0.004f);
    float camX = scene->x + scene->panX * swing, camY = scene->y + scene->panY * swing;
    uint32_t tint = bgr(0xFFFFFF, scene->dim / 100.0f);

    repeat(8, i) {
        const RoomBackground* b = &room->backgrounds[i];
        if (!b->enabled || b->foreground || 0 > b->backgroundDefinition) continue;
        int32_t tpag = Renderer_resolveBackgroundTPAGIndex(gRun->dataWin, b->backgroundDefinition);
        if (tpag >= 0) gReal->drawSpriteTiled(gRun->renderer, tpag, 0, 0, (float) b->x - camX * 0.7f, (float) b->y - camY * 0.7f, 1, 1, b->tileX, b->tileY, 320, 240, tint, 1);
    }
    for (uint32_t i = 0; i < room->tileCount; i++) { // stored back to front
        RoomTile tile = room->tiles[i];
        if ((float) tile.x + (float) tile.width * tile.scaleX < camX || (float) tile.x > camX + 320 || (float) tile.y + (float) tile.height * tile.scaleY < camY || (float) tile.y > camY + 240) continue;
        tile.color = mulColor(tile.color & 0xFFFFFF, tint);
        Renderer_drawTile(gRun->renderer, &tile, -camX, -camY);
    }
    paintTitleWeather(gTitleArea, t);
    // Darker behind the logo and the prompt, and black behind the logo's heart so that it stays red
    static const struct { int16_t y, h; float alpha; } bands[] = { { 96, 52, 0.45f }, { 174, 22, 0.55f } };
    repeat(2, b) repeat(bands[b].h / 2, k) {
        float edge = (float) (k < bands[b].h / 4 ? k + 1 : bands[b].h / 2 - k) / 5;
        box(0, (float) (bands[b].y + k * 2), 320, 2, 0, bands[b].alpha * (edge > 1 ? 1 : edge));
    }
    box(158, 114, 11, 9, 0, 1);
}

// ===[ Enemy colours ]===

// A palette runs from the top of a sprite to its bottom: `top` down to `from` percent, blending into `bottom` until `to` percent.
#define NO_TINT 0xFFFFFFFFu

typedef struct { const char* object; const char* sprite; uint32_t top, bottom; uint8_t from, to; } Palette;
// First match wins: `object` is an object name prefix, `sprite` (if any) must occur in the sprite's name.
static const Palette PALETTES[] = {
    // Speech bubbles, blasts and shots that enemies draw themselves
    { "obj_", "blcon", 0, NO_TINT }, { "obj_", "explosion", 0, NO_TINT }, { "obj_", "shot", 0, NO_TINT }, { "obj_", "pix", 0, NO_TINT },
    // Ruins
    { "obj_frog", nullptr, 0xB4E8A8, 0x5FB47C, 35, 100 },
    { "obj_fakefrog", nullptr, 0xB4E8A8, 0x5FB47C, 35, 100 },
    { "obj_whimsun", nullptr, 0xF5E08A, 0xC7B2F2, 20, 60 },
    { "obj_moldsmalx", nullptr, 0xA6F0C8, 0x55B98E, 10, 90 },
    { "obj_moldsmal", nullptr, 0xA6F0C8, 0x55B98E, 10, 90 },
    { "obj_loox", nullptr, 0xF0A8C8, 0x9A6AD8, 20, 85 },
    { "obj_vegetoid", nullptr, 0x6FCF5B, 0xF59A3C, 22, 30 },
    { "obj_migosp", nullptr, 0xF0C070, 0xB8793E, 25, 90 },
    { "obj_dummymonster", nullptr, 0xF2D9A0, 0xD0A060, 20, 100 },
    { "obj_gladdummy", nullptr, 0xF2D9A0, 0xD0A060, 20, 100 },
    { "obj_napstablook", nullptr, 0xF4F8FF, 0xA9C2F0, 30, 100 },
    { "obj_torielboss", "kneel", 0xFFF8EC, 0xA98AF0, 53, 62 },
    { "obj_torielboss", nullptr, 0xFFF8EC, 0xA98AF0, 24, 40 },
    // Snowdin
    { "obj_drakehead", nullptr, 0xE4F6FF, 0x7FC0F0, 20, 90 },
    { "obj_drakebody", nullptr, 0x8FCBF2, 0xF0C860, 30, 95 },
    { "obj_snowdrake", nullptr, 0xE4F6FF, 0x7FC0F0, 20, 90 },
    { "obj_chilldrake", nullptr, 0xE4F6FF, 0x7FC0F0, 20, 90 },
    { "obj_icecap", nullptr, 0x8FD8FF, 0xF2FAFF, 45, 70 },
    { "obj_jerry", nullptr, 0xE8E488, 0xB8BE62, 10, 90 },
    { "obj_gyftrothead", nullptr, 0x74C878, 0xE09070, 32, 48 },
    { "obj_gyftrot", nullptr, 0xE8A080, 0xC87858, 20, 90 },
    { "obj_lesserdoge", nullptr, 0xFFF6E0, 0xA8B8D0, 25, 60 },
    { "obj_movedogearms", nullptr, 0xF0E0D0, 0xF0E0D0, 0, 100 },
    { "obj_movedoge", nullptr, 0xF6EDE2, 0xE8A0B0, 30, 80 },
    { "obj_mandogax", nullptr, 0xC8D4E4, 0xA8865E, 40, 60 }, { "obj_womandogax", nullptr, 0xC8D4E4, 0xA8865E, 40, 60 },
    { "obj_mandog", nullptr, 0xFFF4DC, 0x9C86C8, 35, 60 },
    { "obj_womandog", nullptr, 0xFFF4DC, 0xC886A8, 35, 60 },
    { "obj_greatdog", nullptr, 0xFFF8E8, 0x9FB2CC, 14, 34 },
    { "obj_papyrus", nullptr, 0xFFF6E4, 0xF07858, 20, 60 },
    { "obj_glyde", nullptr, 0xC8E8FF, 0x7F9CE8, 10, 90 },
    // Waterfall
    { "obj_aaronbody", nullptr, 0xD8986A, 0x5FC07A, 45, 65 },
    { "obj_aaron", nullptr, 0xD8986A, 0x5FC07A, 50, 85 },
    { "obj_tembody", "face", 0xFFF2E4, 0xFFF2E4, 0, 100 },
    { "obj_tem", nullptr, 0xFFF2E4, 0x8FB8F0, 40, 90 },
    { "obj_wosh", "duck", 0xF5E070, 0xF5B050, 20, 90 },
    { "obj_wosh", nullptr, 0x8FE0B0, 0x58A0E0, 25, 90 },
    { "obj_agentbody", nullptr, 0x6FE0F0, 0x48A8D8, 20, 90 },
    { "obj_shyren", nullptr, 0x9FE8F0, 0x6FA0E8, 20, 90 },
    { "obj_maddum", nullptr, 0xF6D090, 0xE08850, 20, 100 },
    // Undyne: her armour, her sweater, and the pieces left behind at the end
    { "obj_undyne", "hair", 0xF04848, 0xC83040, 10, 90 }, { "obj_npc_marker", "undyneb_hair", 0xF04848, 0xC83040, 10, 90 },
    { "obj_undyne", "face", 0x68B8E8, 0x4A94CC, 20, 90 }, { "obj_npc_marker", "undyneb_face", 0x68B8E8, 0x4A94CC, 20, 90 },
    { "obj_undyne", "spear", 0x8FF0F8, 0x58D0E8, 10, 90 },
    { "obj_undynebody2", nullptr, 0x68B8E8, 0x5878C8, 10, 70 },
    { "obj_undynex", "eyebeam", 0, NO_TINT },
    { "obj_undyne", "pants", 0x7888B8, 0x5A6CA0, 10, 90 }, { "obj_npc_marker", "undyneb_pants", 0x7888B8, 0x5A6CA0, 10, 90 },
    { "obj_undyne", nullptr, 0xC4D4EA, 0x8098C0, 10, 90 }, { "obj_npc_marker", "undyneb", 0xC4D4EA, 0x8098C0, 10, 90 },
    // Hotland
    { "obj_vulkinbody", "lava", 0xFFD850, 0xFF8030, 10, 90 },
    { "obj_vulkinbody", nullptr, 0xFF9A50, 0xE85838, 15, 90 },
    { "obj_vulkincloud", nullptr, 0xFFD0B0, 0xFFD0B0, 0, 100 },
    { "obj_tsunderplane", "hat", 0xFF90B0, 0xFF90B0, 0, 100 },
    { "obj_tsunderplane", nullptr, 0xDCECFF, 0xFFA8C0, 45, 100 },
    { "obj_pyropebody", "head", 0xFFE060, 0xFF7830, 15, 85 },
    { "obj_pyropebody", "foot", 0xF8D050, 0xE8A830, 10, 90 },
    { "obj_pyrope", nullptr, 0xE8A068, 0xD08050, 10, 90 },
    { "obj_barabody", "falchion", 0xE4ECF4, 0xB0C0D0, 10, 90 },
    { "obj_barabody", "head1", 0xF4C0D0, 0xC8A0C0, 20, 90 },
    { "obj_barabody", "head2", 0x9CE0C0, 0x80B0B8, 20, 90 },
    { "obj_barabody", "head3", 0xF0D090, 0xC0A890, 20, 90 },
    { "obj_barabody", "head4", 0xA8C8F8, 0x90A8D0, 20, 90 },
    { "obj_bara", nullptr, 0xB8C4D8, 0x8898B8, 10, 90 },
    { "obj_spiderb_body", "hair", 0xA070C8, 0x7850A8, 10, 90 },
    { "obj_spiderb_body", "eye", 0xF0E8FF, 0xF0E8FF, 0, 100 },
    { "obj_spiderb_body", "shirt", 0xF06888, 0xE05078, 10, 90 }, { "obj_spiderb_body", "pants", 0xF09060, 0xE06858, 10, 90 },
    { "obj_spiderb_body", "teapot", 0xF0D890, 0xD8B060, 10, 90 },
    { "obj_spiderb", nullptr, 0xC898F0, 0xA070D8, 10, 90 },
    { "obj_questionasker", "alphyshelper", 0xF8D868, 0xFFFFFF, 40, 60 },
    { "obj_mettatonb", nullptr, 0xD0D4C0, 0xA0A890, 10, 90 },
    { "obj_sorrybody", "hat", 0xC89058, 0xA87040, 10, 90 },
    { "obj_sorry", nullptr, 0xF0C080, 0xD89058, 10, 90 },
    // CORE
    { "obj_finalfroggit", nullptr, 0x80E8C8, 0x40A8B0, 20, 100 },
    { "obj_whimsalot", nullptr, 0xF0B0D8, 0xA888F0, 15, 90 },
    { "obj_astigmatism", nullptr, 0xF8A878, 0xE06878, 15, 90 },
    { "obj_wizard", "orb", 0, NO_TINT },
    { "obj_wizard", "head", 0xF0E098, 0xD8C070, 10, 90 },
    { "obj_wizard", nullptr, 0x9880F0, 0x6858D0, 10, 90 },
    { "obj_finalknight", "helmet", 0xF0D080, 0xC8A050, 10, 90 },
    { "obj_finalknight", "dragon", 0xE0E4F4, 0x98A4D0, 10, 90 },
    { "obj_finalknight", nullptr, 0xA8A0E0, 0x7878C0, 10, 90 },
    { "obj_mettb_body", "leg", 0xE8D8F0, 0xF060B0, 45, 70 },
    { "obj_mettb_body", "heart", 0xFF70B8, 0xFF70B8, 0, 100 },
    { "obj_mettb_body", "upperbody", 0xF898D0, 0xE868B0, 10, 90 },
    { "obj_mettb_body", "arm", 0xD8D8E8, 0xF4ECF8, 10, 90 },
    { "obj_mettb_body", "face", 0xE0D0F8, 0xF8ECF8, 10, 60 },
    { "obj_mneo_body", "burst", 0xFFE080, 0xFF90C0, 10, 90 },
    { "obj_mneo_body", "face", 0xE0D0F8, 0xF8ECF8, 10, 60 },
    { "obj_mneo_body", nullptr, 0xE8D8F0, 0xF070B8, 10, 90 },
    // Hard mode
    { "obj_parsnik", nullptr, 0x7FD070, 0xF0D890, 15, 60 },
    { "obj_moldessa", nullptr, 0xE0F0A0, 0x80C088, 10, 90 },
    // True Lab
    { "obj_memoryhead", nullptr, 0xD8E8E0, 0x90B8A8, 10, 90 },
    { "obj_lemonbread", nullptr, 0xF0E890, 0xC0C070, 10, 90 },
    { "obj_reaperbird", nullptr, 0xD0D8E8, 0x9090B8, 10, 90 },
    { "obj_endogeny", nullptr, 0xF0F0F8, 0xA8B0C8, 20, 90 },
    { "obj_snowdrakemom", nullptr, 0xD8F0FF, 0x90B8D8, 10, 90 },
    // New Home
    { "obj_asgoreb_body", "head", 0xF8E080, 0xFFF6E4, 30, 60 },
    { "obj_asgoreb_body", "cape", 0xA888E8, 0x7858C0, 10, 90 }, { "obj_asgoreb_body", "dress", 0xA888E8, 0x7858C0, 10, 90 },
    { "obj_asgoreb_body", "feet", 0xFFF6E4, 0xFFF6E4, 0, 100 },
    { "obj_asgoreb_body", nullptr, 0xF4D070, 0xC89C48, 10, 90 },
    { "obj_asgorespear", nullptr, 0xF4D070, 0xF0D8A0, 10, 90 },
    { "obj_sansb_body", "face", 0xFFFFFF, 0xFFFFFF, 0, 100 }, { "obj_sansb_body", "blueeye", 0, NO_TINT }, { "obj_sansb_body", "strike", 0, NO_TINT }, { "obj_sansb_body", "legs", 0xE8E8F0, 0xF0A8C0, 60, 90 },
    { "obj_sansb_body", nullptr, 0x78B0F0, 0x5890D8, 10, 90 },
    { "obj_asriel_body", "head", 0xFFFCF0, 0xFFFCF0, 0, 100 }, { "obj_asriel_body", "locket", 0xF4D070, 0xF4D070, 0, 100 }, { "obj_asriel_body", "feet", 0xFFFCF0, 0xFFFCF0, 0, 100 },
    { "obj_asriel_body", nullptr, 0xB098F0, 0x8868D0, 10, 90 },
    { "obj_ripoff", nullptr, 0, NO_TINT },
};
#define PALETTE_COUNT ((int32_t) (sizeof(PALETTES) / sizeof(*PALETTES)))

// Enemies that never show wear: the damage there is scripted, or the sprites already change with it.
static const char* const NO_WEAR[] = {
    "obj_napstablook", "obj_maddummy", "obj_mettaton", "obj_mkid", "obj_ripoff", "obj_asriel", "obj_sans", "obj_lemonbread", "obj_reaperbird", "obj_snowdrakemom",
    "obj_memoryhead", "obj_endogeny", "obj_battlebomb", "obj_sosorry", "obj_undyne_ex",
};

typedef struct { uint32_t ids[5]; int32_t stage; } WearSlot;
static WearSlot gWear[3];
static uint32_t gTpagCount;    // sprites made at runtime get higher numbers and are left alone
static struct { char* key; bool value; }* gPackObjects; // enemies the colour mod has painted: what it left white in them is meant to be white
static int32_t* gTpagSprite;   // tpag -> sprite index, -1 = none
static int8_t* gTpagGrey;      // tpag -> 0 unknown, 1 line art, 2 coloured
static bool* gTpagCleared;     // clearSurround has looked at it
static int32_t gGridSprite;    // spr_battlebg
static int16_t* gTpagPalette;  // tpag -> palette it was last drawn with + 1, for the dust after a defeat
static int16_t gLastDust;      // palette of the last sprite seen turning to dust, for its loose pixels

static struct { const char* object; int32_t stage, slot, drawn; uint32_t seed; bool on, dust, title, attack; } gNow; // the instance being drawn

static const Palette* findPalette(const char* object, int32_t tpag) {
    const char* sprite = gTpagSprite[tpag] >= 0 ? gRun->dataWin->sprt.sprites[gTpagSprite[tpag]].name : "";
    repeat(PALETTE_COUNT, i) {
        if (startsWith(object, PALETTES[i].object) && (PALETTES[i].sprite == nullptr || strstr(sprite, PALETTES[i].sprite) != nullptr)) return PALETTES[i].bottom == NO_TINT ? nullptr : &PALETTES[i];
    }
    return nullptr;
}

// The sprite's pixels as they are on its texture page (RGBA), or null. The caller frees them.
uint8_t* VisualExtras_readPixels(Renderer* renderer, const TexturePageItem* tpag) {
    GLRenderer* gl = (GLRenderer*) renderer;
    if (0 > tpag->texturePageId || 1 > tpag->sourceWidth || 1 > tpag->sourceHeight || !GLRenderer_ensureTextureLoaded(gl, (uint32_t) tpag->texturePageId)) return nullptr;
    uint8_t* pixels = safeMalloc((size_t) tpag->sourceWidth * (size_t) tpag->sourceHeight * 4);
    GLint previous;
    GLuint fbo;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &previous);
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, gl->glTextures[tpag->texturePageId], 0);
    bool readable = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    if (readable) glReadPixels(tpag->sourceX, tpag->sourceY, tpag->sourceWidth, tpag->sourceHeight, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) previous);
    glDeleteFramebuffers(1, &fbo);
    if (readable) return pixels;
    free(pixels);
    return nullptr;
}

static uint8_t* readPixels(const TexturePageItem* tpag) { return VisualExtras_readPixels(gRun->renderer, tpag); }

// Judged once per picture: more than a few per cent of saturated pixels = it already has its colours.
static bool isLineArt(int32_t tpagIndex) {
    if (gTpagGrey[tpagIndex] != 0) return gTpagGrey[tpagIndex] == 1;
    gTpagGrey[tpagIndex] = 2;
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[tpagIndex];
    uint8_t* pixels = readPixels(tpag);
    if (pixels == nullptr) return false;
    int32_t opaque = 0, coloured = 0;
    for (int32_t i = 0; i < tpag->sourceWidth * tpag->sourceHeight; i++) {
        const uint8_t* p = pixels + i * 4;
        if (p[3] < 128) continue;
        int32_t high = p[0] > p[1] ? p[0] : p[1], low = p[0] < p[1] ? p[0] : p[1];
        if (p[2] > high) high = p[2];
        if (p[2] < low) low = p[2];
        opaque++;
        if (high - low > 48) coloured++;
    }
    free(pixels);
    if (coloured * 20 <= opaque) gTpagGrey[tpagIndex] = 1;
    return gTpagGrey[tpagIndex] == 1;
}

// A few enemies (Papyrus, Gyftrot, Endogeny) are painted on an opaque black rectangle, which shows in front of a backdrop.
// Makes the black outside their outline see-through on the loaded texture; on a black battlefield that looks the same.
static void clearSurround(int32_t tpagIndex) {
    if (gTpagCleared[tpagIndex]) return;
    gTpagCleared[tpagIndex] = true;
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[tpagIndex];
    int32_t w = tpag->sourceWidth, h = tpag->sourceHeight, border = 0, black = 0, top = 0;
    uint8_t* pixels = readPixels(tpag);
    if (pixels == nullptr) return;
    #define BLACK(i) (pixels[(i) * 4 + 3] > 200 && pixels[(i) * 4] < 16 && pixels[(i) * 4 + 1] < 16 && pixels[(i) * 4 + 2] < 16)
    bool* outside = safeCalloc((size_t) w * (size_t) h, sizeof(bool));
    int32_t* stack = safeMalloc((size_t) w * (size_t) h * sizeof(int32_t));
    for (int32_t i = 0; i < w * h; i++) {
        int32_t x = i % w, y = i / w;
        if (x > 0 && y > 0 && x < w - 1 && y < h - 1) continue;
        border++;
        if (BLACK(i)) { black++; outside[i] = true; stack[top++] = i; }
    }
    if (black * 2 > border && w * h > 900) {
        while (top > 0) {
            int32_t i = stack[--top], x = i % w, y = i / w;
            const int32_t next[4] = { x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, y > 0 ? i - w : -1, y < h - 1 ? i + w : -1 };
            repeat(4, n) if (next[n] >= 0 && !outside[next[n]] && BLACK(next[n])) { outside[next[n]] = true; stack[top++] = next[n]; }
        }
        for (int32_t i = 0; i < w * h; i++) {
            int32_t x = i % w, y = i / w;
            bool edge = false; // one black pixel stays around the figure
            for (int32_t yy = y - 1; yy <= y + 1; yy++) for (int32_t xx = x - 1; xx <= x + 1; xx++) edge = edge || (xx >= 0 && yy >= 0 && xx < w && yy < h && !outside[yy * w + xx]);
            if (outside[i] && !edge) memset(pixels + i * 4, 0, 4);
        }
        GLint previous;
        glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous);
        glBindTexture(GL_TEXTURE_2D, ((GLRenderer*) gRun->renderer)->glTextures[tpag->texturePageId]);
        glTexSubImage2D(GL_TEXTURE_2D, 0, tpag->sourceX, tpag->sourceY, w, h, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        glBindTexture(GL_TEXTURE_2D, (GLuint) previous);
    }
    #undef BLACK
    free(stack); free(outside); free(pixels);
}

// The colour mod paints Asgore's face the gold of his hair, although it lies in shadow in the original. Darkens it: his face below the
// fringe nearly black, his beard a deep gold. Every picture with this head has it at a known place.
static void shadeAsgore(int32_t tpagIndex) {
    // From the front the fringe is an arc and all is measured from the head's corner. While he swings the spear his head turns: there
    // `x` is the middle of the face, `y` where the shadow begins and `beard` where the beard does.
    static const struct { const char* sprite; int32_t frame, x, y, beard; } heads[] = {
        { "spr_asgoreb_head1", -1, 0, 0, 0 }, { "spr_asgore_brandish", -1, 69, 3, 0 }, { "spr_asgore_bface", 2, 0, 9, 0 },
        { "spr_asgore_swipe_nospear", 0, 88, 45, 54 }, { "spr_asgore_swipe_nospear", 1, 87, 44, 53 }, { "spr_asgore_swipe_nospear", 2, 88, 45, 54 },
        { "spr_asgore_swipe_nospear", 3, 88, 45, 54 }, { "spr_asgore_swipe_nospear", 4, 90, 47, 56 }, { "spr_asgore_swipe_nospear", 5, 73, 26, 0 },
        { "spr_asgore_swipe_nospear", 6, 99, 46, 55 },
    };
    if (gTpagCleared[tpagIndex]) return;
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[tpagIndex];
    const Sprite* sprite = &gRun->dataWin->sprt.sprites[gTpagSprite[tpagIndex]];
    if (!startsWith(sprite->name, "spr_asgore")) return;
    gTpagCleared[tpagIndex] = true;
    int32_t found = -1;
    repeat((int32_t) (sizeof(heads) / sizeof(*heads)), i) {
        int32_t frame = heads[i].frame;
        if (strcmp(sprite->name, heads[i].sprite) != 0) continue;
        if (0 > frame || ((uint32_t) frame < sprite->textureCount && sprite->tpagIndices[frame] == tpagIndex)) found = (int32_t) i;
    }
    if (0 > found) return;
    uint8_t* pixels = readPixels(tpag);
    if (pixels == nullptr) return;
    bool turned = heads[found].beard != 0;
    repeat((int32_t) (tpag->sourceWidth * tpag->sourceHeight), i) {
        uint8_t* p = pixels + i * 4;
        int32_t x = (int32_t) i % tpag->sourceWidth + tpag->targetX, y = (int32_t) i / tpag->sourceWidth + tpag->targetY;
        bool in, beard;
        if (turned) {
            float side = fabsf((float) (x - heads[found].x));
            in = 14 > side && (float) y >= (float) heads[found].y + fmaxf(0, side - 8) * 0.5f && heads[found].y + 18 > y;
            beard = y >= heads[found].beard;
        } else {
            x -= heads[found].x; y -= heads[found].y;
            float side = fabsf((float) x - 23), fringe = side > 8 ? 26.9f + (side - 8) * 0.6f : 28.5f - side * side / 40;
            in = 23 >= side && 44 >= y && (float) y > fringe;
            beard = y >= 36;
        }
        if (!in || p[3] < 128 || p[0] != 228 || p[1] != 186 || p[2] != 0) continue;
        memcpy(p, beard ? (uint8_t[]) { 140, 112, 0 } : (uint8_t[]) { 38, 30, 20 }, 3);
    }
    GLint previous;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous);
    glBindTexture(GL_TEXTURE_2D, ((GLRenderer*) gRun->renderer)->glTextures[tpag->texturePageId]);
    glTexSubImage2D(GL_TEXTURE_2D, 0, tpag->sourceX, tpag->sourceY, tpag->sourceWidth, tpag->sourceHeight, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glBindTexture(GL_TEXTURE_2D, (GLuint) previous);
    free(pixels);
}

static uint32_t paletteAt(const Palette* p, float percent) {
    float t = p->to > p->from ? (percent - p->from) / (float) (p->to - p->from) : (percent >= p->from ? 1.0f : 0.0f);
    return mixColor(bgr(p->top, 1), bgr(p->bottom, 1), t < 0 ? 0 : t > 1 ? 1 : t);
}

// A sprite's draw call, in the terms of drawSpritePart
typedef struct { int32_t tpag; float left, top, w, h, x, y, xs, ys, angle, px, py; uint32_t color; float alpha; } Part;

static void drawPiece(const Part* p, float left, float top, float w, float h, uint32_t topColor, uint32_t bottomColor) {
    gReal->drawSpritePartColor(gRun->renderer, p->tpag, p->left + left, p->top + top, w, h, p->x + left * p->xs, p->y + top * p->ys, p->xs, p->ys, p->angle, p->px, p->py,
        topColor, topColor, bottomColor, bottomColor, p->alpha);
}

// ===[ Wear. After the game's own pictures of it: Toriel's robe, torn once from the hip, and the cut across Undyne's armour. A mark is
// one clean line that runs out thin, on what is worn or on the body, never on a face, and always in the same place. ]===

enum { RIP, CRACK }; // cloth, fur and skin tear; armour, bone and ice crack
// From the wide end to the thin one, in percent of the picture; `wide` counts steps of 2 battle pixels. stage 1: from two thirds of the
// HP, 2: from one third. A * at the end of a name: whatever follows.
typedef struct { const char* sprite; uint8_t kind, wide, x0, y0, x1, y1, stage; } Mark;
static const Mark OWN_MARKS[] = {
    { "spr_torielboss*", RIP, 2, 30, 80, 40, 70, 1 }, { "spr_torielboss*", RIP, 3, 78, 47, 38, 69, 2 }, { "spr_torielboss*", RIP, 2, 66, 85, 60, 77, 2 },
    { "spr_whimsun*", RIP, 2, 62, 60, 52, 70, 1 }, { "spr_whimsun*", RIP, 2, 45, 66, 40, 74, 2 }, { "spr_whimsun*", RIP, 2, 90, 62, 84, 68, 2 },
    { "spr_froglegs", RIP, 2, 32, 60, 22, 76, 1 }, { "spr_froglegs", RIP, 2, 74, 60, 66, 74, 2 }, { "spr_froghead", RIP, 2, 86, 38, 78, 50, 2 },
    { "spr_moldsmal", RIP, 2, 70, 25, 58, 50, 1 }, { "spr_moldsmal", RIP, 2, 35, 30, 25, 55, 2 }, { "spr_moldsmal", RIP, 2, 56, 60, 48, 80, 2 },
    { "spr_loox*", RIP, 2, 20, 58, 30, 72, 1 }, { "spr_loox*", RIP, 2, 84, 50, 74, 64, 2 },
    { "spr_vegetoid*", CRACK, 1, 72, 30, 78, 42, 1 }, { "spr_vegetoid*", CRACK, 1, 24, 32, 20, 46, 2 }, { "spr_vegetoid*", RIP, 2, 58, 86, 50, 94, 2 },
    { "spr_migosp*", RIP, 2, 66, 66, 50, 76, 1 }, { "spr_migosp*", RIP, 2, 40, 72, 34, 82, 2 },
    { "spr_dummybattle", RIP, 2, 70, 64, 56, 74, 1 }, { "spr_dummybattle", RIP, 3, 42, 64, 52, 78, 2 },
    { "spr_snowdrake_body", RIP, 2, 62, 80, 54, 88, 1 }, { "spr_snowdrake_body", RIP, 2, 46, 78, 50, 88, 2 },
    { "spr_icecap*", CRACK, 1, 52, 20, 48, 45, 1 }, { "spr_icecap*", CRACK, 1, 78, 45, 68, 60, 2 }, { "spr_icecap*", CRACK, 1, 20, 50, 32, 62, 2 },
    { "spr_jerry*", RIP, 2, 58, 28, 52, 42, 1 }, { "spr_jerry*", RIP, 2, 24, 62, 32, 72, 2 },
    { "spr_gyftrotbody", RIP, 2, 86, 66, 76, 76, 1 }, { "spr_gyftrotbody", RIP, 2, 66, 68, 60, 78, 2 },
    { "spr_lesserdoge*", CRACK, 1, 14, 45, 26, 60, 1 }, { "spr_lesserdoge*", RIP, 2, 78, 56, 58, 68, 2 }, { "spr_lesserdoge*", CRACK, 1, 30, 72, 22, 84, 2 },
    { "spr_movedogebody", RIP, 2, 64, 58, 50, 68, 1 }, { "spr_movedogebody", RIP, 2, 42, 60, 38, 70, 2 },
    { "spr_mandogax", CRACK, 1, 76, 56, 66, 67, 1 }, { "spr_womandogax", CRACK, 1, 26, 56, 34, 67, 1 },
    { "spr_greatdog*", CRACK, 1, 62, 42, 54, 56, 1 }, { "spr_greatdog*", RIP, 2, 66, 58, 42, 72, 2 }, { "spr_greatdog*", CRACK, 1, 20, 26, 30, 38, 2 },
    { "spr_papyrusboss*", CRACK, 1, 54, 36, 46, 45, 1 }, { "spr_papyrusboss*", CRACK, 1, 70, 34, 76, 41, 2 }, { "spr_papyrusboss*", CRACK, 1, 45, 66, 49, 74, 2 }, { "spr_papyrusboss*", RIP, 2, 44, 22, 38, 29, 2 },
    { "spr_glyde_body", RIP, 2, 30, 60, 18, 70, 1 }, { "spr_glyde_body", RIP, 2, 56, 78, 44, 88, 2 }, { "spr_glyde_body", RIP, 2, 12, 36, 24, 44, 2 },
    { "spr_aaronbody", RIP, 2, 58, 44, 44, 54, 1 }, { "spr_aaronbody", RIP, 2, 80, 62, 70, 72, 2 },
    { "spr_tembody", RIP, 2, 60, 74, 46, 86, 1 }, { "spr_tembody", RIP, 2, 34, 76, 40, 86, 2 },
    { "spr_woshbody", CRACK, 1, 66, 60, 60, 74, 1 }, { "spr_woshbody", CRACK, 1, 36, 50, 42, 64, 2 }, { "spr_woshbody", CRACK, 1, 56, 78, 48, 84, 2 },
    { "spr_shyren_hide", RIP, 2, 40, 45, 34, 60, 1 }, { "spr_shyren_hide", RIP, 2, 64, 30, 58, 48, 2 },
    { "spr_undyneb_armor", CRACK, 1, 32, 46, 42, 66, 1 }, { "spr_undyneb_armor", RIP, 3, 22, 12, 64, 88, 2 },
    { "spr_undyneb_pants", RIP, 2, 18, 46, 34, 66, 2 },
    { "spr_spiderb_pants", RIP, 2, 78, 32, 62, 44, 1 }, { "spr_spiderb_pants", RIP, 2, 26, 34, 38, 48, 2 }, { "spr_spiderb_shirt", RIP, 2, 86, 60, 68, 74, 2 },
    { "spr_tsunderplane", CRACK, 1, 50, 46, 60, 54, 1 }, { "spr_tsunderplane", CRACK, 1, 68, 24, 74, 38, 2 }, { "spr_tsunderplane", RIP, 2, 30, 74, 42, 68, 2 },
    { "spr_vulkinbody", CRACK, 1, 88, 62, 76, 78, 1 }, { "spr_vulkinbody", CRACK, 1, 26, 60, 36, 78, 2 }, { "spr_vulkinbody", CRACK, 1, 64, 82, 50, 90, 2 },
    { "spr_baraarmor", CRACK, 1, 60, 58, 52, 82, 1 }, { "spr_baraarmor", RIP, 2, 80, 50, 34, 84, 2 }, { "spr_baraarmor", CRACK, 1, 16, 30, 22, 52, 2 },
    { "spr_finalfroggit_body", RIP, 2, 80, 20, 72, 52, 1 }, { "spr_finalfroggit_body", RIP, 2, 18, 30, 26, 60, 2 },
    { "spr_whimsalot_body", RIP, 2, 48, 12, 38, 42, 1 }, { "spr_whimsalot_body", RIP, 2, 22, 12, 28, 46, 2 },
    { "spr_whimsalot_head", CRACK, 1, 80, 38, 70, 56, 1 }, { "spr_barafalchion", CRACK, 1, 64, 30, 40, 38, 2 }, { "spr_finalknight_helmet", CRACK, 1, 72, 38, 62, 56, 2 },
    { "spr_astigmatism_anim*", RIP, 2, 84, 45, 76, 60, 1 }, { "spr_astigmatism_anim*", RIP, 2, 14, 30, 26, 42, 2 }, { "spr_astigmatism_anim*", RIP, 2, 58, 86, 42, 92, 2 },
    { "spr_finalknight_body", RIP, 2, 82, 40, 64, 60, 1 }, { "spr_finalknight_body", RIP, 2, 34, 70, 48, 86, 2 }, { "spr_finalknight_body", CRACK, 1, 40, 20, 46, 32, 2 },
    { "spr_wizard_dress", RIP, 2, 66, 58, 50, 84, 1 }, { "spr_wizard_dress", RIP, 2, 30, 62, 38, 84, 2 }, { "spr_wizard_hat", RIP, 2, 58, 48, 46, 64, 2 },
    { "spr_asgoreb_armor", CRACK, 1, 86, 18, 76, 34, 1 }, { "spr_asgoreb_armor", CRACK, 1, 18, 18, 28, 34, 2 }, { "spr_asgoreb_armor", RIP, 2, 62, 58, 38, 84, 2 },
    { "spr_asgoreb_dress", RIP, 2, 64, 28, 54, 62, 2 }, { "spr_asgoreb_cape", RIP, 2, 84, 66, 78, 95, 1 }, { "spr_asgoreb_cape", RIP, 2, 16, 60, 24, 92, 2 },
    { "spr_asgore_swipe_nospear", CRACK, 1, 68, 19, 60, 24, 1 }, { "spr_asgore_swipe_nospear", RIP, 2, 48, 43, 46, 49, 2 },
    { "spr_moldessa_stem", RIP, 2, 62, 30, 48, 46, 1 }, { "spr_moldessa_stem", RIP, 2, 42, 50, 52, 64, 2 },
    { "spr_parsnik_head", CRACK, 1, 80, 38, 72, 54, 1 }, { "spr_parsnik_head", CRACK, 1, 20, 42, 28, 58, 2 },
    { "spr_migospel_body", RIP, 2, 72, 72, 50, 84, 1 }, { "spr_migospel_body", RIP, 2, 28, 78, 42, 90, 2 },
};

// An update pack can bring marks.txt, one mark on each line: sprite rip|crack wide x0 y0 x1 y1 stage. A name there takes the place of the
// same name in the list above; "sprite none" only removes it. # begins a comment. Returns how many lines count, -1 if any of them is wrong.
static Mark* gMarks = nullptr; // what is in use
static int32_t readMarks(const char* path, Mark** marks) {
    FILE* file = fopen(path, "rb");
    if (file == nullptr) return 0;
    char line[256];
    int32_t count = 0;
    while (count >= 0 && fgets(line, sizeof(line), file) != nullptr) {
        char name[64], kind[8];
        int32_t n[6], end = 0;
        size_t length = strlen(line);
        bool whole = length + 1 < sizeof(line) || line[length - 1] == '\n';
        line[strcspn(line, "#\r\n")] = 0;
        if (whole && line[strspn(line, " \t")] == 0) continue;
        int32_t fields = sscanf(line, "%63s %7s %d %d %d %d %d %d %n", name, kind, &n[0], &n[1], &n[2], &n[3], &n[4], &n[5], &end);
        Mark mark = { 0 };
        bool good = whole && 1000 > count;
        if (fields == 2 && strcmp(kind, "none") == 0) mark.stage = 255; // never reached
        else {
            good = good && fields == 8 && line[end] == 0 && (strcmp(kind, "rip") == 0 || strcmp(kind, "crack") == 0) && n[0] >= 1 && 4 >= n[0] && n[5] >= 1 && 2 >= n[5];
            for (int32_t i = 1; good && i < 5; i++) good = n[i] >= 0 && 100 >= n[i];
            if (good) mark = (Mark) { .kind = kind[0] == 'c' ? CRACK : RIP, .wide = (uint8_t) n[0], .x0 = (uint8_t) n[1], .y0 = (uint8_t) n[2], .x1 = (uint8_t) n[3], .y1 = (uint8_t) n[4], .stage = (uint8_t) n[5] };
        }
        if (!good) { count = -1; break; }
        count++;
        if (marks != nullptr) { mark.sprite = safeStrdup(name); arrput(*marks, mark); }
    }
    fclose(file);
    return count;
}

int32_t bs_probe_marks(const char* path) { return path != nullptr ? readMarks(path, nullptr) : 0; }

static int32_t gPackMarks = 0; // the first ones, whose names are ours to free
static void startMarks(const char* dataWinPath) {
    char path[1024];
    if (ExtrasPack_path(path, sizeof(path), dataWinPath, "marks.txt") && bs_probe_marks(path) > 0) readMarks(path, &gMarks);
    gPackMarks = (int32_t) arrlen(gMarks);
    repeat(sizeof(OWN_MARKS) / sizeof(*OWN_MARKS), i) {
        bool replaced = false;
        repeat(gPackMarks, j) replaced = replaced || strcmp(gMarks[j].sprite, OWN_MARKS[i].sprite) == 0;
        if (!replaced) arrput(gMarks, OWN_MARKS[i]);
    }
}

static void stopMarks(void) {
    repeat(gPackMarks, i) free((char*) gMarks[i].sprite);
    arrfree(gMarks);
    gMarks = nullptr;
    gPackMarks = 0;
}

#define MOST_MARKS 4
#define MOST_STEPS 64

// Where a picture's marks lie on it, worked out when it first needs them
typedef struct { uint8_t count; struct { uint16_t mark; uint8_t steps, base[3]; uint64_t on; } marks[MOST_MARKS]; } Marked;
static struct { int32_t key; Marked value; }* gMarked = nullptr;

static bool markFits(const Mark* mark, const char* sprite) {
    // These show their wounds themselves
    if (strstr(sprite, "kneel") != nullptr || strstr(sprite, "reallyhurt") != nullptr || strstr(sprite, "murdered") != nullptr || strstr(sprite, "suicide") != nullptr) return false;
    size_t length = strlen(mark->sprite);
    return mark->sprite[length - 1] == '*' ? strncmp(sprite, mark->sprite, length - 1) == 0 : strcmp(sprite, mark->sprite) == 0;
}

// Step `s` of a mark, in pixels of the whole picture. A crack swerves.
static void markStep(const Mark* mark, int32_t s, int32_t steps, float w, float h, float unit, float* x, float* y) {
    float t = steps > 1 ? (float) s / (float) (steps - 1) : 0, dx = (float) (mark->x1 - mark->x0) / 100 * w, dy = (float) (mark->y1 - mark->y0) / 100 * h;
    *x = (float) mark->x0 / 100 * w + dx * t;
    *y = (float) mark->y0 / 100 * h + dy * t;
    if (mark->kind != CRACK || s == 0) return;
    static const int8_t swerve[] = { 0, 1, 2, 1, 0, -1, 0, 1, 0, -1, -2, -1 };
    float off = (float) swerve[(s + mark->x0) % 12] * unit;
    if (fabsf(dx) >= fabsf(dy)) *y += off;
    else *x += off;
}

static const Marked* marksOf(int32_t tpagIndex, float unit) {
    ptrdiff_t slot = hmgeti(gMarked, tpagIndex);
    if (slot >= 0) return &gMarked[slot].value;
    Marked marked = { 0 };
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[tpagIndex];
    const char* name = gTpagSprite[tpagIndex] >= 0 ? gRun->dataWin->sprt.sprites[gTpagSprite[tpagIndex]].name : "";
    uint8_t* pixels = nullptr;
    repeat(arrlen(gMarks), i) {
        if (marked.count == MOST_MARKS || gMarks[i].stage > 2 || !markFits(&gMarks[i], name) || (pixels == nullptr && (pixels = readPixels(tpag)) == nullptr)) continue;
        float w = tpag->boundingWidth, h = tpag->boundingHeight;
        float along = fmaxf(fabsf((float) (gMarks[i].x1 - gMarks[i].x0)) * w, fabsf((float) (gMarks[i].y1 - gMarks[i].y0)) * h) / 100 / unit;
        int32_t steps = along >= MOST_STEPS ? MOST_STEPS : (int32_t) along + 2, sum[3] = { 0 }, solid = 0;
        uint64_t on = 0;
        repeat(steps, s) {
            float x, y;
            markStep(&gMarks[i], (int32_t) s, steps, w, h, unit, &x, &y);
            int32_t px = (int32_t) x - tpag->targetX, py = (int32_t) y - tpag->targetY;
            if (0 > px || 0 > py || px >= tpag->sourceWidth || py >= tpag->sourceHeight) continue;
            const uint8_t* p = pixels + (py * tpag->sourceWidth + px) * 4;
            if (p[3] < 128) continue;
            on |= 1ull << s;
            solid++;
            repeat(3, c) sum[c] += p[c];
        }
        if (solid == 0) continue;
        marked.marks[marked.count].mark = (uint16_t) i;
        marked.marks[marked.count].steps = (uint8_t) steps;
        repeat(3, c) marked.marks[marked.count].base[c] = (uint8_t) (sum[c] / solid);
        marked.marks[marked.count++].on = on;
    }
    free(pixels);
    hmput(gMarked, tpagIndex, marked);
    return &hmgetp(gMarked, tpagIndex)->value;
}

static void drawMarks(const Part* p, int32_t stage, bool painted) {
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[p->tpag];
    float unit = fabsf(p->ys) > 1.5f ? 1 : 2; // one step = 2 battle pixels, also while a monster squashes and stretches
    const Marked* marked = marksOf(p->tpag, unit);
    // This piece within the whole picture
    float ox = (float) tpag->targetX + p->left, oy = (float) tpag->targetY + p->top;
    #define DAB(dx, dy, dw, dh) do { \
        float l_ = floorf((dx) / unit) * unit - ox, t_ = floorf((dy) / unit) * unit - oy, r_ = l_ + (dw) * unit, b_ = t_ + (dh) * unit; \
        if (0 > l_) l_ = 0; \
        if (0 > t_) t_ = 0; \
        if (r_ > p->w) r_ = p->w; \
        if (b_ > p->h) b_ = p->h; \
        if (r_ > l_ && b_ > t_) { \
            if (light) gReal->drawRectangle(gRun->renderer, p->x + l_ * p->xs, p->y + t_ * p->ys, p->x + r_ * p->xs, p->y + b_ * p->ys, lit, p->alpha, false); \
            else drawPiece(p, l_, t_, r_ - l_, b_ - t_, 0x201418, 0x201418); \
        } \
    } while (0)
    repeat((int32_t) marked->count, i) {
        const Mark* mark = &gMarks[marked->marks[i].mark];
        int32_t steps = marked->marks[i].steps;
        // On black, as Toriel's robe is without colours, the game draws the tear white. In colour it is a paler shade there.
        const uint8_t* base = marked->marks[i].base;
        bool light = (painted ? 220 : 520) > base[0] * 3 + base[1] * 6 + base[2];
        uint32_t lit = painted ? (uint32_t) (base[0] + 62) | (uint32_t) (base[1] + 62) << 8 | (uint32_t) (base[2] + 70) << 16 : 0xFFFFFF;
        if (mark->stage > stage || (light && p->angle != 0)) continue;
        float w = tpag->boundingWidth, h = tpag->boundingHeight;
        bool flat = fabsf((float) (mark->x1 - mark->x0)) * w >= fabsf((float) (mark->y1 - mark->y0)) * h;
        repeat(steps, s) {
            if ((marked->marks[i].on >> s & 1) == 0) continue;
            float x, y, t = (float) s / (float) steps;
            markStep(mark, (int32_t) s, steps, w, h, unit, &x, &y);
            float wide = mark->kind == CRACK ? 1 : ceilf((float) mark->wide * (1 - t * t));
            DAB(x, y, flat ? 1 : wide, flat ? wide : 1);
            // One short branch, from the middle of a crack
            int32_t b = (int32_t) s - steps / 2;
            if (mark->kind == CRACK && stage == 2 && b > 0 && steps / 4 >= b) {
                markStep(mark, steps / 2, steps, w, h, unit, &x, &y);
                DAB(x + (flat ? 1.0f : (mark->x0 % 2 ? 1.0f : -1.0f)) * (float) b * unit, y + (float) b * unit * (flat ? 1.0f : 0.5f), 1, 1);
            }
        }
    }
    #undef DAB
}

// The one place where an enemy's sprite gets its look: every sprite draw of an instance in a battle passes through here,
// hookDrawSprite and hookDrawSpritePart only translate their arguments.
// Draws the sprite of the current instance with its palette and wear. False: draw it the normal way.
static bool drawStyled(Part p) {
    if (0 > p.tpag || (uint32_t) p.tpag >= gTpagCount) return false;
    const TexturePageItem* tpag = &gRun->dataWin->tpag.items[p.tpag];
    const Palette* palette = nullptr;
    bool covered = gTpagSprite[p.tpag] >= 0 && ExtrasPack_covers(gTpagSprite[p.tpag]); // has a replacement picture: no tint, but wear
    if (gBackdrop && !gTpagCleared[p.tpag] && (gNow.dust || findPalette(gNow.object, p.tpag) != nullptr)) clearSurround(p.tpag);
    if (covered) {
        shput(gPackObjects, (char*) gNow.object, true);
        shadeAsgore(p.tpag);
    }
    if (gExtras.coloredSprites && !covered && 0 > shgeti(gPackObjects, (char*) gNow.object) && isLineArt(p.tpag)) {
        if (gNow.dust) {
            int16_t known = gTpagPalette[p.tpag] != 0 ? gTpagPalette[p.tpag] : gLastDust;
            if (gTpagPalette[p.tpag] != 0) gLastDust = known;
            palette = known != 0 ? &PALETTES[known - 1] : nullptr;
        } else {
            palette = findPalette(gNow.object, p.tpag);
            if (palette != nullptr) gTpagPalette[p.tpag] = (int16_t) (palette - PALETTES + 1);
        }
    }
    int32_t stage = gNow.stage;
    if (palette == nullptr && stage == 0) return false;

    #define SHADE(percent) mulColor(p.color, palette == nullptr ? bgr(0xFFFFFF, 1) : paletteAt(palette, percent))
    float full = tpag->boundingHeight > 0 ? tpag->boundingHeight : 1;
    float from = 100 * (tpag->targetY + p.top) / full, to = 100 * (tpag->targetY + p.top + p.h) / full; // this piece within the whole picture
    if (palette == nullptr) {
        drawPiece(&p, 0, 0, p.w, p.h, SHADE(0), SHADE(0));
    } else {
        // Up to three bands: flat, blend, flat
        float stops[4] = { from, palette->from, palette->to, to };
        repeat(3, i) {
            float a = stops[i] < from ? from : stops[i], b = stops[i + 1] > to ? to : stops[i + 1];
            if (i == 0) a = from;
            if (i == 2) b = to;
            if (a >= b) continue;
            float y0 = (a - from) / 100 * full, y1 = (b - from) / 100 * full;
            uint32_t c0 = SHADE(a + 0.001f), c1 = SHADE(b - 0.001f);
            drawPiece(&p, 0, y0, p.w, y1 - y0, c0, c1);
        }
    }
    #undef SHADE
    if (stage > 0 && !gNow.dust) drawMarks(&p, stage, covered || palette != nullptr);
    return true;
}

// ===[ Signs on blue and orange attacks ]===

#define ATTACK_BLUE 16754964
#define ATTACK_ORANGE 4235519
enum { SIGN_NONE, SIGN_STILL, SIGN_MOVE };

static int32_t signOf(uint32_t color) {
    if (!gExtras.attackSigns || !gNow.attack) return SIGN_NONE;
    color &= 0xFFFFFF;
    return color == ATTACK_BLUE ? SIGN_STILL : color == ATTACK_ORANGE ? SIGN_MOVE : SIGN_NONE;
}

static void hookDrawRectangle(Renderer* renderer, float x1, float y1, float x2, float y2, uint32_t color, float alpha, bool outline) {
    gReal->drawRectangle(renderer, x1, y1, x2, y2, color, alpha, outline);
    int32_t sign = outline ? SIGN_NONE : signOf(color);
    if (sign == SIGN_NONE) return;
    if (x1 > x2) { float x = x1; x1 = x2; x2 = x; }
    if (y1 > y2) { float y = y1; y1 = y2; y2 = y; }
    if (sign == SIGN_STILL) {
        for (float y = y1 + 3; y + 1 < y2; y += 8) gReal->drawRectangle(renderer, x1, y, x2, y + 1, 0xFFFFFF, alpha, false);
    } else {
        for (float x = x1 + (x2 - x1 < 8 ? (x2 - x1) / 2 - 0.5f : 3); x + 1 <= x2; x += 8) gReal->drawRectangle(renderer, x, y1, x + 1, y2, 0xFFFFFF, alpha, false);
    }
}

// The same with a sprite: rows or columns of it once more, in white
static void signSprite(const Part* p, int32_t sign) {
    float scale = fabsf(sign == SIGN_STILL ? p->ys : p->xs), size = sign == SIGN_STILL ? p->h : p->w;
    if (0.01f > scale) return;
    float wide = fmaxf(1, 2 / scale), every = fmaxf(3, 8 / scale);
    for (float at = every / 2; at + wide <= size; at += every) {
        float left = sign == SIGN_STILL ? 0 : at, top = sign == SIGN_STILL ? at : 0;
        gReal->drawSpritePart(gRun->renderer, p->tpag, p->left + left, p->top + top, sign == SIGN_STILL ? p->w : wide, sign == SIGN_STILL ? wide : p->h,
            p->x + left * p->xs, p->y + top * p->ys, p->xs, p->ys, p->angle, p->px, p->py, 0xFFFFFF, p->alpha);
    }
}

static int32_t signOfSprite(int32_t tpagIndex, uint32_t color) {
    if (!gExtras.attackSigns || !gNow.attack || 0 > tpagIndex || (uint32_t) tpagIndex >= gTpagCount || 0 > gTpagSprite[tpagIndex]) return SIGN_NONE;
    const char* name = gRun->dataWin->sprt.sprites[gTpagSprite[tpagIndex]].name;
    return strcmp(name, "spr_bluesword") == 0 || strcmp(name, "spr_bluespear") == 0 ? SIGN_STILL : signOf(color);
}

static void hookDrawSprite(Renderer* renderer, int32_t tpagIndex, float x, float y, float originX, float originY, float xscale, float yscale, float angleDeg, uint32_t color, float alpha) {
    if (gBackdrop && tpagIndex >= 0 && (uint32_t) tpagIndex < gTpagCount && gTpagSprite[tpagIndex] == gGridSprite) return; // the green grid
    if (gNow.title) { // black becomes see-through: the logo is added onto the scene behind it
        renderer->vtable->gpuSetBlendMode(renderer, bm_add);
        gReal->drawSprite(renderer, tpagIndex, x, y, originX, originY, xscale, yscale, angleDeg, color, alpha);
        renderer->vtable->gpuSetBlendMode(renderer, bm_normal);
        return;
    }
    bool styled = false;
    if (gNow.on && tpagIndex >= 0 && (uint32_t) tpagIndex < gTpagCount) {
        const TexturePageItem* t = &renderer->dataWin->tpag.items[tpagIndex];
        if (t->targetWidth == t->sourceWidth && t->targetHeight == t->sourceHeight && drawStyled((Part) {
            tpagIndex, 0, 0, t->sourceWidth, t->sourceHeight, x + ((float) t->targetX - originX) * xscale, y + ((float) t->targetY - originY) * yscale,
            xscale, yscale, angleDeg, x, y, color, alpha })) styled = true;
    }
    if (!styled) gReal->drawSprite(renderer, tpagIndex, x, y, originX, originY, xscale, yscale, angleDeg, color, alpha);
    int32_t sign = signOfSprite(tpagIndex, color);
    if (sign == SIGN_NONE) return;
    const TexturePageItem* t = &renderer->dataWin->tpag.items[tpagIndex];
    signSprite(&(Part) { tpagIndex, 0, 0, t->sourceWidth, t->sourceHeight, x + ((float) t->targetX - originX) * xscale, y + ((float) t->targetY - originY) * yscale,
        xscale, yscale, angleDeg, x, y, color, alpha }, sign);
}

static void hookDrawSpritePart(Renderer* renderer, int32_t tpagIndex, float srcOffX, float srcOffY, float srcW, float srcH, float x, float y, float xscale, float yscale, float angleDeg, float pivotX, float pivotY, uint32_t color, float alpha) {
    if (!gNow.on || !drawStyled((Part) { tpagIndex, srcOffX, srcOffY, srcW, srcH, x, y, xscale, yscale, angleDeg, pivotX, pivotY, color, alpha })) gReal->drawSpritePart(renderer, tpagIndex, srcOffX, srcOffY, srcW, srcH, x, y, xscale, yscale, angleDeg, pivotX, pivotY, color, alpha);
    int32_t sign = signOfSprite(tpagIndex, color);
    if (sign != SIGN_NONE) signSprite(&(Part) { tpagIndex, srcOffX, srcOffY, srcW, srcH, x, y, xscale, yscale, angleDeg, pivotX, pivotY, color, alpha }, sign);
}

static void updateWear(void) {
    memset(gWear, 0, sizeof(gWear));
    if (!gExtras.damagedSprites || !inRoom("room_battle")) return;
    repeat(3, i) {
        if (globalReal("monster", i) != 1) continue;
        int32_t id = (int32_t) globalReal("monsterinstance", i);
        Instance* monster = hmget(gRun->instancesById, id);
        if (monster == nullptr || monster->destroyed || 0 > monster->objectIndex) continue;
        const char* object = gRun->dataWin->objt.objects[monster->objectIndex].name;
        bool skip = false;
        repeat(sizeof(NO_WEAR) / sizeof(*NO_WEAR), n) skip = skip || startsWith(object, NO_WEAR[n]);
        double hp = globalReal("monsterhp", i), max = globalReal("monstermaxhp", i);
        if (skip || max <= 0 || hp > max * 0.66 || hp <= 0) continue;
        gWear[i].stage = hp > max * 0.33 ? 1 : 2;
        gWear[i].ids[0] = monster->instanceId;
        static const char* const parts[] = { "mypart1", "mypart2", "mypart3", "mypart4" };
        repeat(4, n) gWear[i].ids[n + 1] = (uint32_t) selfReal(monster, parts[n], 0);
    }
}

void VisualExtras_beginInstance(Runner* runner, Instance* inst) {
    if (gRun != runner || (!gExtras.coloredSprites && !gExtras.damagedSprites && !gExtras.attackSigns && !gExtras.itemInfo && !gBackdrop && gTitleArea == AREA_NONE) || 0 > inst->objectIndex) return;
    memset(&gNow, 0, sizeof(gNow));
    gNow.object = runner->dataWin->objt.objects[inst->objectIndex].name;
    if (inRoom("room_introimage")) {
        gNow.title = gTitleArea != AREA_NONE && strcmp(gNow.object, "obj_titleimage") == 0;
        return;
    }
    gNow.attack = strstr(gNow.object, "laser") != nullptr; // also outside of battles
    if (!inRoom("room_battle")) return;
    // Bullets; and lasers, bones and Asgore's spear, which are objects of their own. Not the souls, menus and talk in the same colours.
    gNow.attack = gNow.attack || startsWith(gNow.object, "blt_") || strstr(gNow.object, "bone") != nullptr
        || strstr(gNow.object, "spearswipe") != nullptr || strstr(gNow.object, "bullet") != nullptr;
    repeat(3, i) repeat(5, n) if (gWear[i].stage > 0 && gWear[i].ids[n] == inst->instanceId) { gNow.stage = gWear[i].stage; gNow.slot = i; }
    // Undyne's limbs and Asgore while he swings, in fights that they have alone
    if (strcmp(gNow.object, "obj_npc_marker") == 0 || strcmp(gNow.object, "obj_asgore_spearswipe") == 0) gNow.stage = gWear[0].stage;
    gNow.dust = startsWith(gNow.object, "obj_vaporized") || startsWith(gNow.object, "obj_whtpxlgrav") || strcmp(gNow.object, "obj_spared") == 0;
    gNow.on = gNow.stage > 0 || gExtras.coloredSprites || gBackdrop;
}

// ===[ What an item does, in battle ]===

// From the game's own INFO text: * "Nice Cream" - Heals 15 HP&* Instead of ...  Its second half fits on the empty line under the items.
static bool itemEffect(int32_t item, char* out, size_t size) {
    VMContext* ctx = gRun->vmContext;
    BuiltinFunc findValue = VM_findBuiltin(ctx, "ds_map_find_value");
    int32_t map = shget(gGlobals, "text_data_en"), language = shget(gGlobals, "language");
    if (findValue == nullptr || 0 > map || 0 > language) return false;
    RValue chosen = Instance_getSelfVar(ctx->globalScopeInstance, language);
    if (chosen.type == RVALUE_STRING && chosen.string != nullptr && strcmp(chosen.string, "en") != 0) return false;
    char key[32];
    snprintf(key, sizeof(key), "item_desc_%d_0", item);
    RValue args[2] = { Instance_getSelfVar(ctx->globalScopeInstance, map), RValue_makeString(key) };
    RValue found = findValue(ctx, args, 2);
    const char* text = found.type == RVALUE_STRING && found.string != nullptr ? strchr(found.string, '"') : nullptr;
    if (text != nullptr) text = strchr(text + 1, '"');
    if (text != nullptr) {
        text++;
        text += strspn(text, " -*&\n");
        snprintf(out, size, "%.*s", (int) strcspn(text, "&^/\n"), text);
    }
    RValue_free(&found);
    return text != nullptr && out[0] != 0;
}

static void drawItemEffect(void) {
    double page = globalReal("bmenuno", -1);
    if (gInfoDrawn == gTick || page < 3 || page >= 4 || globalReal("myfight", -1) != 0 || globalReal("mnfight", -1) != 0) return;
    int32_t place = (int32_t) (globalReal("bmenucoord", 3) + (page - 3) * 8), item = (int32_t) globalReal("item", place), font = assetId("fnt_main");
    char text[18]; // up to PAGE 1
    if (0 >= item || 0 > font || !itemEffect(item, text, sizeof(text))) return;
    gInfoDrawn = gTick;
    Renderer* r = gRun->renderer;
    int32_t wasFont = r->drawFont, wasHalign = r->drawHalign, wasValign = r->drawValign;
    r->drawFont = font;
    r->drawHalign = r->drawValign = 0;
    for (int32_t i = 0; text[i] != 0; i++) { // on the grid of the menu's own letters
        char letter[2] = { text[i], 0 };
        if (letter[0] != ' ') gReal->drawTextColor(r, letter, 100 + 16.0f * (float) i, 334, 1, 1, 0, 0xA0A0A0, 0xA0A0A0, 0xA0A0A0, 0xA0A0A0, 1, -1);
    }
    r->drawFont = wasFont; r->drawHalign = wasHalign; r->drawValign = wasValign;
}

void VisualExtras_endInstance(Runner* runner) {
    if (gRun == runner && gExtras.itemInfo && gNow.object != nullptr && strstr(gNow.object, "WRITER") != nullptr && inRoom("room_battle")) drawItemEffect();
    gNow.on = gNow.title = gNow.attack = false;
}

// ===[ Battle Dojo ]===

typedef struct { const char* name; int32_t area; BSDojoKind kind; int32_t group; const char* room; } DojoEntry;
#define REGULAR BS_DOJO_REGULAR
#define MINI BS_DOJO_MINI
#define MAIN BS_DOJO_MAIN
#define SECRET BS_DOJO_SECRET
#define GENOCIDE BS_DOJO_GENOCIDE
static const DojoEntry DOJO[] = {
    { "Froggit", BS_TITLE_RUINS, REGULAR, 4, "room_ruins5" },
    { "Whimsun", BS_TITLE_RUINS, REGULAR, 5, "room_ruins5" },
    { "Moldsmal", BS_TITLE_RUINS, REGULAR, 7, "room_ruins5" },
    { "Froggit + Whimsun", BS_TITLE_RUINS, REGULAR, 6, "room_ruins8" },
    { "Moldsmal x3", BS_TITLE_RUINS, REGULAR, 8, "room_ruins8" },
    { "Loox", BS_TITLE_RUINS, REGULAR, 13, "room_ruins12" },
    { "Vegetoid", BS_TITLE_RUINS, REGULAR, 18, "room_ruins12" },
    { "Migosp + Vegetoid", BS_TITLE_RUINS, REGULAR, 12, "room_ruins12" },
    { "Loox + Vegetoid + Migosp", BS_TITLE_RUINS, REGULAR, 15, "room_ruins12" },
    { "Dummy", BS_TITLE_RUINS, REGULAR, 2, "room_ruins3" },
    { "Napstablook", BS_TITLE_RUINS, MINI, 20, "room_ruins9" },
    { "Toriel", BS_TITLE_RUINS, MAIN, 22, "room_basement4" },

    { "Snowdrake + Chilldrake", BS_TITLE_SNOWDIN, REGULAR, 30, "room_tundra4" },
    { "Icecap", BS_TITLE_SNOWDIN, REGULAR, 32, "room_tundra4" },
    { "Jerry", BS_TITLE_SNOWDIN, REGULAR, 34, "room_tundra4" },
    { "Icecap + Jerry", BS_TITLE_SNOWDIN, REGULAR, 35, "room_tundra4" },
    { "Icecap + Jerry + Chilldrake", BS_TITLE_SNOWDIN, REGULAR, 36, "room_tundra4" },
    { "Gyftrot", BS_TITLE_SNOWDIN, REGULAR, 28, "room_tundra_iceexit" },
    { "Lesser Dog", BS_TITLE_SNOWDIN, REGULAR, 24, "room_tundra_lesserdog" },
    { "Doggo", BS_TITLE_SNOWDIN, MINI, 23, "room_tundra5" },
    { "Dogamy and Dogaressa", BS_TITLE_SNOWDIN, MINI, 25, "room_tundra_xoxosmall" },
    { "Greater Dog", BS_TITLE_SNOWDIN, MINI, 26, "room_tundra_poffzone" },
    { "Glyde", BS_TITLE_SNOWDIN, SECRET, 135, "room_tundra_dangerbridge" },
    { "Papyrus", BS_TITLE_SNOWDIN, MAIN, 27, "room_fogroom" },

    { "Aaron", BS_TITLE_WATERFALL, REGULAR, 40, "room_water12" },
    { "Temmie", BS_TITLE_WATERFALL, REGULAR, 41, "room_water16" },
    { "Woshua", BS_TITLE_WATERFALL, REGULAR, 43, "room_water12" },
    { "Moldsmal + Moldbygg", BS_TITLE_WATERFALL, REGULAR, 42, "room_water12" },
    { "Woshua + Aaron", BS_TITLE_WATERFALL, REGULAR, 54, "room_water12" },
    { "Woshua + Moldbygg", BS_TITLE_WATERFALL, REGULAR, 55, "room_water12" },
    { "Shyren", BS_TITLE_WATERFALL, MINI, 44, "room_water15" },
    { "Mad Dummy", BS_TITLE_WATERFALL, MINI, 45, "room_water_trashzone2" },
    { "Undyne", BS_TITLE_WATERFALL, MAIN, 47, "room_water_undynefinal" },
    { "Undyne the Undying", BS_TITLE_WATERFALL, GENOCIDE, 92, "room_water_undynefinal" },

    { "Vulkin", BS_TITLE_HOTLAND, REGULAR, 51, "room_fire6" },
    { "Tsunderplane", BS_TITLE_HOTLAND, REGULAR, 50, "room_fire6" },
    { "Pyrope", BS_TITLE_HOTLAND, REGULAR, 52, "room_fire6" },
    { "Tsunderplane + Vulkin", BS_TITLE_HOTLAND, REGULAR, 77, "room_fire6" },
    { "Pyrope x2", BS_TITLE_HOTLAND, REGULAR, 78, "room_fire6" },
    { "Vulkin x2", BS_TITLE_HOTLAND, REGULAR, 79, "room_fire6" },
    { "Royal Guards 01 and 02", BS_TITLE_HOTLAND, MINI, 49, "room_fire_boysnightout" },
    { "Muffet", BS_TITLE_HOTLAND, MINI, 56, "room_fire_spider" },
    { "Mettaton (quiz)", BS_TITLE_HOTLAND, MINI, 48, "room_fire_lab1" },
    { "Mettaton (box form)", BS_TITLE_HOTLAND, MINI, 80, "room_fire_lab1" },
    { "So Sorry", BS_TITLE_HOTLAND, SECRET, 140, "room_fire_sorry" },

    { "Final Froggit", BS_TITLE_CORE, REGULAR, 61, "room_fire_core2" },
    { "Whimsalot", BS_TITLE_CORE, REGULAR, 63, "room_fire_core2" },
    { "Astigmatism", BS_TITLE_CORE, REGULAR, 62, "room_fire_core2" },
    { "Madjick", BS_TITLE_CORE, REGULAR, 59, "room_fire_core2" },
    { "Knight Knight", BS_TITLE_CORE, REGULAR, 60, "room_fire_core2" },
    { "Final Froggit + Astigmatism + Whimsalot", BS_TITLE_CORE, REGULAR, 67, "room_fire_core2" },
    { "Knight Knight + Madjick", BS_TITLE_CORE, MINI, 68, "room_fire_core2" },
    { "Royal Guards 03 and 04", BS_TITLE_CORE, MINI, 76, "room_fire_core2" },
    { "Mettaton EX", BS_TITLE_CORE, MAIN, 81, "room_fire_core_metttest" },
    { "Mettaton NEO", BS_TITLE_CORE, GENOCIDE, 94, "room_fire_core_metttest" },

    { "Migospel", BS_TITLE_RUINS, REGULAR, 121, "room_ruins12" },
    { "Parsnik", BS_TITLE_RUINS, REGULAR, 122, "room_ruins12" },
    { "Moldessa x2", BS_TITLE_RUINS, REGULAR, 123, "room_ruins12" },
    { "Astigmatism + Migospel + Moldessa", BS_TITLE_RUINS, REGULAR, 133, "room_ruins12" },

    { "Memoryhead x3", BS_TITLE_TRUE_LAB, MINI, 85, "room_truelab_operatingroom" },
    { "Lemon Bread", BS_TITLE_TRUE_LAB, MINI, 82, "room_truelab_shower" },
    { "Reaper Bird", BS_TITLE_TRUE_LAB, MINI, 83, "room_truelab_fan" },
    { "Endogeny", BS_TITLE_TRUE_LAB, MINI, 86, "room_truelab_fan" },

    { "Asgore", BS_TITLE_NEW_HOME, MAIN, 101, "room_castle_barrier" },
    { "Sans", BS_TITLE_NEW_HOME, GENOCIDE, 95, "room_sanscorridor" },
    { "Asriel Dreemurr", BS_TITLE_NEW_HOME, MAIN, 255, "room_castle_barrier" },
};
#define DOJO_COUNT ((int32_t) (sizeof(DOJO) / sizeof(*DOJO)))

static struct {
    int32_t* battles;
    int32_t count, won, level;
    bool heal, begun, inBattle, active;
    bool carried; // hp and items are from the fight before
    double hp, items[8];
} gDojo;

int32_t bs_dojo_count(void) { return DOJO_COUNT; }

BSDojoBattle bs_dojo_battle(int32_t index) {
    static const char* const areas[BS_TITLE_COUNT] = { "", "Ruins", "Snowdin", "Waterfall", "Hotland", "CORE", "New Home", "True Lab" };
    if (0 > index || index >= DOJO_COUNT) return (BSDojoBattle) { "", "", BS_DOJO_REGULAR };
    return (BSDojoBattle) { DOJO[index].name, areas[DOJO[index].area], DOJO[index].kind };
}

static void dojoStop(void) {
    free(gDojo.battles);
    gDojo.battles = nullptr;
    gDojo.active = false; // won stays readable
}

bool bs_dojo_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, const int32_t* battles, int32_t count, int32_t level, bool healBetween) {
    if (bs_is_running() || battles == nullptr || count < 1 || count > BS_DOJO_MAX) return false;
    repeat(count, i) if (0 > battles[i] || battles[i] >= DOJO_COUNT) return false;
    dojoStop();
    memset(&gDojo, 0, sizeof(gDojo));
    gDojo.battles = safeMalloc((size_t) count * sizeof(*battles));
    memcpy(gDojo.battles, battles, (size_t) count * sizeof(*battles));
    gDojo.count = count;
    gDojo.level = level < 1 ? 1 : level > 20 ? 20 : level;
    gDojo.heal = healBetween;
    gDojo.active = true;
    if (bs_start(dataWinPath, scratchPath, hostFramebuffer)) {
        if (gExtrasOn) return true;
        bs_stop();
    }
    dojoStop();
    return false;
}

uint32_t Bridge_dojoRules(void); // bs_bridge.c

static void dojoBegin(Runner* runner) {
    // wstrength / adef are what the game's own equip scripts set for these items
    static const struct { int16_t weapon, strength, armor, defense, items[8]; } kits[BS_TITLE_COUNT] = {
        [BS_TITLE_RUINS] = { 13, 3, 12, 3, { 11, 7, 7, 1, 1, 1 } }, // Toy Knife, Faded Ribbon; pie, donuts, candy
        [BS_TITLE_SNOWDIN] = { 13, 3, 15, 7, { 11, 21, 21, 21, 17, 17 } }, // Toy Knife, Bandanna; Cinnamon Bunnies, Nice Cream
        [BS_TITLE_WATERFALL] = { 25, 7, 24, 10, { 11, 35, 35, 37, 37, 41 } }, // Ballet Shoes, Tutu; Astronaut Food, Crab Apples, Sea Tea
        [BS_TITLE_HOTLAND] = { 47, 10, 46, 11, { 40, 40, 40, 42, 42, 41, 39 } }, // Burnt Pan, Apron; Glamburgers, Starfaits, Sea Tea, Hot Cat
        [BS_TITLE_CORE] = { 49, 12, 48, 12, { 61, 61, 43, 43, 43, 42, 42, 41 } }, // Empty Gun, Cowboy Hat; Face Steaks, Heroes, Starfaits, Tea
        [BS_TITLE_NEW_HOME] = { 51, 15, 50, 15, { 11, 61, 61, 43, 43, 43, 42, 36 } }, // Worn Dagger, Heart Locket; Pie, Steaks, Heroes, Noodles
        [BS_TITLE_TRUE_LAB] = { 51, 15, 50, 15, { 61, 61, 43, 43, 58, 58, 62, 36 } },
    };
    static const int32_t xpForLevel[21] = { 0, 0, 10, 30, 70, 120, 200, 300, 500, 800, 1200, 1700, 2500, 3500, 5000, 7000, 10000, 15000, 25000, 50000, 99999 };
    const DojoEntry* entry = &DOJO[gDojo.battles[gDojo.won]];
    int32_t lv = gDojo.level, script = assetId("SCR_GAMESTART"), battleRoom = assetId("room_battle"), currentRoom = assetId(entry->room);
    Instance* time = firstInstance("obj_time");
    if (0 > script || 0 > battleRoom || 0 > currentRoom || time == nullptr) {
        logError("Battle Dojo: this data.win lacks something it needs\n");
        runner->shouldExit = true;
        return;
    }
    RValue result = VM_executeCode(runner->vmContext, runner->dataWin->scpt.scripts[script].codeId, time, nullptr, CODE_NOT_RELATED_TO_EVENTS, CODE_NOT_RELATED_TO_EVENTS, CODE_NOT_RELATED_TO_EVENTS, 0);
    RValue_free(&result);

    setGlobal("charname", -1, RValue_makeString("Frisk"));
    setGlobal("lv", -1, RValue_makeReal(lv));
    setGlobal("xp", -1, RValue_makeReal(xpForLevel[lv]));
    setGlobal("maxhp", -1, RValue_makeReal(lv == 20 ? 99 : 16 + 4 * lv));
    bool carry = gDojo.carried && !gDojo.heal;
    setGlobal("hp", -1, RValue_makeReal(carry ? gDojo.hp : lv == 20 ? 99 : 16 + 4 * lv));
    setGlobal("at", -1, RValue_makeReal(lv == 20 ? 30 : 8 + 2 * lv));
    setGlobal("df", -1, RValue_makeReal(lv == 20 ? 30 : 9 + (lv + 3) / 4));
    setGlobal("weapon", -1, RValue_makeReal(kits[entry->area].weapon));
    setGlobal("armor", -1, RValue_makeReal(kits[entry->area].armor));
    setGlobal("adef", -1, RValue_makeReal(kits[entry->area].defense));
    setGlobal("wstrength", -1, RValue_makeReal(kits[entry->area].strength + (kits[entry->area].armor == 48 ? 5 : 0))); // the hat adds 5 AT
    repeat(8, i) setGlobal("item", i, RValue_makeReal(Bridge_dojoRules() & BS_RULE_NO_ITEMS ? 0 : carry ? gDojo.items[i] : kits[entry->area].items[i]));
    setGlobal("currentroom", -1, RValue_makeReal(currentRoom));
    setGlobal("battlegroup", -1, RValue_makeReal(entry->group));
    runner->pendingRoom = battleRoom;
    gDojo.begun = true;
    gDojo.inBattle = false;
}

bool VisualExtras_dojoFinished(Runner* runner) {
    if (!gDojo.active || runner->shouldExit) return false;
    if (!gDojo.begun) {
        // obj_time has set the language and the texts up by the time it leaves room_start
        if (inRoom("room_introstory")) dojoBegin(runner);
        return false;
    }
    if (inRoom("room_battle")) gDojo.inBattle = true;
    if (!gDojo.inBattle || runner->pendingRoom == -1) return false;
    // Back to the overworld, unless it is the game over room or the player ran
    Instance* controller = firstInstance("obj_battlecontroller");
    if (runner->pendingRoom == assetId("room_gameover") || (controller != nullptr && selfReal(controller, "runaway", 0) == 1)) return true;
    gDojo.hp = globalReal("hp", -1);
    repeat(8, i) gDojo.items[i] = globalReal("item", (int32_t) i);
    gDojo.carried = true;
    if (++gDojo.won == gDojo.count) return true;
    runner->audioSystem->vtable->stopAll(runner->audioSystem);
    dojoBegin(runner);
    return false;
}
bool VisualExtras_dojoRuns(void) { return gDojo.active; }
int32_t VisualExtras_dojoWon(void) { return gDojo.won; }
bool VisualExtras_dojoWaiting(void) { return gDojo.active && !gDojo.inBattle; }

int32_t bs_area(void) {
    if (gRun == nullptr || gRun->currentRoom == nullptr) return AREA_NONE;
    if (!inRoom("room_battle")) return areaOfRoom(gRun->currentRoom->name);
    int32_t room = (int32_t) globalReal("currentroom", -1); // where the battle was met
    if (0 > room || (uint32_t) room >= gRun->dataWin->room.count || gRun->dataWin->room.rooms[room].name == nullptr) return AREA_NONE;
    return areaOfRoom(gRun->dataWin->room.rooms[room].name);
}

// ===[ Hooks ]===

void VisualExtras_drawBackdrop(Runner* runner) {
    if (gRun != runner) return;
    gBackdrop = false;
    if (gTitleArea != AREA_NONE) { paintTitle(); return; }
    if (!gExtras.battleBackgrounds || !inRoom("room_battle") || hasOwnBackdrop()) return;
    int32_t area = bs_area();
    if (area != AREA_NONE) {
        gBackdrop = true;
        paintBackdrop(area, (float) gTick);
    }
}

void VisualExtras_beginFrame(Runner* runner) {
    if (gRun != runner) return;
    if (gFunValue != 0) setGlobal("flag", 5, RValue_makeReal(gFunValue)); // after the step: a room it leads to is built later in this frame
    gTick++;
    updateWear();
    bool title = inRoom("room_introimage");
    if (title && !gOnTitle) {
        gTitleArea = gExtras.title == BS_TITLE_ORIGINAL ? AREA_NONE : pickTitle();
        gTitleStart = gTick;
    }
    if (!title || gExtras.title == BS_TITLE_ORIGINAL) gTitleArea = AREA_NONE;
    gOnTitle = title;
}

void VisualExtras_start(Runner* runner, const char* dataWinPath, const char* savesPath) {
    gRun = runner;
    startMarks(dataWinPath);
    if (!gDojo.active) gDojo.won = 0;
    gSavesPath = safeStrdup(savesPath);
    gTick = 0;
    mapGlobals();
    gGridSprite = assetId("spr_battlebg");
    gReal = runner->renderer->vtable;
    gVtable = *gReal;
    gVtable.drawSprite = hookDrawSprite;
    gVtable.drawSpritePart = hookDrawSpritePart;
    gVtable.drawRectangle = hookDrawRectangle;
    runner->renderer->vtable = &gVtable;

    uint32_t count = gTpagCount = runner->dataWin->tpag.count;
    gTpagSprite = safeMalloc(count * sizeof(*gTpagSprite));
    memset(gTpagSprite, 0xFF, count * sizeof(*gTpagSprite));
    gTpagGrey = safeCalloc(count, sizeof(*gTpagGrey));
    gTpagCleared = safeCalloc(count, sizeof(*gTpagCleared));
    gTpagPalette = safeCalloc(count, sizeof(*gTpagPalette));
    repeat(runner->dataWin->sprt.count, i) {
        const Sprite* sprite = &runner->dataWin->sprt.sprites[i];
        for (uint32_t f = 0; f < sprite->textureCount; f++) if (sprite->tpagIndices[f] >= 0 && (uint32_t) sprite->tpagIndices[f] < count) gTpagSprite[sprite->tpagIndices[f]] = (int32_t) i;
    }
    repeat(count, i) if (gTpagSprite[i] == -1) gTpagSprite[i] = ExtrasPack_spriteOfTpag((int32_t) i);
}

// Before the renderer is destroyed
void VisualExtras_stop(void) {
    if (gRun == nullptr) return;
    gRun->renderer->vtable = gReal;
    shfree(gPackObjects);
    hmfree(gMarked);
    stopMarks();
    free(gTpagSprite); free(gTpagGrey); free(gTpagCleared); free(gTpagPalette); free(gSavesPath);
    gTpagSprite = nullptr; gTpagGrey = nullptr; gTpagCleared = nullptr; gTpagPalette = nullptr; gSavesPath = nullptr;
    shfree(gGlobals);
    gRun = nullptr;
    gLastDust = 0;
    gTitleArea = AREA_NONE;
    gOnTitle = false;
    dojoStop();
}
