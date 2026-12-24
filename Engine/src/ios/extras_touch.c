#ifdef BS_EXTRAS
#include "extras_touch.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "bs_bridge.h"
#include "extras_soul.h"
#include "data_win.h"
#include "instance.h"
#include "log.h"
#include "renderer.h"
#include "runner.h"
#include "runner_keyboard.h"
#include "stb_ds.h"
#include "text_utils.h"
#include "utils.h"

// No menu is known here. What a frame draws says it all: words and buttons are what can be tapped, a heart (or a lit button, or yellow
// letters where there is no heart) shows what is chosen. All places are in parts of the picture, 0...1.

typedef struct { float x0, y0, x1, y1; uint32_t color; bool button, lit; } Item;
typedef struct { float x, y; } Point;

enum { LEFT = 37, UP = 38, RIGHT = 39, DOWN = 40 };
enum { TPAG_NOTHING, TPAG_HEART, TPAG_BUTTON, TPAG_LIT, TPAG_FACE };
#define MOST 1500

static struct {
    Runner* runner;
    RendererVtable vtable;
    RendererVtable* real;
    uint8_t* kinds; // of each texture page item
    uint32_t tpagCount;
    float x, y, w, h; // what the running pass maps onto the picture
    Item items[MOST];
    int32_t count;
    Point heart;
    bool hearts;
    int32_t xHeld;    // steps
    bool skipping;    // X and Z are being pressed for the player
    int32_t mnfight, interact, menuno; // globals
    int32_t halt;     // a writer's own variable: 0 while it types
    bool finished;    // the last tap was X, to finish what is being said
    bool inBattle; // UNDERTALE's
    // The tap being carried out
    bool active;
    BSTap kind;
    struct { bool any; Point tap; BSTap kind; } next; // came while a finger's highlight was still at work
    AudioSystem* audio; // whose sounds go through hookPlaySound
    AudioSystemVtable audioVtable;
    AudioSystemVtable* realAudio;
    Point tap;                                 // x < 0: a swipe, which is only its arrow
    int32_t key, held, wait, presses, backs, settling;
    int32_t useless;                           // presses that brought it no nearer
    float nearest;
    int32_t arrow, stuck;                      // stuck: 1 up and down do nothing here, 2 left and right
    Point origin;                              // what was chosen before
    bool returning;                            // to that
    Point last, from;                          // the mark a frame ago, and before the last arrow
} g;

static bool begin(Point tap, BSTap kind) {
    if (g.runner == nullptr) return false;
    if (g.active) {
        if (g.kind != BS_TAP_POINT) return false;
        g.next.any = true; g.next.tap = tap; g.next.kind = kind;
        return false;
    }
    g.active = true;
    g.kind = kind;
    g.tap = tap;
    g.last = (Point) { -1, -1 };
    g.returning = false;
    g.key = g.held = g.wait = g.presses = g.backs = g.settling = g.arrow = g.stuck = 0;
    return true;
}

void bs_tap(float x, float y, BSTap kind) {
    if (x >= 0 && 1 >= x && y >= 0 && 1 >= y && (kind == BS_TAP_CHOOSE || bs_menu_open())) begin((Point) { x, y }, kind);
}

void bs_swipe(int32_t arrow) {
    if (arrow < LEFT || arrow > DOWN || !begin((Point) { -1, -1 }, BS_TAP_CHOOSE)) return;
    g.key = arrow;
    g.held = 2;
}

// ===[ What is drawn ]===

static void add(float x0, float y0, float x1, float y1, uint32_t color, bool button, bool lit) {
    if (g.w <= 0 || g.h <= 0) return;
    Item item = { (x0 - g.x) / g.w, (y0 - g.y) / g.h, (x1 - g.x) / g.w, (y1 - g.y) / g.h, color, button, lit };
    if (item.x1 <= 0 || item.x0 >= 1 || item.y1 <= 0 || item.y0 >= 1 || g.count == MOST) return;
    g.items[g.count++] = item;
}

static void hookBeginView(Renderer* r, int32_t viewX, int32_t viewY, int32_t viewW, int32_t viewH, int32_t portX, int32_t portY, int32_t portW, int32_t portH, float angle) {
    g.x = (float) viewX; g.y = (float) viewY; g.w = (float) viewW; g.h = (float) viewH;
    g.real->beginView(r, viewX, viewY, viewW, viewH, portX, portY, portW, portH, angle);
}

static void hookBeginGUI(Renderer* r, int32_t guiW, int32_t guiH, int32_t portX, int32_t portY, int32_t portW, int32_t portH, int32_t target) {
    g.x = g.y = 0; g.w = (float) guiW; g.h = (float) guiH;
    g.real->beginGUI(r, guiW, guiH, portX, portY, portW, portH, target);
}

static void hookSetGuiProjection(Renderer* r, int32_t guiW, int32_t guiH, int32_t portW, int32_t portH, bool toSurface) {
    g.x = g.y = 0; g.w = (float) guiW; g.h = (float) guiH;
    g.real->setGuiProjection(r, guiW, guiH, portW, portH, toSurface);
}

static void hookDrawSprite(Renderer* r, int32_t tpag, float x, float y, float originX, float originY, float xscale, float yscale, float angle, uint32_t color, float alpha) {
    if (tpag >= 0 && (uint32_t) tpag < g.tpagCount && g.kinds[tpag] != TPAG_NOTHING && alpha > 0.1f) {
        const TexturePageItem* item = &r->dataWin->tpag.items[tpag];
        float x0 = x - originX * xscale, y0 = y - originY * yscale, x1 = x0 + item->boundingWidth * xscale, y1 = y0 + item->boundingHeight * yscale;
        if (g.kinds[tpag] != TPAG_HEART) {
            add(x0, y0, x1, y1, 0, g.kinds[tpag] != TPAG_FACE, g.kinds[tpag] == TPAG_LIT);
        } else if (g.w > 0 && g.h > 0) {
            Point heart = { ((x0 + x1) / 2 - g.x) / g.w, ((y0 + y1) / 2 - g.y) / g.h };
            if (heart.x > 0 && 1 > heart.x && heart.y > 0 && 1 > heart.y) { g.heart = heart; g.hearts = true; }
        }
    }
    if (!Soul_draw(r, g.real, tpag, x, y, originX, originY, xscale, yscale, angle, color, alpha)) g.real->drawSprite(r, tpag, x, y, originX, originY, xscale, yscale, angle, color, alpha);
}

// Word by word: some menus are one long string, others are typed letter by letter. words() puts them together again.
static void noteText(Renderer* r, const char* text, float x, float y, float xscale, float yscale, float separation, uint32_t color, float alpha) {
    int32_t index = r->drawFont;
    if (text == nullptr || 0 > index || (uint32_t) index >= r->dataWin->font.count || 0.1f > alpha) return;
    Font* font = &r->dataWin->font.fonts[index];
    xscale *= font->scaleX; yscale *= font->scaleY;
    float stride = TextUtils_lineStride(font), step = 0 > separation ? stride : separation / (font->scaleY != 0 ? font->scaleY : 1);
    int32_t length = (int32_t) strlen(text);
    float line = r->drawValign == 0 ? 0 : -step * (float) TextUtils_countLines(text, length) / (r->drawValign == 1 ? 2 : 1);
    for (int32_t start = 0; start <= length;) {
        int32_t end = start;
        while (end < length && text[end] != '\n' && text[end] != '\r') end++;
        float shift = r->drawHalign == 0 ? 0 : -TextUtils_measureLineWidth(font, text + start, end - start) / (r->drawHalign == 1 ? 2 : 1);
        for (int32_t from = start; from < end;) {
            while (from < end && text[from] == ' ') from++;
            int32_t to = from;
            while (to < end && text[to] != ' ') to++;
            if (to > from) {
                float left = shift + TextUtils_measureLineWidth(font, text + start, from - start), width = TextUtils_measureLineWidth(font, text + from, to - from);
                add(x + left * xscale, y + line * yscale, x + (left + width) * xscale, y + (line + stride) * yscale, color, false, false);
            }
            from = to;
        }
        line += step;
        start = end + 1;
        if (end + 1 < length && text[end] != text[end + 1] && (text[end + 1] == '\n' || text[end + 1] == '\r')) start++; // \r\n
    }
}

static void hookDrawText(Renderer* r, const char* text, float x, float y, float xscale, float yscale, float angle, float separation) {
    noteText(r, text, x, y, xscale, yscale, separation, r->drawColor, r->drawAlpha);
    g.real->drawText(r, text, x, y, xscale, yscale, angle, separation);
}

static void hookDrawTextColor(Renderer* r, const char* text, float x, float y, float xscale, float yscale, float angle, int32_t c1, int32_t c2, int32_t c3, int32_t c4, float alpha, float separation) {
    noteText(r, text, x, y, xscale, yscale, separation, (uint32_t) c1, alpha);
    g.real->drawTextColor(r, text, x, y, xscale, yscale, angle, c1, c2, c3, c4, alpha, separation);
}

// ===[ Start ]===

static bool startsWith(const char* text, const char* start) { return strncmp(text, start, strlen(start)) == 0; }

// Not through varNameMap, which mixes locals, globals and instance variables of the same name
static int32_t globalId(const DataWin* data, const char* name) {
    repeat((uint32_t) data->vari.variableCount, i) {
        const Variable* variable = &data->vari.variables[i];
        if (variable->instanceType == INSTANCE_GLOBAL && variable->varID >= 0 && strcmp(variable->name, name) == 0) return variable->varID;
    }
    return -1;
}

// The cursor's own noises on its way would all sound at once.
static int32_t hookPlaySound(AudioSystem* audio, int32_t sound, int32_t priority, bool loop) {
    if (Touch_hurries() && !loop) return -1;
    return g.realAudio->playSound(audio, sound, priority, loop);
}

void Touch_start(Runner* runner) {
    memset(&g, 0, sizeof(g));
    g.runner = runner;
    g.real = runner->renderer->vtable;
    g.vtable = *g.real;
    g.vtable.beginView = hookBeginView;
    g.vtable.beginGUI = hookBeginGUI;
    g.vtable.setGuiProjection = hookSetGuiProjection;
    g.vtable.drawSprite = hookDrawSprite;
    g.vtable.drawText = hookDrawText;
    g.vtable.drawTextColor = hookDrawTextColor;
    runner->renderer->vtable = &g.vtable;
    g.audio = runner->audioSystem;
    g.realAudio = g.audio->vtable;
    g.audioVtable = *g.realAudio;
    g.audioVtable.playSound = hookPlaySound;
    g.audio->vtable = &g.audioVtable;

    static const char* const buttons[] = {
        "spr_fightbt", "spr_talkbt", "spr_itembt", "spr_sparebt", "spr_actbt_center", "spr_mercybutton",               // UNDERTALE's battle
        "spr_btfight", "spr_btact", "spr_bttech", "spr_btitem", "spr_btspare", "spr_btdefend",                         // DELTARUNE's
        "spr_darkitembt", "spr_darkequipbt", "spr_darktechbt", "spr_darktalkbt", "spr_darkconfigbt",                   // and its menu
    };
    const DataWin* data = runner->dataWin;
    g.mnfight = globalId(data, "mnfight");
    g.interact = globalId(data, "interact");
    g.menuno = globalId(data, "menuno");
    g.halt = -1;
    repeat((uint32_t) data->vari.variableCount, i) {
        const Variable* variable = &data->vari.variables[i];
        if (variable->instanceType == INSTANCE_SELF && variable->varID >= 0 && strcmp(variable->name, "halt") == 0) { g.halt = variable->varID; break; }
    }
    g.tpagCount = data->tpag.count;
    g.kinds = safeCalloc(g.tpagCount, 1);
    repeat((uint32_t) data->sprt.count, i) {
        const Sprite* sprite = &data->sprt.sprites[i];
        if (sprite->name == nullptr) continue;
        // The souls of UNDERTALE's battles are the cursor there too. DELTARUNE's dodging soul is not.
        bool heart = (startsWith(sprite->name, "spr_heart") && 16 >= sprite->width && 16 >= sprite->height && strstr(sprite->name, "bullet") == nullptr
            && strstr(sprite->name, "shard") == nullptr) || startsWith(sprite->name, "IMAGE_SOUL") || strcmp(sprite->name, "spr_heart_harrows") == 0;
        bool button = false;
        repeat((int32_t) (sizeof(buttons) / sizeof(*buttons)), b) if (startsWith(sprite->name, buttons[b])) button = true;
        bool face = startsWith(sprite->name, "spr_equipchar"); // whose equipment, in DELTARUNE's menu
        if (!heart && !button && !face) continue;
        bool dark = startsWith(sprite->name, "spr_dark"); // those have the unlit picture second
        repeat((uint32_t) sprite->textureCount, f) {
            int32_t tpag = sprite->tpagIndices[f];
            if (tpag >= 0 && (uint32_t) tpag < g.tpagCount) g.kinds[tpag] = heart ? TPAG_HEART : face ? TPAG_FACE : (f == 1) != dark ? TPAG_LIT : TPAG_BUTTON;
        }
    }
}

void Touch_stop(void) {
    if (g.runner == nullptr) return;
    g.runner->renderer->vtable = g.real;
    g.audio->vtable = g.realAudio;
    free(g.kinds);
    memset(&g, 0, sizeof(g));
}

void Touch_beginFrame(void) {
    g.count = 0;
    g.hearts = false;
    g.inBattle = g.runner != nullptr && g.runner->dataWin->gen8.wadVersion == 16 && strcmp(g.runner->currentRoom->name, "room_battle") == 0;
}

// ===[ A tap ]===

static int byPlace(const void* a, const void* b) {
    const Item *p = a, *q = b;
    float difference = p->y0 + p->y1 - q->y0 - q->y1;
    if (fabsf(difference) > 0.012f) return difference < 0 ? -1 : 1;
    return p->x0 < q->x0 ? -1 : p->x0 > q->x0;
}

// Joins letters and words of a line that are no further apart than an ordinary space.
static void words(void) {
    qsort(g.items, (size_t) g.count, sizeof(Item), byPlace);
    int32_t count = 0;
    float letter = 0; // height of the line, which is about two letters wide
    repeat((int32_t) g.count, i) {
        Item item = g.items[i];
        Item* last = count > 0 ? &g.items[count - 1] : nullptr;
        letter = (item.y1 - item.y0) * 0.75f; // the picture is wider than high
        if (last != nullptr && !item.button && !last->button && 0.012f >= fabsf(item.y0 + item.y1 - last->y0 - last->y1)
            && item.x0 - last->x1 < letter && item.x0 > last->x0 - 0.002f) {
            if (item.x1 > last->x1) last->x1 = item.x1;
            continue;
        }
        g.items[count++] = item;
    }
    g.count = count;
}

static float distance(const Item* item, Point p) {
    float dx = p.x < item->x0 ? item->x0 - p.x : p.x > item->x1 ? p.x - item->x1 : 0;
    float dy = p.y < item->y0 ? item->y0 - p.y : p.y > item->y1 ? p.y - item->y1 : 0;
    return hypotf(dx, dy * 0.75f);
}

static Item* itemAt(Point p, float reach) {
    Item* best = nullptr;
    float least = reach;
    repeat((int32_t) g.count, i) {
        float far = distance(&g.items[i], p);
        if (least > far) { least = far; best = &g.items[i]; }
    }
    return best;
}

static Instance* find(const char* object) {
    ptrdiff_t slot = shgeti(g.runner->assetsByName, (char*) object);
    if (0 > slot) return nullptr;
    Instance** list = g.runner->instancesByObject[g.runner->assetsByName[slot].value];
    repeat((int32_t) arrlen(list), i) if (!list[i]->destroyed && list[i]->active) return list[i];
    return nullptr;
}
static bool exists(const char* object) { return find(object) != nullptr; }

// Somebody is speaking and not done with the line. The bars of FIGHT come first.
static bool isTyping(void) {
    Instance* writer = find("obj_base_writer");
    if (writer == nullptr) writer = find("obj_writer");
    if (writer == nullptr || 0 > g.halt || exists("obj_targetchoice") || exists("obj_attackpress")) return false;
    RValue halt = Instance_getSelfVar(writer, g.halt);
    return halt.type != RVALUE_UNDEFINED && RValue_toInt32(halt) == 0;
}

static int32_t global(int32_t id) {
    return id >= 0 ? RValue_toInt32(Instance_getSelfVar(g.runner->vmContext->globalScopeInstance, id)) : 0;
}

// What the game shows as chosen, and where its mark is; null when nothing is.
static Item* chosen(Point* mark) {
    if (g.hearts) {
        // It stands in front of its line, or in its button
        Item* best = nullptr;
        float least = 0.09f;
        repeat((int32_t) g.count, i) {
            Item* item = &g.items[i];
            float far = distance(item, g.heart);
            if (g.heart.x > item->x1 || fabsf((item->y0 + item->y1) / 2 - g.heart.y) > 0.045f) far += 0.05f;
            if (least > far) { least = far; best = item; }
        }
        *mark = g.heart;
        return best;
    }
    bool yellow = exists("obj_intromenu") || exists("obj_settingsmenu");
    repeat((int32_t) g.count, i) {
        Item* item = &g.items[i];
        if (!item->lit && !(yellow && !item->button && item->color == 0x00FFFF)) continue;
        *mark = (Point) { item->x0, (item->y0 + item->y1) / 2 };
        return item;
    }
    return nullptr;
}

bool bs_menu_open(void) {
    if (g.runner == nullptr || (g.inBattle && global(g.mnfight) != 0)) return false;
    if (g.hearts || exists("obj_intromenu") || exists("obj_settingsmenu")) return true;
    repeat((int32_t) g.count, i) if (g.items[i].lit) return true;
    return global(g.interact) == 5;
}

static void press(int32_t key) {
    // A finger resting on a choice only marks it, and one let go beside the menu changed its mind
    if ((g.kind == BS_TAP_POINT && key >= 'A') || (g.kind == BS_TAP_DROP && key == 'X' && g.backs == 0)) { g.active = false; return; }
    g.key = key;
    g.held = 2;
    g.presses++;
}

static float apart(Point a, Point b) { return hypotf(a.x - b.x, (a.y - b.y) * 0.75f); }

// DELTARUNE draws the buttons of the heroes who are not choosing too, behind their names.
static bool together(const Item* a, const Item* b) {
    float width = a->x1 - a->x0, from = fminf(a->x1, b->x1), to = fmaxf(a->x0, b->x0);
    if (width > 0.055f || fabsf(a->y0 - b->y0) > 0.012f) return true; // UNDERTALE's, or another menu's
    while (to - from > width) { // is there one in between?
        float next = from;
        repeat((int32_t) g.count, i) {
            const Item* item = &g.items[i];
            if (item->button && 0.012f > fabsf(item->y0 - a->y0) && from + width > item->x0 && item->x1 > next) next = item->x1;
        }
        if (next <= from) return false;
        from = next;
    }
    return true;
}

// The menu does not lead there. The price of a thing stands for it; after anything else the mark goes back to where it was.
static void giveUp(const Item* now, const Item* target) {
    float gap = target->x0 - now->x1;
    if (!now->button && !target->button && gap > 0 && 0.3f > gap && 0.012f > fabsf(target->y0 + target->y1 - now->y0 - now->y1)) {
        press('Z');
    } else if (g.presses > 0 && !g.returning) {
        g.returning = true;
        g.tap = g.origin;
        g.kind = BS_TAP_POINT;
        g.presses = g.arrow = g.stuck = g.useless = 0;
    } else {
        g.active = false;
    }
}

static void think(void) {
    words();
    Point mark;
    Item *target = itemAt(g.tap, 0.05f), *now = chosen(&mark);
    #ifdef BS_TOUCH_LOG // the harness
    if (getenv("TOUCHLOG")) {
        fprintf(stderr, "tap %.0f,%.0f heart %d %.0f,%.0f presses %d stuck %d", g.tap.x * 640, g.tap.y * 480, g.hearts, g.heart.x * 640, g.heart.y * 480, g.presses, g.stuck);
        if (target != nullptr) fprintf(stderr, " target %.0f,%.0f-%.0f,%.0f b%d", target->x0 * 640, target->y0 * 480, target->x1 * 640, target->y1 * 480, target->button);
        if (now != nullptr) fprintf(stderr, " now %.0f,%.0f-%.0f,%.0f b%d l%d", now->x0 * 640, now->y0 * 480, now->x1 * 640, now->y1 * 480, now->button, now->lit);
        fprintf(stderr, "\n");
    }
    #endif
    // A soul that dodges is no cursor
    if (g.inBattle && global(g.mnfight) != 0) now = nullptr;

    bool list = !exists("obj_choicer_neo") && !exists("obj_choicer_old");
    // DELTARUNE's choices: the heart starts between them. DEVICE_CHOICE also has lists, which are menus like any other.
    if (target != nullptr && g.hearts && (!list || (exists("DEVICE_CHOICE") && 0.04f > fabsf((target->y0 + target->y1) / 2 - g.heart.y)))) {
        if (apart(g.heart, g.last) > 0.004f && g.settling++ < 40) { g.last = g.heart; return; }
        g.settling = 0;
        // Up to four words around the heart, so close that being near says nothing: always the direction, then Z
        bool around = exists("obj_choicer_neo");
        if (around ? g.presses == 1 : 0.06f > distance(target, g.heart)) { press('Z'); return; }
        if (g.presses > 2) { g.active = false; return; }
        float dx = (target->x0 + target->x1) / 2 - g.heart.x, dy = ((target->y0 + target->y1) / 2 - g.heart.y) * 0.75f;
        bool aside = target->x0 - 0.03f > g.heart.x || g.heart.x > target->x1 + 0.03f;
        press(list || (around ? aside : fabsf(dx) > fabsf(dy)) ? (dx > 0 ? RIGHT : LEFT) : (dy > 0 ? DOWN : UP));
        return;
    }
    if (now == nullptr) { // no menu: go on, talk, or strike; or a page of the menu without a choice, like STAT: close it
        // Z does nothing while a line is typed, X finishes it. Where that is not allowed, the next tap is Z.
        bool page = global(g.interact) == 5, finish = !page && !g.finished && isTyping();
        if (g.presses == 0 && g.kind != BS_TAP_DROP) press(page || finish ? 'X' : 'Z');
        else g.active = false;
        g.finished = finish;
        return;
    }
    if (target == nullptr && (g.hearts || global(g.interact) == 5) && g.presses == 0) { // beside a menu: back
        press('X');
        return;
    }
    if (target == nullptr || (now->button && !target->button)) { g.active = false; return; }
    if (now->button && now != target && !together(now, target)) { g.active = false; return; }

    // Some hearts glide: wait until this one stands
    if (apart(mark, g.last) > 0.004f && g.settling++ < 20) { g.last = mark; return; }
    g.settling = 0;
    // A file, chapter or setting of DELTARUNE's is a whole row of words
    bool file = target != nullptr && target != now && (exists("DEVICE_MENU") || exists("obj_CHAPTER_SELECT") || (global(g.menuno) == 5 && exists("obj_darkcontroller"))) && target->x0 > now->x1 && 0.05f > fabsf(target->y0 - now->y0) && 0.7f > now->y1;
    if (target == now || file) { press('Z'); return; }
    if (target->button && !now->button) { // a button behind an open list
        if (g.backs++ < 3) press('X');
        else g.active = false;
        return;
    }
    if (g.presses == 0 && !g.returning) g.origin = (Point) { (now->x0 + now->x1) / 2, (now->y0 + now->y1) / 2 };
    float dx = target->x0 - now->x0, dy = (target->y0 + target->y1 - now->y0 - now->y1) / 2, far = hypotf(dx, dy);
    if (g.presses == 0 || g.nearest - 0.01f > far) { g.nearest = far; g.useless = 0; }
    else if (++g.useless > 4) { giveUp(now, target); return; }

    // The second line of a choice: the mark stands above it, then below it. The nearer place is meant.
    float up = g.tap.y - mark.y, before = g.tap.y - g.from.y;
    if ((g.arrow == UP || g.arrow == DOWN) && up * before < 0 && 0.09f > fabsf(up) && 0.2f > fabsf(up - before)) {
        if (fabsf(up) <= fabsf(before)) press('Z');
        else {
            g.from = mark;
            g.arrow = g.arrow == UP ? DOWN : UP;
            press(g.arrow);
        }
        return;
    }
    if (g.arrow != 0) { // what came of the last one?
        bool vertical = g.arrow == UP || g.arrow == DOWN;
        if (0.012f > apart(mark, g.from)) g.stuck |= vertical ? 1 : 2;
        else g.stuck &= vertical ? ~2 : ~1; // elsewhere, the other direction is worth another try
    }
    g.from = mark;
    int32_t arrow = 0;
    if (fabsf(dy) > 0.012f && (g.stuck & 1) == 0) arrow = dy > 0 ? DOWN : UP;
    else if (fabsf(dx) > 0.012f && (g.stuck & 2) == 0) arrow = dx > 0 ? RIGHT : LEFT;
    g.arrow = arrow;
    if (arrow != 0) press(arrow);
    else giveUp(now, target); // not something this menu can choose
}

static bool gSkipText;

void Touch_skipText(bool on) { gSkipText = on; }
void Touch_key(int32_t vk, bool down) { if (vk == 'X') g.xHeld = down ? 1 : 0; }

// X finishes a line and Z turns the page, over and over
static void skipText(void) {
    if (!gSkipText || g.xHeld == 0) return;
    if (g.xHeld++ < 12) return;
    RunnerKeyboardState* keyboard = g.runner->keyboard;
    int32_t beat = g.xHeld % 4;
    bool talks = exists("obj_base_writer") || exists("obj_writer");
    if (beat == 0 && talks && !bs_menu_open()) {
        RunnerKeyboard_onKeyUp(keyboard, 'X');
        g.skipping = true;
    }
    if (!g.skipping) return;
    if (beat == 1) RunnerKeyboard_onKeyDown(keyboard, 'X');
    if (beat == 2 && talks && !bs_menu_open()) RunnerKeyboard_onKeyDown(keyboard, 'Z');
    if (beat == 3) { RunnerKeyboard_onKeyUp(keyboard, 'Z'); g.skipping = false; }
}

// The way to a choice is no business of the player's: bs_step_and_draw goes through it within one frame. The Z at its end is seen and heard.
bool Touch_hurries(void) { return g.runner != nullptr && g.active && g.tap.x >= 0 && g.key != 'Z' && !(g.key == 'X' && g.backs == 0); }

void Touch_beforeStep(void) {
    if (g.runner == nullptr) return;
    if (!g.active && g.next.any) {
        g.next.any = false;
        begin(g.next.tap, g.next.kind);
    }
    if (!g.active) { skipText(); return; }
    if (g.key == 0 && g.wait == 0) think();
    if (g.key == 0) { if (g.wait > 0) g.wait--; return; }
    // Down for two steps, then up for as long as a menu may need
    if (g.held == 2) RunnerKeyboard_onKeyDown(g.runner->keyboard, g.key);
    if (g.held-- > 0) return;
    RunnerKeyboard_onKeyUp(g.runner->keyboard, g.key);
    if (g.key == 'Z' || 0 > g.tap.x || (g.key == 'X' && g.backs == 0)) g.active = false;
    g.wait = g.key == 'X' ? 6 : 2;
    g.key = 0;
}
#endif
