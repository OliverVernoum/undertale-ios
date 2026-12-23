#ifdef BS_EXTRAS
#include "extras_assist.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <GLES3/gl3.h>

#include "bs_bridge.h"
#include "gml_array.h"
#include "image/image_decoder.h"
#include "instance.h"
#include "log.h"
#include "overlay_file_system.h"
#include "runner.h"
#include "stb_ds.h"
#include "stb_image_write.h"
#include "utils.h"
#include "vm.h"

static int32_t gPractice;
static bool gCalm;
static uint32_t gEvents;

void bs_set_practice(int32_t practice) { gPractice = practice; }
void bs_set_calm(bool calm) { gCalm = calm; }
uint32_t bs_take_events(void) {
    uint32_t events = gEvents;
    gEvents = 0;
    return events;
}

void Assist_event(uint32_t event) { gEvents |= event; }
int32_t Assist_practice(void) { return gPractice; }

// ===[ The game's variables, by name ]===

// Several variables can share a name, and arrays of the global scope are filed as "self": the one the instance has is meant.
typedef struct { const char* name; int32_t id; int32_t wait; } Name;

static RValue* find(Runner* runner, Instance* inst, Name* name) {
    if (name->id >= 0) {
        RValue* value = IntRValueHashMap_findSlot(&inst->selfVars, name->id);
        if (value != nullptr) return value;
    }
    if (name->wait-- > 0) return nullptr; // the table is long, so not on every step
    name->wait = 30;
    const Vari* vari = &runner->dataWin->vari;
    repeat((uint32_t) vari->variableCount, i) {
        if (0 > vari->variables[i].varID || strcmp(vari->variables[i].name, name->name) != 0) continue;
        RValue* value = IntRValueHashMap_findSlot(&inst->selfVars, vari->variables[i].varID);
        if (value == nullptr) continue;
        name->id = vari->variables[i].varID;
        return value;
    }
    return nullptr;
}

static RValue* cell(RValue* value, int32_t index) { // of an array; a plain number is its own cell 0
    if (value != nullptr && value->type == RVALUE_ARRAY) value = GMLArray_slot(value->array, index);
    else if (index != 0) return nullptr;
    return value == nullptr || value->type == RVALUE_UNDEFINED || value->type == RVALUE_STRING ? nullptr : value;
}

static void put(RValue* value, double number) {
    RValue_free(value);
    *value = RValue_makeReal(number);
}

// ===[ Hits and practice ]===

#define PARTY 5  // Undertale: one. DELTARUNE: 1 Kris, 2 Susie, 3 Ralsei, 4 Noelle
#define ENEMIES 3
static struct {
    Name hp, maxhp, monster, monsterhp, shakes[4];
    double party[PARTY], enemies[ENEMIES];
    bool known, there[ENEMIES];
    uint32_t before;   // the events of the last step
    float shown;       // brightness of the last picture, 0...1
    GLuint program, small, smallFramebuffer;
    GLint alpha;
} g;

void Assist_start(void) {
    GLuint program = g.program, small = g.small, framebuffer = g.smallFramebuffer; // of the context, not of the game
    GLint alpha = g.alpha;
    memset(&g, 0, sizeof(g));
    g.program = program; g.small = small; g.smallFramebuffer = framebuffer; g.alpha = alpha;
    g.hp = (Name) { "hp", -1, 0 };
    g.maxhp = (Name) { "maxhp", -1, 0 };
    g.monster = (Name) { "monster", -1, 0 };
    g.monsterhp = (Name) { "monsterhp", -1, 0 };
    g.shakes[0] = (Name) { "hshake", -1, 0 };
    g.shakes[1] = (Name) { "vshake", -1, 0 };
    g.shakes[2] = (Name) { "shakex", -1, 0 };
    g.shakes[3] = (Name) { "shakey", -1, 0 };
    gEvents = 0;
}

void Assist_stop(void) {
    glDeleteProgram(g.program);
    glDeleteTextures(1, &g.small);
    glDeleteFramebuffers(1, &g.smallFramebuffer);
    memset(&g, 0, sizeof(g));
}

void Assist_afterStep(Runner* runner, bool dojo, bool waiting) {
    Instance* globals = runner->vmContext->globalScopeInstance;
    RValue* hp = find(runner, globals, &g.hp);
    RValue* maxhp = find(runner, globals, &g.maxhp);
    RValue* monster = find(runner, globals, &g.monster);
    RValue* monsterhp = find(runner, globals, &g.monsterhp);
    bool known = g.known && !waiting;
    uint32_t events = 0;
    repeat(PARTY, i) {
        RValue* now = cell(hp, i);
        RValue* max = cell(maxhp, i);
        if (now == nullptr || max == nullptr) continue;
        double number = RValue_toReal(*now), most = RValue_toReal(*max);
        if (known && number < g.party[i]) {
            events |= BS_EVENT_HURT;
            if (dojo && gPractice == BS_PRACTICE_NO_DAMAGE) put(now, number = g.party[i]);
        }
        // Long before it runs out, because one hit can take a third
        if (dojo && !waiting && gPractice == BS_PRACTICE_ENDLESS_HP && number < most * 2 / 3) put(now, number = most);
        g.party[i] = number;
    }
    repeat(ENEMIES, i) {
        RValue* there = cell(monster, i);
        RValue* now = cell(monsterhp, i);
        bool fights = there != nullptr && now != nullptr && RValue_toReal(*there) == 1;
        double number = fights ? RValue_toReal(*now) : 0;
        if (known && fights && g.there[i] && number < g.enemies[i]) events |= BS_EVENT_HIT;
        g.there[i] = fights;
        g.enemies[i] = number;
    }
    g.known = !waiting;
    gEvents |= events & ~g.before; // some drain on every step, which is one hit
    g.before = events;
}

// ===[ Calm ]===

static void still(Runner* runner, const char* object, Name* x, Name* y) {
    ptrdiff_t slot = shgeti(runner->assetsByName, (char*) object);
    if (0 > slot) return;
    Instance** list = runner->instancesByObject[runner->assetsByName[slot].value];
    repeat(arrlen(list), i) {
        if (list[i]->destroyed) continue;
        RValue* values[2] = { find(runner, list[i], x), find(runner, list[i], y) };
        repeat(2, n) if (cell(values[n], 0) != nullptr) put(values[n], 0); // they take themselves away at 0
    }
}

void Assist_beforeStep(Runner* runner) {
    if (!gCalm) return;
    still(runner, "obj_shaker", &g.shakes[0], &g.shakes[1]); // Undertale
    still(runner, "obj_shake", &g.shakes[2], &g.shakes[3]);  // DELTARUNE
}

#define SMALL_W 16
#define SMALL_H 12
#define RISE 0.05f // brightness gained per picture at most: black to white takes two thirds of a second

static bool prepare(void) {
    if (g.program != 0) return true;
    static const char* const sources[2] = {
        "#version 300 es\nvoid main() { gl_Position = vec4(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0, 0.0, 1.0); }",
        "#version 300 es\nprecision mediump float; uniform float alpha; out vec4 color; void main() { color = vec4(0.0, 0.0, 0.0, alpha); }",
    };
    g.program = glCreateProgram();
    repeat(2, i) {
        GLuint shader = glCreateShader(i == 0 ? GL_VERTEX_SHADER : GL_FRAGMENT_SHADER);
        glShaderSource(shader, 1, &sources[i], nullptr);
        glCompileShader(shader);
        glAttachShader(g.program, shader);
        glDeleteShader(shader);
    }
    glLinkProgram(g.program);
    GLint linked = 0;
    glGetProgramiv(g.program, GL_LINK_STATUS, &linked);
    if (!linked) {
        logError("Softer flashes: the shader does not work here\n");
        gCalm = false;
        glDeleteProgram(g.program);
        g.program = 0;
        return false;
    }
    g.alpha = glGetUniformLocation(g.program, "alpha");
    GLint bound;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &bound);
    glGenTextures(1, &g.small);
    glBindTexture(GL_TEXTURE_2D, g.small);
    glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, SMALL_W, SMALL_H);
    glBindTexture(GL_TEXTURE_2D, (GLuint) bound);
    glGenFramebuffers(1, &g.smallFramebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, g.smallFramebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, g.small, 0);
    return true;
}

// Lets the picture get brighter only gradually, by darkening all of it. Whatever the flash is made of, it is caught here.
void Assist_soften(uint32_t framebuffer, int32_t width, int32_t height) {
    if (!gCalm) return;
    GLint viewport[4], program, vertexArray, blend[4], equation[2];
    GLint drawTarget, readTarget;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &drawTarget);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &readTarget);
    GLboolean scissor = glIsEnabled(GL_SCISSOR_TEST), blending = glIsEnabled(GL_BLEND), depth = glIsEnabled(GL_DEPTH_TEST), cull = glIsEnabled(GL_CULL_FACE), mask[4];
    if (!prepare()) return;
    glGetBooleanv(GL_COLOR_WRITEMASK, mask);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glDisable(GL_SCISSOR_TEST);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, framebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, g.smallFramebuffer);
    glBlitFramebuffer(0, 0, width, height, 0, 0, SMALL_W, SMALL_H, GL_COLOR_BUFFER_BIT, GL_LINEAR);
    uint8_t pixels[SMALL_W * SMALL_H * 4];
    GLint buffer;
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &buffer);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, g.smallFramebuffer);
    glReadPixels(0, 0, SMALL_W, SMALL_H, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, (GLuint) buffer);
    int32_t sum = 0;
    repeat(SMALL_W * SMALL_H, i) sum += pixels[i * 4] * 3 + pixels[i * 4 + 1] * 6 + pixels[i * 4 + 2];
    float bright = (float) sum / (SMALL_W * SMALL_H * 10 * 255.0f), allowed = g.shown + RISE;
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    if (bright > allowed) {
        glGetIntegerv(GL_VIEWPORT, viewport);
        glGetIntegerv(GL_CURRENT_PROGRAM, &program);
        glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vertexArray);
        glGetIntegerv(GL_BLEND_SRC_RGB, &blend[0]); glGetIntegerv(GL_BLEND_DST_RGB, &blend[1]);
        glGetIntegerv(GL_BLEND_SRC_ALPHA, &blend[2]); glGetIntegerv(GL_BLEND_DST_ALPHA, &blend[3]);
        glGetIntegerv(GL_BLEND_EQUATION_RGB, &equation[0]); glGetIntegerv(GL_BLEND_EQUATION_ALPHA, &equation[1]);
        glViewport(0, 0, width, height);
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_CULL_FACE);
        glEnable(GL_BLEND);
        glBlendEquation(GL_FUNC_ADD);
        glBlendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ZERO, GL_ONE);
        glUseProgram(g.program);
        glUniform1f(g.alpha, 1 - allowed / bright);
        glBindVertexArray(0);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        glBindVertexArray((GLuint) vertexArray);
        glUseProgram((GLuint) program);
        glBlendEquationSeparate((GLenum) equation[0], (GLenum) equation[1]);
        glBlendFuncSeparate((GLenum) blend[0], (GLenum) blend[1], (GLenum) blend[2], (GLenum) blend[3]);
        if (!blending) glDisable(GL_BLEND);
        if (depth) glEnable(GL_DEPTH_TEST);
        if (cull) glEnable(GL_CULL_FACE);
        glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
        bright = allowed;
    }
    g.shown = bright;
    if (scissor) glEnable(GL_SCISSOR_TEST);
    glColorMask(mask[0], mask[1], mask[2], mask[3]);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, (GLuint) drawTarget);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) readTarget);
}

// ===[ DELTARUNE portrait look ]===

int32_t Assist_lookArea(const Runner* runner) {
    if (runner->currentRoom == nullptr || runner->currentRoom->name == nullptr) return 0;
    // The first that fits. Rooms that are part of no area (shops, menus, minigames) are left out: the last look stays.
    static const struct { const char* prefix; int32_t area; } prefixes[] = {
        { "PLACE_CONTACT", BS_LOOK_OPENING }, { "PLACE_MENU", BS_LOOK_OPENING }, { "PLACE_LOGO", BS_LOOK_OPENING },
        { "town", BS_LOOK_HOMETOWN }, { "kris", BS_LOOK_HOMETOWN }, { "tor", BS_LOOK_HOMETOWN }, { "lw_", BS_LOOK_HOMETOWN },
        { "school", BS_LOOK_HOMETOWN }, { "alphys", BS_LOOK_HOMETOWN }, { "hospital", BS_LOOK_HOMETOWN }, { "library", BS_LOOK_HOMETOWN },
        { "diner", BS_LOOK_HOMETOWN }, { "flowershop", BS_LOOK_HOMETOWN }, { "beach", BS_LOOK_HOMETOWN }, { "graveyard", BS_LOOK_HOMETOWN },
        { "insidecloset", BS_LOOK_HOMETOWN },
        { "dark", BS_LOOK_CASTLE_TOWN }, { "castle_", BS_LOOK_CASTLE_TOWN }, { "dw_castle", BS_LOOK_CASTLE_TOWN }, { "dw_ralsei", BS_LOOK_CASTLE_TOWN },
        { "field", BS_LOOK_FIELD }, { "forest", BS_LOOK_FOREST }, { "cc_", BS_LOOK_CARD_CASTLE },
        { "dw_cyber", BS_LOOK_CYBER_FIELD }, { "dw_city", BS_LOOK_CYBER_CITY }, { "dw_mansion", BS_LOOK_MANSION },
        { "dw_teevie", BS_LOOK_TV_WORLD }, { "dw_couch", BS_LOOK_TV_WORLD }, { "dw_snow", BS_LOOK_TV_WORLD }, { "dw_console", BS_LOOK_TV_WORLD },
        { "dw_puzzlecloset", BS_LOOK_TV_WORLD }, { "dw_susiezilla", BS_LOOK_TV_WORLD }, { "dw_chef", BS_LOOK_TV_WORLD },
        { "board", BS_LOOK_TV_WORLD }, { "ch3_", BS_LOOK_TV_WORLD },
        { "dw_ranking", BS_LOOK_BACKSTAGE }, { "dw_green", BS_LOOK_BACKSTAGE }, { "dw_changing", BS_LOOK_BACKSTAGE },
        { "dw_backstage", BS_LOOK_BACKSTAGE }, { "dw_inbetween", BS_LOOK_BACKSTAGE },
        { "dw_b3bs", BS_LOOK_COLD_PLACE },
        { "dw_churchb", BS_LOOK_SECOND_SANCTUARY }, { "dw_churchc", BS_LOOK_THIRD_SANCTUARY }, { "dw_titan", BS_LOOK_THIRD_SANCTUARY },
        { "dw_church", BS_LOOK_DARK_SANCTUARY },
        { "dw_garden", BS_LOOK_GARDEN }, { "dw_post", BS_LOOK_GARDEN }, { "dw_cliff", BS_LOOK_CLIFFS },
        { "dw_fcastle", BS_LOOK_FLOWER_CASTLE }, { "dw_pink", BS_LOOK_FLOWER_CASTLE }, { "dw_flowery", BS_LOOK_FLOWER_CASTLE },
    };
    const char* name = runner->currentRoom->name;
    if (strncmp(name, "room_", 5) == 0) name += 5;
    repeat(sizeof(prefixes) / sizeof(prefixes[0]), i) {
        if (strncmp(name, prefixes[i].prefix, strlen(prefixes[i].prefix)) == 0) return prefixes[i].area;
    }
    return 0;
}

bool Assist_saveWall(Runner* runner, int32_t area, const char* path) {
    // Tiles (column, row) of one of the area's tile sets that repeat well, and how bright they may be behind the buttons.
    // Tiles have a border of 2 around them. The Dark World's (40) are drawn at twice their size, so every second pixel says it all.
    static const struct { const char* tiles; int8_t size, columns, count, percent, at[6][2]; } walls[] = {
        [BS_LOOK_HOMETOWN] = { "bg_towntiles_tileset", 20, 4, 4, 35, { { 5, 13 }, { 6, 13 }, { 7, 13 }, { 8, 13 } } },
        [BS_LOOK_CASTLE_TOWN] = { "bg_tiles_castle_tileset", 40, 1, 1, 55, { { 2, 3 } } },
        [BS_LOOK_FIELD] = { "bg_darkfield_tiles_tileset", 40, 1, 1, 60, { { 7, 3 } } },
        [BS_LOOK_FOREST] = { "bg_darkforest_tiles_tileset", 40, 1, 1, 50, { { 7, 0 } } },
        [BS_LOOK_CARD_CASTLE] = { "bg_cctiles_tileset", 40, 2, 4, 30, { { 5, 1 }, { 10, 1 }, { 11, 1 }, { 4, 2 } } },
        [BS_LOOK_CYBER_FIELD] = { "bg_dw_cyber_tileset", 40, 3, 6, 60, { { 2, 1 }, { 3, 1 }, { 4, 1 }, { 2, 2 }, { 3, 2 }, { 4, 2 } } },
        [BS_LOOK_CYBER_CITY] = { "bg_dw_city_tileset", 40, 4, 4, 70, { { 7, 24 }, { 8, 24 }, { 9, 24 }, { 10, 24 } } },
        [BS_LOOK_MANSION] = { "bg_dw_mansion_interior_tileset", 40, 3, 3, 40, { { 6, 13 }, { 7, 13 }, { 8, 13 } } },
        [BS_LOOK_TV_WORLD] = { "bg_ch3_dw_teevie_land_tileset", 40, 2, 2, 55, { { 3, 12 }, { 4, 12 } } },
        [BS_LOOK_BACKSTAGE] = { "bg_ch3_dw_tvland_backstage_tileset", 40, 1, 1, 60, { { 11, 0 } } },
        [BS_LOOK_COLD_PLACE] = { "bg_dw_b3bs_tileset", 40, 3, 3, 100, { { 13, 9 }, { 14, 9 }, { 15, 9 } } },
        [BS_LOOK_DARK_SANCTUARY] = { "bg_dw_church_tileset", 40, 6, 6, 42, { { 6, 12 }, { 7, 12 }, { 8, 12 }, { 9, 12 }, { 10, 12 }, { 11, 12 } } },
        [BS_LOOK_SECOND_SANCTUARY] = { "bg_dw_church_tileset_new", 40, 1, 1, 50, { { 16, 8 } } },
        [BS_LOOK_THIRD_SANCTUARY] = { "bg_dw_church_c_tileset", 40, 1, 1, 60, { { 14, 7 } } },
        [BS_LOOK_GARDEN] = { "bg_dw_grasspurple_tileset", 40, 4, 4, 50, { { 1, 8 }, { 2, 8 }, { 3, 8 }, { 4, 8 } } },
        [BS_LOOK_CLIFFS] = { "tiles_cliff_dark_new", 40, 2, 2, 90, { { 5, 18 }, { 6, 18 } } },
        [BS_LOOK_FLOWER_CASTLE] = { "tiles_flowercastle", 40, 3, 3, 80, { { 24, 22 }, { 25, 22 }, { 26, 22 } } },
    };
    if (BS_LOOK_HOMETOWN > area || area > BS_LOOK_OPENING) return false;
    bool opening = area == BS_LOOK_OPENING;
    DataWin* data = runner->dataWin;
    int32_t item = -1;
    if (opening) {
        ptrdiff_t slot = shgeti(runner->assetsByName, "IMAGE_DEPTH");
        int32_t sprite = 0 > slot ? -1 : runner->assetsByName[slot].value;
        if (sprite >= 0 && (uint32_t) sprite < data->sprt.count && data->sprt.sprites[sprite].textureCount > 0) item = data->sprt.sprites[sprite].tpagIndices[0];
    } else repeat(data->bgnd.count, i) {
        const Background* background = &data->bgnd.backgrounds[i];
        if (background->present && background->name != nullptr && strcmp(background->name, walls[area].tiles) == 0) item = background->tpagIndex;
    }
    if (0 > item || (uint32_t) item >= data->tpag.count) return false;
    const TexturePageItem* set = &data->tpag.items[item];
    if (0 > set->texturePageId || (uint32_t) set->texturePageId >= data->txtr.count) return false;
    const Texture* page = &data->txtr.textures[set->texturePageId];
    if (page->blobData == nullptr || page->blobSize == 0) return false; // only while it is mapped
    int pageW, pageH;
    uint8_t* pixels = ImageDecoder_decodeToRgba(page->blobData, page->blobSize, DataWin_isVersionAtLeast(data, 2022, 5, 0, 0), &pageW, &pageH);
    if (pixels == nullptr) return false;
    if (opening) { // the swirls behind the vessel, mirrored both ways as the game does, which also makes them repeat
        int32_t w = set->sourceWidth, h = set->sourceHeight;
        uint8_t* wall = safeCalloc((size_t) w * h * 4, 3);
        repeat(h * 2, y) repeat(w * 2, x) {
            int32_t fromX = set->sourceX + (x < w ? x : w * 2 - 1 - x), fromY = set->sourceY + (y < h ? y : h * 2 - 1 - y);
            if (fromX >= pageW || fromY >= pageH) continue;
            int32_t grey = pixels[((size_t) fromY * pageW + fromX) * 4 + 1];
            uint8_t* to = &wall[((size_t) y * w * 2 + x) * 3];
            to[0] = (uint8_t) (10 + grey * 26 / 100); to[1] = (uint8_t) (6 + grey * 24 / 100); to[2] = (uint8_t) (30 + grey * 36 / 100);
        }
        free(pixels);
        bool saved = stbi_write_png(path, w * 2, h * 2, 3, wall, w * 6) != 0;
        free(wall);
        return saved;
    }
    int32_t stride = walls[area].size + 4, step = walls[area].size / 20;
    int32_t columns = walls[area].columns, count = walls[area].count, half = 20, w = columns * half, h = count / columns * half;
    uint8_t* wall = safeCalloc((size_t) w * h, 3);
    repeat((int32_t) count, n) repeat((int32_t) half, y) repeat((int32_t) half, x) {
        int32_t fromX = set->sourceX - set->targetX + walls[area].at[n][0] * stride + 2 + x * step;
        int32_t fromY = set->sourceY - set->targetY + walls[area].at[n][1] * stride + 2 + y * step;
        if (set->sourceX > fromX || fromX >= set->sourceX + set->sourceWidth || fromX >= pageW) continue;
        if (set->sourceY > fromY || fromY >= set->sourceY + set->sourceHeight || fromY >= pageH) continue;
        const uint8_t* from = &pixels[((size_t) fromY * pageW + fromX) * 4];
        uint8_t* to = &wall[((n / columns * half + y) * w + n % columns * half + x) * 3];
        repeat(3, c) to[c] = (uint8_t) (from[c] * from[3] / 255 * walls[area].percent / 100);
    }
    free(pixels);
    bool saved = stbi_write_png(path, w, h, 3, wall, w * 3) != 0;
    free(wall);
    return saved;
}
#endif
