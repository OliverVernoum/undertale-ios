// DELTARUNE battle dojo. Puts the party of the story into the room of the story and starts the encounter with the
// game's own scripts; the objects that would play the scene around it are taken out of the room first. Everything is found by name.
#ifdef BS_EXTRAS
#include "extras_dr_dojo.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "bs_bridge.h"
#include "extras.h"
#include "gml_array.h"
#include "instance.h"
#include "log.h"
#include "runner.h"
#include "stb_ds.h"
#include "utils.h"
#include "vm.h"

typedef struct {
    BSDrBattle info;
    int32_t encounter;
    const char* party; // K, S, R, N in the order of the story
    const char* room;
    int32_t x, y;      // where Kris stands, which decides what the camera shows; 0 = as the room has it
    const char* music; // null: battle.ogg
    int32_t special;   // scr_battle's argument, global.specialbattle
    // What the scene around it does: "flag.54=1 plot=20" sets globals, "obj_a.con=2" a variable of an object of the room, "+obj_a" or
    // "+obj_a@40,20" creates an object (from the camera's corner) and "-obj_a" takes one away once the battle is on its way
    const char* set;
    const char* keep;  // objects of the scene that the battle needs, " obj_a obj_b "
} Entry;

// ===[ The game's own things, by name ]===

static int32_t asset(Runner* runner, const char* name) {
    ptrdiff_t slot = shgeti(runner->assetsByName, (char*) name);
    return 0 > slot ? -1 : runner->assetsByName[slot].value;
}

static Instance* first(Runner* runner, const char* object) {
    int32_t index = asset(runner, object);
    if (0 > index) return nullptr;
    repeat(arrlen(runner->instancesByObject[index]), i) {
        Instance* inst = runner->instancesByObject[index][i];
        if (inst->active && !inst->destroyed) return inst;
    }
    return nullptr;
}

// A name can stand for several variables, and arrays of the global scope are filed as "self": the one the instance has is meant
static RValue* variable(Runner* runner, Instance* inst, const char* name, int32_t index) {
    Vari* vari = &runner->dataWin->vari;
    repeat(vari->variableCount, i) {
        if (0 > vari->variables[i].varID || strcmp(vari->variables[i].name, name) != 0) continue;
        RValue* value = IntRValueHashMap_findSlot(&inst->selfVars, vari->variables[i].varID);
        if (value == nullptr) continue;
        if (0 > index) return value;
        return value->type == RVALUE_ARRAY ? GMLArray_slot(value->array, index) : nullptr;
    }
    return nullptr;
}

static RValue* global(Runner* runner, const char* name, int32_t index) {
    return variable(runner, runner->vmContext->globalScopeInstance, name, index);
}

static double get(Runner* runner, const char* name, int32_t index) {
    RValue* value = global(runner, name, index);
    return value != nullptr && value->type != RVALUE_UNDEFINED ? RValue_toReal(*value) : 0;
}

static void set(Runner* runner, const char* name, int32_t index, double number) {
    RValue* value = global(runner, name, index);
    if (value == nullptr) { logWarn("DELTARUNE dojo: no global.%s[%d]\n", name, index); return; }
    RValue_free(value);
    *value = RValue_makeReal(number);
}

static double number(Runner* runner, Instance* inst, const char* name) {
    RValue* value = variable(runner, inst, name, -1);
    return value != nullptr && value->type != RVALUE_UNDEFINED ? RValue_toReal(*value) : 0;
}

// One of the game's scripts, run as if by its menu object. The arguments are given away.
static double call(Runner* runner, const char* script, int32_t argCount, const RValue* args) {
    char name[96];
    snprintf(name, sizeof(name), "gml_Script_%s", script);
    VMContext* vm = runner->vmContext;
    ptrdiff_t slot = shgeti(vm->codeIndexByName, name);
    Instance* self = first(runner, "obj_darkcontroller");
    if (self == nullptr) self = first(runner, "obj_gamecontroller");
    if (self == nullptr) self = first(runner, "obj_time");
    if (0 > slot || self == nullptr) { logError("DELTARUNE dojo: cannot call %s\n", script); return 0; }
    int32_t base = vm->stack.top;
    repeat(argCount, i) vm->stack.slots[vm->stack.top++] = args[i];
    RValue result = VM_executeCode(vm, vm->codeIndexByName[slot].value, self, self, CODE_NOT_RELATED_TO_EVENTS, CODE_NOT_RELATED_TO_EVENTS, CODE_NOT_RELATED_TO_EVENTS, argCount);
    while (vm->stack.top > base) RValue_free(&vm->stack.slots[--vm->stack.top]);
    double number = result.type == RVALUE_UNDEFINED || result.type == RVALUE_STRING ? 0 : RValue_toReal(result);
    RValue_free(&result);
    return number;
}
#define ARGS(...) (int32_t) (sizeof((RValue[]) { __VA_ARGS__ }) / sizeof(RValue)), (RValue[]) { __VA_ARGS__ }
#define NUM(number) RValue_makeReal(number)

// Through the game's script: objects have no depth of their own in this version of GameMaker, it knows them
static Instance* create(Runner* runner, const char* object, double x, double y) {
    int32_t index = asset(runner, object);
    if (0 > index) return nullptr;
    int32_t id = (int32_t) call(runner, "instance_create", ARGS(NUM(x), NUM(y), NUM(index)));
    return hmget(runner->instancesById, id);
}

static double music(Runner* runner, const char* file) {
    return call(runner, "snd_init", ARGS(RValue_makeString(file)));
}

static void destroyAll(Runner* runner, const char* object) {
    int32_t index = asset(runner, object);
    if (index >= 0) repeat(arrlen(runner->instancesByObject[index]), i) Runner_destroyInstance(runner, runner->instancesByObject[index][i], false);
}

// ===[ The battles ]===

#define MAIN BS_DR_MAIN
#define MINI BS_DR_MINI
#define SECRET BS_DR_SECRET
#define REGULAR BS_DR_REGULAR
static const Entry ENTRIES[] = {
    // Chapter 1. Until the castle Susie fights as she likes (global.charauto)
    { { "Lancer", 1, MAIN }, 2, "KS", "room_castle_front", .special = 3 },
    { { "Dummy", 1, REGULAR }, 3, "KR", "room_castle_tutorial", .special = 3 },
    { { "Rudinn", 1, REGULAR }, 4, "KR", "room_field1" },
    { { "Rudinn x2", 1, REGULAR }, 5, "KR", "room_field2" },
    { { "Rudinn + Hathy", 1, REGULAR }, 6, "KR", "room_field_puzzle1" },
    { { "Hathy x3", 1, REGULAR }, 9, "KR", "room_field_maze" },
    { { "C.Round", 1, REGULAR }, 7, "KRS", "room_field_getsusie" },
    { { "Jigsawry x3", 1, REGULAR }, 22, "KRS", "room_field3" },
    { { "Rudinn x2 + Hathy", 1, REGULAR }, 33, "KRS", "room_field4" },
    { { "Jigsawry + Rudinn + Hathy", 1, REGULAR }, 23, "KRS", "room_field_secret1" },
    { { "Ponman x2", 1, REGULAR }, 13, "KRS", "room_field_checkers2" },
    { { "Ponman x3", 1, REGULAR }, 14, "KRS", "room_field_checkers5" },
    { { "K.Round", 1, MINI }, 12, "KRS", "room_field_checkersboss", .music = "checkers.ogg", .special = 3 },
    { { "Rabbick", 1, REGULAR }, 16, "KR", "room_forest_area0" },
    { { "Rabbick x2", 1, REGULAR }, 17, "KR", "room_forest_area1" },
    { { "Clover", 1, MINI }, 8, "KR", "room_forest_area3" },
    { { "Rabbick + Rudinn", 1, REGULAR }, 24, "KR", "room_forest_area3" },
    { { "Rabbick x3", 1, REGULAR }, 32, "KR", "room_forest_secret1" },
    { { "Bloxer", 1, REGULAR }, 18, "KR", "room_forest_beforeclover" },
    { { "Bloxer x2", 1, REGULAR }, 19, "KR", "room_forest_area4" },
    { { "Susie & Lancer", 1, MAIN }, 31, "KR", "room_forest_fightsusie", .music = "lancerfight.ogg", .special = 3 },
    { { "Lancer (Susie alone)", 1, MAIN }, 20, "S", "room_cc_prisonlancer", .music = "vs_susie.ogg", .set = "charauto.2=0" },
    { { "Jevil", 1, SECRET }, 25, "KSR", "room_cc_joker", .music = "joker.ogg", .special = 3, .set = "charauto.2=0" },
    { { "Rudinn Ranger x2", 1, REGULAR }, 28, "KSR", "room_cc_1f", .set = "charauto.2=0" },
    { { "Head Hathy x3", 1, REGULAR }, 30, "KSR", "room_cc_3f", .set = "charauto.2=0" },
    { { "K.Round (round two)", 1, MINI }, 27, "KSR", "room_cc_6f", .music = "checkers.ogg", .special = 3, .set = "charauto.2=0" },
    { { "King", 1, MAIN }, 40, "KSR", "room_cc_kingbattle", .music = "kingboss.ogg", .special = 3, .set = "charauto.2=0" },

    // Chapter 2
    { { "Werewire x2", 2, REGULAR }, 53, "KSR", "room_dw_cyber_intro_2" },
    { { "Tasque x2", 2, REGULAR }, 52, "KSR", "room_dw_cyber_tasque_battle" },
    { { "Virovirokun x2", 2, REGULAR }, 55, "KSR", "room_dw_cyber_maze_virokun" },
    { { "Werewire + Tasque + Virovirokun", 2, REGULAR }, 74, "KSR", "room_dw_cyber_maze_queenscreen" },
    { { "Sweet Cap'n Cakes", 2, MINI }, 62, "KSR", "room_dw_cyber_music_final", .special = 1 },
    { { "Berdly", 2, MAIN }, 58, "KSR", "room_dw_cyber_rollercoaster", .music = "berdly_chase.ogg", .special = 3 },
    { { "Poppup x2", 2, REGULAR }, 51, "KN", "room_dw_city_roadblock" },
    { { "Poppup + Virovirokun", 2, REGULAR }, 88, "KN", "room_dw_city_poppup" },
    { { "Poppup + Maus", 2, REGULAR }, 101, "KN", "room_dw_city_poppup" },
    { { "Ambyu-Lance", 2, REGULAR }, 97, "KN", "room_dw_city_traffic_1" },
    { { "Tasque", 2, REGULAR }, 98, "KN", "room_dw_city_traffic_1" },
    { { "Werewire", 2, REGULAR }, 95, "KN", "room_dw_city_traffic_2" },
    { { "Virovirokun", 2, REGULAR }, 96, "KN", "room_dw_city_traffic_2" },
    { { "Ambyu-Lance x2", 2, REGULAR }, 50, "KN", "room_dw_city_big_1" },
    { { "Ambyu-Lance + Virovirokun", 2, REGULAR }, 69, "KN", "room_dw_city_big_2" },
    { { "Tasque x3", 2, REGULAR }, 87, "KN", "room_dw_city_queen_drunk" },
    { { "Maus", 2, REGULAR }, 66, "KN", "room_dw_city_cheesemaze" },
    { { "Maus x2", 2, REGULAR }, 54, "KN", "room_dw_city_cheesemaze" },
    { { "Ambyu-Lance x3", 2, REGULAR }, 85, "KN", "room_dw_city_traffic_3" },
    { { "Virovirokun x2 + Tasque", 2, REGULAR }, 86, "KN", "room_dw_city_traffic_3" },
    { { "Berdly (in the city)", 2, MAIN }, 82, "KN", "room_dw_city_berdly", .music = "berdly_chase.ogg", .special = 1 },
    { { "Spamton", 2, MAIN }, 60, "K", "room_dw_city_spamton_alley", .music = "spamton_battle.ogg", .special = 1 },
    { { "Maus x3", 2, REGULAR }, 79, "KSR", "room_dw_city_postbaseball_2" },
    { { "Tasque Manager", 2, MINI }, 57, "KSR", "room_dw_mansion_tasquePaintings" },
    { { "Swatchling x2", 2, REGULAR }, 64, "KSR", "room_dw_mansion_single_pot" },
    { { "Swatchling x3", 2, REGULAR }, 56, "KSR", "room_dw_mansion_east_2f_c" },
    { { "Mauswheel", 2, MINI }, 83, "KSR", "room_dw_mansion_kitchen" },
    { { "Pipis x3", 2, REGULAR }, 102, "KSR", "room_dw_mansion_dining3" },
    { { "Rouxls Kaard", 2, MINI }, 63, "KR", "room_dw_mansion_acid_tunnel_loop_rouxls", .music = "rouxls_battle.ogg", .special = 1 },
    { { "Werewerewire", 2, MINI }, 81, "KSR", "room_dw_mansion_east_4f_b" },
    { { "Queen", 2, MAIN }, 59, "KSR", "room_dw_mansion_east_4f_d", .music = "queen_boss.ogg", .special = 1, .set = "-obj_battleback" },
    { { "Giga Queen", 2, MAIN }, 84, "K", "room_dw_mansion_top", .special = 2 },
    { { "Spamton NEO", 2, SECRET }, 61, "KSR", "room_dw_mansion_b_east", .music = "spamton_neo_mix_ex_wip.ogg", .special = 1, .keep = " obj_ch2_sceneex2 ",
        .set = "flag.309=8 obj_ch2_sceneex2.con=-1 obj_ch2_sceneex2.cityscape_active=1 +o_coaster_controller_sneo -obj_battleback" },

    // Chapter 3
    { { "Shadowguy x2", 3, REGULAR }, 110, "KSR", "room_board_1", .special = 0 },
    { { "Lanino & Elnina", 3, MINI }, 113, "KSR", "room_board_1" },
    { { "Pippins x2", 3, REGULAR }, 122, "KSR", "room_board_2" },
    { { "Pippins x3", 3, REGULAR }, 123, "KSR", "room_board_2" },
    { { "Shuttah", 3, MINI }, 111, "KSR", "room_board_2" },
    { { "Rouxls Kaard", 3, MINI }, 114, "KSR", "room_dw_teevie_chef", .special = 1 },
    { { "Zapper x2", 3, REGULAR }, 112, "KSR", "room_dw_teevie_stealth" },
    { { "Zapper + Shuttah", 3, REGULAR }, 118, "KSR", "room_dw_teevie_shuttahmaze" },
    { { "Zapper + Pippins", 3, REGULAR }, 137, "KSR", "room_dw_teevie_maze" },
    { { "Shadowguy + Pippins x2", 3, REGULAR }, 136, "KSR", "room_dw_teevie_susiezilla" },
    { { "Ribbick", 3, REGULAR }, 125, "KSR", "room_dw_teevie_ribbicks_a" },
    { { "Ribbick x2", 3, REGULAR }, 126, "KSR", "room_dw_b3bs_rabbick_b" },
    { { "Zapper", 3, REGULAR }, 138, "K", "room_dw_green_room" },
    { { "Watercooler", 3, MINI }, 139, "KSR", "room_dw_b3bs_watercooler" },
    { { "Tenna (the challenge)", 3, REGULAR }, 133, "KSR", "room_ch3_gameshowroom", .music = "board_4_challenge.ogg", .special = 1 },
    { { "Shadowguy (the challenge)", 3, REGULAR }, 134, "KSR", "room_ch3_gameshowroom", .music = "board_4_challenge.ogg", .special = 1 },
    { { "Zapper (the challenge)", 3, REGULAR }, 135, "KSR", "room_ch3_gameshowroom", .music = "board_4_challenge.ogg", .special = 1 },
    { { "Lanino & Elnina (the rematch)", 3, MINI }, 141, "KSR", "room_ch3_gameshowroom", .special = 0 },
    { { "Tenna", 3, MAIN }, 121, "KSR", "room_dw_snow_zone_battle", .music = "tenna_battle.ogg", .special = 1, .set = "-obj_battleback" },
    { { "Roaring Knight", 3, MAIN }, 115, "KSR", "room_dw_snow_zone", .x = 2560, .y = 240, .music = "knight.ogg", .special = 1, .set = "-obj_battleback" },

    // Chapter 4
    { { "Guei x2", 4, REGULAR }, 150, "KSR", "room_dw_church_intro_guei" },
    { { "Balthizard x2", 4, REGULAR }, 151, "KSR", "room_dw_church_turtles" },
    { { "Bibliox x2", 4, REGULAR }, 152, "KSR", "room_dw_church_biblioxencounter" },
    { { "Guei + Balthizard", 4, REGULAR }, 158, "KSR", "room_dw_church_tallbookcases" },
    { { "Mizzle x2", 4, REGULAR }, 153, "KSR", "room_dw_church_mizzleencounter" },
    { { "Miss Mizzle", 4, MINI }, 183, "KSR", "room_dw_church_holywatercooler" },
    { { "Wicabel x2", 4, REGULAR }, 154, "KSR", "room_dw_church_secretpiano" },
    { { "Organikk x2", 4, REGULAR }, 156, "KSR", "room_dw_church_worshiproom" },
    { { "Jackenstein", 4, MINI }, 174, "KSR", "room_dw_church_jackenstein", .music = "pumpkin_boss.ogg", .special = 1 },
    { { "Hammer of Justice", 4, SECRET }, 160, "S", "room_dw_church_arena", .x = 821, .y = 381, .music = "ch4_extra_boss.ogg", .special = 1,
        .set = "+obj_dw_church_arena_bg -obj_battleback" },
    { { "Winglade x2", 4, REGULAR }, 155, "KS", "room_dw_churchb_prophecyencounter" },
    { { "Winglade + Organikk", 4, REGULAR }, 191, "KS", "room_dw_churchb_moneyfountain" },
    { { "Wicabel", 4, REGULAR }, 190, "K", "room_dw_churchb_bellroom" },
    { { "Wicabel + Organikk", 4, REGULAR }, 157, "K", "room_dw_churchb_gallery" },
    { { "Organikk + Wicabel", 4, REGULAR }, 187, "KS", "room_dw_churchb_darkclimb" },
    { { "The Sound of Justice", 4, MAIN }, 176, "S", "room_dw_churchb_nongerson", .music = "statue_chord_basic.ogg", .special = 1 },
    { { "The Sound of Justice 2", 4, MAIN }, 186, "K", "room_dw_churchb_nongerson", .music = "statue_chord_basic.ogg", .special = 1 },
    { { "Bibliox + Winglade", 4, REGULAR }, 161, "KSR", "room_dw_churchc_encounter1" },
    { { "Organikk x2 + Wicabel", 4, REGULAR }, 188, "KSR", "room_dw_churchc_encounter2" },
    { { "Balthizard + Mizzle + Guei", 4, REGULAR }, 189, "KSR", "room_dw_churchc_angelprophecy_encounter" },
    { { "Titan Spawn x2", 4, REGULAR }, 177, "KSR", "room_dw_churchc_titanclimb1_post" },
    { { "Titan", 4, MAIN }, 175, "KSR", "room_dw_churchc_titanclimb2_post", .music = "titan_battle.ogg", .special = 1, .set = "-obj_battleback" },

    // Chapter 5
    { { "Floradinn x2", 5, REGULAR }, 200, "KSR", "room_dw_garden_floradinnencounter" },
    { { "Floradinn x2 (the rush)", 5, REGULAR }, 226, "KSR", "room_dw_garden_enemyrush" },
    { { "Leafling x2", 5, REGULAR }, 201, "KSR", "room_dw_cliff_twirlflowerwind" },
    { { "Sheary x2", 5, REGULAR }, 205, "KSR", "room_dw_garden_shearyguide" },
    { { "Aqua", 5, MINI }, 220, "K", "room_dw_garden_aqua", .special = 3 },
    { { "Pink", 5, SECRET }, 224, "KSR", "room_dw_pink_encounter", .special = 3 },
    { { "Scarecrow", 5, REGULAR }, 212, "KSR", "room_dw_cliff_shicave" },
    { { "Scarecrow x2", 5, REGULAR }, 211, "KSR", "room_dw_cliff_precipice" },
    { { "Scarecrow + Kawkaw", 5, REGULAR }, 202, "KSR", "room_dw_cliff_precipice" },
    { { "Kawkaw x2", 5, REGULAR }, 204, "KSR", "room_dw_cliff_kawkawdash" },
    { { "Netskie", 5, MINI }, 206, "KSR", "room_dw_cliff_netskieclimb" },
    { { "Seth & Aqua", 5, MINI }, 223, "KSR", "room_dw_cliff_sethaqua_battle", .special = 3 },
    { { "Shinobeetle x2", 5, REGULAR }, 203, "KSR", "room_dw_fcastle_shinobeetle_encounter" },
    { { "Shinobeetle", 5, REGULAR }, 232, "KSR", "room_dw_fcastle_seth_encounter" },
    { { "Terracota", 5, MINI }, 207, "KSR", "room_dw_fcastle_terracotta_encounter" },
    { { "Blue & Yellow", 5, MINI }, 222, "KSR", "room_dw_fcastle_yellowjail", .music = "miniboss_new_section_idea_wip.ogg", .special = 3 },
    { { "Orange & Green", 5, MINI }, 221, "KSR", "room_dw_fcastle_green_orange_battle", .special = 3 },
    { { "Scarecrow x3", 5, REGULAR }, 233, "KSR", "room_dw_fcastle_ultradash" },
    { { "Floradinn x3", 5, REGULAR }, 214, "KSR", "room_dw_fcastle_ultradash" },
    { { "Floradinn", 5, REGULAR }, 230, "KSR", "room_dw_post_fountain_close" },
    { { "Flowery", 5, MAIN }, 225, "KSR", "room_dw_fcastle_flowery", .x = 1622, .y = 160,
        .set = "+obj_flowery_battle_transition obj_flowery_battle_transition.con=3 -obj_battleback" },
};
#define ENTRY_COUNT ((int32_t) (sizeof(ENTRIES) / sizeof(*ENTRIES)))

int32_t bs_dr_battle_count(void) { return ENTRY_COUNT; }

const BSDrBattle* bs_dr_battle(int32_t index) {
    return 0 > index || index >= ENTRY_COUNT ? nullptr : &ENTRIES[index].info;
}

// ===[ A run ]===

typedef enum { BOOT, ENTERING, STARTING, FIGHTING } Phase;
#define ITEM_COUNT 12
#define PATIENCE 300 // steps a battle may take to appear before something is broken

static struct {
    bool active;
    int32_t* battles;
    int32_t count, won, chapter;
    bool heal;
    Phase phase;
    int32_t steps; // in this phase
    bool seen;     // the battle is up
    bool carried;  // hp and items below are from the fight before
    double hp[5], items[ITEM_COUNT];
} g;

bool DrDojo_active(void) { return g.active; }
bool DrDojo_waiting(void) { return g.active && g.phase != FIGHTING; }
int32_t bs_dr_dojo_won(void) { return g.won; }

static const Entry* current(void) { return &ENTRIES[g.battles[g.won]]; }

static void enterPhase(Phase phase) {
    g.phase = phase;
    g.steps = 0;
    g.seen = false;
}

static void openChapter(Runner* runner) {
    char folder[32];
    snprintf(folder, sizeof(folder), "%s/chapter%d_windows", g.chapter != 0 ? "/.." : "", current()->info.chapter);
    runner->pendingWorkingDirectory = safeStrdup(folder);
    runner->pendingLaunchParameters = safeStrdup("-game data.win launcher switch_-1 returning_0");
    g.chapter = current()->info.chapter;
    enterPhase(BOOT);
}

bool bs_dr_dojo_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, const int32_t* battles, int32_t count, bool healBetween) {
    if (bs_is_running() || battles == nullptr || count < 1 || count > BS_DOJO_MAX) return false;
    repeat(count, i) if (0 > battles[i] || battles[i] >= ENTRY_COUNT) return false;
    if (!bs_start(dataWinPath, scratchPath, hostFramebuffer)) return false;
    if (gExtrasOn) { bs_stop(); return false; } // Undertale
    memset(&g, 0, sizeof(g));
    g.battles = safeMalloc((size_t) count * sizeof(*battles));
    memcpy(g.battles, battles, (size_t) count * sizeof(*battles));
    g.count = count;
    g.heal = healBetween;
    g.active = true;
    return true;
}

void DrDojo_stop(void) {
    free(g.battles);
    g.battles = nullptr;
    g.active = false; // g.won stays readable
}

static bool startsWith(const char* text, const char* start) { return strncmp(text, start, strlen(start)) == 0; }

static void setAll(Runner* runner, const char* list, bool started) {
    char word[128];
    int length;
    for (; list != nullptr && sscanf(list, " %127s%n", word, &length) == 1; list += length) {
        if (word[0] == '-') { if (started) destroyAll(runner, word + 1); continue; }
        if (word[0] == '+') {
            float x = 0, y = 0;
            char* at = strchr(word, '@');
            if (at != nullptr) { sscanf(at, "@%f,%f", &x, &y); *at = '\0'; }
            if (started) create(runner, word + 1, call(runner, "camerax", 0, nullptr) + x, call(runner, "cameray", 0, nullptr) + y);
            continue;
        }
        char* value = strchr(word, '=');
        if (value == nullptr) continue;
        *value++ = '\0';
        char* dot = strchr(word, '.');
        if (dot != nullptr) *dot++ = '\0';
        if (startsWith(word, "obj_") || startsWith(word, "o_")) {
            Instance* inst = first(runner, word);
            RValue* slot = inst != nullptr ? variable(runner, inst, dot, -1) : nullptr;
            if (slot == nullptr) continue;
            RValue_free(slot);
            *slot = NUM(atof(value));
        } else if (!started) {
            set(runner, word, dot != nullptr ? atoi(dot) : -1, atof(value));
        }
    }
}

// What the party of each chapter wears and carries: things its chests, shops and defeated enemies give before its end
typedef struct { int8_t weapon, armor1, armor2; } Gear;
static const struct { Gear gear[5]; int8_t items[ITEM_COUNT]; } KITS[6] = {
    [1] = { { [1] = { 5, 1, 1 }, [2] = { 6, 1, 1 }, [3] = { 9, 4, 1 } }, { 6, 2, 11, 8, 8, 1, 1, 1 } },
    [2] = { { [1] = { 16, 11, 10 }, [2] = { 17, 11, 8 }, [3] = { 18, 9, 10 }, [4] = { 12, 14, 22 } }, { 6, 2, 22, 22, 16, 25, 8, 28 } },
    [3] = { { [1] = { 23, 25, 11 }, [2] = { 24, 25, 11 }, [3] = { 25, 9, 11 } }, { 39, 2, 39, 34, 34, 22, 36, 28 } },
    [4] = { { [1] = { 53, 50, 25 }, [2] = { 54, 50, 25 }, [3] = { 51, 53, 25 } }, { 39, 2, 2, 60, 61, 61, 62, 34, 28 } },
    [5] = { { [1] = { 30, 32, 50 }, [2] = { 31, 32, 50 }, [3] = { 37, 33, 50 } }, { 65, 31, 2, 41, 41, 42, 43, 70, 28 } },
};

static int32_t character(char letter) {
    static const char letters[] = "KSRN";
    return (int32_t) (strchr(letters, letter) - letters) + 1;
}

uint32_t Bridge_dojoRules(void); // bs_bridge.c

static void enterRoom(Runner* runner) {
    const Entry* entry = current();
    call(runner, "snd_free_all", 0, nullptr);
    call(runner, "scr_gamestart", 0, nullptr);
    int32_t chapter = entry->info.chapter;
    set(runner, "darkzone", -1, 1);
    set(runner, "entrance", -1, 0);
    set(runner, "interact", -1, 0);
    repeat(4, i) {
        const Gear* gear = &KITS[chapter].gear[i + 1];
        if (gear->weapon == 0) continue;
        set(runner, "charweapon", (int32_t) i + 1, gear->weapon);
        set(runner, "chararmor1", (int32_t) i + 1, gear->armor1);
        set(runner, "chararmor2", (int32_t) i + 1, gear->armor2);
    }
    bool carry = g.carried && !g.heal;
    repeat(ITEM_COUNT, i) set(runner, "item", (int32_t) i, Bridge_dojoRules() & BS_RULE_NO_ITEMS ? 0 : carry ? g.items[i] : KITS[chapter].items[i]);
    repeat(4, i) {
        if (KITS[chapter].gear[i + 1].weapon == 0) continue; // chapter 1 does not know Noelle
        double max = get(runner, "maxhp", (int32_t) i + 1);
        set(runner, "hp", (int32_t) i + 1, carry && g.hp[i + 1] < max ? g.hp[i + 1] : max);
    }
    repeat(3, i) set(runner, "char", (int32_t) i, i < strlen(entry->party) ? character(entry->party[i]) : 0);
    setAll(runner, entry->set, false);
    call(runner, "scr_weaponinfo_mine", 0, nullptr);
    call(runner, "scr_armorinfo_mine", 0, nullptr);
    int32_t room = asset(runner, entry->room);
    if (0 > room) {
        logError("DELTARUNE dojo: no %s\n", entry->room);
        runner->shouldExit = true;
        return;
    }
    runner->pendingRoom = room;
    enterPhase(ENTERING);
}

// Whatever would start a scene, music or a walk out of the room
static bool belongsToScene(const char* name) {
    static const char* const parts[] = { "event", "cutscene", "encounter", "enemy", "door", "npc", "treasure", "trigger", "savepoint", "readable", "musicer", "muslogo", "overworld",
        "obj_dw_", "obj_ch1_", "obj_ch2_", "obj_ch3_", "obj_ch4_", "obj_ch5_", "spawner", "caterpillar", "marker", "actor", "dialoguer", "writer", "animtest" };
    repeat(sizeof(parts) / sizeof(*parts), i) if (strstr(name, parts[i]) != nullptr) return true;
    return false;
}

void DrDojo_roomChanged(Runner* runner) {
    if (!g.active || g.phase != ENTERING) return;
    const Entry* entry = current();
    call(runner, "snd_free_all", 0, nullptr);
    repeat(arrlen(runner->instances), i) {
        Instance* inst = runner->instances[i];
        if (0 > inst->objectIndex || inst->destroyed || inst->persistent) continue;
        const char* name = runner->dataWin->objt.objects[inst->objectIndex].name;
        char listed[96];
        snprintf(listed, sizeof(listed), " %s ", name);
        if (belongsToScene(name) && (entry->keep == nullptr || strstr(entry->keep, listed) == nullptr)) Runner_destroyInstance(runner, inst, false);
    }
    Runner_cleanupDestroyedInstances(runner);

    Instance* kris = first(runner, "obj_mainchara");
    if (kris == nullptr) kris = create(runner, "obj_mainchara", 0, 0);
    if (kris != nullptr && (entry->x != 0 || entry->y != 0)) { kris->x = (float) entry->x; kris->y = (float) entry->y; }
    repeat(3, i) set(runner, "char", (int32_t) i, i < strlen(entry->party) ? character(entry->party[i]) : 0);
    for (int32_t i = 1; kris != nullptr && i < (int32_t) strlen(entry->party); i++) {
        call(runner, "scr_makecaterpillar", ARGS(NUM(kris->x - 60 * i), NUM(kris->y), NUM(character(entry->party[i])), NUM(i - 1)));
    }
    setAll(runner, entry->set, false);
    enterPhase(STARTING);
}

static void startBattle(Runner* runner) {
    const Entry* entry = current();
    if (entry->info.chapter == 1) {
        set(runner, "batmusic", 0, music(runner, entry->music != nullptr ? entry->music : "battle.ogg"));
        set(runner, "flag", 9, 1);
        set(runner, "encounterno", -1, entry->encounter);
        set(runner, "specialbattle", -1, entry->special);
        call(runner, "scr_encountersetup", ARGS(NUM(entry->encounter)));
        create(runner, "obj_battleback", 0, 0);
        create(runner, "obj_encounterbasic", 0, 0);
    } else {
        set(runner, "flag", 9, entry->music != nullptr ? 2 : 1); // 2: it does not choose the music itself
        if (entry->music != nullptr) set(runner, "batmusic", 0, music(runner, entry->music));
        call(runner, "scr_battle", ARGS(NUM(entry->encounter), NUM(entry->special), NUM(0), NUM(0), NUM(0)));
        set(runner, "flag", 9, 1);
    }
    setAll(runner, entry->set, true);
    enterPhase(FIGHTING);
}

static bool nextBattle(Runner* runner) {
    repeat(4, i) g.hp[i + 1] = get(runner, "hp", (int32_t) i + 1);
    repeat(ITEM_COUNT, i) g.items[i] = get(runner, "item", (int32_t) i);
    g.carried = true;
    if (++g.won == g.count) return true;
    if (current()->info.chapter != g.chapter) openChapter(runner);
    else enterRoom(runner);
    return false;
}

bool DrDojo_finished(Runner* runner) {
    if (!g.active || runner->shouldExit) return false;
    g.steps++;
    int32_t pending = runner->pendingRoom;
    switch (g.phase) {
        case BOOT:
            if (g.chapter == 0) openChapter(runner);
            else if (pending >= 0 && strcmp(runner->currentRoom->name, "ROOM_INITIALIZE") == 0) enterRoom(runner); // everything is loaded
            return false;
        case ENTERING: return false;
        case STARTING:
            if (g.steps == 2) startBattle(runner);
            return false;
        case FIGHTING: break;
    }
    if (pending >= 0 && strstr(runner->dataWin->room.rooms[pending].name, "gameover") != nullptr) return true;
    // Giga Queen ends when this alarm tells obj_ch2_scene26, which the dojo removed, to leave the battle
    Instance* punch = first(runner, "obj_rocketpunch_bhero");
    if (punch != nullptr && punch->alarm[1] == 1) return nextBattle(runner);
    Instance* controller = first(runner, "obj_battlecontroller");
    // 2: the bar goes down after the victory. The scenes of the bosses take over from there
    if (controller != nullptr && get(runner, "fighting", -1) == 1 && !(g.seen && number(runner, controller, "intro") == 2)) g.seen = true;
    else if (g.seen) return nextBattle(runner);
    else if (g.steps > PATIENCE) {
        logError("DELTARUNE dojo: %s did not start\n", current()->info.name);
        runner->shouldExit = true;
    }
    return false;
}
#endif
