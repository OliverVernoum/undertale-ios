#ifdef BS_EXTRAS
#include "extras_console.h"

#include <string.h>

#include "extras.h"
#include "extras_borders.h"
#include "instance.h"
#include "runner.h"
#include "runner_keyboard.h"
#include "stb_ds.h"
#include "utils.h"

#define BORDER_W 1920
#define BORDER_H 1080

float gMusicVolume = 1.0f;
float gEffectsVolume = 1.0f;

enum { SEES_PS4_FOR_BORDER = 1, SEES_PS4_FOR_CONTENT = 2, KITCHEN_CREATE = 4 };

static const struct { const char* code; uint8_t flags; } allowlist[] = {
    { "gml_Object_obj_time_Draw_76", SEES_PS4_FOR_BORDER }, // whole-number window scale
    { "gml_Object_obj_time_Draw_77", SEES_PS4_FOR_BORDER }, // border, then the game's picture
    { "gml_Object_obj_kitchenchecker_Create_0", SEES_PS4_FOR_CONTENT | KITCHEN_CREATE },
    { "gml_Object_obj_kitchenchecker_Alarm_2", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_dogshrine_Create_0", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_papdate_Create_0", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_npc_room_Create_0", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_smallfrog_Alarm_0", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_readable_room1_Alarm_0", SEES_PS4_FOR_CONTENT },
    { "gml_Object_obj_mettatonex_Alarm_6", SEES_PS4_FOR_CONTENT },
};

// BSBorder to global.screen_border_id
static const struct { uint8_t id; const char* background; } borders[] = {
    [BS_BORDER_SIMPLE] = { 1, "bg_border_line_1080" },
    [BS_BORDER_SEPIA] = { 2, "bg_border_sepia_1080" },
    [BS_BORDER_DYNAMIC] = { 3, "bg_border_ruins_1080" }, // one of the six it switches between
    [BS_BORDER_RUINS] = { 4, "bg_border_ruins_1080" },
    [BS_BORDER_TUNDRA] = { 5, "bg_border_tundra_1080" },
    [BS_BORDER_WATER] = { 6, "bg_border_water1_1080" },
    [BS_BORDER_FIRE] = { 7, "bg_border_fire_1080" },
    [BS_BORDER_CASTLE] = { 8, "bg_border_castle_1080" },
    [BS_BORDER_TRUELAB] = { 9, "bg_border_truelab_1080" },
    [BS_BORDER_RAD] = { 10, "bg_border_rad_1080" },
};

static int32_t gBorderBackgrounds[BS_BORDER_RAD + 1];
static Runner* gConsoleRunner = nullptr;
static uint8_t* gCodeFlags = nullptr; // per code entry
static bool gSeesPs4 = false;
static uint32_t gPrimedTime = 0; // instance id of the obj_time whose border was switched on
static int32_t gShownBorder = BS_BORDER_OFF;
static int32_t gGameBorderId = 0; // the game's own setting while ours stands in for it
static int32_t gTimeObject = -1;
static int32_t gEssayObject = -1;
static int32_t gShrineObject = -1;
static uint8_t gText[256];
static uint32_t gTextHead = 0;
static uint32_t gTextCount = 0;
static int32_t gTextKey = 0; // key held down for the current step

// Not through vm->varNameMap: it mixes locals, globals and instance variables of the same name, and keeps only one ("flag" is all three).
static int32_t varId(Runner* runner, Instance* inst, const char* name) {
    int32_t scope = inst == runner->vmContext->globalScopeInstance ? INSTANCE_GLOBAL : INSTANCE_SELF;
    forEach(Variable, variable, runner->dataWin->vari.variables, runner->dataWin->vari.variableCount) {
        if (variable->instanceType == scope && variable->varID >= 0 && strcmp(variable->name, name) == 0) return variable->varID;
    }
    return -1;
}

static float getNumber(Runner* runner, Instance* inst, const char* name) {
    int32_t id = varId(runner, inst, name);
    return id >= 0 ? (float) RValue_toReal(Instance_getSelfVar(inst, id)) : 0.0f;
}

static void setGlobal(Runner* runner, const char* name, int32_t value) {
    Instance* globals = runner->vmContext->globalScopeInstance;
    int32_t id = varId(runner, globals, name);
    if (id >= 0) Instance_setSelfVar(globals, id, RValue_makeInt32(value));
}

static Instance* findInstance(Runner* runner, int32_t objectIndex) {
    if (0 > objectIndex) return nullptr;
    repeat(arrlen(runner->instancesByObject[objectIndex]), i) {
        Instance* inst = runner->instancesByObject[objectIndex][i];
        if (inst->active && !inst->destroyed) return inst;
    }
    return nullptr;
}

void ExtrasConsole_start(Runner* runner) {
    DataWin* dataWin = runner->dataWin;
    ExtrasConsole_stop();
    gConsoleRunner = runner;
    ExtrasBorders_start(runner);
    gCodeFlags = safeCalloc(dataWin->code.count, 1);
    repeat(dataWin->code.count, i) {
        repeat(sizeof(allowlist) / sizeof(*allowlist), j) {
            if (strcmp(dataWin->code.entries[i].name, allowlist[j].code) == 0) gCodeFlags[i] = allowlist[j].flags;
        }
    }
    repeat(dataWin->bgnd.count, i) {
        repeat(sizeof(borders) / sizeof(*borders), j) {
            if (j > 0 && strcmp(dataWin->bgnd.backgrounds[i].name, borders[j].background) == 0) gBorderBackgrounds[j] = (int32_t) i;
        }
    }
    repeat(dataWin->objt.count, i) {
        const char* name = dataWin->objt.objects[i].name;
        if (strcmp(name, "obj_time") == 0) gTimeObject = (int32_t) i;
        else if (strcmp(name, "obj_essaystuff") == 0) gEssayObject = (int32_t) i;
        else if (strcmp(name, "obj_dogshrine") == 0) gShrineObject = (int32_t) i;
    }
}

void ExtrasConsole_stop(void) {
    free(gCodeFlags);
    gCodeFlags = nullptr;
    repeat(BS_BORDER_RAD + 1, i) gBorderBackgrounds[i] = -1;
    gConsoleRunner = nullptr;
    ExtrasBorders_stop();
    gSeesPs4 = false;
    gPrimedTime = 0;
    gShownBorder = BS_BORDER_OFF;
    gTimeObject = gEssayObject = gShrineObject = -1;
    gTextCount = 0;
    gTextKey = 0;
}

// ===[ PS4 for a few events ]===

static void seePs4(Runner* runner, bool on) {
    gSeesPs4 = on;
    runner->osType = on ? OS_PS4 : OS_WINDOWS;
    setGlobal(runner, "osflavor", on ? 4 : 1); // the values obj_time gives PS4 and Windows
}

// The PS4 date with Papyrus sets flag 82, which opens the sink. A save that finished the date on PC would be locked out for good.
static void openSinkAfterDate(Runner* runner) {
    int32_t id = varId(runner, runner->vmContext->globalScopeInstance, "flag");
    RValue flags = id >= 0 ? Instance_getSelfVar(runner->vmContext->globalScopeInstance, id) : RValue_makeUndefined();
    if (flags.type != RVALUE_ARRAY) return;
    RValue* date = GMLArray_slot(flags.array, 88);
    RValue* sink = GMLArray_slot(flags.array, 82);
    if (date != nullptr && sink != nullptr && RValue_toReal(*date) >= 4) *sink = RValue_makeReal(1);
}

bool ExtrasConsole_enterEvent(Runner* runner, int32_t codeId) {
    bool previous = gSeesPs4;
    uint8_t flags = gCodeFlags != nullptr && codeId >= 0 ? gCodeFlags[codeId] : 0;
    bool wanted = (flags & SEES_PS4_FOR_BORDER && ExtrasConsole_borderOn()) || (flags & SEES_PS4_FOR_CONTENT && gExtras.consoleContent);
    if (wanted != previous) seePs4(runner, wanted);
    if (wanted && flags & KITCHEN_CREATE) openSinkAfterDate(runner);
    return previous;
}

void ExtrasConsole_leaveEvent(Runner* runner, bool previous) {
    if (previous != gSeesPs4) seePs4(runner, previous);
}

// The PC data.win has the shrine's object, art and text, but its room is empty. The object puts itself in the right place.
static void placeDogShrine(Runner* runner) {
    if (!gExtras.consoleContent || 0 > gShrineObject || runner->currentRoom == nullptr || strcmp(runner->currentRoom->name, "room_dogshrine") != 0) return;
    if (findInstance(runner, gShrineObject) == nullptr) Runner_createInstance(runner, 0, 0, gShrineObject);
}

// ===[ Borders ]===

// The PC data.win names the border backgrounds but has no picture for them; extras_borders.c steps in.
bool ExtrasConsole_borderOn(void) {
    if (gConsoleRunner == nullptr || BS_BORDER_OFF >= gExtras.border || gExtras.border > BS_BORDER_RAD) return false;
    return ExtrasBorders_has(gConsoleRunner, gBorderBackgrounds[gExtras.border]);
}

// The app's choice must not reach the game's own setting, which its settings menu saves in config.ini.
void ExtrasConsole_beginPostDraw(Runner* runner) {
    Instance* globals = runner->vmContext->globalScopeInstance;
    if (gShownBorder != gExtras.border) { // like the settings menu: the state means different things per border
        gShownBorder = gExtras.border;
        setGlobal(runner, "screen_border_state", 0);
        setGlobal(runner, "screen_border_dynamic_fade_id", 0);
        setGlobal(runner, "screen_border_dynamic_fade_level", 0);
    }
    gGameBorderId = (int32_t) getNumber(runner, globals, "screen_border_id");
    setGlobal(runner, "screen_border_id", borders[gExtras.border].id);
}

void ExtrasConsole_endPostDraw(Runner* runner) {
    setGlobal(runner, "screen_border_id", gGameBorderId);
}

void ExtrasConsole_postDrawSize(int32_t* w, int32_t* h) {
    if (!ExtrasConsole_borderOn()) return;
    *w = BORDER_W;
    *h = BORDER_H;
}

void ExtrasConsole_windowSize(int32_t* w, int32_t* h) {
    if (gSeesPs4) ExtrasConsole_postDrawSize(w, h);
}

// A PS4 switches borders on at boot, in an event that must stay PC. From there on the game's own code keeps the flag right on PC too,
// so it is always done: a border chosen in the middle of a fight then behaves as if it had been there from the start.
static void primeBorder(Runner* runner) {
    Instance* time = findInstance(runner, gTimeObject);
    if (time == nullptr || time->instanceId == gPrimedTime || getNumber(runner, time, "started") != 1) return;
    gPrimedTime = time->instanceId;
    setGlobal(runner, "screen_border_active", 1);
}

// ===[ Typed text ]===

#define VK_PACKET 231 // Windows' key for typed characters: a key press that is no real key, so never confirm or cancel

bool ExtrasConsole_wantsText(Runner* runner) {
    Instance* essay = findInstance(runner, gEssayObject);
    return essay != nullptr && getNumber(runner, essay, "cantype") == 1 && getNumber(runner, essay, "keyboard_present") == 1;
}

void ExtrasConsole_queueText(uint32_t codepoint) {
    // keyboard_lastchar holds one ASCII character
    if ((codepoint != VK_BACKSPACE && ' ' > codepoint) || codepoint > '~' || gTextCount == sizeof(gText)) return;
    gText[(gTextHead + gTextCount++) % sizeof(gText)] = (uint8_t) codepoint;
}

// Text, one per step: the game looks at a single character each step, but a keyboard can deliver a whole word at once.
void ExtrasConsole_beforeStep(Runner* runner) {
    placeDogShrine(runner);
    if (gTextCount == 0) return;
    if (!ExtrasConsole_wantsText(runner)) {
        gTextCount = 0;
        return;
    }
    uint8_t character = gText[gTextHead];
    gTextHead = (gTextHead + 1) % sizeof(gText);
    gTextCount--;
    gTextKey = character == VK_BACKSPACE ? VK_BACKSPACE : VK_PACKET;
    RunnerKeyboard_onKeyDown(runner->keyboard, gTextKey);
    RunnerKeyboard_onCharacter(runner->keyboard, character);
}

void ExtrasConsole_afterStep(Runner* runner) {
    if (gTextKey != 0) RunnerKeyboard_onKeyUp(runner->keyboard, gTextKey);
    gTextKey = 0;
    primeBorder(runner);
}

// ===[ Music or effect ]===

// Music: the .ogg files next to data.win, that is everything not embedded in AUDO, except the effects among them.
static bool isMusic(const DataWin* dataWin, int32_t soundIndex) {
    static const char* const effects[] = {
        "mus_churchbell", "mus_cymbal", "mus_doorclose", "mus_dooropen", "mus_harpnoise", "mus_intronoise", "mus_mett_applause", "mus_mett_cheer",
        "mus_rimshot", "mus_smallshock", "mus_snowwalk", "mus_sticksnap", "mus_whoopee",
    };
    if (0 > soundIndex || (uint32_t) soundIndex >= dataWin->sond.count) return true; // audio_create_stream: always a file
    const Sound* sound = &dataWin->sond.sounds[soundIndex];
    if (sound->flags & (AUDIO_ENTRY_FLAG_IS_EMBEDDED | AUDIO_ENTRY_FLAG_IS_COMPRESSED)) return false;
    if (strcmp(sound->name, "snd_mushroomdance") == 0) return true;
    if (strncmp(sound->name, "snd_", 4) == 0 || strncmp(sound->name, "mus_sfx_", 8) == 0 || strstr(sound->name, "laugh") != nullptr) return false;
    repeat(sizeof(effects) / sizeof(*effects), i) {
        if (strcmp(sound->name, effects[i]) == 0) return false;
    }
    return true;
}

float ExtrasConsole_soundVolume(const DataWin* dataWin, int32_t soundIndex) {
    return isMusic(dataWin, soundIndex) ? gMusicVolume : gEffectsVolume;
}
#endif
