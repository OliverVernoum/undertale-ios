// Runs a data.win through the bs_* API with a surfaceless GLES3 context: there is no FBO 0 to draw to, as on iOS.
//   harness run   data.win saves/ out/ WxH frames "frame:vk:hold,..." "shotframe,..." [suspendframe [cycles]]
//   harness probe data.win scratch/
//   harness colour mod.win data.win   prints how many sprites it recolours; keeps its verdicts in TMPDIR
//   harness border mod.win            prints how many border pictures it has
//   env: EXTRAS="title,colours,backdrops,damage" (numbers), COLOURS_AT=frame (switches the colours over at that frame)
#include "bs_bridge.h"

#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include "stb_image_write.h"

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
    assert(!bs_is_running() && bs_target_hz() == 30 && bs_step_and_draw(1, 1, 0) == BS_FRAME_EXIT);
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

int main(int argc, char** argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc == 4 && strcmp(argv[1], "probe") == 0) return probeTests(argv[2], argv[3]);
    if (argc == 3 && strcmp(argv[1], "border") == 0) { printf("%d pictures\n", bs_probe_border_mod(argv[2])); return 0; }
    if (argc == 4 && strcmp(argv[1], "colour") == 0) {
        double t0 = now();
        int count = bs_probe_colour_mod(argv[2], argv[3]);
        printf("%d sprites, %.2fs\n", count, now() - t0);
        return 0;
    }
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

    int title = 0, coloured = 0, backdrops = 0, damaged = 0, coloursAt = getenv("COLOURS_AT") ? atoi(getenv("COLOURS_AT")) : -1;
    if (getenv("EXTRAS")) sscanf(getenv("EXTRAS"), "%d,%d,%d,%d", &title, &coloured, &backdrops, &damaged);
    BSExtras extras = { .title = title, .coloredSprites = coloured, .battleBackgrounds = backdrops, .damagedSprites = damaged };
    bs_set_extras(extras);

    initGL();
    GLuint fbo[8], color;
    glGenFramebuffers(8, fbo); // a high id, so that a hard-coded 0 or 1 shows
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, w, h);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo[7]);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);
    assert(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);

    int glErrors = 0;
    for (int cycle = 0; cycle < cycles; cycle++) {
        double t0 = now();
        assert(bs_start(argv[2], argv[3], fbo[7]) && bs_is_running());
        assert(!bs_start(argv[2], argv[3], fbo[7])); // second start is refused, the first keeps running
        printf("cycle %d: start %.2fs, %d Hz\n", cycle, now() - t0, bs_target_hz());
        double worst = 0, total = 0;
        for (int frame = 0; frame < frames; frame++) {
            t0 = now();
            bs_begin_frame();
            for (const char* p = argv[7]; p && *p; p = strchr(p, ',') ? strchr(p, ',') + 1 : NULL) {
                int f, vk, hold;
                assert(sscanf(p, "%d:%d:%d", &f, &vk, &hold) == 3);
                if (f == frame) bs_key(vk, true);
                if (f + hold == frame) bs_key(vk, false);
            }
            if (frame == coloursAt) { extras.coloredSprites = !extras.coloredSprites; bs_set_extras(extras); }
            if (frame == suspendAt) { bs_release_all_keys(); bs_audio_suspend(); sleep(1); bs_audio_resume(); }
            BSFrameResult result = bs_step_and_draw(w, h, 1.0f / 30);
            double spent = now() - t0;
            total += spent;
            if (spent > worst) worst = spent;
            for (GLenum e; (e = glGetError()) != GL_NO_ERROR;) if (glErrors++ < 10) printf("GL error 0x%x at frame %d\n", e, frame);
            if (listed(argv[8], frame)) saveShot(argv[4], cycle, frame, fbo[7], w, h);
            if (result == BS_FRAME_EXIT) { printf("game exited at frame %d\n", frame); break; }
            if (realtime && spent < 1.0 / 30) usleep((useconds_t) ((1.0 / 30 - spent) * 1e6));
        }
        printf("cycle %d: avg %.1f ms, worst %.1f ms\n", cycle, total * 1000 / frames, worst * 1000);
        bs_stop();
        assert(!bs_is_running());
    }
    printf("done, %d GL errors\n", glErrors);
    return glErrors != 0;
}
