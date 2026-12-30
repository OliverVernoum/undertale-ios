// Runs a data.win through the bs_* API with a surfaceless GLES3 context: there is no FBO 0 to draw to, as on iOS.
//   harness run   data.win saves/ out/ WxH frames "frame:vk:hold,..." "shotframe,..." [suspendframe [cycles]]
//   harness probe data.win scratch/
//   harness look  data.win scratch/ out/   makes the app's look, see bs_look_start
// Environment, lists separated by commas: VOLUME=0...1  REALTIME=1  WHILE_SUSPENDED=shell command
//   VOLUMES=frame:music:effects,...  frame -1 is before the first start
//   EXTRAS=frame:border:consoleContent,...  TEXT=frame:words (backspace is <)
//   POKE=frame:name=value,...  name is a global, object.variable, flag.N, or room with a room name as value
//   PEEK=frame:name,...        prints it after that frame
//   env: VISUAL="title,colours,backdrops,damage" (numbers), DOJO=index+index+...:level (fights those in saves/, HEAL=1)  PRACTICE=1|2 (see BSPractice)  CALM=1
//   EVENTS=1 (prints hits)  WALL=file.png (saves the area's wall at the last frame)  BRIGHT=1 (prints sudden changes of brightness)
//   harness music file.ogg data.win  plays menu music and blips for a moment
//   harness dojo           lists the battles
//   harness titles saves/  prints the unlocked title screens
//   harness colour mod.win data.win   prints how many sprites it recolours; keeps its verdicts in TMPDIR
//   harness border mod.win            prints how many border pictures it has
//   FUN=1...100 (the fun value)
//   COLOURS_AT=frame (switches the colours over at that frame)
//   DRDOJO=index,first-last,... or all (DELTARUNE battles; saves/ is their scratch folder)  HEAL=1
//     BOT=1 mashes Z and keeps the party alive, BOT=2 also moves about the menus (ACT)  WEAK=frames sets the enemies to 1 HP every so many frames  LOSE=index lets the party fall there
//     LIMIT=frames gives up on a longer battle
//     DRSHOTS=frame,... pictures so many frames into each battle, named after its index
//   harness drdojo         lists them
//   MAPPED=1 (mapped loading)  BUDGET=bytes (texture budget)  WARN=frame,... (a memory warning after that frame)
//   CHAPTER=n (with DELTARUNE's main data.win: goes to that chapter)
//   harness other data.win copy.win   writes a copy with another internal name: the same game, but not Undertale to the engine
//   harness change folder/ scratch/ [rounds]   game_change back and forth between copies of the game made of symlinks in scratch/ (emptied by
//                                      you), then the requests that must be refused. folder/ is the one with data.win.
#include "bs_bridge.h"

#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <dirent.h>
#include <limits.h>
#include <malloc.h>
#include <sys/stat.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include "stb_image_write.h"

#include "runner.h"
#include "instance.h"
#include "extras.h"
#include "overlay_file_system.h"
#include "audio/miniaudio/ma_audio_system.h"
#include "gl/gl_renderer.h"
#include "stb_ds.h"

// The linker sends the engine's Runner_step here (--wrap), which is how the tests get at the running game.
static Runner* gGame;
void __real_Runner_step(Runner* runner);
void __wrap_Runner_step(Runner* runner) { gGame = runner; __real_Runner_step(runner); }
void __real_Runner_free(Runner* runner);
void __wrap_Runner_free(Runner* runner) { gGame = NULL; __real_Runner_free(runner); }

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void initGL(void) {
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    assert(eglInitialize(display, NULL, NULL));
    assert(eglBindAPI(EGL_OPENGL_ES_API));
    EGLConfig config;
    EGLint count;
    assert(eglChooseConfig(display, (EGLint[]) { EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE }, &config, 1, &count) && count);
    // 3.0 exactly: Mesa may hand out 3.2 but Apple stops at 3.0
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, (EGLint[]) { EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE });
    assert(context && eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context));
    printf("GL: %s\n", (const char*) glGetString(GL_VERSION));
}

static void writeFile(const char* path, const void* data, size_t size) {
    FILE* f = fopen(path, "wb");
    assert(f && fwrite(data, 1, size, f) == size && fclose(f) == 0);
}

static int probeTests(const char* dataWin, const char* dir) {
    char name[64], path[1024];
    assert(bs_probe(dataWin, name, sizeof(name)) == 16 && strcmp(name, "UNDERTALE") == 0);
    assert(bs_probe(dataWin, name, 4) == 16 && strcmp(name, "UND") == 0);
    assert(bs_probe(dataWin, name, 1) == 16 && name[0] == '\0');
    assert(bs_probe(dataWin, NULL, 0) == 16);
    assert(bs_probe(NULL, name, sizeof(name)) == 0);
    assert(bs_probe("/nonexistent", name, sizeof(name)) == 0);
    assert(bs_probe("/tmp", name, sizeof(name)) == 0);

    static unsigned char buffer[1 << 20];
    FILE* f = fopen(dataWin, "rb");
    assert(f && fread(buffer, 1, sizeof(buffer), f) == sizeof(buffer));
    fclose(f);
    snprintf(path, sizeof(path), "%s/bad.win", dir);
    size_t sizes[] = { 0, 1, 7, 8, 16, 59, 60, 4096, sizeof(buffer) };
    for (size_t i = 0; i < sizeof(sizes) / sizeof(*sizes); i++) { // truncated
        writeFile(path, buffer, sizes[i]);
        assert(bs_probe(path, name, sizeof(name)) == 0 && name[0] == '\0');
        assert(!bs_start(path, dir, 1));
    }
    buffer[0] = 'X'; // not FORM
    writeFile(path, buffer, sizeof(buffer));
    assert(bs_probe(path, name, sizeof(name)) == 0);
    srand(1);
    for (int round = 0; round < 2000; round++) { // garbage behind a plausible header
        for (int i = 0; i < 512; i++) buffer[i] = (unsigned char) rand();
        memcpy(buffer, "FORM\xF8\x01\0\0GEN8", 12);
        if (round % 2) memcpy(buffer + 12, "\x30\0\0\0\0\x10", 6);
        writeFile(path, buffer, 512);
        assert(bs_probe(path, name, sizeof(name)) == 0);
    }
    // smallest file the probe accepts, with a wild name pointer and then a wild name length
    memset(buffer, 0, 512);
    memcpy(buffer, "FORM\x50\0\0\0GEN8\x30\0\0\0\0\x10", 18);
    memcpy(buffer + 64, "STRG\x04\0\0\0\xFF\xFF\xFF\xFF" "CODE\x04\0\0\0ABCD", 24);
    memset(buffer + 56, 0xFF, 4);
    writeFile(path, buffer, 88);
    assert(bs_probe(path, name, sizeof(name)) == 16 && name[0] == '\0');
    memcpy(buffer + 56, "\x4C\0\0\0", 4);
    writeFile(path, buffer, 88);
    assert(bs_probe(path, name, sizeof(name)) == 16 && strncmp(name, "CODE", 4) == 0);

    // every call must be safe without a runner
    bs_begin_frame(); bs_key(90, true); bs_release_all_keys(); bs_audio_suspend(); bs_audio_resume(); bs_stop();
    bs_text('a'); bs_set_extras((BSExtras) { 0 }); bs_set_music_volume(1); bs_set_effects_volume(1); bs_tap(0.5f, 0.5f, BS_TAP_CHOOSE); bs_swipe(39);
    assert(!bs_is_running() && !bs_wants_text() && bs_target_hz() == 30 && bs_step_and_draw(1, 1, 0) == BS_FRAME_EXIT);
    puts("probe tests passed");
    return 0;
}

static void saveShot(const char* dir, int cycle, int frame, GLuint fbo, int w, int h) {
    char path[1024];
    snprintf(path, sizeof(path), "%s/c%d_%05d.png", dir, cycle, frame);
    unsigned char* pixels = malloc((size_t) w * h * 4);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    stbi_flip_vertically_on_write(1);
    assert(stbi_write_png(path, w, h, 4, pixels, w * 4));
    free(pixels);
}

static bool listed(const char* list, int frame) {
    for (const char* p = list; p && *p; p = strchr(p, ',') ? strchr(p, ',') + 1 : NULL) if (atoi(p) == frame) return true;
    return false;
}

static const char* next(const char* list) { char* p = strchr(list, ','); return p ? p + 1 : NULL; }

static RValue* findVar(char* name) {
    Instance* inst = gGame->vmContext->globalScopeInstance;
    char* dot = strchr(name, '.');
    if (dot) *dot = 0;
    if (dot && strcmp(name, "flag") != 0) {
        inst = NULL;
        for (uint32_t o = 0; o < gGame->dataWin->objt.count; o++)
            if (strcmp(gGame->dataWin->objt.objects[o].name, name) == 0 && arrlen(gGame->instancesByObject[o])) inst = gGame->instancesByObject[o][0];
        if (!inst) return NULL;
        name = dot + 1;
    }
    int scope = inst == gGame->vmContext->globalScopeInstance ? INSTANCE_GLOBAL : INSTANCE_SELF;
    RValue* value = NULL;
    for (uint32_t i = 0; i < gGame->dataWin->vari.variableCount && !value; i++) {
        Variable* v = &gGame->dataWin->vari.variables[i];
        if ((v->instanceType == scope || scope == INSTANCE_GLOBAL) && v->varID >= 0 && strcmp(v->name, name) == 0) value = IntRValueHashMap_findSlot(&inst->selfVars, v->varID);
    }
    return value && dot && strcmp(name, "flag") == 0 ? GMLArray_slot(value->array, atoi(dot + 1)) : value;
}

static RValue* drValue(const char* name, int index);
static void pokes(const char* list, int frame) {
    for (const char* p = list; p; p = next(p)) {
        int f;
        char name[128], value[64];
        assert(sscanf(p, "%d:%127[^=]=%63[^,]", &f, name, value) == 3);
        if (f != frame) continue;
        if (strcmp(name, "room") == 0) {
            for (uint32_t i = 0; i < gGame->dataWin->room.count; i++) if (strcmp(gGame->dataWin->room.rooms[i].name, value) == 0) gGame->pendingRoom = (int32_t) i;
            assert(gGame->pendingRoom >= 0);
            continue;
        }
        if (strchr(name, '[')) { // a cell of a global array: item[0]
            int cell = atoi(strchr(name, '[') + 1);
            *strchr(name, '[') = 0;
            RValue* slot = drValue(name, cell);
            if (slot) *slot = RValue_makeReal(atof(value));
            continue;
        }
        if (strcmp(name, "hero") == 0) { // hero=x+y puts the player there
            for (uint32_t o = 0; o < gGame->dataWin->objt.count; o++)
                if (strcmp(gGame->dataWin->objt.objects[o].name, "obj_mainchara") == 0 && arrlen(gGame->instancesByObject[o])) sscanf(value, "%f+%f", &gGame->instancesByObject[o][0]->x, &gGame->instancesByObject[o][0]->y);
            continue;
        }
        if (strcmp(name, "hide") == 0) { // an object, for pictures of an empty room
            for (uint32_t o = 0; o < gGame->dataWin->objt.count; o++)
                if (strcmp(gGame->dataWin->objt.objects[o].name, value) == 0) repeat(arrlen(gGame->instancesByObject[o]), i) gGame->instancesByObject[o][i]->visible = false;
            continue;
        }
        RValue* var = findVar(name);
        if (!var) { printf("frame %d: no variable for poke %s\n", frame, name); continue; }
        RValue_free(var);
        *var = RValue_makeReal(atof(value));
    }
}

static void peeks(const char* list, int frame) {
    for (const char* p = list; p; p = next(p)) {
        int f;
        char name[128], shown[128];
        assert(sscanf(p, "%d:%127[^,]", &f, name) == 2);
        if (f != frame) continue;
        strcpy(shown, name);
        RValue* var = findVar(name);
        char* text = var ? RValue_toString(*var, gGame->dataWin) : NULL;
        printf("frame %d (%s, wants text %d): %s = %s\n", frame, gGame->currentRoom->name, bs_wants_text(), shown, text ? text : "?");
        free(text);
    }
}

static void volumes(int frame) {
    for (const char* p = getenv("VOLUMES"); p; p = next(p)) {
        int f;
        float music, effects;
        assert(sscanf(p, "%d:%f:%f", &f, &music, &effects) == 3);
        if (f == frame) { bs_set_music_volume(music); bs_set_effects_volume(effects); }
    }
}

// ===[ DELTARUNE battle dojo ]===

static int gDrList[4096], gDrCount;

static void parseBattles(const char* list) {
    if (strcmp(list, "all") == 0) for (int i = 0; i < bs_dr_battle_count(); i++) gDrList[gDrCount++] = i;
    else for (const char* p = list; p; p = next(p)) {
        int from, to;
        int fields = sscanf(p, "%d-%d", &from, &to);
        assert(fields >= 1);
        for (int i = from; i <= (fields == 2 ? to : from); i++) gDrList[gDrCount++] = i;
    }
}

static RValue* drValue(const char* name, int index) {
    char copy[64];
    strcpy(copy, name);
    RValue* value = findVar(copy);
    if (value && index >= 0) value = value->type == RVALUE_ARRAY ? GMLArray_slot(value->array, index) : NULL;
    return value && value->type != RVALUE_UNDEFINED ? value : NULL;
}

static double drGlobal(const char* name, int index) {
    RValue* value = drValue(name, index);
    return value ? RValue_toReal(*value) : 0;
}

static void drSetGlobal(const char* name, int index, double number) {
    RValue* value = drValue(name, index);
    if (value) { RValue_free(value); *value = RValue_makeReal(number); }
}

static bool drExists(const char* object) {
    ptrdiff_t slot = shgeti(gGame->assetsByName, (char*) object);
    return slot >= 0 && arrlen(gGame->instancesByObject[gGame->assetsByName[slot].value]) > 0;
}

static int gDrSince = -1; // frames since the battle appeared

static void drBefore(int frame) { // between bs_begin_frame and the step
    if (!getenv("BOT")) return;
    static int key = 'Z';
    static const int keys[] = { 37, 38, 39, 40, 'X', 'C', 'Z', 'Z', 'Z', 'Z' };
    if (frame % 6 == 0) { bs_key(key, false); if (atoi(getenv("BOT")) == 2) key = keys[rand() % 10]; }
    else bs_key(key, frame % 6 >= 3);
    if (gDrSince < 0) return;
    int loseAt = getenv("LOSE") ? atoi(getenv("LOSE")) : -1;
    bool lose = bs_dr_dojo_won() < gDrCount && gDrList[bs_dr_dojo_won()] == loseAt;
    for (int i = 1; i <= 4; i++) if (gDrSince > 30 && (lose || !getenv("PRACTICE"))) drSetGlobal("hp", i, lose ? 1 : drGlobal("maxhp", i));
    if (getenv("WEAK") && gDrSince > 0 && gDrSince % atoi(getenv("WEAK")) == 0) for (int i = 0; i < 3; i++) if (drGlobal("monsterhp", i) > 1) drSetGlobal("monsterhp", i, 1);
}

// Undertale's dojo: the same bot
static void utBefore(int frame) {
    for (const char* p = getenv("HP"); p; p = next(p)) { // frame:percent left to every enemy
        int f, percent;
        if (sscanf(p, "%d:%d", &f, &percent) == 2 && f == frame) for (int i = 0; i < 3; i++) if (drGlobal("monstermaxhp", i) > 0) drSetGlobal("monsterhp", i, drGlobal("monstermaxhp", i) * percent / 100);
    }
    if (!getenv("BOT")) return;
    if (frame % 6 == 0) bs_key('Z', false);
    else bs_key('Z', frame % 6 >= 3);
    if (bs_dojo_waiting() || !drExists("obj_battlecontroller")) return;
    bool lose = getenv("LOSE") && bs_dojo_won() == atoi(getenv("LOSE"));
    if (lose || !getenv("PRACTICE")) drSetGlobal("hp", -1, lose ? 1 : drGlobal("maxhp", -1));
    if (getenv("WEAK") && frame % atoi(getenv("WEAK")) == 0) for (int i = 0; i < 3; i++) if (drGlobal("monsterhp", i) > 1) drSetGlobal("monsterhp", i, 1);
}

static void drAfter(int frame, const char* dir, GLuint fbo, int w, int h) {
    static int won, turns, phase;
    if (bs_dr_dojo_won() != won) {
        won = bs_dr_dojo_won();
        printf("frame %d: won %d of %d after %d frames, %d enemy turns\n", frame, won, gDrCount, gDrSince, turns);
        gDrSince = -1;
    }
    if (won == gDrCount || !gGame) return;
    int index = gDrList[won];
    if (gDrSince >= 0) {
        if (++gDrSince == (getenv("LIMIT") ? atoi(getenv("LIMIT")) : 0)) { printf("frame %d: battle %d is not over after %d frames, %d enemy turns\n", frame, index, gDrSince, turns); exit(3); }
    }
    else if (gGame->currentRoom && drExists("obj_battlecontroller") && drGlobal("fighting", -1) == 1) {
        gDrSince = turns = phase = 0;
        const BSDrBattle* battle = bs_dr_battle(index);
        printf("frame %d: battle %d \"%s\" chapter %d room %s encounter %g party %g %g %g:", frame, index, battle->name, battle->chapter, gGame->currentRoom->name,
            drGlobal("encounterno", -1), drGlobal("char", 0), drGlobal("char", 1), drGlobal("char", 2));
        for (int i = 0; i < 3; i++) if (drGlobal("monster", i)) {
            char* text = RValue_toString(*drValue("monstername", i), gGame->dataWin);
            printf(" [%s %g HP]", text, drGlobal("monsterhp", i));
            free(text);
        }
        puts("");
    }
    int now = (int) drGlobal("mnfight", -1);
    if (now == 2 && phase != 2) turns++;
    phase = now;
    if (gDrSince > 0 && listed(getenv("DRSHOTS"), gDrSince)) saveShot(dir, index, gDrSince, fbo, w, h);
}

static GLuint makeFramebuffer(int w, int h) {
    GLuint fbo[8], color;
    glGenFramebuffers(8, fbo); // a high id, so that a hard-coded 0 or 1 shows
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, w, h);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo[7]);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);
    assert(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
    return fbo[7];
}

// ===[ game_change ]===

static void writeOther(const char* from, const char* to) {
    FILE* f = fopen(from, "rb");
    assert(f && fseek(f, 0, SEEK_END) == 0);
    size_t size = (size_t) ftell(f);
    unsigned char* data = malloc(size);
    rewind(f);
    assert(fread(data, 1, size, f) == size);
    fclose(f);
    uint32_t name;
    memcpy(&name, data + 56, 4);
    assert(memcmp(data + name, "UNDERTALE", 9) == 0);
    data[name + 8] = 'X';
    writeFile(to, data, size);
    free(data);
}

static void linkGame(const char* from, const char* to) {
    assert(mkdir(to, 0777) == 0);
    DIR* dir = opendir(from);
    assert(dir);
    for (struct dirent* entry; (entry = readdir(dir));) {
        char target[PATH_MAX], path[2048];
        if (entry->d_name[0] == '.') continue;
        snprintf(path, sizeof(path), "%s/%s", from, entry->d_name);
        assert(realpath(path, target));
        snprintf(path, sizeof(path), "%s/%s", to, entry->d_name);
        assert(symlink(target, path) == 0);
    }
    closedir(dir);
}

static double residentMB(void) {
    long pages = 0, resident = 0;
    FILE* f = fopen("/proc/self/statm", "r");
    assert(f && fscanf(f, "%ld %ld", &pages, &resident) == 2);
    fclose(f);
    return (double) resident * (double) sysconf(_SC_PAGESIZE) / 1e6;
}

static void playFrames(int count, bool held) {
    for (int i = 0; i < count; i++) {
        bs_begin_frame();
        if (held) bs_key('X', true);
        assert(bs_step_and_draw(640, 480, 1.0f / 30) != BS_FRAME_EXIT && glGetError() == GL_NO_ERROR);
    }
}

// As if the game had called game_change in this step
static BSFrameResult change(const char* folder, const char* parameters) {
    gGame->pendingWorkingDirectory = strdup(folder);
    gGame->pendingLaunchParameters = strdup(parameters);
    bs_begin_frame();
    BSFrameResult result = bs_step_and_draw(640, 480, 1.0f / 30);
    assert(glGetError() == GL_NO_ERROR);
    return result;
}

static int changeTests(const char* game, const char* scratch, int rounds) {
    char root[1024], path[1200], saves[1200];
    assert(mkdir(scratch, 0777) == 0 || access(scratch, W_OK) == 0);
    snprintf(root, sizeof(root), "%s/root", scratch);
    linkGame(game, root);
    snprintf(path, sizeof(path), "%s/chapter1_windows", root); linkGame(game, path);
    snprintf(path, sizeof(path), "%s/chapter2_windows", root); linkGame(game, path);
    snprintf(path, sizeof(path), "%s/chapter2_windows/data.win", root);
    char from[1200], data[1200];
    snprintf(from, sizeof(from), "%s/data.win", game);
    assert(unlink(path) == 0);
    writeOther(from, path); // a game that is not Undertale: its extras must go off and come back
    snprintf(path, sizeof(path), "%s/root2", scratch); linkGame(game, path); // starts with the root's name, but is outside
    snprintf(path, sizeof(path), "%s/broken", root); assert(mkdir(path, 0777) == 0);
    snprintf(path, sizeof(path), "%s/broken/data.win", root); writeFile(path, "FORM", 4);
    snprintf(saves, sizeof(saves), "%s/saves", scratch);
    snprintf(data, sizeof(data), "%s/data.win", root);

    GLuint fbo = makeFramebuffer(640, 480);
    bs_set_extras((BSExtras) { .border = BS_BORDER_SIMPLE, .title = BS_TITLE_RUINS, .consoleContent = true, .coloredSprites = true, .madMewMew = true });
    bs_set_fun_value(66);
    bs_set_master_volume(0.5f);
    assert(bs_start(data, saves, fbo) && bs_last_error()[0] == 0);
    playFrames(30, true);
    static const struct { const char* folder; const char* parameters; const char* arrives; bool undertale; } steps[] = {
        { "/chapter1_windows", "-game data.win", "chapter1_windows/", true },
        { "/../chapter2_windows", "-game data.win -switch_1 0", "chapter2_windows/", false },
        { "\\..\\", " -launcher\t-game  data.win ", "root/", true },
        { "", "-game chapter2_windows\\data.win", "chapter2_windows/", false },
        { "../", "-game data.win", "root/", true },
    };
    double early = 0;
    for (int i = 0; i < rounds; i++) {
        for (size_t s = 0; s < sizeof(steps) / sizeof(*steps); s++) {
            char number[32];
            snprintf(number, sizeof(number), "%d", i * 10 + (int) s);
            assert(gGame->fileSystem->vtable->writeFileText(gGame->fileSystem, "shared.ini", number));
            assert(change(steps[s].folder, steps[s].parameters) == BS_FRAME_SKIP_PRESENT && bs_is_running() && bs_last_error()[0] == 0);
            playFrames(1, false);
            assert(!gGame->keyboard->keyDown['X'] && !gGame->keyboard->keyPressed['X'] && !gGame->keyboard->keyReleased['X']);
            const char* bundle = ((OverlayFileSystem*) gGame->fileSystem)->bundlePath;
            assert(strlen(bundle) > strlen(steps[s].arrives) && strcmp(bundle + strlen(bundle) - strlen(steps[s].arrives), steps[s].arrives) == 0);
            char* text = gGame->fileSystem->vtable->readFileText(gGame->fileSystem, "shared.ini");
            assert(text && strcmp(text, number) == 0); // the same saves folder
            free(text);
            assert(gExtrasOn == steps[s].undertale && gExtras.coloredSprites == gExtrasOn && gFunValue == (gExtrasOn ? 66 : 0));
            assert(((GLModernRenderer*) gGame->renderer)->hostFramebuffer == fbo);
            if (s == 1) assert(arrlen(gGame->gameArgs) == 5 && strcmp(gGame->gameArgs[3], "-switch_1") == 0 && strcmp(gGame->gameArgs[4], "0") == 0);
            playFrames(40, true);
        }
        printf("round %d: %.0f MB resident\n", i, residentMB());
        if (i != 1 && i != rounds - 1) continue;
        bs_stop(); // what is left without a game must be the same after 2 rounds and after all
        glFinish();
        struct mallinfo2 heap = mallinfo2(); // all 0 under ASan, which finds leaks by itself
        double left = (double) (heap.uordblks + heap.hblkhd) / 1e6;
        printf("round %d: %.2f MB allocated after a stop\n", i, left);
        if (i == 1) early = left;
        else assert(left < early + 0.1 * rounds); // Mesa's software driver itself keeps about 12 KB per start; the engine must add nothing
        assert(bs_start(data, saves, fbo));
        playFrames(2, false);
    }

    char tooLong[6000];
    memset(tooLong, 'a', sizeof(tooLong));
    tooLong[sizeof(tooLong) - 1] = 0;
    const struct { const char* folder; const char* parameters; const char* says; } refused[] = {
        { "/..", "-game data.win", "outside" }, { "/../root2", "-game data.win", "outside" }, { "\\..\\root2\\", "-game data.win", "outside" },
        { "/chapter1_windows", "-game ../../root2/data.win", "outside" }, { "../../../../../../../../../../etc", "-game passwd", "outside" },
        { "/chapter9_windows", "-game data.win", "missing" }, { "/chapter1_windows", "-game nothing.win", "missing" }, { "/", "-game chapter1_windows", "missing" },
        { "/", "-game ..", "missing" }, { "/broken", "-game data.win", "missing" }, { tooLong, "-game data.win", "missing" },
        { "/chapter1_windows", "", "without naming" }, { "/chapter1_windows", "data.win -game", "without naming" },
    };
    for (size_t i = 0; i < sizeof(refused) / sizeof(*refused); i++) {
        assert(change(refused[i].folder, refused[i].parameters) == BS_FRAME_EXIT && bs_is_running());
        printf("refused: %.160s\n", bs_last_error());
        assert(strstr(bs_last_error(), refused[i].says));
        assert(bs_step_and_draw(640, 480, 0) == BS_FRAME_EXIT);
        bs_stop();
        assert(bs_last_error()[0] != 0 && !bs_is_running());
        assert(bs_start(data, saves, fbo) && bs_last_error()[0] == 0);
        playFrames(2, false);
    }
    bs_stop();
    snprintf(path, sizeof(path), "%s/chapter2_windows/data.win", root); // the dojo is Undertale's
    assert(!bs_dojo_start(path, saves, fbo, (int32_t[]) { 0 }, 1, 1, true) && !bs_mewmew_start(path, saves, fbo, 1) && !bs_is_running());
    puts("change tests passed");
    return 0;
}

int main(int argc, char** argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 4 && strcmp(argv[1], "probe") == 0) return probeTests(argv[2], argv[3]);
    if (argc == 4 && strcmp(argv[1], "music") == 0) { // blips alone, then music with blips
        assert(!bs_menu_sounds_load("/dev/null", "snd_squeak", "snd_select") && bs_menu_sounds_load(argv[3], "snd_squeak", "snd_select"));
        bs_menu_sound(BS_MENU_MOVE, 1); usleep(300000); bs_menu_sound(BS_MENU_SELECT, 1); usleep(700000);
        assert(bs_menu_music_start(argv[2], 0.5f));
        for (int i = 0; i < 40; i++) { bs_menu_sound(i % 2 ? BS_MENU_SELECT : BS_MENU_MOVE, 0.7f); usleep(25000); }
        bs_menu_audio_stop(); bs_menu_audio_stop();
        assert(!bs_menu_music_start("/nonexistent.ogg", 1));
        puts("music ok");
        return 0;
    }
    if (argc == 2 && strcmp(argv[1], "dojo") == 0) {
        for (int i = 0; i < bs_dojo_count(); i++) printf("%d|%s|%s|%d\n", i, bs_dojo_battle(i).name, bs_dojo_battle(i).area, bs_dojo_battle(i).kind);
        return 0;
    }
    if (argc == 2 && strcmp(argv[1], "drdojo") == 0) {
        static const char* const kinds[] = { "main", "mini", "secret", "regular" };
        for (int i = 0; i < bs_dr_battle_count(); i++) printf("%d|%d|%s|%s\n", i, bs_dr_battle(i)->chapter, kinds[bs_dr_battle(i)->kind], bs_dr_battle(i)->name);
        return 0;
    }
    if (argc == 5 && strcmp(argv[1], "look") == 0) {
        bs_set_extras((BSExtras) { .coloredSprites = true, .battleBackgrounds = true, .madMewMew = true }); // must not show
        initGL();
        double t0 = now();
        int percent = 0, steps = 0;
        if (!bs_look_start(argv[2], argv[3], makeFramebuffer(640, 480), argv[4])) { puts("no look"); return 1; }
        while (percent >= 0 && percent < 100) { percent = bs_look_step(); steps++; }
        bs_stop();
        printf("look %d after %d steps, %.1f s, GL error %x\n", percent, steps, now() - t0, glGetError());
        return percent != 100;
    }
    if (argc == 4 && strcmp(argv[1], "call") == 0) { printf("%s\n", bs_menu_call_load(argv[2], argv[3]) ? "sound" : "NO SOUND"); return 0; } // call data.win snd_name
    if (argc == 5 && strcmp(argv[1], "icons") == 0) { // icons list.txt data.win out
        static char list[65536];
        FILE* file = fopen(argv[2], "rb");
        list[fread(list, 1, sizeof(list) - 1, file)] = 0;
        fclose(file);
        double t0 = now();
        int made = bs_make_icons(list, argv[3], argv[4]);
        printf("%d icons, %.2fs\n", made, now() - t0);
        return 0;
    }
    if (argc == 3 && strcmp(argv[1], "titles") == 0) { printf("%#x\n", bs_unlocked_titles(argv[2])); return 0; }
    if (argc == 3 && strcmp(argv[1], "border") == 0) { printf("%d pictures\n", bs_probe_border_mod(argv[2])); return 0; }
    if (argc == 4 && strcmp(argv[1], "colour") == 0) {
        double t0 = now();
        int count = bs_probe_colour_mod(argv[2], argv[3]);
        printf("%d sprites, %.2fs\n", count, now() - t0);
        return 0;
    }
    if (argc == 3 && strcmp(argv[1], "marks") == 0) { printf("%d marks\n", bs_probe_marks(argv[2])); return 0; }
    if (getenv("AWARDS")) { // a file with lines "id condition"
        static char list[65536];
        FILE* file = fopen(getenv("AWARDS"), "rb");
        list[fread(list, 1, sizeof(list) - 1, file)] = 0;
        fclose(file);
        bs_set_awards(list);
    }
    if (getenv("RULES")) bs_set_dojo_rules((uint32_t) atoi(getenv("RULES")));
    if (getenv("PHOTO")) bs_take_photo(getenv("PHOTO"));
    if (getenv("SOUL")) bs_set_soul_colour((int32_t) strtol(getenv("SOUL"), NULL, 16));
    if (getenv("PACK")) bs_set_pack_folder(getenv("PACK"));
    if (argc == 4 && strcmp(argv[1], "other") == 0) { writeOther(argv[2], argv[3]); return 0; }
    bs_set_mapped_loading(getenv("MAPPED") != NULL);
    if (getenv("BUDGET")) bs_set_texture_budget(strtoull(getenv("BUDGET"), NULL, 10));
    if (argc >= 4 && strcmp(argv[1], "change") == 0) { initGL(); return changeTests(argv[2], argv[3], argc > 4 ? atoi(argv[4]) : 20); }
    int w, h;
    if (argc < 9 || strcmp(argv[1], "run") != 0 || sscanf(argv[5], "%dx%d", &w, &h) != 2) {
        fprintf(stderr, "bad arguments, see main.c\n");
        return 2;
    }
    int frames = atoi(argv[6]);
    int suspendAt = argc > 9 ? atoi(argv[9]) : -1;
    int cycles = argc > 10 ? atoi(argv[10]) : 1;
    bool realtime = getenv("REALTIME") != NULL;
    if (getenv("VOLUME")) bs_set_master_volume((float) atof(getenv("VOLUME")));
    volumes(-1);

    int title = 0, coloured = 0, backdrops = 0, damaged = 0, signs = 0, info = 0, dojo[256], dojoCount = 0, level = 1;
    int coloursAt = getenv("COLOURS_AT") ? atoi(getenv("COLOURS_AT")) : -1;
    if (getenv("VISUAL")) sscanf(getenv("VISUAL"), "%d,%d,%d,%d,%d,%d", &title, &coloured, &backdrops, &damaged, &signs, &info);
    BSExtras extras = { .title = title, .coloredSprites = coloured, .battleBackgrounds = backdrops, .damagedSprites = damaged, .attackSigns = signs != 0, .itemInfo = info != 0, .madMewMew = true };
    bs_set_extras(extras);
    if (getenv("FUN")) bs_set_fun_value(atoi(getenv("FUN")));
    if (getenv("DRDOJO")) parseBattles(getenv("DRDOJO"));
    if (getenv("DOJO")) {
        for (const char* p = getenv("DOJO"); p; p = strpbrk(p, "+") ? strpbrk(p, "+") + 1 : NULL) dojo[dojoCount++] = atoi(p);
        if (strchr(getenv("DOJO"), ':')) level = atoi(strchr(getenv("DOJO"), ':') + 1);
    }
    if (getenv("ASSIST")) { // damage,longer mercy,run,quick retry
        int damage = 100, mercy = 0, run = 0, retry = 0, skip = 0;
        sscanf(getenv("ASSIST"), "%d,%d,%d,%d,%d", &damage, &mercy, &run, &retry, &skip);
        bs_set_assist((BSAssist) { damage, mercy != 0, run, retry != 0, skip != 0 });
    }
    if (getenv("PRACTICE")) bs_set_practice(atoi(getenv("PRACTICE")));
    if (getenv("CALM")) bs_set_calm(true);

    initGL();
    GLuint fbo = makeFramebuffer(w, h);

    int glErrors = 0;
    for (int cycle = 0; cycle < cycles; cycle++) {
        double t0 = now();
        assert((cycle > 0 && getenv("THEN") ? bs_start(argv[2], getenv("THEN"), fbo) : gDrCount > 0 ? bs_dr_dojo_start(argv[2], argv[3], fbo, gDrList, gDrCount, getenv("HEAL") != NULL) : dojoCount > 0 ? bs_dojo_start(argv[2], argv[3], fbo, dojo, dojoCount, level, getenv("HEAL") != NULL) : bs_start(argv[2], argv[3], fbo)) && bs_is_running());
        assert(!bs_start(argv[2], argv[3], fbo)); // second start is refused, the first keeps running
        printf("cycle %d: start %.2fs, %d Hz\n", cycle, now() - t0, bs_target_hz());
        double worst = 0, total = 0;
        for (int frame = 0; frame < frames; frame++) {
            t0 = now();
            if (getenv("CHAPTER") && frame == 2) { // as DELTARUNE's chapter select does it
                char folder[64];
                snprintf(folder, sizeof(folder), "/chapter%s_windows", getenv("CHAPTER"));
                gGame->pendingWorkingDirectory = strdup(folder);
                gGame->pendingLaunchParameters = strdup("-game data.win launcher switch_-1 returning_0");
            }
            bs_begin_frame();
            for (const char* p = argv[7]; p && *p; p = strchr(p, ',') ? strchr(p, ',') + 1 : NULL) {
                int f, vk, hold;
                assert(sscanf(p, "%d:%d:%d", &f, &vk, &hold) == 3);
                if (f == frame) bs_key(vk, true);
                if (f + hold == frame) bs_key(vk, false);
            }
            for (const char* p = getenv("TAP"); p; p = next(p)) { // frame:x:y[:BSTap] in 640x480, or frame:arrow
                float x, y; int f, kind = 0, n = sscanf(p, "%d:%f:%f:%d", &f, &x, &y, &kind);
                if (f == frame && n >= 3) bs_tap(x / 640, y / 480, (BSTap) kind);
                if (f == frame && n == 2) bs_swipe((int) x);
            }
            for (const char* id; (id = bs_take_award()) != NULL;) printf("AWARD %d %s\n", frame, id);
            const char* spawn = getenv("SPAWN"); // frame:object, as its script would; a choice gets four words
            if (gGame && spawn && atoi(spawn) == frame) {
                static const char* const words[] = { "Yes", "No", "Maybe", "Never" };
                for (int i = 0; i < 4; i++) { RValue* word = drValue("choicemsg", i); if (word) *word = RValue_makeOwnedString(strdup(words[i])); }
                for (uint32_t o = 0; o < gGame->dataWin->objt.count; o++)
                    if (strcmp(gGame->dataWin->objt.objects[o].name, strchr(spawn, ':') + 1) == 0) Runner_createInstance(gGame, 0, 0, (int32_t) o);
            }
            if (frame == suspendAt) { bs_release_all_keys(); bs_audio_suspend(); if (getenv("WHILE_SUSPENDED")) assert(system(getenv("WHILE_SUSPENDED")) == 0); sleep(1); bs_audio_resume(); }
            for (const char* p = getenv("EXTRAS"); p; p = next(p)) {
                int f, border, console;
                assert(sscanf(p, "%d:%d:%d", &f, &border, &console) == 3);
                if (f == frame) { extras.border = border; extras.consoleContent = console; bs_set_extras(extras); }
            }
            volumes(frame);
            const char* text = getenv("TEXT");
            if (text && atoi(text) == frame) for (text = strchr(text, ':') + 1; *text; text++) bs_text(*text == '<' ? 8 : (uint32_t) *text);
            if (gGame) pokes(getenv("POKE"), frame);
            if (frame == coloursAt) { extras.coloredSprites = !extras.coloredSprites; bs_set_extras(extras); }
            if (gDrCount > 0 && gGame) drBefore(frame);
            if (dojoCount > 0 && gGame) utBefore(frame);
            int wonBefore = bs_dojo_won();
            BSFrameResult result = bs_step_and_draw(w, h, 1.0f / 30);
            if (gDrCount > 0) drAfter(frame, argv[4], fbo, w, h);
            double spent = now() - t0;
            total += spent;
            if (spent > worst) worst = spent;
            for (GLenum e; (e = glGetError()) != GL_NO_ERROR;) if (glErrors++ < 10) printf("GL error 0x%x at frame %d\n", e, frame);
            peeks(getenv("PEEK"), frame);
            if (bs_dojo_won() != wonBefore) printf("frame %d: won %d of %d\n", frame, bs_dojo_won(), dojoCount);
            uint32_t events = bs_take_events();
            if (getenv("EVENTS") && events) printf("frame %d: %s%s\n", frame, events & BS_EVENT_HURT ? "hurt " : "", events & BS_EVENT_HIT ? "hit" : "");
            if (getenv("EVENTS") && gDrCount && gGame && frame % 300 == 0) printf("frame %d: party HP %g %g %g\n", frame, drGlobal("hp", 1), drGlobal("hp", 2), drGlobal("hp", 3));
            if (getenv("BRIGHT") && result == BS_FRAME_PRESENT) {
                static double before = 0;
                unsigned char* pixels = malloc((size_t) w * h * 4);
                double sum = 0;
                glBindFramebuffer(GL_FRAMEBUFFER, fbo);
                glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
                for (int i = 0; i < w * h * 4; i += 4) sum += pixels[i] * .3 + pixels[i + 1] * .6 + pixels[i + 2] * .1;
                sum /= (double) w * h * 255;
                if (sum - before > 0.1) printf("frame %d: flash %.2f -> %.2f\n", frame, before, sum);
                before = sum;
                free(pixels);
            }
            if (getenv("SPEED") && gGame) { // how much sound went by in a second of real time
                ma_engine* engine = &((MaAudioSystem*) gGame->audioSystem)->engine;
                if (frame == 100 || frame == 101) {
                    bs_set_sound_speed(frame == 100 ? 1 : atoi(getenv("SPEED")));
                    usleep(100000);
                    ma_uint64 start = ma_engine_get_time_in_pcm_frames(engine);
                    usleep(1000000);
                    printf("sound speed %.2f\n", (double) (ma_engine_get_time_in_pcm_frames(engine) - start) / ma_engine_get_sample_rate(engine));
                }
            }
            if (getenv("WALL") && frame == frames - 1) printf("area %d, wall %d\n", bs_look_area(), bs_save_wall(bs_look_area(), getenv("WALL")));
            if (getenv("AREA") && frame == frames - 1) printf("area %d\n", bs_area());
            if (listed(argv[8], frame)) saveShot(argv[4], cycle, frame, fbo, w, h);
            if (listed(getenv("WARN"), frame)) bs_memory_warning();
            if (result == BS_FRAME_EXIT) { printf("game exited at frame %d %s\n", frame, bs_last_error()); break; }
            if (realtime && spent < 1.0 / 30) usleep((useconds_t) ((1.0 / 30 - spent) * 1e6));
        }
        printf("cycle %d: avg %.1f ms, worst %.1f ms\n", cycle, total * 1000 / frames, worst * 1000);
        bs_stop();
        gGame = NULL;
        assert(!bs_is_running());
    }
    printf("done, %d GL errors\n", glErrors);
    return glErrors != 0;
}
