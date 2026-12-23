// The Mad Mew Mew fight for people whose Undertale does not have it.
// This is a C adaptation of the game logic of "Mad Mew Mew Port" by DeadDuck (2020), for personal use. The fight, the characters and the art are
// by Toby Fox and Temmie Chang. No art, sound or text is in here: all of it is read at runtime from the user's own copy of that program.
#ifdef BS_EXTRAS
#include "extras_mewmew.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "collision.h"
#include "extras.h"
#include "extras_assist.h"
#include "extras_mewmew_pck.h"
#include "instance.h"
#include "log.h"
#include "ma_audio_system.h"
#include "overlay_file_system.h"
#include "renderer.h"
#include "runner.h"
#include "runner_keyboard.h"
#include "stb_ds.h"
#include "stb_image.h"
#include "text_utils.h"
#include "utils.h"
#include "vm.h"

extern float gMusicVolume;
extern float gEffectsVolume;

#define DT (1.0f / 60) // the port runs at 60 frames per second: two of its frames per step, so its per-frame formulas need no conversion
#define BOX_X 319.0f
#define BOX_Y 339.0f
#define SHOT_COUNT 64
#define LINE_COUNT 77

typedef struct { int16_t x, y; char kind; } Wave;
#include "extras_mewmew_waves.h"

// ===[ What is read from the file ]===

enum {
    IMG_OVERWORLD, IMG_DOLL, IMG_DOLL_BROKEN, IMG_FRISK, IMG_ALERT, IMG_RED_SOUL, IMG_DOG, IMG_FRAME, IMG_BUBBLE, IMG_IDLE, IMG_HEADLESS, IMG_STAFF,
    IMG_HEAD, IMG_FACES, IMG_STRIKE, IMG_HP, IMG_BOX, IMG_BOX_UP, IMG_SOUL_BLUE, IMG_SOUL_RED, IMG_BALL, IMG_BALL_BLUE, IMG_BALL_RED, IMG_CAT, IMG_CHOICE_FRAME,
    IMG_CHOICE_SOUL, IMG_SOUL_BROKEN, IMG_SHARD, IMG_GAME_OVER, IMG_COUNT
};
#define IMG_PICTURE IMG_COUNT // the user's own picture of her
static const char* const lookFolders[2] = { "res://Sprites/MewMew/Standart/", "res://Sprites/MewMew/Color 1/" };
static const struct { const char* path; int16_t w, h; } imageFiles[IMG_COUNT] = { // a bare name: from the folder of the look
    [IMG_OVERWORLD] = { "res://Sprites/overworld.png", 640, 480 },
    [IMG_DOLL] = { "res://Sprites/MewMew/World.png", 276, 84 },
    [IMG_DOLL_BROKEN] = { "res://Sprites/MewMew/Broken.png", 276, 84 },
    [IMG_FRISK] = { "res://Sprites/Frisk.png", 38, 58 },
    [IMG_ALERT] = { "res://Sprites/alert.png", 24, 24 },
    [IMG_RED_SOUL] = { "res://Sprites/red_soul.png", 16, 16 },
    [IMG_DOG] = { "res://Sprites/dog.png", 176, 76 },
    [IMG_FRAME] = { "res://Sprites/Border.png", 14, 14 },
    [IMG_BUBBLE] = { "res://Sprites/dialogue_box.png", 237, 104 },
    [IMG_IDLE] = { "Body_IDLE.png", 582, 368 },
    [IMG_HEADLESS] = { "Body_headless.png", 198, 144 },
    [IMG_STAFF] = { "Staff.png", 258, 206 },
    [IMG_HEAD] = { "head.png", 122, 64 },
    [IMG_FACES] = { "faces.png", 126, 138 },
    [IMG_STRIKE] = { "res://Sprites/Strike.png", 159, 440 },
    [IMG_HP] = { "res://Sprites/HP.png", 23, 16 },
    [IMG_BOX] = { "res://Sprites/battle_border.png", 316, 158 },
    [IMG_BOX_UP] = { "res://Sprites/battle_border_up.png", 158, 46 },
    [IMG_SOUL_BLUE] = { "res://Sprites/soul_b.png", 32, 16 },
    [IMG_SOUL_RED] = { "res://Sprites/soul_r.png", 32, 16 },
    [IMG_BALL] = { "res://Sprites/Attacks/sphere.png", 114, 38 },
    [IMG_BALL_BLUE] = { "res://Sprites/Attacks/sphere_l.png", 114, 38 },
    [IMG_BALL_RED] = { "res://Sprites/Attacks/sphere_r.png", 114, 38 },
    [IMG_CAT] = { "res://Sprites/Attacks/cat.png", 126, 38 },
    [IMG_CHOICE_FRAME] = { "res://Sprites/Border_tr.png", 14, 14 },
    [IMG_CHOICE_SOUL] = { "res://Sprites/choose_soul.png", 16, 16 },
    [IMG_SOUL_BROKEN] = { "res://Sprites/soul_broken.png", 40, 16 },
    [IMG_SHARD] = { "res://Sprites/soul_particle.png", 14, 16 },
    [IMG_GAME_OVER] = { "res://Sprites/Game Over/en.png", 422, 182 },
};

enum {
    SND_THEME, SND_DOGSONG, SND_VOICE, SND_CHOICE_VOICE, SND_ALERT, SND_FLASH, SND_BATTLE_START, SND_BYE, SND_BREAK, SND_ATTACK, SND_HIT, SND_BOOM, SND_HURT,
    SND_SHOT, SND_COUNT
};
static const char* const soundFiles[SND_COUNT] = {
    [SND_THEME] = "res://Music/theme.ogg", [SND_DOGSONG] = "res://Music/dogsong.ogg", [SND_VOICE] = "res://Voices/Default.wav",
    [SND_CHOICE_VOICE] = "res://Voices/Intro.wav", [SND_ALERT] = "res://Sounds/monster_encounter.wav", [SND_FLASH] = "res://Sounds/soul_battle_flash.wav",
    [SND_BATTLE_START] = "res://Sounds/soul_battle_start.wav", [SND_BYE] = "res://Sounds/bye-bye.wav", [SND_BREAK] = "res://Sounds/soul_break.wav",
    [SND_ATTACK] = "res://Sounds/attack.wav", [SND_HIT] = "res://Sounds/hit.wav", [SND_BOOM] = "res://Sounds/boom.wav",
    [SND_HURT] = "res://Sounds/soul_damage.wav", [SND_SHOT] = "res://Sounds/soul_hit.wav",
};
static const char* const textFiles[2] = { "res://Languages/dialogues.en.translation", "res://Languages/lang.en.translation" };

// ===[ State ]===

enum { STAGE_INTRO, STAGE_BATTLE, STAGE_OUTRO, STAGE_DEAD };
enum { SCENE_OVERWORLD, SCENE_ENCOUNTER, SCENE_DOG, SCENE_TALK, SCENE_BATTLE, SCENE_DEAD };
enum { RESULT_NONE, RESULT_SPARED, RESULT_KILLED, RESULT_DIED };
enum { BODY_IDLE, BODY_HEADLESS, BODY_STAFF };
enum { HEAD_STILL, HEAD_OFF, HEAD_ON };
enum { FONT_PLAIN, FONT_MAIN, FONT_CURS, FONT_COUNT };

typedef struct {
    char text[512]; // without its tags
    uint8_t pauses[512]; // per character, in 1/60 s
    int32_t length, lines;
    float glyph, pause;
    int32_t heard;
    bool visible, wobbles, done; // done: confirmed, for one frame
} Talk;

typedef struct {
    float x, y, vx, vy, angle, alpha, time;
    char kind; // of a ball, or 'c' = a cat from the staff
    bool active, last, arrived, touchesBlue, touchesRed;
} Shot;

typedef struct {
    bool on, story;
    int32_t look; // BSMewSkin, never RANDOM
    int32_t images[IMG_COUNT + 1]; // surfaces
    int32_t pictureFrames;
    uint8_t* sounds[SND_COUNT];
    size_t soundSizes[SND_COUNT];
    int32_t voices[SND_COUNT]; // what is playing
    PckTexts texts[2];

    int32_t stage, scene, result;
    int32_t line, hitLine; // where the stage's script and the shared hit script wait
    float wait, hitWait;
    int32_t cur;
    float time; // of the whole fight, for animation

    int32_t maxHp, hp, defence, lv, hits;
    float invincible;
    char name[32];

    Talk talk;
    char side[2][128]; // the shouts beside the staff
    float sideGlyphs[2];

    bool alert, heart, showDollBroken;
    float heartX, heartY, dollY;

    int32_t body, headAnimation, face;
    float bodyX, bodyY, bodyAlpha, tailTime, headTime, headX, headY, headAngle, shaker, shakeSign, strikeTime;
    bool headShown, dim, mirrored;

    bool boxShown, boxOpen, soulsMove;
    int32_t boxFrame;
    float boxScale;
    float soulX[2], soulY[2]; // blue, red; from the middle of the box

    Shot shots[SHOT_COUNT];
    bool waveOver;
    int32_t staff, volley, burst; // kind of staff attack, which volley, shots left in it
    float burstTime, aimX;

    float fade, fadeSign;
    uint32_t fadeColor;

    float choiceGlyph, choiceAlpha[2];
    bool choosing;
    int32_t choice, chosen;

    float deadTitle, deadText;
    int32_t deadSoul;
    struct { float x, y, vx, vy, angle; int32_t frame; } shards[4];
    float shardTime;
} Fight;

static Fight g;
static char* gPackPath = nullptr;
static char* gPicturePath = nullptr;
static char* gRecordPath = nullptr;
static int32_t gSkin = BS_MEW_RANDOM;
static bool gHavePack = false;
static int32_t gPracticeLevel = 0; // 0 = this is the story
static bool gPracticeWon;
static int32_t gBootSteps = 0;
static bool gExit = false;
static int32_t gEscapeSteps = 0;
static int32_t gFonts[FONT_COUNT];
static int32_t gPlayerObject = -1;
static int32_t gTimeObject = -1;
static uint32_t gSeed = 1;

// keys for the current frame of the port
static struct { bool confirm, cancel, press, up, down, left, right, z, x, c, skip; } gIn;

static float rnd(void) { // 0...1
    gSeed = gSeed * 1664525 + 1013904223;
    return (float) (gSeed >> 8) / 16777216.0f;
}

static float toward(float value, float target, float step) {
    return value < target ? fminf(value + step, target) : fmaxf(value - step, target);
}

static float mix(float a, float b, float t) {
    return a + (b - a) * fminf(fmaxf(t, 0), 1);
}

// ===[ The game's own variables ]===

// By scope and name; vm->varNameMap mixes locals, globals and instance variables.
static RValue* gameVar(Runner* runner, Instance* inst, const char* name) {
    int32_t scope = inst == runner->vmContext->globalScopeInstance ? INSTANCE_GLOBAL : INSTANCE_SELF;
    forEach(Variable, variable, runner->dataWin->vari.variables, runner->dataWin->vari.variableCount) {
        if (variable->instanceType == scope && variable->varID >= 0 && strcmp(variable->name, name) == 0) return IntRValueHashMap_findSlot(&inst->selfVars, variable->varID);
    }
    return nullptr;
}

static float getNumber(Runner* runner, Instance* inst, const char* name, float fallback) {
    RValue* value = inst != nullptr ? gameVar(runner, inst, name) : nullptr;
    return value != nullptr ? (float) RValue_toReal(*value) : fallback;
}

static float getGlobal(Runner* runner, const char* name, float fallback) {
    return getNumber(runner, runner->vmContext->globalScopeInstance, name, fallback);
}

static void setGlobal(Runner* runner, const char* name, float number) {
    RValue* value = gameVar(runner, runner->vmContext->globalScopeInstance, name);
    if (value == nullptr) return;
    RValue_free(value);
    *value = RValue_makeReal(number);
}

static int32_t findObject(Runner* runner, const char* name) {
    repeat(runner->dataWin->objt.count, i) if (strcmp(runner->dataWin->objt.objects[i].name, name) == 0) return (int32_t) i;
    return -1;
}

static Instance* findInstance(Runner* runner, int32_t object) {
    if (0 > object) return nullptr;
    repeat(arrlen(runner->instancesByObject[object]), i) {
        Instance* inst = runner->instancesByObject[object][i];
        if (inst->active && !inst->destroyed) return inst;
    }
    return nullptr;
}

// ===[ Sound ]===

static bool isMusic(int32_t sound) { return sound == SND_THEME || sound == SND_DOGSONG; }

static void stopSound(Runner* runner, int32_t sound) {
    if (g.voices[sound] >= 0) runner->audioSystem->vtable->stopSound(runner->audioSystem, g.voices[sound]);
    g.voices[sound] = -1;
}

// Not through setSoundGain: the engine cannot tell whether an encoded voice is music or an effect. Every step, so that a moved slider is heard.
static void applyVolumes(Runner* runner) {
    repeat(SND_COUNT, i) {
        if (0 > g.voices[i]) continue; // also what the silent audio system hands out
        MaAudioSystem* ma = (MaAudioSystem*) runner->audioSystem;
        repeat(MAX_SOUND_INSTANCES, j) {
            SoundInstance* inst = &ma->instances[j];
            if (inst->active && inst->instanceId == g.voices[i]) ma_sound_set_volume(&inst->maSound, isMusic(i) ? gMusicVolume : gEffectsVolume);
        }
    }
}

static void play(Runner* runner, int32_t sound) { // like an AudioStreamPlayer: one voice each, started again from the top
    AudioSystem* audio = runner->audioSystem;
    stopSound(runner, sound);
    g.voices[sound] = audio->vtable->playEncoded(audio, g.sounds[sound], g.soundSizes[sound], isMusic(sound));
    if (sound == SND_THEME && g.voices[sound] >= 0) audio->vtable->setSoundPitch(audio, g.voices[sound], 0.95f);
    applyVolumes(runner);
}

static float soundSeconds(int32_t sound) { // of a .wav this file's reader made
    const uint8_t* p = g.sounds[sound] + 28;
    uint32_t bytesPerSecond = p[0] | p[1] << 8 | p[2] << 16 | (uint32_t) p[3] << 24;
    return (float) (g.soundSizes[sound] - 44) / (float) bytesPerSecond;
}

// ===[ Loading ]===

static const char* imagePath(int32_t image, bool coloured, char* buffer, size_t size) {
    if (strncmp(imageFiles[image].path, "res://", 6) == 0) return imageFiles[image].path;
    snprintf(buffer, size, "%s%s", lookFolders[coloured], imageFiles[image].path);
    return buffer;
}

static bool probe(const char* path) {
    Pck pck;
    if (!Pck_open(&pck, path)) return false;
    bool ok = true;
    char name[128];
    repeat(IMG_COUNT, i) ok = ok && Pck_has(&pck, imagePath(i, false, name, sizeof(name))) && Pck_has(&pck, imagePath(i, true, name, sizeof(name)));
    repeat(SND_COUNT, i) ok = ok && Pck_has(&pck, soundFiles[i]);
    repeat(2, i) ok = ok && Pck_has(&pck, textFiles[i]);
    Pck_close(&pck);
    return ok;
}

bool bs_probe_mewmew(const char* path) {
    return probe(path);
}

void bs_set_mewmew_skin(int32_t skin) {
    gSkin = skin > BS_MEW_RANDOM && BS_MEW_DETAILED >= skin ? skin : BS_MEW_RANDOM;
}

// Her standing pose at half size, 97x92, alone or five times side by side for the five pictures of the wagging tail. Null if it is anything else.
#define PICTURE_W 97
#define PICTURE_H 92
static uint8_t* readPicture(int32_t* frames) {
    FILE* file = fopen(gPicturePath, "rb");
    if (file == nullptr) return nullptr;
    enum { MAX_SIZE = 1 << 20 };
    uint8_t* data = malloc(MAX_SIZE);
    uint8_t* pixels = nullptr;
    int size = data != nullptr ? (int) fread(data, 1, MAX_SIZE, file) : 0, w, h, channels;
    fclose(file);
    if (size > 0 && stbi_info_from_memory(data, size, &w, &h, &channels) && h == PICTURE_H && (w == PICTURE_W || w == 5 * PICTURE_W)) {
        pixels = stbi_load_from_memory(data, size, &w, &h, &channels, 4);
        *frames = w / PICTURE_W;
    }
    free(data);
    return pixels;
}

// Gives the first coloured set the colours of the picture. Skin and gloves are the same colour in it, so the skin needs to be told where it is.
static void matchPicture(int32_t image, uint8_t* pixels) {
    static const uint8_t colours[][2][3] = {
        { { 0xFF, 0x8B, 0x90 }, { 0xFD, 0x8B, 0x91 } }, { { 0xA6, 0x48, 0x4F }, { 0xA4, 0x49, 0x50 } }, { { 0xFF, 0xE2, 0x1F }, { 0xFB, 0xE1, 0x28 } },
        { { 0x81, 0xA2, 0x5F }, { 0x83, 0x9D, 0x64 } }, { { 0xFF, 0xEA, 0xE9 }, { 0xFE, 0xF7, 0xF7 } },
    };
    static const uint8_t skin[3] = { 0xF9, 0xD6, 0x9E };
    static const struct { int32_t image; int16_t left, top, right, bottom; } faces[] = {
        { IMG_FACES, 0, 0, 125, 137 }, { IMG_STAFF, 156, 108, 191, 145 }, { IMG_DOLL, 33, 16, 56, 37 }, { IMG_DOLL_BROKEN, 26, 42, 49, 63 },
    };
    int32_t w = imageFiles[image].w;
    repeat(w * imageFiles[image].h, i) {
        uint8_t* p = pixels + (size_t) i * 4;
        int32_t x = i % w, y = i / w, colour = -1;
        repeat(5, c) if (memcmp(p, colours[c][0], 3) == 0) colour = (int32_t) c;
        if (0 > colour) continue;
        const uint8_t* wanted = colours[colour][1];
        repeat(4, f) {
            if (colour == 4 && faces[f].image == image && x >= faces[f].left && faces[f].right >= x && y >= faces[f].top && faces[f].bottom >= y) wanted = skin;
        }
        memcpy(p, wanted, 3);
    }
}

static void unload(Runner* runner) {
    repeat(SND_COUNT, i) {
        stopSound(runner, (int32_t) i);
        free(g.sounds[i]);
    }
    repeat(IMG_COUNT + 1, i) if (g.images[i] > 0) runner->renderer->vtable->surfaceFree(runner->renderer, g.images[i] - 1);
    repeat(2, i) free(g.texts[i].data);
    memset(&g, 0, sizeof(g));
}

static bool load(Runner* runner) {
    Pck pck;
    memset(&g, 0, sizeof(g));
    repeat(SND_COUNT, i) g.voices[i] = -1;
    if (!Pck_open(&pck, gPackPath)) return false;
    Renderer* renderer = runner->renderer;
    bool ok = true;
    bool filter = renderer->texFilter;
    renderer->texFilter = false;
    uint8_t* picture = gSkin == BS_MEW_RANDOM || gSkin == BS_MEW_DETAILED ? readPicture(&g.pictureFrames) : nullptr;
    g.look = gSkin == BS_MEW_RANDOM ? BS_MEW_WHITE + (int32_t) (rnd() * (picture != nullptr ? 3 : 2)) : gSkin;
    if (g.look == BS_MEW_DETAILED && picture == nullptr) g.look = BS_MEW_COLOUR_1;
    for (int32_t i = 0; IMG_COUNT + (g.look == BS_MEW_DETAILED) > i && ok; i++) {
        char name[128];
        int32_t w = i == IMG_PICTURE ? g.pictureFrames * PICTURE_W : imageFiles[i].w, h = i == IMG_PICTURE ? PICTURE_H : imageFiles[i].h;
        uint8_t* pixels = picture;
        if (i == IMG_PICTURE) picture = nullptr;
        else pixels = Pck_image(&pck, imagePath(i, g.look != BS_MEW_WHITE, name, sizeof(name)), w, h);
        ok = pixels != nullptr;
        if (!ok) break;
        if (g.look == BS_MEW_DETAILED && i != IMG_PICTURE) matchPicture(i, pixels);
        g.images[i] = renderer->vtable->createSurface(renderer, w, h) + 1; // 0 = none
        ok = g.images[i] > 0;
        if (ok) renderer->vtable->surfaceUploadPixels(renderer, g.images[i] - 1, w, h, pixels);
        stbi_image_free(pixels);
    }
    stbi_image_free(picture);
    renderer->texFilter = filter;
    for (int32_t i = 0; SND_COUNT > i && ok; i++) {
        g.sounds[i] = Pck_sound(&pck, soundFiles[i], &g.soundSizes[i]);
        ok = g.sounds[i] != nullptr && (memcmp(g.sounds[i], "OggS", 4) == 0) == isMusic(i);
    }
    repeat(2, i) ok = ok && Pck_texts(&pck, textFiles[i], &g.texts[i]);
    Pck_close(&pck);
    if (!ok) {
        logWarn("Mad Mew Mew: mewmew.pck is damaged\n");
        unload(runner);
    }
    return ok;
}

static char* text(int32_t file, const char* key) {
    char* found = PckTexts_get(&g.texts[file], key);
    return found != nullptr ? found : safeStrdup("...");
}

static char* line(const char* kind, int32_t number) {
    char key[32];
    snprintf(key, sizeof(key), "{%s_%d}", kind, number);
    return text(0, key);
}

// ===[ Talking ]===

// Tags: [n] new line, ^NN pause, [voice ...] and [tornado ...] effects.
static void say(const char* kind, int32_t number) {
    char* source = line(kind, number);
    Talk* t = &g.talk;
    memset(t, 0, sizeof(*t));
    t->visible = true;
    t->lines = 1;
    int32_t tags = 0;
    for (const char* p = source; *p && t->length < (int32_t) sizeof(t->text) - 1;) {
        if (strncmp(p, "[n]", 3) == 0) {
            t->text[t->length++] = '\n';
            t->lines++;
            p += 3;
        } else if (*p == '[' && strchr(p, ']') != nullptr) {
            if (strncmp(p, "[tornado", 8) == 0) t->wobbles = true;
            tags++; // the port counts one character per tag here, so its pauses come that much late
            p = strchr(p, ']') + 1;
        } else if (*p == '^' && p[1] >= '0' && '9' >= p[1] && p[2] >= '0' && '9' >= p[2]) {
            int32_t at = t->length + tags;
            if (at < (int32_t) sizeof(t->pauses)) t->pauses[at] = (uint8_t) ((p[1] - '0') * 10 + p[2] - '0');
            p += 3;
        } else {
            t->text[t->length++] = *p++;
        }
    }
    free(source);
}

static void updateTalk(Runner* runner) {
    Talk* t = &g.talk;
    t->done = false;
    if (!t->visible) return;
    if (gIn.confirm && t->glyph >= (float) t->length) t->done = true;
    else if (gIn.cancel && t->glyph < (float) t->length) {
        play(runner, SND_VOICE);
        t->glyph = (float) t->length;
        t->pause = 0;
    }
    if (t->pause > 0) {
        t->pause -= DT;
        return;
    }
    if (t->glyph >= (float) t->length) return;
    t->glyph = fminf(t->glyph + DT * 20, (float) t->length);
    int32_t shown = (int32_t) t->glyph;
    if (shown > t->heard) {
        t->heard = shown;
        if (t->text[shown - 1] != ' ') play(runner, SND_VOICE);
    }
    if (t->pauses[shown] > 0) {
        t->pause = t->pauses[shown] / 60.0f;
        t->glyph = (float) shown + 0.99f;
    }
}

static void shout(int32_t kind, int32_t volley) {
    static const struct { int8_t kind, volley, side, text; } shouts[] = {
        { 1, 1, 0, 1 }, { 1, 2, 1, 2 }, { 1, 3, 0, 1 }, { 1, 4, 1, 2 },
        { 2, 1, 0, 1 }, { 2, 2, 1, 2 }, { 2, 3, 0, 3 }, { 2, 4, 1, 4 }, { 2, 5, 0, 5 },
        { 3, 1, 0, 1 }, { 3, 5, 1, 5 }, { 3, 10, 0, 10 }, { 3, 15, 1, 15 }, { 3, 20, 0, 20 }, { 3, 25, 1, 25 }, { 3, 30, 0, 30 },
    };
    repeat(sizeof(shouts) / sizeof(*shouts), i) {
        if (shouts[i].kind != kind || shouts[i].volley != volley) continue;
        char name[16];
        snprintf(name, sizeof(name), "STAFF_%d", kind);
        char* words = line(name, shouts[i].text);
        snprintf(g.side[shouts[i].side], sizeof(g.side[0]), "%s", words);
        g.sideGlyphs[shouts[i].side] = 0;
        free(words);
    }
}

// ===[ Mew Mew ]===

static void setBody(int32_t body) {
    g.body = body;
    g.tailTime = 0;
    g.bodyX = body == BODY_HEADLESS ? 308 : 322;
    g.bodyY = body == BODY_HEADLESS ? 171 : body == BODY_STAFF ? 140 : 151;
    if (body == BODY_IDLE) { g.headX = -16; g.headY = -60; g.headAngle = 0; }
}

static void setFace(int32_t cur) {
    static const int8_t faces[LINE_COUNT + 1] = { // 0 = keep the last one, otherwise face + 1
        [1] = 1, [2] = 7, [3] = 9, [4] = 5, [5] = 1, [6] = 7, [7] = 1, [8] = 2, [9] = 7, [10] = 1, [11] = 9, [12] = 3, [13] = 6, [14] = 1, [16] = 6, [18] = 7,
        [19] = 2, [20] = 7, [21] = 6, [22] = 1, [23] = 3, [24] = 7, [25] = 6, [26] = 7, [27] = 1, [29] = 2, [30] = 1, [31] = 7, [32] = 6, [33] = 1, [34] = 2,
        [38] = 7, [39] = 6, [40] = 4, [42] = 7, [43] = 6, [44] = 1, [45] = 3, [49] = 7, [50] = 6, [51] = 7, [52] = 1, [53] = 3, [55] = 1, [56] = 2, [57] = 9,
        [58] = 3, [64] = 7, [65] = 4, [66] = 6, [68] = 7, [69] = 6, [70] = 2, [71] = 4, [73] = 7, [74] = 8,
    };
    if (faces[cur] > 0) g.face = faces[cur] - 1;
}

static bool putsHeadBack(int32_t cur) {
    static const int8_t list[] = { 9, 16, 20, 24, 26, 28, 30, 34, 36, 38, 41, 45, 48, 49, 53, 56, 59 };
    return memchr(list, cur, sizeof(list)) != nullptr;
}

static void updateBody(void) {
    g.tailTime += DT;
    g.bodyAlpha = toward(g.bodyAlpha, g.dim ? 0.607843f : 1, DT / 0.2f * (1 - 0.607843f));
    if (g.shaker > 0) {
        g.shakeSign = -g.shakeSign;
        g.bodyX = 322 + g.shaker * g.shakeSign;
        g.shaker -= DT * 15;
        if (0 >= g.shaker) { g.shaker = 0; g.bodyX = 322; }
    }
    if (g.headAnimation == HEAD_STILL) return;
    float t = g.headTime += DT;
    if (g.headAnimation == HEAD_OFF) {
        g.headX = mix(-2, -78, (t - 0.5f) / 0.1f);
        g.headY = t < 0.6f ? mix(-82, -260, t / 0.5f) : mix(-260, -84, (t - 0.6f) / 0.4f);
        g.headAngle = mix(0, 720, t);
        g.bodyY = 171 + (t < 1.1f ? mix(0, 2, (t - 1) / 0.1f) : mix(2, 0, (t - 1.1f) / 0.1f));
    } else {
        g.headX = mix(-78, -2, t / 0.2f);
        g.headY = mix(-84, -80, t / 0.2f);
    }
}

// ===[ Shots ]===

static Shot* newShot(void) {
    repeat(SHOT_COUNT, i) {
        if (g.shots[i].active) continue;
        g.shots[i] = (Shot) { .active = true, .alpha = 1 };
        return &g.shots[i];
    }
    return nullptr; // cannot happen: the longest wave has 43
}

static void startWave(const Wave* wave, int32_t count) {
    repeat(count, i) {
        Shot* shot = newShot();
        if (shot == nullptr) return;
        shot->x = wave[i].x;
        shot->y = wave[i].y;
        shot->kind = wave[i].kind;
        shot->last = (int32_t) i == count - 1;
        shot->time = 2 / 7.0f; // its animation starts at the last picture
        if (0 > shot->y) shot->vy = 190;
        else if (0 > shot->x) shot->vx = 190;
        else shot->vx = -190;
    }
}

static void throwCat(Runner* runner, bool last) {
    Shot* shot = newShot();
    play(runner, SND_SHOT);
    if (shot == nullptr) return;
    shot->kind = 'c';
    shot->last = last;
    shot->time = 1 / 4.0f;
    shot->x = g.bodyX + (g.mirrored ? -97 : 97);
    shot->y = g.bodyY - 25;
    shot->angle = atan2f(338 - shot->y, g.aimX - shot->x);
    shot->vx = cosf(shot->angle) * 260;
    shot->vy = sinf(shot->angle) * 260;
}

static void hurt(Runner* runner) {
    if (g.invincible > 0) return;
    // The port takes 5 of 20 HP. At LV 1 without armour this is the same; from there on it is the game's own formula (scr_damagestandard).
    int32_t damage = 7 + (g.hp > 20);
    for (int32_t step = 30; 90 >= step; step += 10) damage += g.hp >= step;
    damage = (int32_t) lrintf((float) damage - (float) g.defence / 5);
    Assist_event(BS_EVENT_HURT);
    int32_t practice = g.story ? BS_PRACTICE_OFF : Assist_practice();
    if (practice != BS_PRACTICE_NO_DAMAGE) g.hp -= damage > 1 ? damage : 1;
    if (practice == BS_PRACTICE_ENDLESS_HP && g.hp < g.maxHp * 2 / 3) g.hp = g.maxHp;
    if (0 > g.hp) g.hp = 0;
    g.hits++;
    g.invincible = 2;
    if (g.hp > 0) play(runner, SND_HURT);
}

static bool touches(const Shot* shot, int32_t soul) { // circle against the soul's 8x8 core
    float dx = fmaxf(fabsf(shot->x - BOX_X - g.soulX[soul]) - 4, 0), dy = fmaxf(fabsf(shot->y - BOX_Y - g.soulY[soul]) - 4, 0);
    float radius = shot->kind == 'c' ? 7 : 9;
    return dx * dx + dy * dy < radius * radius;
}

static void updateShots(Runner* runner) {
    repeat(SHOT_COUNT, i) {
        Shot* shot = &g.shots[i];
        if (!shot->active) continue;
        shot->time += DT;
        shot->x += shot->vx * DT;
        shot->y += shot->vy * DT;
        bool near = hypotf(shot->x - BOX_X, shot->y - BOX_Y) <= 60;
        if (near) shot->arrived = true;
        else if (shot->arrived && 0 >= (shot->alpha -= DT * 10)) {
            shot->active = false;
            if (shot->last) g.waveOver = true;
            if (shot->kind == 'o') g.boxOpen = true;
            continue;
        }
        // it hurts when it starts to touch, not while it does
        bool blue = touches(shot, 0), red = touches(shot, 1);
        if (blue && !shot->touchesBlue && shot->kind != 'b') hurt(runner);
        if (red && !shot->touchesRed && shot->kind != 'r') hurt(runner);
        shot->touchesBlue = blue;
        shot->touchesRed = red;
    }
}

static void startStaff(int32_t kind) {
    setBody(BODY_STAFF);
    g.staff = kind;
    g.volley = 1;
    g.burst = 0;
    g.mirrored = false;
    shout(kind, 1);
}

static void updateStaff(Runner* runner) {
    static const int8_t volleys[] = { 0, 3, 4, 29 };
    if (g.staff == 0) return;
    bool swings = volleys[g.staff] >= g.volley;
    float side = g.volley % 2 == 1 ? 342 : 302;
    bool shoots = false;
    if (g.burst > 0) {
        g.burstTime -= DT;
        shoots = 0 >= g.burstTime;
    } else if (swings && g.bodyX >= side - 5 && side + 5 > g.bodyX) {
        g.aimX = 271 + 48 * floorf(rnd() * 3);
        g.burst = g.staff == 3 ? 1 : 3;
        shoots = true;
        swings = false; // stands still for this frame
    }
    if (shoots) {
        g.burst--;
        g.burstTime += 0.05f;
        throwCat(runner, g.burst == 0 && g.volley == volleys[g.staff]);
        if (g.burst == 0) {
            g.burstTime = 0;
            if (g.volley != volleys[g.staff]) g.mirrored = !g.mirrored;
            shout(g.staff, ++g.volley);
        }
    }
    if (swings) g.bodyX += (side - g.bodyX) * DT * (g.staff == 3 ? 6 : 4);
}

static void stopStaff(void) {
    g.staff = 0;
    g.side[0][0] = g.side[1][0] = '\0';
    memset(g.shots, 0, sizeof(g.shots));
    g.mirrored = false;
    setBody(BODY_IDLE);
}

// ===[ The two halves of the soul ]===

// The port has WASD for the blue half and IJKL for the red one. With one set of arrows: both halves go together; Z held = only the blue half,
// X = only the red half, C = the red half goes the opposite way. That reaches every position the waves ask for.
static void updateSouls(Runner* runner) {
    static const float places[5][2] = { { 0, -1 }, { 0, -50 }, { -48, -1 }, { 0, 48 }, { 48, -1 } }; // middle, up, left, down, right
    static const char letters[2][5] = { "WASD", "IJKL" };
    const bool* down = runner->keyboard->keyDown;
    int32_t arrow = gIn.up ? 1 : gIn.left ? 2 : gIn.down ? 3 : gIn.right ? 4 : 0;
    int32_t place[2] = { arrow, arrow };
    if (gIn.z) place[1] = 0;
    else if (gIn.x) place[0] = 0;
    else if (gIn.c && arrow > 0) place[1] = (arrow + 1) % 4 + 1;
    repeat(2, soul) { // a keyboard or a second stick
        for (int32_t i = 3; i >= 0; i--) if (down[(uint8_t) letters[soul][i]]) place[soul] = i + 1;
        if (!g.boxOpen && place[soul] % 2 == 1) place[soul] = 0;
        g.soulX[soul] += (places[place[soul]][0] - g.soulX[soul]) * DT * 30;
        g.soulY[soul] += (places[place[soul]][1] - g.soulY[soul]) * DT * 30;
    }
}

static void setBox(bool open, bool atOnce) {
    g.boxOpen = open;
    if (atOnce) g.boxScale = open ? 1 : 0;
}

static void updateBox(void) {
    g.boxScale = toward(g.boxScale, g.boxOpen ? 1 : 0, DT * 7);
    g.boxFrame = g.boxOpen || g.boxScale > 0;
    if (g.invincible > 0) g.invincible -= DT;
}

// ===[ Scripts ]===

// A script runs from its last wait to the next one, once per frame of the port. Nothing local survives a wait.
#define SCRIPT_BEGIN(line) switch (line) { case 0:
#define SCRIPT_END }
#define WAIT_FOR(condition) do { g.line = __LINE__; return; case __LINE__: if (!(condition)) return; } while (0)
#define WAIT_SECONDS(seconds) do { g.wait = (seconds); g.line = __LINE__; return; case __LINE__: if ((g.wait -= DT) > 0.0001f) return; } while (0)
#define HIT_WAIT_FOR(condition) do { g.hitLine = __LINE__; return false; case __LINE__: if (!(condition)) return false; } while (0)
#define HIT_WAIT_SECONDS(seconds) do { g.hitWait = (seconds); g.hitLine = __LINE__; return false; case __LINE__: if ((g.hitWait -= DT) > 0.0001f) return false; } while (0)

static void setStage(int32_t stage) {
    g.stage = stage;
    g.line = 0;
}

static void introScript(Runner* runner) {
    static const int8_t faces[] = { 0, 0, 2, 2, 2, 1, 5, 4, 6, 1, 7, 5, 2, 2, 2, 2, 6, 7, 6, 0, 0 };
    SCRIPT_BEGIN(g.line)
    g.scene = SCENE_OVERWORLD;
    for (g.cur = 1; 2 >= g.cur; g.cur++) {
        say("INTRO", g.cur);
        WAIT_FOR(g.talk.done);
    }
    g.talk.visible = false;
    g.alert = true;
    play(runner, SND_ALERT);
    WAIT_SECONDS(0.8f);
    g.scene = SCENE_ENCOUNTER;
    g.heartX = 319;
    g.heartY = 320;
    WAIT_SECONDS(0.1f); g.heart = true; play(runner, SND_FLASH);
    WAIT_SECONDS(0.1f); g.heart = false;
    WAIT_SECONDS(0.1f); g.heart = true; play(runner, SND_FLASH);
    WAIT_SECONDS(0.1f); g.heart = false;
    WAIT_SECONDS(0.1f); g.heart = true; play(runner, SND_FLASH);
    WAIT_SECONDS(0.1f); play(runner, SND_BATTLE_START);
    for (g.wait = 0; 0.35f > g.wait; g.wait += DT) {
        g.heartX = mix(319, 48, g.wait / 0.35f);
        g.heartY = mix(320, 453, g.wait / 0.35f);
        WAIT_FOR(true);
    }
    WAIT_SECONDS(0.05f);
    g.scene = SCENE_DOG;
    g.time = 0;
    play(runner, SND_DOGSONG);
    WAIT_FOR(g.time * 0.9f >= 2 * (float) M_PI);
    stopSound(runner, SND_DOGSONG);
    g.scene = SCENE_TALK;
    for (g.cur = 3; 20 >= g.cur; g.cur++) {
        say("INTRO", g.cur);
        g.face = faces[g.cur - 1];
        WAIT_FOR(g.talk.done);
    }
    setStage(STAGE_BATTLE);
    SCRIPT_END
}

// After her attack the player strikes by himself, and her head comes off.
static bool hitScript(Runner* runner) {
    SCRIPT_BEGIN(g.hitLine)
    g.dim = false;
    HIT_WAIT_FOR(g.bodyAlpha >= 1);
    play(runner, SND_ATTACK);
    g.strikeTime = 0.6f;
    HIT_WAIT_SECONDS(0.6f);
    play(runner, SND_HIT);
    Assist_event(BS_EVENT_HIT);
    g.shaker = 6;
    g.shakeSign = 1;
    HIT_WAIT_FOR(g.shaker == 0);
    g.headShown = true;
    setBody(BODY_HEADLESS);
    g.headAnimation = HEAD_OFF;
    g.headTime = 0;
    HIT_WAIT_SECONDS(1);
    play(runner, SND_FLASH);
    HIT_WAIT_SECONDS(0.2f);
    g.headAnimation = HEAD_STILL;
    g.headX = -78; g.headY = -84; g.headAngle = 0; g.bodyY = 171;
    SCRIPT_END
    g.hitLine = 0;
    return true;
}

static void battleScript(Runner* runner) {
    SCRIPT_BEGIN(g.line)
    g.scene = SCENE_BATTLE;
    g.talk.visible = false;
    g.boxShown = g.soulsMove = true;
    g.bodyAlpha = 1;
    g.headShown = false;
    g.face = 0;
    setBox(false, true);
    setBody(BODY_IDLE);
    g.fade = 1;
    g.fadeSign = -1;
    g.fadeColor = 0xFFFFFF;
    repeat(2, i) { g.soulX[i] = 0; g.soulY[i] = -1; }
    play(runner, SND_BREAK);
    WAIT_SECONDS(soundSeconds(SND_BREAK));
    play(runner, SND_THEME);
    g.cur = 1;
    say("BATTLE", 1);
    for (;;) {
        WAIT_FOR(g.talk.done);
        if (g.cur == 74) break;
        g.cur++;
        say("BATTLE", g.cur);
        g.waveOver = false;
        if (g.cur == 30 || g.cur == 45 || g.cur == 53) {
            if (g.cur > 30) setBox(false, false);
            startStaff(g.cur == 30 ? 1 : g.cur == 45 ? 2 : 3);
        } else {
            bool attacks = false;
            repeat(sizeof(waves) / sizeof(*waves), i) {
                if (waves[i].text != g.cur) continue;
                startWave(waves[i].bullets, waves[i].count);
                attacks = g.dim = true;
            }
            if (!attacks) goto talking;
        }
        g.talk.visible = false;
        WAIT_FOR(g.waveOver);
        if (g.staff > 0) stopStaff();
        WAIT_FOR(hitScript(runner));
        if (g.cur > 34) setBox(true, false);
        if (g.cur == 49 && g.hits > 0) { // the last three attacks are for those she has not hit once
            g.cur = 59;
            say("BATTLE", 59);
            g.talk.visible = false;
        }
        if (g.cur == 59) stopSound(runner, SND_THEME);
        g.talk.visible = !putsHeadBack(g.cur);
    talking:
        setFace(g.cur);
        if (!putsHeadBack(g.cur)) continue;
        g.talk.visible = false;
        g.headAnimation = HEAD_ON;
        g.headTime = 0;
        WAIT_SECONDS(0.2f);
        g.headAnimation = HEAD_STILL;
        g.headShown = false;
        setBody(BODY_IDLE);
        g.talk.visible = true;
    }

    g.soulsMove = g.boxShown = false;
    g.choosing = true;
    g.choiceGlyph = 1;
    g.chosen = -1;
    WAIT_FOR(g.chosen >= 0);
    g.choosing = false;
    if (g.chosen == 0) {
        g.talk.visible = false;
        WAIT_FOR(hitScript(runner));
        say("BATTLE", 75);
        WAIT_FOR(g.talk.done);
        play(runner, SND_BOOM);
        g.fadeSign = 1;
        WAIT_SECONDS(soundSeconds(SND_BOOM));
        g.showDollBroken = true;
    } else {
        g.fadeSign = 1;
        g.fadeColor = 0;
        WAIT_FOR(g.fade >= 1);
    }
    stopSound(runner, SND_THEME);
    setStage(STAGE_OUTRO);
    SCRIPT_END
}

static void outroScript(Runner* runner) {
    SCRIPT_BEGIN(g.line)
    g.scene = SCENE_OVERWORLD;
    g.talk.visible = g.alert = false;
    g.dollY = 0;
    g.fade = g.showDollBroken ? 1 : 0;
    g.fadeSign = -1;
    WAIT_FOR(0 >= g.fade);
    // The port skips OUTRO_2 because of a slip in its counting; it is shown here.
    for (g.cur = g.showDollBroken ? 8 : 1; (g.showDollBroken ? 13 : 7) >= g.cur; g.cur++) {
        say("OUTRO", g.cur);
        WAIT_FOR(g.talk.done);
    }
    g.talk.visible = false;
    play(runner, SND_BYE);
    for (g.wait = 0; 0.9f > g.wait; g.wait += DT) {
        g.dollY = mix(0, -286, g.wait / 0.8f);
        WAIT_FOR(true);
    }
    g.result = g.showDollBroken ? RESULT_KILLED : RESULT_SPARED;
    SCRIPT_END
}

// Practice only: in the story the game's own game over follows.
static void deadScript(Runner* runner) {
    SCRIPT_BEGIN(g.line)
    g.scene = SCENE_DEAD;
    g.talk.visible = false;
    repeat(SND_COUNT, i) stopSound(runner, (int32_t) i);
    g.deadSoul = 0;
    WAIT_SECONDS(1);
    g.deadSoul = 1;
    play(runner, SND_SHOT);
    WAIT_SECONDS(soundSeconds(SND_SHOT));
    play(runner, SND_BREAK);
    g.deadSoul = -1;
    g.shardTime = 3;
    repeat(4, i) {
        float direction = rnd() * 2 * (float) M_PI, speed = rnd() * 60;
        g.shards[i].x = BOX_X;
        g.shards[i].y = BOX_Y;
        g.shards[i].vx = cosf(direction) * speed;
        g.shards[i].vy = sinf(direction) * speed;
        g.shards[i].angle = rnd() * 360;
        g.shards[i].frame = (int32_t) (rnd() * 4);
    }
    WAIT_SECONDS(0.5f);
    for (g.wait = 0; 0.5f > g.wait; g.wait += DT) {
        g.deadTitle = mix(0, 1, g.wait / 0.3f);
        g.deadText = mix(0, 1, (g.wait - 0.3f) / 0.2f);
        WAIT_FOR(true);
    }
    g.deadText = 1;
    WAIT_FOR(gIn.confirm);
    g.result = RESULT_DIED;
    SCRIPT_END
}

static void updateChoice(Runner* runner) {
    if (!g.choosing) return;
    char* question = text(0, "{LOVE}");
    float length = (float) strlen(question);
    if (g.choiceGlyph < length) {
        int32_t before = (int32_t) g.choiceGlyph;
        g.choiceGlyph = fminf(g.choiceGlyph + DT * 20, length);
        int32_t now = (int32_t) g.choiceGlyph;
        if (now > before && question[now - 1] != ' ') play(runner, SND_CHOICE_VOICE);
    } else if (g.choiceAlpha[0] < 1) g.choiceAlpha[0] = fminf(g.choiceAlpha[0] + DT * 10, 1);
    else if (g.choiceAlpha[1] < 1) g.choiceAlpha[1] = fminf(g.choiceAlpha[1] + DT * 10, 1);
    else {
        if (gIn.down) g.choice = 1;
        if (gIn.up) g.choice = 0;
        if (gIn.press) g.chosen = g.choice;
    }
    free(question);
}

static void update(Runner* runner) {
    g.time += DT;
    if (gIn.skip && (g.stage == STAGE_INTRO || g.stage == STAGE_OUTRO)) {
        stopSound(runner, SND_DOGSONG);
        if (g.stage == STAGE_OUTRO) g.result = g.showDollBroken ? RESULT_KILLED : RESULT_SPARED;
        else setStage(STAGE_BATTLE);
    }
    updateTalk(runner);
    updateChoice(runner);
    if (g.scene == SCENE_BATTLE) {
        repeat(2, i) g.sideGlyphs[i] += DT * 40;
        if (g.strikeTime > 0) g.strikeTime -= DT;
        if (g.soulsMove) updateSouls(runner);
        updateBox();
        updateBody();
        updateStaff(runner);
        updateShots(runner);
        if (g.hp == 0 && g.stage == STAGE_BATTLE) {
            if (g.story) { g.result = RESULT_DIED; return; }
            setStage(STAGE_DEAD);
        }
    }
    g.fade = toward(g.fade, g.fadeSign > 0 ? 1 : 0, DT * 1.1f);
    if (g.shardTime > 0) {
        g.shardTime -= DT;
        repeat(4, i) {
            g.shards[i].vy += 98 * DT;
            g.shards[i].x += g.shards[i].vx * DT;
            g.shards[i].y += g.shards[i].vy * DT;
        }
    }
    switch (g.stage) {
        case STAGE_INTRO: introScript(runner); break;
        case STAGE_BATTLE: battleScript(runner); break;
        case STAGE_OUTRO: outroScript(runner); break;
        case STAGE_DEAD: deadScript(runner); break;
    }
}

// ===[ Drawing ]===

static void drawPart(Renderer* r, int32_t image, int32_t sx, int32_t sy, int32_t sw, int32_t sh, float x, float y, float xscale, float yscale) {
    r->vtable->drawSurface(r, g.images[image] - 1, sx, sy, sw, sh, x, y, xscale, yscale, 0, 0xFFFFFF, 1);
}

// Frame n of a sheet with this many columns, centred on x, y. The angle is clockwise.
static void drawFrame(Renderer* r, int32_t image, int32_t columns, int32_t rows, int32_t n, float x, float y, bool mirrored, float degrees, float alpha) {
    int32_t w = imageFiles[image].w / columns, h = imageFiles[image].h / rows;
    float radians = degrees * (float) M_PI / 180, halfW = mirrored ? -w / 2.0f : w / 2.0f, halfH = h / 2.0f;
    x -= cosf(radians) * halfW - sinf(radians) * halfH;
    y -= sinf(radians) * halfW + cosf(radians) * halfH;
    if (degrees == 0) { x = roundf(x); y = roundf(y); }
    r->vtable->drawSurface(r, g.images[image] - 1, n % columns * w, n / columns * h, w, h, x, y, mirrored ? -1 : 1, 1, -degrees, 0xFFFFFF, alpha);
}

static void drawBar(Renderer* r, float x, float y, float w, float h, uint32_t bgr, float alpha) {
    if (w > 0 && alpha > 0) r->vtable->drawRectangle(r, x, y, x + w - 1, y + h - 1, bgr, alpha, false);
}

static void drawNinePatch(Renderer* r, int32_t image, float x, float y, float w, float h) {
    const int32_t from[4] = { 0, 6, 8, 14 };
    const float toX[4] = { x, x + 6, x + w - 6, x + w }, toY[4] = { y, y + 6, y + h - 6, y + h };
    repeat(9, i) {
        int32_t c = i % 3, l = i / 3, sw = from[c + 1] - from[c], sh = from[l + 1] - from[l];
        drawPart(r, image, from[c], from[l], sw, sh, toX[c], toY[l], (toX[c + 1] - toX[c]) / sw, (toY[l + 1] - toY[l]) / sh);
    }
}

// Letters one by one on the grid the game itself uses for its monospaced fonts, broken between words.
static const struct { const char* name; float advance, height; } fontInfo[FONT_COUNT] = {
    [FONT_PLAIN] = { "fnt_plain", 9, 18 }, [FONT_MAIN] = { "fnt_main", 16, 42 }, [FONT_CURS] = { "fnt_curs", 15, 24 },
};
enum { ALIGN_LEFT, ALIGN_CENTRE, ALIGN_RIGHT };

static void drawWords(Renderer* r, int32_t font, const char* words, float shown, float x, float y, float width, int32_t align, uint32_t bgr, float alpha, bool wobbles) {
    float advance = fontInfo[font].advance;
    int32_t columns = (int32_t) (width / advance), length = (int32_t) strlen(words), start = 0;
    r->drawFont = gFonts[font];
    while (length > start) {
        int32_t end = start, space = -1;
        while (length > end && words[end] != '\n' && columns > end - start) {
            if (words[end] == ' ') space = end;
            end++;
        }
        int32_t next = end;
        if (length > end && (words[end] == '\n' || words[end] == ' ')) next = end + 1;
        else if (length > end && space > start) { end = space; next = space + 1; }
        float left = align == ALIGN_LEFT ? x : x + (width - (end - start) * advance) / (align == ALIGN_CENTRE ? 2 : 1);
        for (int32_t i = start; end > i && shown > i; i++) {
            char letter[2] = { words[i], 0 };
            float lx = left + (i - start) * advance, ly = y;
            if (letter[0] == ' ') continue;
            if (wobbles) {
                lx += sinf(g.time * 6 + (i - start) * advance / 50);
                ly += cosf(g.time * 6 + (i - start) * advance / 50);
            }
            r->vtable->drawTextColor(r, letter, roundf(lx), roundf(ly), 1, 1, 0, bgr, bgr, bgr, bgr, alpha, -1);
        }
        y += fontInfo[font].height;
        start = next;
    }
}

static void drawBubble(Renderer* r) {
    if (!g.talk.visible) return;
    drawPart(r, IMG_BUBBLE, 0, 0, 237, 104, 388, 60, 1, 1);
    drawWords(r, FONT_PLAIN, g.talk.text, floorf(g.talk.glyph), 428, 65, 178, ALIGN_LEFT, 0, 1, g.talk.wobbles);
}

static void drawTextBox(Renderer* r) {
    if (!g.talk.visible) return;
    drawNinePatch(r, IMG_FRAME, 50, 300, 540, 152);
    drawWords(r, FONT_MAIN, g.talk.text, floorf(g.talk.glyph), 95, 316, 488, ALIGN_LEFT, 0xFFFFFF, 1, false);
    float y = 316;
    for (int32_t i = 0; g.talk.length > i; i++) {
        if (i > 0 && g.talk.text[i - 1] != '\n') continue;
        if (i > 0) y += fontInfo[FONT_MAIN].height;
        if (i == 0 || g.talk.glyph >= (float) i) drawWords(r, FONT_MAIN, "*", 1, 70, y, 25, ALIGN_LEFT, 0xFFFFFF, 1, false);
    }
}

static void drawSkip(Renderer* r) {
    char* word = text(1, "{SKIP}");
    char label[40];
    snprintf(label, sizeof(label), "[C] %s", word);
    drawWords(r, FONT_MAIN, label, 40, 320, 8, 310, ALIGN_RIGHT, 0xFFFFFF, 1, false);
    free(word);
}

// Her standing pose with its face
static void drawStanding(Renderer* r, float x, float y, int32_t tail, float headX, float headY, float alpha) {
    if (g.look == BS_MEW_DETAILED) {
        r->vtable->drawSurface(r, g.images[IMG_PICTURE] - 1, tail % g.pictureFrames * PICTURE_W, 0, PICTURE_W, PICTURE_H, roundf(x - PICTURE_W), roundf(y - PICTURE_H), 2, 2, 0, 0xFFFFFF, alpha);
        if (g.face == 7) return; // the face that is drawn in the picture
    } else {
        drawFrame(r, IMG_IDLE, 3, 2, tail, x, y, false, 0, alpha);
    }
    drawFrame(r, IMG_FACES, 3, 3, g.face, x + headX + 2, y + headY + 9, false, 0, alpha);
}

static void drawMewMew(Renderer* r) {
    float x = g.bodyX, y = g.bodyY, a = g.bodyAlpha;
    if (g.body == BODY_STAFF) {
        drawFrame(r, IMG_STAFF, 1, 1, 0, x, y, g.mirrored, 0, a);
    } else if (g.body == BODY_IDLE) {
        float tail = fmodf(g.tailTime, 1.5f); // wags for half a second, rests for one
        drawStanding(r, x, y, tail < 0.5f ? (int32_t) (tail * 10) : 0, g.headX, g.headY, a);
    } else {
        drawFrame(r, IMG_HEADLESS, 1, 1, 0, x, y, false, 0, a);
        float radians = g.headAngle * (float) M_PI / 180;
        x += g.headX;
        y += g.headY;
        if (g.headShown) drawFrame(r, IMG_HEAD, 1, 1, 0, x, y, false, g.headAngle, a);
        drawFrame(r, IMG_FACES, 3, 3, g.face, x + 2 * cosf(radians) - 9 * sinf(radians), y + 2 * sinf(radians) + 9 * cosf(radians), false, g.headAngle, a);
    }
    if (g.strikeTime > 0) drawFrame(r, IMG_STRIKE, 3, 2, 5 - (int32_t) fminf(g.strikeTime * 10, 5), g.bodyX, g.bodyY, false, 0, a);
}

static void drawControls(Renderer* r) { // ours, not the port's: its controls screen describes two sets of keys
    if (g.cur > 18 || !g.soulsMove) return;
    drawWords(r, FONT_PLAIN, "Arrows: both halves", 99, 24, 300, 200, ALIGN_LEFT, 0xC0C0C0, 1, false);
    drawWords(r, FONT_PLAIN, "Hold Z: blue half", 99, 24, 322, 200, ALIGN_LEFT, 0xFFB000, 1, false);
    drawWords(r, FONT_PLAIN, "Hold X: red half", 99, 24, 344, 200, ALIGN_LEFT, 0x3030FF, 1, false);
    drawWords(r, FONT_PLAIN, "Hold C: opposite ways", 99, 24, 366, 200, ALIGN_LEFT, 0xC0C0C0, 1, false);
}

static void drawBattle(Renderer* r) {
    char label[80];
    drawWords(r, FONT_PLAIN, g.side[0], floorf(g.sideGlyphs[0]), 40, 140, 160, ALIGN_LEFT, 0xFFFFFF, 1, false);
    drawWords(r, FONT_PLAIN, g.side[1], floorf(g.sideGlyphs[1]), 460, 140, 160, ALIGN_LEFT, 0xFFFFFF, 1, false);
    drawMewMew(r);
    drawBubble(r);
    float x = 307 - (float) g.maxHp;
    drawPart(r, IMG_HP, 0, 0, 23, 16, x - 23, 450, 1, 1);
    drawBar(r, x + 7, 450, (float) g.maxHp, 16, 0x0000FF, 1);
    drawBar(r, x + 7, 450, (float) g.hp, 16, 0x00FFFF, 1);
    snprintf(label, sizeof(label), "%d/%d", g.hp, g.maxHp);
    drawWords(r, FONT_CURS, label, 99, x + 14 + (float) g.maxHp, 449, 200, ALIGN_LEFT, 0xFFFFFF, 1, false);
    char* level = text(1, "{LV}");
    snprintf(label, sizeof(label), "%s%s%d", g.name, level, g.lv);
    free(level);
    drawWords(r, FONT_CURS, label, 99, 20, 449, 300, ALIGN_LEFT, 0xFFFFFF, 1, false);
    drawControls(r);
    drawBar(r, 0, 0, 640, 480, g.fadeColor, g.fade);

    if (g.choosing) {
        static const char* const keys[2] = { "{LOVE_A}", "{LOVE_M}" };
        repeat(2, i) {
            char* option = text(0, keys[i]);
            drawWords(r, FONT_MAIN, option, 99, 40, 350 + 40 * (float) i, 355, ALIGN_LEFT, 0xFFFFFF, g.choiceAlpha[i], false);
            free(option);
        }
        drawNinePatch(r, IMG_CHOICE_FRAME, 20, 260, 600, 180);
        char* question = text(0, "{LOVE}");
        drawWords(r, FONT_MAIN, question, floorf(g.choiceGlyph), 40, 280, 560, ALIGN_LEFT, 0xFFFFFF, 1, false);
        free(question);
        if (g.choiceAlpha[1] >= 1) drawPart(r, IMG_CHOICE_SOUL, 0, 0, 16, 16, 40, 359 + 40 * (float) g.choice, 1, 1);
    }

    repeat(SHOT_COUNT, i) {
        const Shot* shot = &g.shots[i];
        if (!shot->active) continue;
        static const int8_t cat[] = { 0, 1, 2, 1 };
        if (shot->kind == 'c') drawFrame(r, IMG_CAT, 3, 1, cat[(int32_t) (shot->time * 4) % 4], shot->x, shot->y, false, shot->angle * 180 / (float) M_PI, shot->alpha);
        else drawFrame(r, shot->kind == 'b' ? IMG_BALL_BLUE : shot->kind == 'r' ? IMG_BALL_RED : IMG_BALL, 3, 1, (int32_t) (shot->time * 7) % 3, shot->x, shot->y, false, 0, shot->alpha);
    }
    if (!g.boxShown) return;
    drawFrame(r, IMG_BOX, 2, 1, g.boxFrame, BOX_X, BOX_Y, false, 0, 1);
    if (g.boxScale > 0) {
        drawPart(r, IMG_BOX_UP, 0, 0, 158, 46, 240, 306 - 46 * g.boxScale, 1, g.boxScale);
        drawPart(r, IMG_BOX_UP, 0, 0, 158, 46, 240, 372 + 46 * g.boxScale, 1, -g.boxScale);
    }
    int32_t blink = g.invincible > 0 ? (int32_t) ((2 - g.invincible) * 5) % 2 : 0;
    drawFrame(r, IMG_SOUL_BLUE, 2, 1, blink, BOX_X + g.soulX[0], BOX_Y + g.soulY[0], false, 0, 1);
    drawFrame(r, IMG_SOUL_RED, 2, 1, blink, BOX_X + g.soulX[1], BOX_Y + g.soulY[1], false, 0, 1);
}

static void drawScene(Renderer* r) {
    drawBar(r, 0, 0, 640, 480, 0, 1);
    switch (g.scene) {
        case SCENE_OVERWORLD:
        case SCENE_ENCOUNTER:
            if (g.scene == SCENE_OVERWORLD || !g.heart) {
                drawPart(r, IMG_OVERWORLD, 0, 0, 640, 480, 0, 0, 1, 1);
                drawFrame(r, g.showDollBroken ? IMG_DOLL_BROKEN : IMG_DOLL, 3, 1, 0, 320, 240 + g.dollY, false, 0, 1);
                drawFrame(r, IMG_FRISK, 1, 1, 0, 320, 311, false, 0, 1);
                if (g.alert) drawFrame(r, IMG_ALERT, 1, 1, 0, 321, 268, false, 0, 1);
            } else {
                drawFrame(r, IMG_RED_SOUL, 1, 1, 0, g.heartX, g.heartY, false, 0, 1);
            }
            drawTextBox(r);
            drawBar(r, 0, 0, 640, 480, 0xFFFFFF, g.stage == STAGE_OUTRO ? g.fade : 0);
            drawSkip(r);
            break;
        case SCENE_DOG: {
            drawFrame(r, IMG_DOG, 2, 1, (int32_t) (g.time * 7) % 2, 320, 138, false, g.time * 0.9f * 180 / (float) M_PI, 1);
            char* words = text(0, "{STR_ACT}");
            drawWords(r, FONT_MAIN, words, 999, 80, 240, 480, ALIGN_CENTRE, 0xC0C0C0, 1, false);
            free(words);
            drawSkip(r);
            break;
        }
        case SCENE_TALK:
            drawBubble(r);
            drawStanding(r, 322, 151, 0, -16, -60, 1);
            drawSkip(r);
            break;
        case SCENE_BATTLE:
            drawBattle(r);
            break;
        case SCENE_DEAD: {
            if (g.deadSoul >= 0) drawFrame(r, IMG_SOUL_BROKEN, 2, 1, g.deadSoul, BOX_X, BOX_Y, false, 0, 1);
            if (g.shardTime > 0) {
                repeat(4, i) drawFrame(r, IMG_SHARD, 2, 2, (g.shards[i].frame + (int32_t) ((3 - g.shardTime) * 6)) % 4, g.shards[i].x, g.shards[i].y, false, g.shards[i].angle, 1);
            }
            drawFrame(r, IMG_GAME_OVER, 1, 1, 0, 320, 120, false, 0, g.deadTitle);
            char* words = text(1, "{DEAD}");
            char* key = strstr(words, "CONT_1");
            if (key != nullptr) { *key = 'Z'; memmove(key + 1, key + 6, strlen(key + 6) + 1); }
            drawWords(r, FONT_MAIN, words, 999, 0, 401, 640, ALIGN_CENTRE, 0xFFFFFF, g.deadText, false);
            free(words);
            break;
        }
    }
}

bool ExtrasMewmew_draw(Runner* runner, int32_t gameW, int32_t gameH) {
    if (!g.on) return false;
    Renderer* r = runner->renderer;
    uint32_t color = r->drawColor;
    float alpha = r->drawAlpha;
    int32_t font = r->drawFont, halign = r->drawHalign, valign = r->drawValign;
    r->vtable->beginGUI(r, 640, 480, 0, 0, gameW, gameH, runner->applicationSurfaceId); // a view would use the room's camera
    r->vtable->setGuiProjection(r, 640, 480, gameW, gameH, true); // this pass is upside down for surfaces
    r->vtable->gpuSetBlendMode(r, bm_normal);
    r->vtable->gpuSetBlendEnable(r, true);
    r->drawHalign = r->drawValign = 0;
    drawScene(r);
    r->vtable->endGUI(r);
    r->drawColor = color;
    r->drawAlpha = alpha;
    r->drawFont = font;
    r->drawHalign = halign;
    r->drawValign = valign;
    return true;
}

// ===[ Practice and story ]===

static bool begin(Runner* runner, bool story) {
    if (!load(runner)) return false;
    g.story = story;
    g.shakeSign = 1;
    if (story) {
        g.hp = (int32_t) getGlobal(runner, "hp", 20);
        g.maxHp = (int32_t) getGlobal(runner, "maxhp", 20);
        g.lv = (int32_t) getGlobal(runner, "lv", 1);
        g.defence = (int32_t) (getGlobal(runner, "df", 10) + getGlobal(runner, "adef", 0));
        RValue* name = gameVar(runner, runner->vmContext->globalScopeInstance, "charname");
        char* shown = name != nullptr ? RValue_toString(*name, runner->dataWin) : safeStrdup("");
        snprintf(g.name, 16, "%s", shown);
        free(shown);
        runner->audioSystem->vtable->pauseAll(runner->audioSystem);
    } else { // the values the game gives each LV, without armour
        g.lv = gPracticeLevel;
        g.hp = g.maxHp = g.lv == 20 ? 99 : 16 + 4 * g.lv;
        g.defence = 10 + (g.lv - 1) / 4;
        char* name = text(1, "{FRISK}");
        snprintf(g.name, 16, "%s", name);
        free(name);
        runner->audioSystem->vtable->stopAll(runner->audioSystem);
    }
    if (1 > g.hp) g.hp = 1;
    g.on = true;
    return true;
}

// The result belongs to a playthrough, not to the saves folder: it counts as long as the playtime is not before the moment it happened, so
// a reload of an older save, a reset or a true reset gives the fight back.
static int32_t gResult = RESULT_NONE;
static float gResultTime = 0;

static void readRecord(void) {
    gResult = RESULT_NONE;
    FILE* file = fopen(gRecordPath, "rb");
    if (file == nullptr) return;
    int result;
    float time;
    if (fscanf(file, "[MewMew]\nresult=%d\ntime=%f", &result, &time) == 2 && (result == RESULT_SPARED || result == RESULT_KILLED)) {
        gResult = result;
        gResultTime = time;
    }
    fclose(file);
}

static void writeRecord(int32_t result, float time) {
    gResult = result;
    gResultTime = time;
    char temporary[1100];
    if ((size_t) snprintf(temporary, sizeof(temporary), "%s.tmp", gRecordPath) >= sizeof(temporary)) return;
    FILE* file = fopen(temporary, "wb");
    if (file == nullptr) return;
    bool ok = fprintf(file, "[MewMew]\nresult=%d\ntime=%.0f\n", result, time) > 0;
    ok = fclose(file) == 0 && ok;
    if (!ok || rename(temporary, gRecordPath) != 0) {
        remove(temporary);
        logWarn("Mad Mew Mew: could not write %s\n", gRecordPath);
    }
}

static void finish(Runner* runner) {
    int32_t result = g.result, hp = g.hp;
    bool story = g.story;
    float heartX = BOX_X + g.soulX[0] - 8, heartY = BOX_Y + g.soulY[0] - 8;
    unload(runner);
    if (!story) {
        gExit = true;
        return;
    }
    setGlobal(runner, "hp", result == RESULT_DIED ? 0 : (float) hp);
    if (result != RESULT_DIED) {
        writeRecord(result, getNumber(runner, findInstance(runner, gTimeObject), "time", 0));
        runner->audioSystem->vtable->resumeAll(runner->audioSystem);
        return;
    }
    setGlobal(runner, "myxb", heartX);
    setGlobal(runner, "myyb", heartY);
    Instance* player = findInstance(runner, gPlayerObject);
    ptrdiff_t code = shgeti(runner->vmContext->codeIndexByName, "gml_Script_scr_gameoverb");
    if (player == nullptr || 0 > code) return;
    RValue ignored = VM_executeCode(runner->vmContext, runner->vmContext->codeIndexByName[code].value, player, player, CODE_NOT_RELATED_TO_EVENTS,
        CODE_NOT_RELATED_TO_EVENTS, CODE_NOT_RELATED_TO_EVENTS, 0);
    RValue_free(&ignored);
}

// In the lower wall, in the left corner: free and in reach however full the shrine gets (the back wall is not)
#define DOOR_X 42
#define DOOR_Y 189
#define DOOR_W 20
#define DOOR_H 16

static bool inShrine(Runner* runner) {
    // 199: set when Mettaton EX is beaten
    return gHavePack && gPracticeLevel == 0 && gExtras.consoleContent && gExtras.madMewMew && runner->currentRoom != nullptr && strcmp(runner->currentRoom->name, "room_dogshrine") == 0 &&
        getGlobal(runner, "plot", 0) >= 199;
}

void ExtrasMewmew_drawRoom(Runner* runner, int32_t previousDepth, int32_t depth) {
    if (800000 > previousDepth || depth >= 800000 || !inShrine(runner)) return; // in front of the shrine, behind everyone
    Renderer* r = runner->renderer;
    bool open = gResult != RESULT_NONE;
    drawBar(r, DOOR_X - 2, DOOR_Y, DOOR_W + 4, DOOR_H + 2, 0x606060, 1);
    drawBar(r, DOOR_X, DOOR_Y, DOOR_W / 2, DOOR_H, open ? 0 : 0xF0B030, 1); // blue and red, like the soul
    drawBar(r, DOOR_X + DOOR_W / 2, DOOR_Y, DOOR_W / 2, DOOR_H, open ? 0 : 0x3030F0, 1);
}

static bool knocks(Runner* runner) {
    const bool* pressed = runner->keyboard->keyPressed;
    if ((!pressed['Z'] && !pressed[VK_ENTER]) || gResult != RESULT_NONE || !inShrine(runner)) return false;
    Instance* player = findInstance(runner, gPlayerObject);
    if (player == nullptr || getGlobal(runner, "interact", 1) != 0 || getGlobal(runner, "facing", -1) != 0) return false; // looks down
    InstanceBBox box = Collision_computeBBox(runner, player);
    float middle = (float) (box.left + box.right) / 2;
    return box.valid && fabsf(middle - (DOOR_X + DOOR_W / 2.0f)) <= 10 && box.bottom >= DOOR_Y - 14;
}

static void readKeys(Runner* runner, bool first) {
    const RunnerKeyboardState* k = runner->keyboard;
    memset(&gIn, 0, sizeof(gIn));
    gIn.up = k->keyDown[VK_UP];
    gIn.down = k->keyDown[VK_DOWN];
    gIn.left = k->keyDown[VK_LEFT];
    gIn.right = k->keyDown[VK_RIGHT];
    gIn.z = k->keyDown['Z'] || k->keyDown[VK_ENTER];
    gIn.x = k->keyDown['X'] || k->keyDown[VK_SHIFT];
    gIn.c = k->keyDown['C'] || k->keyDown[VK_CONTROL];
    if (!first) return;
    gIn.confirm = k->keyReleased['Z'] || k->keyReleased[VK_ENTER];
    gIn.cancel = k->keyReleased['X'] || k->keyReleased[VK_SHIFT];
    gIn.press = k->keyPressed['Z'] || k->keyPressed[VK_ENTER];
    gIn.skip = k->keyPressed['C'] || k->keyPressed[VK_CONTROL];
}

bool ExtrasMewmew_step(Runner* runner) {
    if (!g.on) {
        if (gPracticeLevel > 0) {
            // The first steps are the game's, so that its own start (and the border) is done
            if (gBootSteps++ < 5) return false;
            if (!begin(runner, false)) gExit = true;
            return true;
        }
        if (gResult != RESULT_NONE && findInstance(runner, gPlayerObject) != nullptr && getNumber(runner, findInstance(runner, gTimeObject), "time", gResultTime) < gResultTime) {
            gResult = RESULT_NONE;
            remove(gRecordPath);
        }
        return knocks(runner) && begin(runner, true);
    }
    gEscapeSteps = runner->keyboard->keyDown[VK_ESCAPE] ? gEscapeSteps + 1 : 0;
    if (gEscapeSteps >= 20) gExit = true; // as in the game
    repeat(2, i) {
        readKeys(runner, i == 0);
        update(runner);
        if (g.result != RESULT_NONE) {
            gPracticeWon = !g.story && g.result != RESULT_DIED;
            finish(runner);
            return !gExit ? false : true;
        }
    }
    applyVolumes(runner);
    return true;
}

bool ExtrasMewmew_wantsExit(void) {
    return gExit;
}

bool ExtrasMewmew_practising(void) { return gPracticeLevel > 0; }
int32_t ExtrasMewmew_practiceWon(void) { return gPracticeWon; }

bool ExtrasMewmew_practice(int32_t level) {
    gPracticeLevel = level < 1 ? 1 : level > 20 ? 20 : level;
    return gHavePack;
}

void ExtrasMewmew_start(Runner* runner, const char* dataWinPath, const char* savesPath) {
    char path[1024];
    const char* slash = strrchr(dataWinPath, '/');
    int32_t folder = slash != nullptr ? (int32_t) (slash - dataWinPath) + 1 : 0;
    snprintf(path, sizeof(path), "%.*smewmew.pck", folder, dataWinPath);
    gPackPath = safeStrdup(path);
    snprintf(path, sizeof(path), "%.*smewmew_skin.png", folder, dataWinPath);
    gPicturePath = safeStrdup(path);
    snprintf(path, sizeof(path), "%s/extras_mewmew.ini", savesPath);
    gRecordPath = safeStrdup(path);
    gHavePack = probe(gPackPath);
    gPlayerObject = findObject(runner, "obj_mainchara");
    gTimeObject = findObject(runner, "obj_time");
    repeat(FONT_COUNT, i) {
        gFonts[i] = -1;
        repeat(runner->dataWin->font.count, j) if (strcmp(runner->dataWin->font.fonts[j].name, fontInfo[i].name) == 0) gFonts[i] = (int32_t) j;
    }
    gPracticeWon = false;
    gSeed = (uint32_t) time(NULL);
    readRecord();
}

void ExtrasMewmew_stop(Runner* runner) {
    if (g.on) unload(runner);
    free(gPackPath);
    free(gPicturePath);
    free(gRecordPath);
    gPackPath = gPicturePath = gRecordPath = nullptr;
    gHavePack = gExit = false;
    gPracticeLevel = gBootSteps = gEscapeSteps = 0;
}
#endif
