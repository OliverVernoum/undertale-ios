#include "bs_bridge.h"

#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <GLES3/gl3.h>

#include "common.h"
#include "stdio_compat.h"
#include "string_compat.h"
#include "data_win.h"
#include "runner.h"
#include "overlay_file_system.h"
#include "ma_audio_system.h"
#include "noop_audio_system.h"
#include "gl/gl_renderer.h"
#include "utils.h"
#include "log.h"
#include "gettime.h"
#include "stb_ds.h"
#include "video.h"
#include "extras.h"
#include "extras_mewmew.h"
#include "extras_console.h"
#include "extras_borders.h"
#include "extras_visual.h"
#include "extras_pack.h"
#include "extras_touch.h"
#include "extras_dr_dojo.h"
#include "extras_look.h"
#include "extras_assist.h"
#include "extras_awards.h"
#include "extras_soul.h"

#define STB_IMAGE_IMPLEMENTATION
#define STBI_NO_STDIO
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_ONLY_GIF
#include "stb_image.h"
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

static Runner* gRunner = nullptr;
static ma_device* gAudioDevice = nullptr; // null when the silent fallback is in use
static float gMasterVolume = 1.0f;
static GLuint gHostFramebuffer = 0;
static int32_t gWindowW = 0;
static int32_t gWindowH = 0;
bool gExtrasOn;
BSExtras gExtras;
int32_t gFunValue;
static BSExtras gWantedExtras; // what the app asked for; in force only for Undertale
static int32_t gWantedFun = 0;

static char gError[256];
static char* gRootFolder = nullptr; // real path of the folder of the first data.win: game_change never leaves it
static char* gSavesPath = nullptr;
static bool gMappedLoading = false;
static uint64_t gTextureBudget = 0;
#define PAGE_IDLE_FRAMES 60 // about two seconds, so that pages used in turn are not decoded again and again

void platformLog(const logType type, const char* format, va_list va) {
    static const char* const prefixes[] = { "", "Warning: ", "Error: ", "Debug: " };
    fputs(prefixes[type], stderr);
    vfprintf(stderr, format, va);
}

// For the app to show, see bs_last_error
static bool fail(const char* format, ...) {
    va_list va;
    va_start(va, format);
    vsnprintf(gError, sizeof(gError), format, va);
    va_end(va);
    logError("%s\n", gError);
    return false;
}

const char* bs_last_error(void) {
    return gError;
}

// ===[ data.win probe ]===

static uint32_t readU32(const uint8_t* p) {
    return (uint32_t) p[0] | (uint32_t) p[1] << 8 | (uint32_t) p[2] << 16 | (uint32_t) p[3] << 24;
}

static bool readAt(FILE* file, uint64_t offset, void* out, size_t size) {
    return fseeko(file, (off_t) offset, SEEK_SET) == 0 && fread(out, 1, size, file) == size;
}

// DataWin_parse calls exit()/abort() on bad input, so everything it needs is checked here first.
int32_t bs_probe(const char* dataWinPath, char* name, int32_t nameSize) {
    if (name != nullptr && nameSize > 0) name[0] = '\0';
    if (dataWinPath == nullptr) return 0;

    struct stat st;
    if (stat(dataWinPath, &st) != 0 || !S_ISREG(st.st_mode)) return 0;
    uint64_t fileSize = (uint64_t) st.st_size;
    FILE* file = fopen(dataWinPath, "rb");
    if (file == nullptr) return 0;

    int32_t version = 0;
    bool hasStrings = false;
    bool hasCode = false;
    uint8_t header[60]; // FORM header (8) + GEN8 header (8) + GEN8 body up to and including the name pointer
    if (!readAt(file, 0, header, sizeof(header))) goto done;
    if (memcmp(header, "FORM", 4) != 0 || memcmp(header + 8, "GEN8", 4) != 0) goto done;
    uint64_t end = 8 + (uint64_t) readU32(header + 4);
    if (end > fileSize) goto done;

    uint64_t offset = 8;
    while (end >= offset + 8) {
        uint8_t chunk[8];
        if (!readAt(file, offset, chunk, sizeof(chunk))) goto done;
        uint32_t length = readU32(chunk + 4);
        if (offset + 8 + length > end) goto done;
        if (memcmp(chunk, "STRG", 4) == 0) hasStrings = true;
        if (memcmp(chunk, "CODE", 4) == 0 && length > 0) hasCode = true;
        offset += 8 + (uint64_t) length;
    }

    // Below 10 the GEN8 layout differs, above 17 is unknown to the engine
    if (!hasStrings || !hasCode || 10 > header[17] || header[17] > 17) goto done;
    version = header[17];

    // String pointers point at the characters; the length is the uint32 before them
    uint32_t nameOffset = readU32(header + 56);
    uint8_t rawLength[4];
    if (name != nullptr && nameSize > 0 && nameOffset >= 4 && readAt(file, nameOffset - 4, rawLength, sizeof(rawLength))) {
        uint32_t length = readU32(rawLength);
        if (length > (uint32_t) nameSize - 1) length = (uint32_t) nameSize - 1;
        name[fread(name, 1, length, file)] = '\0';
    }

done:
    fclose(file);
    return version;
}

// ===[ Lifecycle ]===

static bool getWindowSize(int32_t* outW, int32_t* outH) {
    if (gWindowW <= 0 || gWindowH <= 0) return false;
    int32_t w = gWindowW, h = gWindowH;
    ExtrasConsole_windowSize(&w, &h);
    if (outW != nullptr) *outW = w;
    if (outH != nullptr) *outH = h;
    return true;
}

static bool gLooking = false; // between bs_look_start and bs_stop
static void applyExtras(void) {
    gExtras = gExtrasOn && !gLooking ? gWantedExtras : (BSExtras) { 0 };
    gFunValue = gExtrasOn && !gLooking ? gWantedFun : 0;
}

// The renderer takes a new context's state for granted, but a game may have left its own behind
static void resetGLState(void) {
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glDepthMask(GL_TRUE);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glBlendEquation(GL_FUNC_ADD);
}

static bool startGame(const char* dataWinPath, const char* savesPath, uint32_t hostFramebuffer, char** gameArgs, int32_t gameArgCount) {

    DataWin* dataWin = DataWin_parse(
        dataWinPath,
        (DataWinParserOptions) {
            .parseGen8 = true,
            .parseOptn = true,
            .parseLang = true,
            .parseExtn = true,
            .parseSond = true,
            .parseAgrp = true,
            .parseSprt = true,
            .parseBgnd = true,
            .parsePath = true,
            .parseScpt = true,
            .parseGlob = true,
            .parseShdr = true,
            .parseFont = true,
            .parseTmln = true,
            .parseObjt = true,
            .parseRoom = true,
            .parseTgin = true,
            .parseTpag = true,
            .parseCode = true,
            .parseVari = true,
            .parseFunc = true,
            .parseStrg = true,
            .parseTxtr = true,
            .parseAudo = true,
            .skipLoadingPreciseMasksForNonPreciseSprites = true,
            .loadType = gMappedLoading ? DATAWINLOADTYPE_MAP_FILE : DATAWINLOADTYPE_LOAD_IN_MEMORY_AHEAD_OF_TIME,
        }
    );
    if (dataWin == nullptr) return fail("The game's data.win could not be read.");
    gExtrasOn = dataWin->gen8.wadVersion == 16 && dataWin->gen8.name != nullptr && strcmp(dataWin->gen8.name, "UNDERTALE") == 0;
    applyExtras();
    if (gExtrasOn) ExtrasPack_start(dataWin, dataWinPath);

    Assist_start();
    resetGLState();
    VMContext* vm = VM_create(dataWin);
    Renderer* renderer = GLRenderer_create();
    gHostFramebuffer = hostFramebuffer;
    ((GLModernRenderer*) renderer)->hostFramebuffer = hostFramebuffer;
    ((GLRenderer*) renderer)->textureFormat = GL_RGBA;

    char* bundleDir = safeStrdup(dataWinPath);
    bsGetDirname(bundleDir);
    OverlayFileSystem* overlayFs = OverlayFileSystem_create(bundleDir, savesPath);
    free(bundleDir);

    MaAudioSystem* maAudio = MaAudioSystem_create(dataWin);
    AudioSystem* audioSystem = (AudioSystem*) maAudio;
    if (audioSystem == nullptr) {
        logWarn("MaAudioSystem_create returned NULL; falling back to silent audio\n");
        audioSystem = (AudioSystem*) NoopAudioSystem_create();
    }

    gWindowW = 0;
    gWindowH = 0;
    Runner* runner = Runner_create(dataWin, vm, renderer, (FileSystem*) overlayFs, audioSystem, 0);
    runner->osType = OS_WINDOWS; // Undertale picks its touch/console code paths from os_type; we want the PC ones
    runner->getWindowSize = getWindowSize;
    Runner_setGameArgs(runner, gameArgs, gameArgCount);

    gAudioDevice = maAudio != nullptr ? &maAudio->device : nullptr;
    bs_set_master_volume(gMasterVolume);

    if (gExtrasOn) {
        ExtrasConsole_start(runner);
        VisualExtras_start(runner, dataWinPath, savesPath);
    }
    Runner_initFirstRoom(runner);
    gRunner = runner;
    if (gExtrasOn) ExtrasMewmew_start(runner, dataWinPath, savesPath);
    Touch_start(runner);
    Soul_start(runner);
    Awards_start(savesPath);
    return true;
}

bool bs_start(const char* dataWinPath, const char* savesPath, uint32_t hostFramebuffer) {
    if (gRunner != nullptr) {
        logWarn("bs_start called while a runner is already alive; ignoring\n");
        return false;
    }
    gError[0] = '\0';
    if (savesPath == nullptr || bs_probe(dataWinPath, nullptr, 0) == 0) return fail("The game's data.win is missing or not usable.");
    bs_menu_audio_stop();
    if (mkdir(savesPath, 0777) != 0 && errno != EEXIST) return fail("Could not create the saves folder: %s", strerror(errno));

    char* folder = safeStrdup(dataWinPath);
    bsGetDirname(folder);
    free(gRootFolder);
    gRootFolder = realpath(folder, nullptr);
    free(folder);
    free(gSavesPath);
    gSavesPath = safeStrdup(savesPath);
    char* gameArgs[] = { "butterscotch" };
    return startGame(dataWinPath, savesPath, hostFramebuffer, gameArgs, 1);
}

// ===[ game_change ]===

// The data.win that "folder" + "file" mean, seen from the running game's folder. Null, with bs_last_error set, if it is not a usable one.
static char* resolveGameChange(const Runner* runner, const char* folder, const char* file) {
    char path[PATH_MAX];
    char* real = nullptr;
    if ((size_t) snprintf(path, sizeof(path), "%s/%s/%s", ((OverlayFileSystem*) runner->fileSystem)->bundlePath, folder, file) < sizeof(path)) {
        for (char* c = path; *c != '\0'; c++) if (*c == '\\') *c = '/';
        char* slash = strrchr(path, '/');
        *slash = '\0';
        // The folder's real path decides, not the file's: only the user can put a link there, never the game
        real = realpath(path, nullptr);
        size_t rootLength = gRootFolder != nullptr ? strlen(gRootFolder) : 0;
        if (real != nullptr && (rootLength == 0 || strncmp(real, gRootFolder, rootLength) != 0 || (real[rootLength] != '/' && real[rootLength] != '\0'))) {
            free(real);
            fail("The game asked for a file outside its own folder: %s/%s", folder, file);
            return nullptr;
        }
        if (real != nullptr) {
            size_t size = strlen(real) + strlen(slash + 1) + 2;
            char* target = safeMalloc(size);
            snprintf(target, size, "%s/%s", real, slash + 1);
            free(real);
            if (bs_probe(target, nullptr, 0) != 0) return target;
            free(target);
        }
    }
    fail("A part of the game is missing or not usable. Try importing the whole game folder again. (%s/%s)", folder, file);
    return nullptr;
}

static void stopGame(void);

// Replaces the running game with the one it asked for. Keys start released, the app's volumes and extras stay.
static BSFrameResult changeGame(void) {
    Runner* runner = gRunner;
    char* folder = runner->pendingWorkingDirectory;
    char* parameters = runner->pendingLaunchParameters;
    runner->pendingWorkingDirectory = nullptr;
    runner->pendingLaunchParameters = nullptr;
    logInfo("game_change(\"%s\", \"%s\")\n", folder, parameters);

    char** gameArgs = nullptr;
    const char* file = nullptr;
    char* rest = nullptr;
    arrput(gameArgs, "butterscotch");
    for (char* word = strtok_r(parameters, " \t\r\n", &rest); word != nullptr; word = strtok_r(nullptr, " \t\r\n", &rest)) {
        if (file == nullptr && strcmp(arrlast(gameArgs), "-game") == 0) file = word;
        arrput(gameArgs, word);
    }

    bool started = false;
    char* target = nullptr;
    if (file != nullptr) target = resolveGameChange(runner, folder, file);
    else fail("The game asked for another game without naming it.");
    if (target != nullptr) {
        stopGame();
        started = startGame(target, gSavesPath, gHostFramebuffer, gameArgs, (int32_t) arrlen(gameArgs));
    } else {
        runner->shouldExit = true;
    }
    free(target);
    arrfree(gameArgs);
    free(folder);
    free(parameters);
    return started ? BS_FRAME_SKIP_PRESENT : BS_FRAME_EXIT;
}

bool bs_mewmew_start(const char* dataWinPath, const char* scratchPath, uint32_t hostFramebuffer, int32_t level) {
    if (!bs_start(dataWinPath, scratchPath, hostFramebuffer)) return false;
    if (ExtrasMewmew_practice(level)) return true;
    bs_stop();
    return false;
}

void bs_stop(void) {
    stopGame();
    DrDojo_stop();
    Look_stop();
    gLooking = false;
}

bool bs_look_start(const char* dataWinPath, const char* scratchPath, uint32_t framebuffer, const char* outFolder) {
    if (gRunner != nullptr) return false;
    gLooking = true;
    if (bs_start(dataWinPath, scratchPath, framebuffer) && gExtrasOn) {
        bs_set_master_volume(gMasterVolume);
        if (Look_start(gRunner, dataWinPath, outFolder)) return true;
    }
    bs_stop();
    return false;
}

int32_t bs_look_step(void) {
    if (gRunner == nullptr || !gLooking) return -1;
    bs_begin_frame();
    Look_beforeFrame(gRunner);
    if (bs_step_and_draw(640, 480, 1.0f / 30) == BS_FRAME_EXIT) return -1;
    int32_t percent = Look_afterFrame(gHostFramebuffer);
    return Look_failed() ? -1 : percent;
}

static void stopGame(void) {
    Runner* runner = gRunner;
    if (runner == nullptr) return;
    gRunner = nullptr;
    gAudioDevice = nullptr;
    Touch_stop();
    Soul_stop();
    Awards_stop();
    Assist_stop();
    ExtrasMewmew_stop(runner);
    ExtrasConsole_stop();
    VisualExtras_stop();

    Video_close(runner);
    // Audio first: its mixer thread reads sound data owned by the data.win
    runner->audioSystem->vtable->destroy(runner->audioSystem);
    runner->audioSystem = nullptr;
    runner->renderer->vtable->destroy(runner->renderer);

    DataWin* dataWin = runner->dataWin;
    VMContext* vm = runner->vmContext;
    OverlayFileSystem* overlayFs = (OverlayFileSystem*) runner->fileSystem;
    Runner_free(runner);
    OverlayFileSystem_destroy(overlayFs);
    VM_free(vm);
    ExtrasPack_stop();
    DataWin_free(dataWin);
    gExtrasOn = false;
    applyExtras();
}

bool bs_is_running(void) {
    return gRunner != nullptr;
}

int32_t bs_target_hz(void) {
    if (gRunner == nullptr || gRunner->currentRoom == nullptr || gRunner->currentRoom->speed == 0) return 30;
    return (int32_t) gRunner->currentRoom->speed;
}

// ===[ Memory ]===

void bs_set_mapped_loading(bool on) {
    gMappedLoading = on;
}

void bs_set_texture_budget(uint64_t bytes) {
    gTextureBudget = bytes;
}

// Never in Undertale: the extras draw into its pages (clearSurround in extras_visual.c), and a page loaded again would not have that
static void unloadPages(uint64_t budget, uint32_t idleFrames) {
    if (gRunner != nullptr && !gExtrasOn) GLRenderer_unloadPages((GLRenderer*) gRunner->renderer, budget, idleFrames);
}

void bs_memory_warning(void) {
    unloadPages(0, 0);
}

// ===[ Frame ]===

void bs_begin_frame(void) {
    if (gRunner == nullptr) return;
    RunnerKeyboard_beginFrame(gRunner->keyboard);
    RunnerMouse_beginFrame(gRunner->mouse);
}

bool bs_dojo_waiting(void) {
    return (gExtrasOn && VisualExtras_dojoWaiting()) || DrDojo_waiting();
}

static bool dojoRuns(void) {
    return DrDojo_active() || (gExtrasOn && (VisualExtras_dojoRuns() || ExtrasMewmew_practising()));
}

int32_t bs_dojo_won(void) {
    return VisualExtras_dojoWon() + ExtrasMewmew_practiceWon();
}

int32_t bs_look_area(void) {
    return gRunner == nullptr || gExtrasOn ? 0 : Assist_lookArea(gRunner);
}

bool bs_save_wall(int32_t area, const char* pngPath) {
    return gRunner != nullptr && !gExtrasOn && gMappedLoading && Assist_saveWall(gRunner, area, pngPath);
}

static BSFrameResult stepAndDraw(int32_t widthPx, int32_t heightPx, float deltaSeconds) {
    Runner* runner = gRunner;
    if (runner == nullptr || runner->shouldExit) return BS_FRAME_EXIT;

    if (0.0f > deltaSeconds) deltaSeconds = 0.0f;
    runner->deltaTime = deltaSeconds * 1000000;
    Assist_beforeStep(runner);
    Touch_beforeStep();
    if (!gExtrasOn) {
        Runner_step(runner);
    } else {
        if (!ExtrasMewmew_step(runner)) {
            ExtrasConsole_beforeStep(runner);
            ExtrasPack_beginStep();
            Runner_step(runner);
            ExtrasConsole_afterStep(runner);
        }
        if (ExtrasMewmew_wantsExit()) return BS_FRAME_EXIT;
        VisualExtras_beginFrame(runner);
    }
    Assist_afterStep(runner, dojoRuns(), bs_dojo_waiting());
    #ifdef BS_TOUCH_LOG // the harness has its battles from the dojo
    Awards_afterStep(runner);
    #else
    if (!dojoRuns()) Awards_afterStep(runner);
    #endif
    repeat(dojoRuns() ? 0 : Assist_extraSteps(runner), i) { // Z over and over, until it leads somewhere
        if (runner->pendingRoom != -1 || runner->shouldExit) break;
        RunnerKeyboard_beginFrame(runner->keyboard);
        if (i % 4 == 0) RunnerKeyboard_onKeyDown(runner->keyboard, 'Z');
        if (i % 4 == 2) RunnerKeyboard_onKeyUp(runner->keyboard, 'Z');
        Runner_step(runner);
    }
    // Capped so that a lag spike does not finish an audio fade at once
    runner->audioSystem->vtable->update(runner->audioSystem, deltaSeconds > 0.1f ? 0.1f : deltaSeconds);

    if (widthPx < 1) widthPx = 1;
    if (heightPx < 1) heightPx = 1;
    gWindowW = widthPx;
    gWindowH = heightPx;

    runner->usingAppSurface = runner->appSurfaceEnabled;
    if (!runner->appSurfaceEnabled) {
        runner->applicationWidth = widthPx;
        runner->applicationHeight = heightPx;
    } else if (runner->applicationWidth <= 0 || runner->applicationHeight <= 0) {
        runner->applicationWidth = (int32_t) runner->dataWin->gen8.defaultWindowWidth;
        runner->applicationHeight = (int32_t) runner->dataWin->gen8.defaultWindowHeight;
    }
    int32_t gameW = runner->applicationWidth;
    int32_t gameH = runner->applicationHeight;

    bool border = gExtrasOn && ExtrasConsole_borderOn();
    bool gameAutoDraw = runner->appSurfaceAutoDraw;
    if (border) runner->appSurfaceAutoDraw = false; // obj_time draws it, inside the border

    glBindFramebuffer(GL_FRAMEBUFFER, gHostFramebuffer);
    glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);

    Touch_beginFrame();
    Soul_beginFrame(dojoRuns());
    Runner_drawPre(runner, widthPx, heightPx);
    Runner_beginFrame(runner, gameW, gameH, widthPx, heightPx, widthPx, heightPx);
    if (!gExtrasOn || !ExtrasMewmew_draw(runner, gameW, gameH)) Runner_drawViews(runner, gameW, gameH, false);
    runner->renderer->vtable->endFrameInit(runner->renderer);
    if (border) ExtrasConsole_beginPostDraw(runner);
    Runner_drawPost(runner, widthPx, heightPx);
    if (border) ExtrasConsole_endPostDraw(runner);
    if (gExtrasOn) ExtrasBorders_endFrame(runner);
    runner->renderer->vtable->endFrameEnd(runner->renderer);
    Runner_drawGUI(runner, widthPx, heightPx, gameW, gameH);
    if (border) runner->appSurfaceAutoDraw = gameAutoDraw;

    if (gExtrasOn && VisualExtras_dojoFinished(runner)) return BS_FRAME_EXIT;
    if (DrDojo_finished(runner)) return BS_FRAME_EXIT;
    if (runner->pendingWorkingDirectory != nullptr) return changeGame();
    if (gTextureBudget != 0) unloadPages(gTextureBudget, PAGE_IDLE_FRAMES);
    // Like the original runner, a frame that queued a room change is not presented
    bool present = runner->pendingRoom == -1 && !bs_dojo_waiting();
    if (present) Assist_soften(gHostFramebuffer, widthPx, heightPx);
    bool roomChange = runner->pendingRoom >= 0;
    Runner_handlePendingRoomChange(runner);
    if (roomChange) DrDojo_roomChanged(runner);
    return present ? BS_FRAME_PRESENT : BS_FRAME_SKIP_PRESENT;
}

// ===[ Photos and rules ]===

static char gPhotoPath[1024];
static int32_t gPhotoDone;
static uint32_t gDojoRules;

void bs_set_dojo_rules(uint32_t rules) { gDojoRules = rules; }
uint32_t Bridge_dojoRules(void) { return gDojoRules; }

void bs_take_photo(const char* pngPath) {
    gPhotoDone = 0;
    if ((size_t) snprintf(gPhotoPath, sizeof(gPhotoPath), "%s", pngPath) >= sizeof(gPhotoPath)) { gPhotoPath[0] = '\0'; gPhotoDone = -1; }
}

int32_t bs_photo_done(void) { return gPhotoDone; }

static void takePhoto(int32_t w, int32_t h) {
    uint8_t* pixels = safeMalloc((size_t) w * (size_t) h * 4);
    glBindFramebuffer(GL_FRAMEBUFFER, gHostFramebuffer);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    uint8_t* rows = safeMalloc((size_t) w * (size_t) h * 3); // without alpha, which games leave in any state; OpenGL's first row is the lowest
    repeat(h, y) repeat(w, x) memcpy(rows + ((size_t) y * w + x) * 3, pixels + ((size_t) (h - 1 - (int32_t) y) * w + x) * 4, 3);
    gPhotoDone = stbi_write_png(gPhotoPath, w, h, 3, rows, w * 3) != 0 ? 1 : -1;
    gPhotoPath[0] = '\0';
    free(rows);
    free(pixels);
}

void bs_award_sound(void) {
    if (gRunner == nullptr) return;
    repeat((uint32_t) gRunner->dataWin->sond.count, i) {
        const char* name = gRunner->dataWin->sond.sounds[i].name;
        if (name != nullptr && strcmp(name, "snd_item") == 0) { gRunner->audioSystem->vtable->playSound(gRunner->audioSystem, (int32_t) i, 10, false); return; }
    }
}

BSFrameResult bs_step_and_draw(int32_t widthPx, int32_t heightPx, float deltaSeconds) {
    BSFrameResult result = stepAndDraw(widthPx, heightPx, deltaSeconds);
    // A menu reached by touch: the cursor's steps are drawn, as that is how the tap finds its way, but only the last one is shown.
    uint64_t start = nowNanos();
    #ifdef BS_TOUCH_LOG
    const uint64_t most = 10000000000; // the harness draws slowly
    #else
    const uint64_t most = 60000000; // what is left goes on in the next frame
    #endif
    for (int32_t i = 0; i < 90 && result == BS_FRAME_PRESENT && Touch_hurries() && most > nowNanos() - start; i++) {
        bs_begin_frame();
        result = stepAndDraw(widthPx, heightPx, 0.001f);
    }
    if (result == BS_FRAME_PRESENT && gPhotoPath[0] != '\0') takePhoto(widthPx, heightPx);
    return result;
}

// ===[ Input ]===

void bs_key(int32_t vk, bool down) {
    if (gRunner == nullptr) return; // the keyboard functions range-check vk
    // A hardware keyboard sends its letters both as keys and as text
    if (down && (vk == 'Z' || vk == 'X' || vk == 'C') && bs_wants_text()) return;
    Touch_key(vk, down);
    if (down) RunnerKeyboard_onKeyDown(gRunner->keyboard, vk);
    else RunnerKeyboard_onKeyUp(gRunner->keyboard, vk);
}

void bs_release_all_keys(void) {
    if (gRunner == nullptr) return;
    Touch_key('X', false);
    // simulateRelease because keyDown[] is already past the game's key map
    repeat(GML_KEY_COUNT, vk) {
        if (gRunner->keyboard->keyDown[vk]) RunnerKeyboard_simulateRelease(gRunner->keyboard, (int32_t) vk);
    }
}

void bs_text(uint32_t codepoint) {
    if (bs_wants_text()) ExtrasConsole_queueText(codepoint);
}

bool bs_wants_text(void) {
    return gRunner != nullptr && gExtrasOn && ExtrasConsole_wantsText(gRunner);
}

void bs_set_extras(BSExtras extras) {
    gWantedExtras = extras;
    applyExtras();
}

void bs_set_fun_value(int32_t fun) {
    gWantedFun = fun >= 1 && fun <= 100 ? fun : 0;
    applyExtras();
}

// ===[ Audio ]===

void bs_audio_suspend(void) {
    if (gRunner != nullptr) gRunner->audioSystem->vtable->suspend(gRunner->audioSystem);
}

void bs_audio_resume(void) {
    if (gRunner != nullptr) gRunner->audioSystem->vtable->resume(gRunner->audioSystem);
    bs_set_master_volume(gMasterVolume); // resume may have made a new device
}

static float clampVolume(float volume) {
    return volume > 0.0f ? (volume < 1.0f ? volume : 1.0f) : 0.0f; // NaN becomes 0
}

void bs_set_sound_speed(int32_t speed) { MaAudioSystem_setSpeed(speed); }

void bs_set_music_volume(float volume) {
    gMusicVolume = clampVolume(volume);
    if (gAudioDevice != nullptr) MaAudioSystem_refreshVolumes((MaAudioSystem*) gRunner->audioSystem);
}

void bs_set_effects_volume(float volume) {
    gEffectsVolume = clampVolume(volume);
    if (gAudioDevice != nullptr) MaAudioSystem_refreshVolumes((MaAudioSystem*) gRunner->audioSystem);
}

// On the device, not through setMasterGain: the game owns that one (audio_master_gain) and would overwrite it.
void bs_set_master_volume(float volume) {
    gMasterVolume = clampVolume(volume);
    if (gAudioDevice != nullptr) ma_device_set_master_volume(gAudioDevice, gLooking ? 0.0f : gMasterVolume);
}
