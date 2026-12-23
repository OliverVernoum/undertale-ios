// Checks the built-ins that DELTARUNE may need and the video playback around a made-up decoder.
//   make OUT=/tmp/x SAN=1 /tmp/x/builtins && /tmp/x/builtins data.win saves/ out/
// data.win is any game the engine starts: the functions are called directly, not from its code.
//   builtins parse data.win            what the engine's parser reads, for tools/test_inspect_game.py
//   builtins missing data.win saves/   the functions the engine does not find, likewise
#include "bs_bridge.h"

#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include "stb_image_write.h"

#include "runner.h"
#include "instance.h"
#include "gettime.h"
#include "json_reader.h"
#include "stb_ds.h"
#include "video.h"
#include "video_player.h"

static Runner* gGame;
void __real_Runner_step(Runner* runner);
void __wrap_Runner_step(Runner* runner) { gGame = runner; __real_Runner_step(runner); }

// ===[ A decoder with a clip of red over blue (first half second) or green ]===

#define W 64
#define H 48
#define FRAMES 30
typedef struct {
    VideoPlayer player;
    int next;
    int frame;
    int breaks;  // this many errors before the next picture
    int starts;
    uint8_t pixels[W * H * 4];
} Clip;
static Clip gClip;
static bool gRefuse;
static char gWav[512];

static bool clipStart(void* source, double seconds) { Clip* c = source; c->starts++; c->next = (int) ceil(seconds * FRAMES - 1e-6); return true; }
static VideoSourceResult clipFetch(void* source, double* seconds) {
    Clip* c = source;
    if (c->breaks > 0) { c->breaks--; return VIDEO_SOURCE_ERROR; }
    if (c->next >= FRAMES) return VIDEO_SOURCE_END;
    *seconds = (double) c->next++ / FRAMES;
    return VIDEO_SOURCE_OK;
}
static void clipShow(void* source) {
    Clip* c = source;
    c->frame = c->next - 1;
    for (int i = 0; i < W * H; i++) {
        bool top = i < W * H / 2, late = c->frame >= FRAMES / 2;
        memcpy(c->pixels + i * 4, (uint8_t[]) { top ? 255 : 0, !top && late ? 255 : 0, !top && !late ? 255 : 0, 255 }, 4);
    }
}
static const VideoSource clipSource = { clipStart, clipFetch, clipShow };

static void newClip(void) {
    memset(&gClip, 0, sizeof(gClip));
    gClip.frame = -1;
    VideoPlayer_init(&gClip.player, &clipSource, &gClip, 1, 1.0 / FRAMES);
}
static bool dInit(void) { return true; }
static void dQuit(VideoDecoder* d) { (void) d; }
static bool gOpen;
static bool dOpen(VideoDecoder* d, const char* url) { (void) d; (void) url; if (gRefuse) return false; newClip(); return gOpen = true; }
static void dClose(VideoDecoder* d) { (void) d; gOpen = false; }
static bool dAudio(VideoDecoder* d, Runner* runner, const char* url) {
    (void) runner; (void) url;
    d->audioPath = gWav;
    FILE* f = fopen(gWav, "wb");
    assert(f);
    uint8_t header[44];
    VideoPlayer_wavHeader(header, VIDEO_WAV_RATE * 4);
    fwrite(header, 1, 44, f);
    for (int i = 0; i < VIDEO_WAV_RATE; i++) { int16_t s = (int16_t) (8000 * sin(i * 2 * M_PI * 440 / VIDEO_WAV_RATE)); fwrite((int16_t[]) { s, s }, 4, 1, f); }
    return fclose(f) == 0;
}
static bool dRunning(VideoDecoder* d) { (void) d; return gOpen && !gClip.player.finished; }
static bool dPaused(VideoDecoder* d) { (void) d; return gClip.player.paused; }
static void dPause(VideoDecoder* d) { (void) d; gClip.player.paused = true; }
static void dResume(VideoDecoder* d) { (void) d; gClip.player.paused = false; }
static void dLoop(VideoDecoder* d, bool loop) { (void) d; gClip.player.loop = loop; }
static void dClock(VideoDecoder* d, double seconds) { (void) d; gClip.player.sound = seconds; }
static int32_t dUpdate(VideoDecoder* d) { (void) d; return VideoPlayer_update(&gClip.player, nowNanos()); }
static void dDraw(VideoDecoder* d, Runner* runner, int32_t surface) { (void) d; runner->renderer->vtable->surfaceUploadPixels(runner->renderer, surface, W, H, gClip.pixels); }
static double dDuration(VideoDecoder* d) { (void) d; return 1; }
static double dPosition(VideoDecoder* d) { (void) d; return gClip.player.shownSeconds; }
static int32_t dWidth(VideoDecoder* d) { (void) d; return W; }
static int32_t dHeight(VideoDecoder* d) { (void) d; return H; }
static void dSeek(VideoDecoder* d, double seconds) { (void) d; VideoPlayer_seek(&gClip.player, seconds); }
static VideoDecoderVtable clipVtable = { dInit, dQuit, dOpen, dClose, dAudio, dRunning, dPaused, dPause, dResume, dLoop, dClock, dUpdate, dDraw, dDuration, dPosition, dWidth, dHeight, dSeek };
VideoDecoder* VideoDecoder_createBackend(void) {
    VideoDecoder* d = calloc(1, sizeof(*d));
    d->vtable = &clipVtable;
    return d;
}

// ===[ The player alone, with made-up time ]===

static uint64_t gNow = 1;
static int32_t after(double seconds, double sound) {
    gNow += (uint64_t) (seconds * 1e9);
    gClip.player.sound = sound;
    return VideoPlayer_update(&gClip.player, gNow);
}

static void playerTests(void) {
    newClip(); // no sound: goes by the clock
    assert(after(0, -1) == VIDEO_FRAME_READY && gClip.frame == 0);
    assert(after(0.01, -1) == VIDEO_FRAME_HELD);
    for (int i = 0; i < 20; i++) after(0.02, -1);
    assert(gClip.frame == 12);
    after(60, -1); // the app slept for a minute
    assert(gClip.frame >= 14 && gClip.frame <= 15);
    gClip.player.paused = true;
    int frame = gClip.frame;
    for (int i = 0; i < 50; i++) assert(after(0.05, -1) == VIDEO_FRAME_HELD);
    gClip.player.paused = false;
    assert(gClip.frame == frame);
    int steps = 0;
    while (!gClip.player.finished) { after(0.02, -1); assert(++steps < 100); }
    assert(gClip.frame == 29 && steps >= 24 && steps <= 28 && after(0.1, -1) == VIDEO_FRAME_NONE);

    newClip(); // sound that lags, runs and stops halfway
    for (int i = 0; i < 15; i++) after(1.0 / 30, 0);          // up to half a second without moving: wait for it
    assert(gClip.frame <= 3);
    for (int i = 0; i < 20; i++) after(1.0 / 30, i * 0.032);   // a little slower than the clock
    assert(abs(gClip.frame - 18) <= 1);
    for (int i = 0; i < 60; i++) after(1.0 / 30, 19 * 0.032); // dead: must not freeze the video
    assert(gClip.player.finished);

    newClip(); // loop
    gClip.player.loop = true;
    int loops = 0;
    for (int i = 0; i < 95; i++) loops += after(1.0 / 30, -1) == VIDEO_FRAME_LOOPED;
    assert(loops == 3 && !gClip.player.finished);

    newClip(); // seek while the sound still tells the old place
    after(0, 0); after(0.03, 0.9);
    assert(gClip.frame == 27);
    VideoPlayer_seek(&gClip.player, 0.2);
    assert(after(0.03, 0.9) == VIDEO_FRAME_READY && gClip.frame <= 7);
    after(0.03, 0.25);
    assert(gClip.frame <= 8);
    gClip.player.paused = true;
    VideoPlayer_seek(&gClip.player, 0.6);
    assert(after(0.03, 0.25) == VIDEO_FRAME_READY && gClip.frame == 18 && after(0.03, 0.25) == VIDEO_FRAME_HELD);
    VideoPlayer_seek(&gClip.player, 5);
    after(0.03, -1);
    assert(gClip.player.finished);

    newClip(); // the decoder is taken away for a moment, then for good
    after(0, -1); after(0.1, -1); after(0.1, -1);
    int starts = gClip.starts;
    gClip.breaks = 3;
    for (int i = 0; i < 6; i++) after(0.03, -1);
    assert(gClip.starts == starts + 3 && gClip.frame >= 10 && gClip.frame <= 11);
    gClip.breaks = 1000;
    for (int i = 0; i < 40; i++) after(0.03, -1);
    assert(gClip.player.finished);
    puts("player: passed");
}

// ===[ Built-ins ]===

static CallFrame gFrame;
static RValue call(const char* name, int count, ...) {
    RValue args[9];
    va_list list;
    va_start(list, count);
    assert(count <= 9);
    for (int i = 0; i < count; i++) args[i] = va_arg(list, RValue);
    va_end(list);
    BuiltinFunc function = VM_findBuiltin(gGame->vmContext, name);
    if (!function) { printf("%s is not registered\n", name); abort(); }
    CallFrame* before = gGame->vmContext->currentCallFrame;
    gGame->vmContext->currentCallFrame = &gFrame;
    RValue result = function(gGame->vmContext, args, count);
    gGame->vmContext->currentCallFrame = before;
    return result;
}
#define TEXT(s) RValue_makeString(s)
#define REAL(x) RValue_makeReal(x)

static void expect(RValue result, const char* wanted) {
    assert(result.type == RVALUE_STRING);
    if (strcmp(result.string, wanted) != 0) { printf("got    %s\nwanted %s\n", result.string, wanted); abort(); }
    RValue_free(&result);
}

static RValue noUndefined(VMContext* ctx, RValue* args, int32_t count) {
    (void) ctx;
    assert(count == 2 && args[0].type == RVALUE_STRING);
    if (args[1].type == RVALUE_UNDEFINED) return REAL(0);
    if (strcmp(args[0].string, "secret") == 0) return TEXT("***");
    return RValue_makeIndependent(args[1]);
}

static void jsonTests(void) {
    VMContext* ctx = gGame->vmContext;
    DataWin* dw = gGame->dataWin;
    expect(call("json_stringify", 1, REAL(1.5)), "1.5");
    expect(call("json_stringify", 1, TEXT("a \"b\"\n\\")), "\"a \\\"b\\\"\\n\\\\\"");
    expect(call("json_stringify", 1, RValue_makeUndefined()), "null");

    const char* text = "{\"list\":[1,2.25,true,null,\"x,{y}\",[],{}]}";
    RValue parsed = call("json_parse", 1, TEXT(text));
    expect(call("json_stringify", 1, parsed), text);
    expect(call("json_stringify", 2, parsed, RValue_makeBool(true)),
        "{\n  \"list\":[\n    1,\n    2.25,\n    true,\n    null,\n    \"x,{y}\",\n    [],\n    {}\n  ]\n}");
    GMLMethod* filter = GMLMethod_createBuiltin(noUndefined, -1);
    expect(call("json_stringify", 3, parsed, RValue_makeBool(false), RValue_makeMethodWeak(filter)), "{\"list\":[1,2.25,true,0,\"x,{y}\",[],{}]}");
    VM_structSetAndFreeVal(ctx, parsed.structInst, "list", RValue_makeUndefined(), -1);
    VM_structSetAndFreeVal(ctx, parsed.structInst, "bs_method", RValue_makeMethodWeak(filter), -1);
    expect(call("json_stringify", 1, parsed), "{\"list\":null}"); // without the method
    VM_structSetAndFreeVal(ctx, parsed.structInst, "list", REAL(NAN), -1);
    expect(call("json_stringify", 1, parsed), "{\"list\":nan}"); // the markers came with GameMaker 2023.2
    DetectedFormat version = dw->detectedFormat;
    dw->detectedFormat = (DetectedFormat) { 2023, 6, 0, 0 };
    expect(call("json_stringify", 1, parsed), "{\"list\":\"@@nan$$\"}");
    dw->detectedFormat = version;

    // a big struct of many members survives the trip, whatever the order
    char big[4096] = "{";
    for (int i = 0; i < 100; i++) sprintf(big + strlen(big), "%s\"bs_m%d\":%d", i ? "," : "", i, i * i);
    strcat(big, "}");
    RValue many = call("json_parse", 1, TEXT(big));
    RValue out = call("json_stringify", 2, many, RValue_makeBool(true));
    JsonValue* json = JsonReader_parse(out.string);
    assert(json && JsonReader_objectLength(json) == 100);
    for (int i = 0; i < 100; i++) { char key[16]; sprintf(key, "bs_m%d", i); assert(JsonReader_getInt(JsonReader_getJsonValueByKey(json, key)) == i * i); }
    JsonReader_free(json);
    RValue_free(&out);

    // an array that contains itself must not overflow the stack
    GMLArray* loop = GMLArray_create(dw, 0);
    GMLArray_add(loop, RValue_makeArrayWeak(loop));
    out = call("json_stringify", 1, RValue_makeArrayWeak(loop));
    assert(strlen(out.string) < 1000 && strstr(out.string, "null"));
    RValue_free(&out);
    puts("json_stringify: passed");
}

static int32_t gHandle;
static float gSent[16];
static void spyUniform(Renderer* renderer, int32_t handle, float* values, uint32_t count) { (void) renderer; assert(count == 16); gHandle = handle; memcpy(gSent, values, sizeof(gSent)); }

static void otherTests(void) {
    DataWin* dw = gGame->dataWin;
    Renderer* renderer = gGame->renderer;
    void (*sent)(Renderer*, int32_t, float*, uint32_t) = renderer->vtable->shaderSetUniformFArray;
    renderer->vtable->shaderSetUniformFArray = spyUniform;
    call("shader_set_uniform_matrix", 1, REAL(7));
    assert(gHandle == 7 && memcmp(gSent, renderer->gmlMatrices[MATRIX_WORLD].m, sizeof(gSent)) == 0);
    GMLArray* matrix = GMLArray_create(dw, 16);
    for (int i = 0; i < 16; i++) *GMLArray_slot(matrix, i) = REAL(i);
    call("shader_set_uniform_matrix_array", 2, REAL(8), RValue_makeArrayWeak(matrix));
    assert(gHandle == 8 && gSent[15] == 15);
    renderer->vtable->shaderSetUniformFArray = sent;

    // one made-up group with the page of sprite 0
    uint32_t page = (uint32_t) dw->tpag.items[dw->sprt.sprites[0].tpagIndices[0]].texturePageId;
    TextureGroup groups[2] = { { 0 }, { .present = true, .name = "bs_group", .directory = "", .texturePageCount = 1, .texturePages = &page } };
    Tgin before = dw->tgin;
    dw->tgin.count = 2;
    dw->tgin.textureGroups = groups;
    assert(RValue_toReal(call("texturegroup_load", 1, TEXT("bs_group"))) == 0 && RValue_toReal(call("texturegroup_load", 2, TEXT("none"), RValue_makeBool(true))) == -1);
    assert(RValue_toReal(call("texturegroup_unload", 1, TEXT("bs_group"))) == 0 && RValue_toReal(call("texturegroup_load", 1, REAL(3))) == -1);
    RValue list = call("texturegroup_get_names", 0);
    assert(GMLArray_length1D(list.array) == 1 && strcmp(GMLArray_slot(list.array, 0)->string, "bs_group") == 0);
    RValue_free(&list);
    list = call("texturegroup_get_sprites", 1, TEXT("bs_group"));
    int sprites = 0;
    repeat(dw->sprt.count, i) sprites += dw->sprt.sprites[i].textureCount > 0 && dw->tpag.items[dw->sprt.sprites[i].tpagIndices[0]].texturePageId == (int16_t) page;
    assert(sprites > 0 && GMLArray_length1D(list.array) == sprites && RValue_toInt32(*GMLArray_slot(list.array, 0)) == 0);
    RValue_free(&list);
    list = call("texturegroup_get_fonts", 1, TEXT("none"));
    assert(GMLArray_length1D(list.array) == 0);
    RValue_free(&list);
    list = call("texturegroup_get_tilesets", 1, TEXT("bs_group"));
    RValue_free(&list);
    dw->tgin = before;

    // no-ops: safe answers
    RValue fx = call("fx_create", 1, TEXT("_filter_tintfilter"));
    assert(RValue_toReal(fx) == -1 && RValue_toReal(call("layer_get_fx", 1, TEXT("Effects"))) == -1);
    call("fx_set_parameter", 3, fx, TEXT("g_TintCol"), REAL(1));
    assert(call("fx_get_parameter", 2, fx, TEXT("g_TintCol")).type == RVALUE_UNDEFINED);
    call("layer_set_fx", 2, TEXT("Effects"), fx);
    call("layer_enable_fx", 2, TEXT("Effects"), RValue_makeBool(true));
    assert(!RValue_toBool(call("layer_fx_is_enabled", 1, TEXT("Effects"))));
    list = call("fx_get_parameter_names", 1, fx);
    assert(GMLArray_length1D(list.array) == 0);
    RValue_free(&list);
    RValue params = call("fx_get_parameters", 1, fx);
    expect(call("json_stringify", 1, params), "{}");
    RValue_free(&params);
    call("texturegroup_set_mode", 1, RValue_makeBool(true));
    assert(RValue_toBool(call("texture_is_ready", 1, REAL(0))));
    call("gamepad_set_vibration", 3, REAL(0), REAL(1), REAL(1));
    puts("shader matrix, texture groups, no-ops: passed");
}

// ===[ Video functions ]===

static char gEvents[256];
void __real_Runner_executeEventForAll(Runner* runner, int32_t type, int32_t subtype);
void __wrap_Runner_executeEventForAll(Runner* runner, int32_t type, int32_t subtype) {
    if (type == EVENT_OTHER && subtype == 70) {
        DsMapEntry* map = runner->dsMapPool[runner->asyncLoadMapId];
        strcat(strcat(gEvents, shget(map, "type").string), " ");
    }
    __real_Runner_executeEventForAll(runner, type, subtype);
}
static void events(const char* wanted) {
    if (strcmp(gEvents, wanted) != 0) { printf("events: %s, wanted: %s\n", gEvents, wanted); abort(); }
    gEvents[0] = 0;
}
static int32_t drawVideo(void) {
    RValue result = call("video_draw", 0);
    assert(GMLArray_length1D(result.array) == 2);
    int32_t surface = RValue_toInt32(*GMLArray_slot(result.array, 1));
    RValue_free(&result);
    return surface;
}
static double videoStatus(void) { return RValue_toReal(call("video_get_status", 0)); }
static double position(void) { return RValue_toReal(call("video_get_position", 0)); }

static void videoTests(const char* shots) {
    Renderer* renderer = gGame->renderer;
    call("video_open", 1, TEXT("vid/bs.mp4"));
    events("video_start ");
    assert(access(gWav, F_OK) == 0);
    assert(videoStatus() == 2); // video_status_playing
    call("video_pause", 0);
    assert(videoStatus() == 3);
    call("video_resume", 0);
    int32_t surface = 0;
    int draws = 0;
    double start = nowNanos() / 1e9;
    while (gEvents[0] == 0 && ++draws < 100) {
        surface = drawVideo();
        assert(surface > 0);
        gGame->audioSystem->vtable->update(gGame->audioSystem, 1.0f / 30);
        if (draws == 25) { // drawn the way the game would, to see that it is not upside down
            uint8_t picture[W * H * 4], *full = malloc(200 * 200 * 4);
            assert(renderer->vtable->surfaceGetPixels(renderer, surface, picture));
            int32_t target = renderer->vtable->createSurface(renderer, 200, 200);
            call("surface_set_target", 1, REAL(target));
            call("draw_clear", 1, REAL(0xFFFFFF));
            call("draw_surface", 3, REAL(surface), REAL(10), REAL(20));
            call("draw_rectangle_color", 9, REAL(100), REAL(20), REAL(140), REAL(20 + H / 2 - 1), REAL(0xFF0000), REAL(0xFF0000), REAL(0xFF0000), REAL(0xFF0000), RValue_makeBool(false));
            call("surface_reset_target", 0);
            assert(renderer->vtable->surfaceGetPixels(renderer, target, full));
            char path[600];
            snprintf(path, sizeof(path), "%s/video.png", shots);
            stbi_flip_vertically_on_write(0);
            stbi_write_png(path, 200, 200, 4, full, 800);
            int upper = 0, lower = 0; // beside the blue rectangle at the height of the upper half must be the red
            for (int y = 0; y < 200; y++) {
                const uint8_t* video = full + (y * 200 + 40) * 4, * mark = full + (y * 200 + 120) * 4;
                bool red = video[0] == 255 && video[1] == 0, green = video[0] == 0 && video[1] == 255, blue = mark[2] == 255 && mark[0] == 0;
                upper += red && blue;
                lower += green && !blue;
            }
            printf("sound at %.0f ms\n", gClip.player.sound * 1000);
            assert(fabs(gClip.player.sound - position() / 1000) < 0.1); // the mixer plays the WAV and leads the picture
            printf("drawn at %.0f ms: %d red rows beside the mark, %d green rows below it\n", position(), upper, lower);
            assert(upper >= H / 2 - 1 && lower >= H / 2 - 1);
            renderer->vtable->surfaceFree(renderer, target);
            free(full);
        }
        usleep(33000);
    }
    double lasted = nowNanos() / 1e9 - start;
    printf("a clip of 1 s ended after %.2f s, %d draws\n", lasted, draws);
    assert(lasted > 0.95 && lasted < 1.6);
    events("video_end ");
    call("video_close", 0);
    assert(access(gWav, F_OK) != 0 && !renderer->vtable->surfaceExists(renderer, surface) && !gOpen);

    call("video_open", 1, TEXT("vid/bs.mp4")); // seek, pause, loop
    events("video_start ");
    drawVideo();
    call("video_seek_to", 1, REAL(500));
    drawVideo();
    assert(fabs(position() - 500) < 80);
    call("video_seek_to", 1, REAL(NAN));
    drawVideo();
    assert(position() < 80);
    call("video_pause", 0);
    call("video_seek_to", 1, REAL(99999)); // past the end: the end, which waits for the resume
    call("video_seek_to", 1, REAL(700));
    drawVideo(); usleep(200000); drawVideo();
    assert(fabs(position() - 700) < 40);
    call("video_enable_loop", 1, RValue_makeBool(true));
    call("video_resume", 0);
    bool looped = false;
    for (int i = 0; i < 25; i++) { drawVideo(); looped |= position() < 200; usleep(33000); }
    assert(looped);
    events("");
    call("video_open", 1, TEXT("vid/other.mp4")); // without closing the first
    events("video_start ");
    Video_close(gGame); // what the bridge must call when the game stops
    Video_close(gGame);
    assert(!gOpen && access(gWav, F_OK) != 0);

    gRefuse = true; // a missing or broken file: both events, one per step
    call("video_open", 1, TEXT("vid/missing.mp4"));
    assert(drawVideo() == 0);
    events("");
    bs_begin_frame(); bs_step_and_draw(640, 480, 1.0f / 30);
    events("video_start ");
    bs_begin_frame(); bs_step_and_draw(640, 480, 1.0f / 30);
    events("video_end ");
    call("video_seek_to", 1, REAL(1));
    Video_close(gGame);
    puts("video functions: passed");
}

static int parse(const char* path) {
    DataWin* dw = DataWin_parse(path, (DataWinParserOptions) { .parseGen8 = true, .parseExtn = true, .parseAgrp = true, .parseShdr = true, .parseTgin = true, .parseCode = true,
        .parseScpt = true, .parseFunc = true, .parseStrg = true, .parseTxtr = true, .loadType = DATAWINLOADTYPE_LOAD_IN_MEMORY_AHEAD_OF_TIME });
    DetectedFormat v = dw->detectedFormat;
    printf("game|%s|%s|%d|%u.%u.%u.%u|%u|%u\n", dw->gen8.name, dw->gen8.displayName, dw->gen8.wadVersion, v.major, v.minor, v.release, v.build, dw->gen8.defaultWindowWidth, dw->gen8.defaultWindowHeight);
    repeat(dw->extn.count, i) repeat(dw->extn.extensions[i].fileCount, j) repeat(dw->extn.extensions[i].files[j].functionCount, k)
        printf("extension|%s|%s|%s|%s\n", dw->extn.extensions[i].name, dw->extn.extensions[i].files[j].filename, dw->extn.extensions[i].files[j].functions[k].name, dw->extn.extensions[i].files[j].functions[k].extName);
    repeat(dw->agrp.count, i) printf("group|%s\n", dw->agrp.audioGroups[i].name);
    repeat(dw->shdr.count, i) if (dw->shdr.shaders[i].present) printf("shader|%s|%zu|%zu|%u\n", dw->shdr.shaders[i].name, strlen(dw->shdr.shaders[i].glslES_Vertex), strlen(dw->shdr.shaders[i].glslES_Fragment), dw->shdr.shaders[i].vertexAttributeCount);
    repeat(dw->tgin.count, i) printf("textures|%s|%u\n", dw->tgin.textureGroups[i].name, dw->tgin.textureGroups[i].texturePageCount);
    repeat(dw->txtr.count, i) printf("page|%.4s|%s\n", dw->txtr.textures[i].blobSize ? (const char*) dw->txtr.textures[i].blobData : "none", dw->txtr.textures[i].externalPath ? dw->txtr.textures[i].externalPath : "");
    repeat(dw->func.functionCount, i) printf("function|%s|%u\n", dw->func.functions[i].name, dw->func.functions[i].occurrences);
    DataWin_free(dw);
    return 0;
}

int main(int argc, char** argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 3 && strcmp(argv[1], "parse") == 0) return parse(argv[2]);
    bool missing = argc == 4 && strcmp(argv[1], "missing") == 0;
    assert(argc == 4);
    if (missing) { argv++; argv[3] = argv[2]; }
    else playerTests();
    snprintf(gWav, sizeof(gWav), "%s/bs_test.wav", argv[3]);

    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    EGLConfig config;
    EGLint found;
    assert(eglInitialize(display, NULL, NULL) && eglBindAPI(EGL_OPENGL_ES_API));
    assert(eglChooseConfig(display, (EGLint[]) { EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE }, &config, 1, &found) && found);
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, (EGLint[]) { EGL_CONTEXT_MAJOR_VERSION, 3, EGL_NONE });
    assert(eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context));
    GLuint fbo, color;
    glGenFramebuffers(1, &fbo);
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 640, 480);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);

    assert(bs_start(argv[1], argv[2], fbo));
    if (missing) {
        bs_begin_frame(); bs_step_and_draw(640, 480, 1.0f / 30);
        repeat(gGame->dataWin->func.functionCount, i) {
            FuncCallCache* found = &gGame->vmContext->funcCallCache[i];
            if (!found->builtin && found->scriptCodeIndex < 0 && gGame->dataWin->func.functions[i].occurrences) printf("missing|%s|%u\n", gGame->dataWin->func.functions[i].name, gGame->dataWin->func.functions[i].occurrences);
        }
        bs_stop();
        return 0;
    }
    for (int i = 0; i < 5; i++) { bs_begin_frame(); bs_step_and_draw(640, 480, 1.0f / 30); }
    gFrame.self = gFrame.other = gGame->vmContext->globalScopeInstance;
    jsonTests();
    otherTests();
    videoTests(argv[3]);
    assert(glGetError() == GL_NO_ERROR);
    gRefuse = false; // a change of game, then a stop, while a video plays
    for (int i = 0; i < 2; i++) {
        call("video_open", 1, TEXT("vid/bs.mp4"));
        assert(gOpen && access(gWav, F_OK) == 0);
        if (i == 0) {
            call("game_change", 2, TEXT("/"), TEXT("-game data.win -video_test"));
            bs_begin_frame();
            assert(bs_step_and_draw(640, 480, 1.0f / 30) == BS_FRAME_SKIP_PRESENT && !gOpen);
            bs_begin_frame(); bs_step_and_draw(640, 480, 1.0f / 30);
            assert(arrlen(gGame->gameArgs) == 4);
            gFrame.self = gFrame.other = gGame->vmContext->globalScopeInstance;
        }
    }
    bs_stop();
    assert(!gOpen && glGetError() == GL_NO_ERROR);
    puts("all passed");
    return 0;
}
