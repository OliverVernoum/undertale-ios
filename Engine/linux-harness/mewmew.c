// Plays the Mad Mew Mew fight without a person. The data.win and a mewmew.pck must lie side by side in the game folder.
//   mewmew play  game/ scratch/ out/ LV spare|kill|die|quit [every Nth frame as a picture]   practice fight; the bot plays except for die
//   mewmew story game/ saves/   out/ LV spare|kill|die       [every Nth frame as a picture]   from the Dog Shrine and back
//   mewmew looks game/ scratch/ out/ LV -                   every face and pose, one picture each. SKIN=0...3 (BSMewSkin) works for all of these
//   mewmew fuzz  mewmew.pck scratch/ rounds [other.pck...]   damaged files must be refused or read, never crash; the others must be refused
#define ExtrasMewmew_start realStart
#include "../src/ios/extras_mewmew.c"
#include "../src/ios/extras_mewmew_pck.c"
#undef ExtrasMewmew_start
#undef NDEBUG
#include <assert.h>
#include <unistd.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include "stb_image_write.h"

static Runner* gGame;
void ExtrasMewmew_start(Runner* runner, const char* dataWinPath, const char* savesPath) {
    gGame = runner;
    realStart(runner, dataWinPath, savesPath);
    if (getenv("SEED")) gSeed = (uint32_t) atoi(getenv("SEED"));
}

static GLuint gFbo;
static int gFrame, gEvery, gW = 640, gH = 480;
static const char* gOut;

static void initGL(void) {
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    assert(eglInitialize(display, NULL, NULL) && eglBindAPI(EGL_OPENGL_ES_API));
    EGLConfig config;
    EGLint count;
    assert(eglChooseConfig(display, (EGLint[]) { EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE }, &config, 1, &count) && count);
    EGLContext context = eglCreateContext(display, config, EGL_NO_CONTEXT, (EGLint[]) { EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE });
    assert(context && eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context));
    GLuint fbos[8], color;
    glGenFramebuffers(8, fbos);
    gFbo = fbos[7];
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, gW, gH);
    glBindFramebuffer(GL_FRAMEBUFFER, gFbo);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);
    assert(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
}

static void picture(const char* label) {
    static unsigned char pixels[1920 * 1080 * 4];
    char path[1024];
    snprintf(path, sizeof(path), "%s/%05d_%s.png", gOut, gFrame, label);
    glBindFramebuffer(GL_FRAMEBUFFER, gFbo);
    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, gW, gH, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    stbi_flip_vertically_on_write(1);
    assert(stbi_write_png(path, gW, gH, 4, pixels, gW * 4));
}

static void hold(int vk, bool down) { if (gGame->keyboard->keyDown[vk] != down) bs_key(vk, down); }

static BSFrameResult frame(void) {
    BSFrameResult result = bs_step_and_draw(gW, gH, 1.0f / 30);
    for (GLenum e; (e = glGetError()) != GL_NO_ERROR;) { printf("GL error 0x%x at frame %d\n", e, gFrame); exit(1); }
    char label[40];
    snprintf(label, sizeof(label), "s%d_%s%d", g.scene, g.waveOver || !g.on || g.talk.visible ? "t" : "w", g.cur);
    if (gEvery > 0 && gFrame % gEvery == 0 && result != BS_FRAME_EXIT) picture(label);
    gFrame++;
    return result;
}

// ===[ Bot ]===

// How long nothing hits if the two halves go to these places and stay
static float safeFor(int blue, int red) {
    static const float places[5][2] = { { 0, -1 }, { 0, -50 }, { -48, -1 }, { 0, 48 }, { 48, -1 } };
    float x[2] = { g.soulX[0], g.soulX[1] }, y[2] = { g.soulY[0], g.soulY[1] };
    int place[2] = { blue, red };
    for (int i = 0; 60 > i; i++) {
        for (int s = 0; 2 > s; s++) { x[s] += (places[place[s]][0] - x[s]) / 2; y[s] += (places[place[s]][1] - y[s]) / 2; }
        for (int n = 0; SHOT_COUNT > n; n++) {
            const Shot* shot = &g.shots[n];
            if (!shot->active) continue;
            float sx = shot->x + shot->vx * DT * (i + 1) - BOX_X, sy = shot->y + shot->vy * DT * (i + 1) - BOX_Y;
            for (int s = 0; 2 > s; s++) {
                if (shot->kind == (s ? 'r' : 'b')) continue;
                if (hypotf(fmaxf(fabsf(sx - x[s]) - 4, 0), fmaxf(fabsf(sy - y[s]) - 4, 0)) < 10) return i;
            }
        }
    }
    return 60;
}

static void dodge(void) { // only with keys a player has
    static const int arrows[5] = { 0, VK_UP, VK_LEFT, VK_DOWN, VK_RIGHT };
    static const int modifiers[4] = { 0, 'Z', 'X', 'C' };
    static int arrow = 0, modifier = 0;
    float best = -1;
    int bestArrow = 0, bestModifier = 0;
    for (int a = 0; 5 > a; a++) for (int m = 0; (a ? 4 : 1) > m; m++) {
        if (!g.boxOpen && a % 2 == 1) continue;
        float safe = safeFor(m == 2 ? 0 : a, m == 1 ? 0 : m == 3 ? (a + 1) % 4 + 1 : a) + (a == arrow && m == modifier ? 0.5f : 0);
        if (safe > best) { best = safe; bestArrow = a; bestModifier = m; }
    }
    arrow = bestArrow;
    modifier = bestModifier;
    for (int a = 1; 5 > a; a++) hold(arrows[a], a == arrow);
    for (int m = 1; 4 > m; m++) hold(modifiers[m], m == modifier);
}

static void letGo(void) { for (int vk = 0; 256 > vk; vk++) if (gGame->keyboard->keyDown[vk]) bs_key(vk, false); }

// Plays until the fight is over. Returns the last frame's result.
static BSFrameResult fight(const char* how) {
    int seen[LINE_COUNT + 1] = { 0 }, start = gFrame, lastCur = -1, lastHits = 0;
    bool wasOn = false;
    for (;;) {
        bs_begin_frame();
        bool attack = g.scene == SCENE_BATTLE && !g.talk.visible && !g.choosing;
        if (attack && strcmp(how, "die") != 0) dodge();
        else if (attack) letGo();
        else if (g.choosing) {
            if (gFrame % 4 == 0) { letGo(); hold(strcmp(how, "kill") == 0 ? VK_UP : VK_DOWN, true); }
            if (gFrame % 40 == 10) hold('Z', true);
        } else if (gFrame % 8 == 0) { letGo(); hold('Z', true); }
        else if (gFrame % 8 == 4) { hold('Z', false); hold('X', !getenv("SLOW")); }
        BSFrameResult result = frame();
        if (getenv("REALTIME")) usleep(33000); // to listen to it; the volumes change on the way
        if (getenv("REALTIME") && g.on && gFrame == start + 200) {
            bs_audio_suspend(); puts("suspended"); sleep(1); bs_audio_resume();
            bs_set_music_volume(0.25f);
            bs_set_effects_volume(0.5f);
        }
        if (getenv("REALTIME") && g.on && gFrame == start + 210) repeat(SND_COUNT, i) repeat(MAX_SOUND_INSTANCES, j) {
            SoundInstance* inst = &((MaAudioSystem*) gGame->audioSystem)->instances[j];
            if (inst->active && inst->instanceId == g.voices[i]) printf("%s: volume %.2f, position %d\n", soundFiles[i], ma_sound_get_volume(&inst->maSound), (int) ma_sound_get_time_in_pcm_frames(&inst->maSound));
        }
        if (g.on) wasOn = true;
        if (g.on && attack && g.cur != lastCur) { lastCur = g.cur; seen[g.cur]++; printf("frame %d: attack at line %d\n", gFrame, g.cur); }
        if (g.on && g.hits != lastHits) { lastHits = g.hits; printf("frame %d: hit %d, %d/%d HP, line %d\n", gFrame, g.hits, g.hp, g.maxHp, g.cur); }
        if (strcmp(how, "quit") == 0 && gFrame == start + 900) { bs_begin_frame(); bs_key(VK_ESCAPE, true); }
        if (result == BS_FRAME_EXIT || (wasOn && !g.on)) return result;
        assert(60000 > gFrame);
    }
}

static void jump(const char* room) {
    repeat(gGame->dataWin->room.count, i) if (strcmp(gGame->dataWin->room.rooms[i].name, room) == 0) gGame->pendingRoom = (int32_t) i;
}

static void run(int frames, int vk) { // vk held all the time
    for (int i = 0; frames > i; i++) {
        bs_begin_frame();
        if (i == 0 && vk) bs_key(vk, true);
        if (i == frames - 1 && vk) bs_key(vk, false);
        assert(frame() != BS_FRAME_EXIT);
    }
}

static int story(const char* how, int level) {
    Instance* player;
    // through the menu into the saved game, then straight to the shrine
    for (int i = 0; 600 > i && !findInstance(gGame, gPlayerObject); i++) run(5, i % 2 ? 'Z' : 0);
    assert(findInstance(gGame, gPlayerObject));
    run(30, 0);
    setGlobal(gGame, "plot", 198);
    setGlobal(gGame, "lv", level);
    setGlobal(gGame, "maxhp", 16 + 4 * level);
    setGlobal(gGame, "hp", 16 + 4 * level - 3);
    setGlobal(gGame, "interact", 0);
    bs_set_extras((BSExtras) { .consoleContent = true });
    if (getenv("DOGLEVEL")) { // how furnished the shrine is, 0...15 (needs the console branch)
        RValue* flags = gameVar(gGame, gGame->vmContext->globalScopeInstance, "flag");
        *GMLArray_slot(flags->array, 294) = RValue_makeReal(atof(getenv("DOGLEVEL")));
    }
    jump("room_dogshrine");
    run(20, 0);
    assert(strcmp(gGame->currentRoom->name, "room_dogshrine") == 0 && (player = findInstance(gGame, gPlayerObject)));
    picture("locked");
    run(40, VK_LEFT); // on foot, into the corner
    run(5, VK_DOWN);
    run(4, 'Z');
    assert(!g.on);
    setGlobal(gGame, "plot", 199);
    run(2, 0);
    picture("door");
    printf("player at %.0f,%.0f facing %.0f interact %.0f\n", player->x, player->y, getGlobal(gGame, "facing", -1), getGlobal(gGame, "interact", -1));
    bs_begin_frame();
    bs_key('Z', true);
    frame();
    assert(g.on && g.story);
    float gold = getGlobal(gGame, "gold", -1), xp = getGlobal(gGame, "xp", -1), px = player->x;
    BSFrameResult result = fight(how);
    letGo();
    assert(result != BS_FRAME_EXIT);
    if (strcmp(how, "die") == 0) {
        run(10, 0);
        printf("after death: %s, hp %.0f\n", gGame->currentRoom->name, getGlobal(gGame, "hp", -1));
        assert(strcmp(gGame->currentRoom->name, "room_gameover") == 0 && gResult == RESULT_NONE);
        run(200, 0);
        picture("gameover");
        for (int i = 0; 60 > i; i++) run(5, i % 2 ? 'Z' : 0);
        printf("later: %s, hp %.0f\n", gGame->currentRoom->name, getGlobal(gGame, "hp", -1));
        return 0;
    }
    run(5, 0);
    picture("back");
    player = findInstance(gGame, gPlayerObject);
    printf("back in %s: hp %.0f, result %d\n", gGame->currentRoom->name, getGlobal(gGame, "hp", -1), gResult);
    assert(player && player->x == px && getGlobal(gGame, "gold", -1) == gold && getGlobal(gGame, "xp", -1) == xp);
    run(4, 'Z');
    assert(!g.on); // once per playthrough
    float py = player->y;
    run(10, VK_UP);
    assert(player->y < py); // walks again

    // the save the game writes now
    ptrdiff_t save = shgeti(gGame->vmContext->codeIndexByName, "gml_Script_scr_save");
    assert(save >= 0);
    VM_executeCode(gGame->vmContext, gGame->vmContext->codeIndexByName[save].value, player, player, -1, -1, -1, 0);
    // a playtime before the fight = an older save or a reset
    gResultTime += 100000;
    run(2, 0);
    assert(gResult == RESULT_NONE && access(gRecordPath, F_OK) != 0);
    writeRecord(RESULT_SPARED, 5);
    gResult = RESULT_NONE;
    readRecord();
    assert(gResult == RESULT_SPARED && gResultTime == 5);
    return 0;
}

static void looks(void) {
    static const char* const poses[] = { "wag1", "wag2", "wag3", "wag4", "dim", "struck", "staff", "mirrored", "flying", "off", "doll", "broken", "talk" };
    for (int i = 0; 9 + 13 > i; i++) {
        int pose = i - 9;
        while (!g.on) { bs_begin_frame(); frame(); }
        Fight before = g;
        g.stage = 99; // no script
        g.scene = pose >= 10 && 11 >= pose ? SCENE_OVERWORLD : pose == 12 ? SCENE_TALK : SCENE_BATTLE;
        g.talk.visible = false;
        g.bodyAlpha = pose == 4 ? 0.607843f : 1;
        g.dim = pose == 4;
        setBody(pose == 6 || pose == 7 ? BODY_STAFF : pose == 8 || pose == 9 ? BODY_HEADLESS : BODY_IDLE);
        g.face = 0 > pose ? i : pose >= 8 ? 5 : 0;
        g.mirrored = pose == 7;
        g.showDollBroken = pose == 11;
        g.tailTime = pose >= 0 && 4 > pose ? 0.1f * (pose + 1) + 0.02f : 1;
        g.strikeTime = pose == 5 ? 0.35f : 0;
        g.headShown = pose == 8 || pose == 9;
        g.headX = pose == 8 ? -60 : pose == 9 ? -78 : g.headX;
        g.headY = pose == 8 ? -110 : pose == 9 ? -84 : g.headY;
        g.headAngle = pose == 8 ? 40 : 0;
        bs_begin_frame();
        g.tailTime -= 2 * DT;
        frame();
        char label[40];
        snprintf(label, sizeof(label), "look%d_%02d_%s", g.look, i, pose >= 0 ? poses[pose] : "face");
        picture(label);
        before.time = g.time;
        g = before;
    }
}

// ===[ Fuzzing ]===

static void readAll(const char* path) {
    Pck pck;
    if (!Pck_open(&pck, path)) return;
    char name[128];
    repeat(IMG_COUNT * 2, i) free(Pck_image(&pck, imagePath(i / 2, i % 2, name, sizeof(name)), imageFiles[i / 2].w, imageFiles[i / 2].h));
    size_t size;
    repeat(SND_COUNT, i) free(Pck_sound(&pck, soundFiles[i], &size));
    repeat(2, i) {
        PckTexts texts;
        if (!Pck_texts(&pck, textFiles[i], &texts)) continue;
        free(PckTexts_get(&texts, "{BATTLE_14}"));
        free(PckTexts_get(&texts, "{SKIP}"));
        free(PckTexts_get(&texts, "{nothing}"));
        free(texts.data);
    }
    Pck_close(&pck);
}

static uint8_t* gSmall;
static size_t gSmallSize;
static void put(const void* data, size_t size) { gSmall = realloc(gSmall, gSmallSize + size); memcpy(gSmall + gSmallSize, data, size); gSmallSize += size; }

// A pack with only the files the fight needs: small enough to damage thousands of times
static void makeSmall(const char* path) {
    Pck pck;
    assert(Pck_open(&pck, path));
    const char* names[256];
    static char resolved[256][512];
    uint32_t count = 0, extra = 0;
    for (int j = 0; IMG_COUNT * 2 + SND_COUNT + 2 > j; j++) {
        char buffer[128];
        int i = j - IMG_COUNT; // the images of the second look come first
        const char* name = j < IMG_COUNT * 2 ? imagePath(j % IMG_COUNT, i >= 0, buffer, sizeof(buffer)) : i < IMG_COUNT + SND_COUNT ? soundFiles[i - IMG_COUNT] : textFiles[i - IMG_COUNT - SND_COUNT];
        if (0 > i && strncmp(imageFiles[j].path, "res://", 6) == 0) continue;
        assert(resolve(&pck, name, resolved[extra], 512));
        names[count++] = resolved[extra++];
        if (i >= IMG_COUNT + SND_COUNT) continue;
        snprintf(resolved[extra], 512, "%s.import", name);
        names[count++] = resolved[extra++];
        assert(extra < 250);
    }
    uint8_t header[88] = "GDPC\1\0\0\0\3\0\0\0\2\0\0\0\2";
    header[84] = (uint8_t) count;
    put(header, 88);
    size_t body = 88;
    for (uint32_t i = 0; count > i; i++) body += 4 + strlen(names[i]) + 32;
    for (int pass = 0; 2 > pass; pass++) for (uint32_t i = 0; count > i; i++) {
        size_t size;
        uint8_t* data = readEntry(&pck, names[i], &size);
        assert(data);
        if (size > 20000) size = 20000; // sounds lose their end, which must be survived as well
        uint32_t length = (uint32_t) strlen(names[i]);
        uint64_t place[4] = { body, size, 0, 0 };
        if (pass) put(data, size);
        else { put(&length, 4); put(names[i], length); put(place, 32); body += size; }
        free(data);
    }
    Pck_close(&pck);
}

static void writeFile(const char* path, const void* data, size_t size) {
    FILE* f = fopen(path, "wb");
    assert(f && fwrite(data, 1, size, f) == size && fclose(f) == 0);
}

static int fuzz(int argc, char** argv) {
    char path[1024];
    assert(bs_probe_mewmew(argv[2]) && !bs_probe_mewmew(NULL) && !bs_probe_mewmew("/nonexistent") && !bs_probe_mewmew("/tmp"));
    for (int i = 5; argc > i; i++) { assert(!bs_probe_mewmew(argv[i])); printf("refused: %s\n", argv[i]); }
    readAll(argv[2]);
    makeSmall(argv[2]);
    snprintf(path, sizeof(path), "%s/fuzz.pck", argv[3]);
    writeFile(path, gSmall, gSmallSize);
    assert(bs_probe_mewmew(path)); // bare
    readAll(path);
    uint8_t* copy = malloc(gSmallSize + 1000);
    int accepted = 0;
    for (int round = 0; atoi(argv[4]) > round; round++) {
        size_t size = gSmallSize;
        memcpy(copy, gSmall, size);
        srand((unsigned) round);
        size_t ranges[] = { 88, 9000, size };
        if (round % 5 == 0) size = (size_t) (rand() % (round % 2 ? 12000 : (int) gSmallSize)); // cut off
        else for (int n = 1 + rand() % 12; n > 0; n--) {
            // often the start of a contained file, where its lengths are
            uint32_t at = (uint32_t) rand() % (uint32_t) ranges[rand() % 3];
            if (rand() % 2) for (uint32_t i = at; size - 4 > i; i++) if (!memcmp(copy + i, "RSRC", 4) || !memcmp(copy + i, "GDST", 4)) { at = i + 4 * ((uint32_t) rand() % 100); break; }
            if (at + 4 > size) continue;
            uint32_t values[] = { 0, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, (uint32_t) rand(), (uint32_t) rand() % 64 };
            if (rand() % 3) memcpy(copy + at, &values[rand() % 6], 4);
            else copy[at] = (uint8_t) rand();
        }
        writeFile(path, copy, size);
        accepted += bs_probe_mewmew(path);
        readAll(path);
    }
    // the user's picture, whole, damaged, and not a picture
    gPicturePath = path;
    int32_t frames, usable = 0;
    size_t size = 0;
    FILE* f = getenv("PICTURE") ? fopen(getenv("PICTURE"), "rb") : NULL;
    if (f) { size = fread(copy, 1, 100000, f); fclose(f); }
    for (int round = 0; f && 3000 > round; round++) {
        uint8_t* bad = malloc(size);
        memcpy(bad, copy, size);
        size_t kept = round % 4 == 1 ? (size_t) rand() % size : size;
        for (int n = rand() % 6; round > 0 && n >= 0; n--) bad[(size_t) rand() % (rand() % 2 ? 60 : size)] = (uint8_t) rand();
        writeFile(path, bad, kept);
        uint8_t* pixels = readPicture(&frames);
        assert(round > 0 || (pixels && frames == 5));
        usable += pixels != NULL;
        free(pixels);
        free(bad);
    }
    if (f) printf("picture: %d of 3000 damaged ones still open\n", usable);
    // an .exe whose trailer lies
    for (int round = 0; 300 > round; round++) {
        uint64_t size = round < 100 ? (uint64_t) round : round < 200 ? UINT64_MAX - (uint64_t) round : 900 + (uint64_t) rand() % 200;
        memset(copy, 'M', 1000);
        memcpy(copy + 988, &size, 8);
        memcpy(copy + 996, "GDPC", 4);
        writeFile(path, copy, 1000);
        assert(!bs_probe_mewmew(path));
    }
    remove(path);
    printf("fuzz passed, %d damaged files still had every name\n", accepted);
    return 0;
}

int main(int argc, char** argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc >= 5 && strcmp(argv[1], "fuzz") == 0) return fuzz(argc, argv);
    if (argc < 7) { fprintf(stderr, "bad arguments, see mewmew.c\n"); return 2; }
    char data[1024];
    snprintf(data, sizeof(data), "%s/data.win", argv[2]);
    gOut = argv[4];
    gEvery = argc > 7 ? atoi(argv[7]) : 0;
    if (getenv("BORDER")) { // BSBorder, practice only
        gW = 1280;
        gH = 720;
        bs_set_extras((BSExtras) { .border = atoi(getenv("BORDER")) });
    }
    initGL();
    if (getenv("SKIN")) bs_set_mewmew_skin(atoi(getenv("SKIN")));
    int status = 0;
    if (strcmp(argv[1], "story") == 0) {
        assert(bs_start(data, argv[3], gFbo));
        status = story(argv[6], atoi(argv[5]));
    } else {
        assert(bs_mewmew_start(data, argv[3], gFbo, atoi(argv[5])));
        if (strcmp(argv[1], "looks") == 0) looks();
        else assert(fight(argv[6]) == BS_FRAME_EXIT);
        printf("over at frame %d\n", gFrame);
    }
    bs_stop();
    puts("done");
    return status;
}
