// The Battle Dojo of the phone apps as a window of its own: their engine with a keyboard, a controller and a pause menu. The launcher starts it.
// It is engine.dll, which Launcher.exe starts as "Launcher.exe --engine ...", so that there is one program only.
//   dojo run job.txt result.json   job.txt: lines "key=value", see readJob. The result is written when it closes
//   dojo list battles.json         the fights of both games, for the launcher's page
//   icons | sounds list.txt data.win folder   see ../art.c
//   mewmew file                    0 = a usable Mad Mew Mew file; it is only read
//   dojo test job.txt folder       for the build server: no waiting, a picture every now and then
// It only reads the game's folder. What the game wants to save goes to an empty folder that is thrown away.
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <windows.h>
__declspec(dllimport) UINT WINAPI timeBeginPeriod(UINT); // of mmsystem.h, which wants more headers
#include <xinput.h>
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include "bs_bridge.h"

// ===[ What to fight ]===

static struct {
    char data[1024], scratch[1024], mods[1024], font[1024], fontName[64];
    bool fan; // a whole game made by fans: `scratch` has its saves then, and they stay
    bool deltarune, heal, slow, fast, noItems, calm, splits;
    int battles[BS_DOJO_MAX], count, level, practice, hits, soul, mewSkin; // battle -1, alone: Mad Mew Mew, out of `mods`
    float music, effects;
    double best[BS_DOJO_MAX];
    int bestCount;
    long long window; // see `inside`
} job = { .level = 1, .music = 1, .effects = 1 };

static bool readJob(const char* path) {
    char line[8192];
    FILE* file = fopen(path, "rb");
    if (!file) return false;
    while (fgets(line, sizeof(line), file)) {
        line[strcspn(line, "\r\n")] = 0;
        char* value = strchr(line, '=');
        if (!value) continue;
        *value++ = 0;
        #define TEXT_OF(name) if (!strcmp(line, #name)) snprintf(job.name, sizeof(job.name), "%s", value)
        #define NUMBER_OF(name) if (!strcmp(line, #name)) job.name = atoi(value)
        TEXT_OF(data); TEXT_OF(scratch); TEXT_OF(mods); TEXT_OF(font); TEXT_OF(fontName);
        NUMBER_OF(fan); NUMBER_OF(deltarune); NUMBER_OF(heal); NUMBER_OF(slow); NUMBER_OF(fast); NUMBER_OF(noItems); NUMBER_OF(calm); NUMBER_OF(splits);
        NUMBER_OF(level); NUMBER_OF(practice); NUMBER_OF(hits); NUMBER_OF(soul); NUMBER_OF(mewSkin);
        if (!strcmp(line, "window")) job.window = atoll(value);
        if (!strcmp(line, "music")) job.music = atoi(value) / 100.0f;
        if (!strcmp(line, "effects")) job.effects = atoi(value) / 100.0f;
        if (!strcmp(line, "battles")) for (char* part = strtok(value, ","); part && job.count < BS_DOJO_MAX; part = strtok(NULL, ",")) job.battles[job.count++] = atoi(part);
        if (!strcmp(line, "best")) for (char* part = strtok(value, ","); part && job.bestCount < BS_DOJO_MAX; part = strtok(NULL, ",")) job.best[job.bestCount++] = atof(part);
    }
    fclose(file);
    return job.data[0] && job.scratch[0] && (job.fan || job.count > 0);
}

static int list(const char* path) {
    FILE* out = fopen(path, "wb");
    if (!out) return 1;
    fputs("{\"undertale\":[", out); // the names are ours and have nothing that JSON would need escaped
    for (int i = 0; i < bs_dojo_count(); i++) fprintf(out, "%s{\"id\":%d,\"name\":\"%s\",\"group\":\"%s\",\"kind\":%d}", i ? "," : "", i, bs_dojo_battle(i).name, bs_dojo_battle(i).area, bs_dojo_battle(i).kind);
    fputs("],\"deltarune\":[", out);
    static const int kinds[] = { BS_DOJO_MAIN, BS_DOJO_MINI, BS_DOJO_SECRET, BS_DOJO_REGULAR };
    for (int i = 0; i < bs_dr_battle_count(); i++) fprintf(out, "%s{\"id\":%d,\"name\":\"%s\",\"group\":\"Chapter %d\",\"kind\":%d}", i ? "," : "", i, bs_dr_battle(i)->name, bs_dr_battle(i)->chapter, kinds[bs_dr_battle(i)->kind]);
    fputs("]}", out);
    return fclose(out) != 0;
}

// ===[ The window ]===

static HWND window, inside; // of ours, and the part of the launcher's window that it fills; without one it is a window of its own, for the test
static EGLDisplay display;
static EGLSurface surface;
static EGLContext context;
static int width, height;
static bool closing, active = true, paused, fastKey, keysDown[256];
static int chosen;

/** The launcher's window grows, and this one with it. */
static void fullScreen(void) { if (inside) PostMessageA(inside, WM_APP + 1, 0, 0); }

// Keys wait for the next frame: bs_begin_frame forgets the taps of the one before. KeyQueue.swift
static struct { uint8_t key; bool down; } queue[64];
static int queued;

static void queueKey(int key, bool down) {
    if (queued == 64) { memmove(queue, queue + 1, sizeof(queue) - sizeof(*queue)); queued--; }
    queue[queued].key = (uint8_t) key;
    queue[queued++].down = down;
}

/** Each key changes once in a frame, so that a tap shorter than one is still seen. */
static void giveKeys(void) {
    bool changed[256] = { false };
    int left = 0;
    for (int i = 0; i < queued; i++) {
        if (changed[queue[i].key]) { queue[left++] = queue[i]; continue; }
        changed[queue[i].key] = true;
        bs_key(queue[i].key, queue[i].down);
    }
    queued = left;
}

static void pauseGame(bool on) {
    if (paused == on) return;
    paused = on;
    chosen = 0;
    queued = 0;
    if (!bs_is_running()) return;
    bs_release_all_keys();
    if (on) bs_audio_suspend(); else bs_audio_resume();
}

enum { CONTINUE, AGAIN, LEAVE, CHOICES };
static bool again;

static void choose(void) {
    int what = chosen;
    pauseGame(false);
    if (what == AGAIN) again = true;
    if (what == LEAVE) closing = true;
}

/** From the keyboard and the controller. */
static void press(int key, bool down) {
    if (paused) {
        if (!down) return;
        if (key == VK_UP) chosen = (chosen + CHOICES - 1) % CHOICES;
        if (key == VK_DOWN) chosen = (chosen + 1) % CHOICES;
        if (key == 'Z' || key == VK_RETURN) choose();
        if (key == 'X' || key == VK_ESCAPE) pauseGame(false);
        return;
    }
    if (key == VK_ESCAPE) { if (down) pauseGame(true); return; }
    if (key == VK_TAB) { fastKey = down; return; }
    queueKey(key, down);
}

static LRESULT CALLBACK heard(HWND of, UINT message, WPARAM what, LPARAM more) {
    switch (message) {
    case WM_CLOSE: closing = true; return 0;
    case WM_SIZE: width = LOWORD(more); height = HIWORD(more); return 0;
    case WM_ERASEBKGND: return 1;
    case WM_SETCURSOR: if (LOWORD(more) == HTCLIENT) { SetCursor(NULL); return 1; } break;
    case WM_DESTROY: closing = true; return 0; // the launcher was closed
    case WM_LBUTTONDOWN: SetFocus(of); return 0;
    case WM_KEYDOWN: case WM_KEYUP: case WM_SYSKEYDOWN: case WM_SYSKEYUP: {
        bool down = message == WM_KEYDOWN || message == WM_SYSKEYDOWN, repeated = down && (more & (1 << 30));
        if (message == WM_SYSKEYDOWN && what == VK_F4 && (GetKeyState(VK_MENU) & 0x8000)) { closing = true; return 0; }
        if (repeated) return 0;
        if (what == VK_F4 || what == VK_F11 || what == VK_RETURN && message == WM_SYSKEYDOWN) { if (down) fullScreen(); return 0; }
        if (what < 256 && keysDown[what] != down) { keysDown[what] = down; press((int) what, down); }
        return 0;
    }
    }
    return DefWindowProcA(of, message, what, more);
}

/** Is the player here? Asked for each picture: a window inside another is told nothing about that. */
static void lookAround(void) {
    HWND front = GetForegroundWindow(), top = GetAncestor(window, GA_ROOT);
    if (front) { // none for a moment while they change
        bool was = active;
        active = front == top;
        if (was && !active) { fastKey = false; memset(keysDown, 0, sizeof(keysDown)); pauseGame(true); }
    }
    if (!inside) return;
    if (active && GetFocus() != window) SetFocus(window);
    RECT room;
    if (GetClientRect(inside, &room) && !IsIconic(top) && (room.right != width || room.bottom != height)) SetWindowPos(window, NULL, 0, 0, room.right, room.bottom, SWP_NOZORDER | SWP_NOACTIVATE);
}

static bool openWindow(HINSTANCE instance) {
    WNDCLASSA kind = { .lpfnWndProc = heard, .hInstance = instance, .hIcon = LoadIconA(instance, MAKEINTRESOURCEA(32512)), .lpszClassName = "Dojo", .hbrBackground = GetStockObject(BLACK_BRUSH) };
    RegisterClassA(&kind);
    RECT room;
    SystemParametersInfoA(SPI_GETWORKAREA, 0, &room, 0);
    // The largest whole multiple of the game's 640x480 that fits, at least one
    int scale = 1;
    while ((scale + 1) * 640 <= (room.right - room.left) * 9 / 10 && (scale + 1) * 480 <= (room.bottom - room.top) * 9 / 10) scale++;
    RECT size = { 0, 0, 640 * scale, 480 * scale };
    AdjustWindowRect(&size, WS_OVERLAPPEDWINDOW, FALSE);
    int w = size.right - size.left, h = size.bottom - size.top;
    inside = (HWND) (intptr_t) job.window;
    if (inside) {
        RECT all;
        if (!GetClientRect(inside, &all)) return false;
        window = CreateWindowA("Dojo", "Battle Dojo", WS_CHILD, 0, 0, max(1, all.right), max(1, all.bottom), inside, NULL, instance, NULL);
    } else window = CreateWindowA("Dojo", "Battle Dojo", WS_OVERLAPPEDWINDOW, (room.left + room.right - w) / 2, (room.top + room.bottom - h) / 2, w, h, NULL, NULL, instance, NULL);
    if (!window) return false;
    const char* backend = getenv("DOJO_GL"); // for the test: 1 = through OpenGL instead of Direct3D
    EGLDisplay (*with)(EGLenum, void*, const EGLint*) = (void*) eglGetProcAddress("eglGetPlatformDisplayEXT");
    display = backend && with ? with(0x3202 /* EGL_PLATFORM_ANGLE_ANGLE */, GetDC(window), (EGLint[]) { 0x3203 /* its type */, 0x320D /* OpenGL */, EGL_NONE }) : eglGetDisplay(GetDC(window));
    EGLint n;
    EGLConfig config;
    if (!eglInitialize(display, NULL, NULL) || !eglChooseConfig(display, (EGLint[]) { EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE }, &config, 1, &n) || n < 1) return false;
    surface = eglCreateWindowSurface(display, config, window, NULL);
    context = eglCreateContext(display, config, EGL_NO_CONTEXT, (EGLint[]) { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE });
    if (!surface || !context || !eglMakeCurrent(display, surface, surface, context)) return false;
    eglSwapInterval(display, 1);
    fprintf(stderr, "%s, %s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
    ShowWindow(window, SW_SHOW);
    if (inside) SetFocus(window); else SetForegroundWindow(window);
    return true;
}

// ===[ The picture: the engine draws into a framebuffer of ours, which is copied to the window ]===

typedef struct { GLuint framebuffer, texture; int w, h; } Picture;

/** Keeps the engine's bindings as they were. */
static void fill(Picture* p, int w, int h, const void* pixels) {
    GLint texture, framebuffer, unpack;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &framebuffer);
    glGetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING, &unpack);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, 0);
    if (!p->framebuffer) { glGenFramebuffers(1, &p->framebuffer); glGenTextures(1, &p->texture); }
    glBindTexture(GL_TEXTURE_2D, p->texture);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, p->framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, p->texture, 0);
    if (!pixels) {
        GLboolean scissor = glIsEnabled(GL_SCISSOR_TEST);
        glDisable(GL_SCISSOR_TEST);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        if (scissor) glEnable(GL_SCISSOR_TEST);
    }
    glBindTexture(GL_TEXTURE_2D, (GLuint) texture);
    glBindFramebuffer(GL_FRAMEBUFFER, (GLuint) framebuffer);
    glBindBuffer(GL_PIXEL_UNPACK_BUFFER, (GLuint) unpack);
    p->w = w;
    p->h = h;
}

static void rectangle(HDC dc, int x, int y, int w, int h, COLORREF colour) {
    RECT all = { x, y, x + w, y + h };
    HBRUSH brush = CreateSolidBrush(colour);
    FillRect(dc, &all, brush);
    DeleteObject(brush);
}

static void frame(HDC dc, int x, int y, int w, int h, int line, COLORREF colour) {
    rectangle(dc, x, y, w, h, colour);
    rectangle(dc, x + line, y + line, w - 2 * line, h - 2 * line, 0);
}

static void lettering(HDC dc, const char* text, RECT place, UINT how, int size, COLORREF colour) {
    HFONT font = CreateFontA(-size, 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS, NONANTIALIASED_QUALITY, FF_DONTCARE, job.fontName[0] ? job.fontName : "Pixel Type");
    HGDIOBJ old = SelectObject(dc, font);
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, colour);
    DrawTextA(dc, text, -1, &place, how | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX | DT_NOCLIP);
    SelectObject(dc, old);
    DeleteObject(font);
}
/** In the middle of a place. */
static void words(HDC dc, const char* text, int x, int y, int w, int h, int size, COLORREF colour) { lettering(dc, text, (RECT) { x, y, x + w, y + h }, DT_CENTER, size, colour); }
static void wordsAt(HDC dc, const char* text, int x, int y, int h, int size, COLORREF colour) { lettering(dc, text, (RECT) { x, y, x + 1, y + h }, DT_LEFT, size, colour); }

/** Draws with `paint` on a picture that begins as `under`, or black. */
static void drawInto(Picture* into, int w, int h, const uint32_t* under, void (*paint)(HDC, int, int, int, const void*), int unit, const void* what) {
    HDC dc = CreateCompatibleDC(NULL);
    BITMAPINFO info = { { sizeof(BITMAPINFOHEADER), w, h, 1, 32, BI_RGB } }; // from the bottom up, as GL has it
    uint32_t* pixels;
    HBITMAP bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, (void**) &pixels, NULL, 0);
    if (bitmap) {
        HGDIOBJ old = SelectObject(dc, bitmap);
        for (int i = 0; under && i < w * h; i++) { // a quarter as bright; red and blue are the other way round here
            uint32_t p = under[i];
            pixels[i] = (p & 0xFF) / 4 << 16 | (p >> 8 & 0xFF) / 4 << 8 | (p >> 16 & 0xFF) / 4;
        }
        paint(dc, w, h, unit, what);
        GdiFlush();
        for (int i = 0; i < w * h; i++) { uint32_t p = pixels[i]; pixels[i] = 0xFF000000 | (p & 0xFF) << 16 | (p & 0xFF00) | (p >> 16 & 0xFF); }
        fill(into, w, h, pixels);
        SelectObject(dc, old);
        DeleteObject(bitmap);
    }
    DeleteDC(dc);
}

// As the games draw their own menus: a black box in a white frame, plain words, and the soul beside the choice
#define YELLOW RGB(255, 255, 0)

static void paintPause(HDC dc, int w, int h, int unit, const void* what) {
    static const char* const lines[CHOICES] = { "Continue", "Try again", "Leave" };
    static const char* const heart[] = { "..####....####..", ".######..######.", "################", "################", "################", "################", "################", "################",
        "################", ".##############.", ".##############.", "..############..", "...##########...", ".....######.....", "......####......", ".......##......." };
    int marked = *(const int*) what, step = 44 * unit, wide = 300 * unit, high = 78 * unit + CHOICES * step, x = (w - wide) / 2, y = (h - high) / 2 - 20 * unit;
    frame(dc, x, y, wide, high, 5 * unit, RGB(255, 255, 255));
    words(dc, "PAUSED", x, y + 16 * unit, wide, 36 * unit, 32 * unit, RGB(255, 255, 255));
    for (int i = 0; i < CHOICES; i++) {
        int top = y + 60 * unit + i * step;
        wordsAt(dc, lines[i], x + 98 * unit, top, step, 32 * unit, i == marked ? YELLOW : RGB(255, 255, 255));
        if (i == marked) for (int row = 0; row < 16; row++) for (int column = 0; column < 16; column++)
            if (heart[row][column] == '#') rectangle(dc, x + (62 + column) * unit, top + step / 2 + (row - 8) * unit, unit, unit, RGB(255, 0, 0));
    }
}

static void drawPause(Picture* into, const Picture* game, int marked, int unit) {
    uint32_t* under = malloc((size_t) game->w * (size_t) game->h * 4);
    GLint read, pack;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &pack);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, game->framebuffer);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, game->w, game->h, GL_RGBA, GL_UNSIGNED_BYTE, under);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) read);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, (GLuint) pack);
    drawInto(into, game->w, game->h, under, paintPause, unit, &marked);
    free(under);
}

/** Two lines after a fight of a rush. */
static void paintNote(HDC dc, int w, int h, int unit, const void* what) {
    const char* const* lines = what;
    frame(dc, 0, 0, w, h, 5 * unit, RGB(255, 255, 255));
    words(dc, lines[0], 0, 10 * unit, w, 24 * unit, 16 * unit, RGB(170, 170, 170));
    words(dc, lines[1], 0, 30 * unit, w, 36 * unit, 32 * unit, YELLOW);
}

static void copy(const Picture* from, int x, int y) { // from the bottom left of the window
    glBindFramebuffer(GL_READ_FRAMEBUFFER, from->framebuffer);
    glBlitFramebuffer(0, 0, from->w, from->h, x, y, x + from->w, y + from->h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
}

static void present(const Picture* game, const Picture* menu, const Picture* note) {
    GLint read, draw;
    GLboolean mask[4], scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLfloat clear[4];
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &draw);
    glGetBooleanv(GL_COLOR_WRITEMASK, mask);
    glGetFloatv(GL_COLOR_CLEAR_VALUE, clear);
    glDisable(GL_SCISSOR_TEST);
    glColorMask(1, 1, 1, 1);
    glClearColor(0, 0, 0, 1);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    if (game->framebuffer) copy(game, (width - game->w) / 2, (height - game->h) / 2);
    if (menu) copy(menu, (width - menu->w) / 2, (height - menu->h) / 2);
    if (note) copy(note, (width - note->w) / 2, height - note->h - 12);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) read);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, (GLuint) draw);
    glColorMask(mask[0], mask[1], mask[2], mask[3]);
    glClearColor(clear[0], clear[1], clear[2], clear[3]);
    if (scissor) glEnable(GL_SCISSOR_TEST);
}

// ===[ A controller ]===

static DWORD (WINAPI* padState)(DWORD, XINPUT_STATE*);
static bool fastPad;

static void readPad(void) {
    static WORD last;
    static DWORD asleep;
    if (!padState || GetTickCount() < asleep) return;
    WORD now = 0;
    int stick = 0;
    bool any = false;
    for (DWORD i = 0; i < 4; i++) {
        XINPUT_STATE state;
        if (padState(i, &state) != ERROR_SUCCESS) continue;
        any = true;
        now |= state.Gamepad.wButtons;
        stick |= (state.Gamepad.sThumbRX < -14000) | (state.Gamepad.sThumbRY > 14000) << 1 | (state.Gamepad.sThumbRX > 14000) << 2 | (state.Gamepad.sThumbRY < -14000) << 3;
        if (state.Gamepad.sThumbLX < -14000) now |= XINPUT_GAMEPAD_DPAD_LEFT;
        if (state.Gamepad.sThumbLX > 14000) now |= XINPUT_GAMEPAD_DPAD_RIGHT;
        if (state.Gamepad.sThumbLY < -14000) now |= XINPUT_GAMEPAD_DPAD_DOWN;
        if (state.Gamepad.sThumbLY > 14000) now |= XINPUT_GAMEPAD_DPAD_UP;
    }
    if (!active) stick = 0;
    if (!any) asleep = GetTickCount() + 2000; // asking for one that is not there takes long
    if (!active) now = 0;
    static const struct { WORD button; int key; } map[] = { { XINPUT_GAMEPAD_DPAD_UP, VK_UP }, { XINPUT_GAMEPAD_DPAD_DOWN, VK_DOWN }, { XINPUT_GAMEPAD_DPAD_LEFT, VK_LEFT }, { XINPUT_GAMEPAD_DPAD_RIGHT, VK_RIGHT },
        { XINPUT_GAMEPAD_A, 'Z' }, { XINPUT_GAMEPAD_B, 'X' }, { XINPUT_GAMEPAD_Y, 'C' }, { XINPUT_GAMEPAD_X, 'X' }, { XINPUT_GAMEPAD_START, VK_ESCAPE } };
    WORD changed = now ^ last;
    last = now;
    static bool red[4]; // the right stick: Mad Mew Mew's red half
    for (int i = 0; i < 4; i++) if (red[i] != (stick >> i & 1)) press("JILK"[i], red[i] = stick >> i & 1);
    for (size_t i = 0; i < sizeof(map) / sizeof(*map); i++) if (changed & map[i].button) press(map[i].key, now & map[i].button);
    fastPad = now & XINPUT_GAMEPAD_RIGHT_SHOULDER;
}

// ===[ The loop: Game.java ]===

static double seconds, splits[BS_DOJO_MAX];
static int hits, splitCount;

static int won(void) { return job.deltarune ? bs_dr_dojo_won() : bs_dojo_won(); }
static double now(void) { LARGE_INTEGER count, rate; QueryPerformanceCounter(&count); QueryPerformanceFrequency(&rate); return (double) count.QuadPart / (double) rate.QuadPart; }

static void clearFolder(const char* folder) { // only files: the game makes no folders in it
    char path[2048];
    WIN32_FIND_DATAA found;
    snprintf(path, sizeof(path), "%s/*", folder);
    HANDLE search = FindFirstFileA(path, &found);
    if (search == INVALID_HANDLE_VALUE) return;
    do {
        if (found.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
        snprintf(path, sizeof(path), "%s/%s", folder, found.cFileName);
        DeleteFileA(path);
    } while (FindNextFileA(search, &found));
    FindClose(search);
}

static bool start(GLuint framebuffer) {
    seconds = 0;
    hits = splitCount = 0;
    if (!job.fan) clearFolder(job.scratch);
    bs_set_extras((BSExtras) { 0 });
    bs_set_calm(job.calm);
    bs_set_soul_colour(job.soul);
    bs_set_practice(job.practice);
    bs_set_dojo_rules(job.noItems ? BS_RULE_NO_ITEMS : 0);
    bs_set_awards(NULL);
    if (job.mods[0]) bs_set_pack_folder(job.mods);
    bs_set_mewmew_skin(job.mewSkin);
    bs_set_mapped_loading(job.deltarune);
    bs_set_texture_budget(job.deltarune ? 1000000000 : 0);
    if (!(job.fan ? bs_start(job.data, job.scratch, framebuffer) : job.battles[0] == -1 ? bs_mewmew_start(job.data, job.scratch, framebuffer, job.level) : job.deltarune ? bs_dr_dojo_start(job.data, job.scratch, framebuffer, job.battles, job.count, job.heal) : bs_dojo_start(job.data, job.scratch, framebuffer, job.battles, job.count, job.level, job.heal))) return false;
    bs_set_master_volume(1); // these only reach a sound device that is there
    bs_set_music_volume(job.music);
    bs_set_effects_volume(job.effects);
    return true;
}

static void writeResult(const char* path, bool ended, const char* error) {
    char temporary[2048];
    snprintf(temporary, sizeof(temporary), "%s.new", path);
    FILE* out = fopen(temporary, "wb");
    if (!out) return;
    fprintf(out, "{\"ended\":%s,\"won\":%d,\"of\":%d,\"seconds\":%.2f,\"hits\":%d,\"splits\":[", ended ? "true" : "false", won(), job.count, seconds, hits);
    for (int i = 0; i < splitCount; i++) fprintf(out, "%s%.2f", i ? "," : "", splits[i]);
    fputs("],\"error\":\"", out);
    for (const char* c = error; *c; c++) { if (*c == '"' || *c == '\\') fputc('\\', out); if ((unsigned char) *c >= 32) fputc(*c, out); }
    fputs("\"}", out);
    if (fclose(out) == 0) MoveFileExA(temporary, path, MOVEFILE_REPLACE_EXISTING);
}

static int run(HINSTANCE instance, const char* result, bool test) {
    SetProcessDPIAware();
    if (job.font[0]) AddFontResourceExA(job.font, FR_PRIVATE, NULL);
    if (!openWindow(instance)) { writeResult(result, false, "This PC's graphics could not be started. A newer driver may help."); return 1; }
    HMODULE pads = LoadLibraryA("xinput1_4.dll");
    if (!pads) pads = LoadLibraryA("xinput9_1_0.dll");
    if (pads) padState = (void*) GetProcAddress(pads, "XInputGetState");
    timeBeginPeriod(1);

    Picture game = { 0 }, menu = { 0 }, note = { 0 };
    int menuShown = -1, frames = 0, sound = 1;
    double last = 0, owed = 0, noteUntil = 0;
    const char* error = "";
    bool ended = false;
    while (!closing && !ended) {
        MSG message;
        while (PeekMessageA(&message, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&message); DispatchMessageA(&message); }
        if (closing) break;
        lookAround();
        if (width < 1 || height < 1) { Sleep(50); last = 0; continue; } // minimised
        int unit = max(1, min(width / 640, height / 480)), h = min(height, width * 3 / 4), w = h * 4 / 3;
        if (game.w != w || game.h != h) { // the old picture stays under the pause menu until the game goes on
            if (!paused || !game.framebuffer) fill(&game, w, h, NULL);
        }
        if (again) { again = false; if (bs_is_running()) bs_stop(); sound = 1; noteUntil = 0; fill(&game, w, h, NULL); }
        if (!bs_is_running()) {
            present(&game, NULL, NULL);
            eglSwapBuffers(display, surface);
            if (!start(game.framebuffer)) { error = bs_last_error()[0] ? bs_last_error() : "The fight could not be started."; break; }
            last = 0;
        }
        readPad();
        if (!paused) {
            menuShown = -1;
            double step = 1.0 / max(1, bs_target_hz()), slack = 0.002, time = now(), speed = (fastKey || fastPad ? 3 : 1) * (job.slow ? 0.5 : 1) * (job.fast ? 1.5 : 1);
            if ((fastKey || fastPad ? 3 : 1) != sound) bs_set_sound_speed(sound = fastKey || fastPad ? 3 : 1);
            int most = max(2, (int) ceil(2 * speed));
            owed = last == 0 || test ? step : owed + max(0, time - last) * speed;
            last = time;
            for (int steps = 0; owed >= step - slack && steps < most && !ended; steps++) {
                owed -= step;
                bs_begin_frame();
                giveKeys();
                if (test && frames % 9 == 0) bs_key('Z', true);
                if (test && frames % 9 == 3) bs_key('Z', false);
                BSFrameResult done = bs_step_and_draw(game.w, game.h, (float) step);
                if (bs_take_events() & BS_EVENT_HURT) hits++;
                if (!bs_dojo_waiting()) seconds += step;
                if (job.count > 1 && won() > splitCount && splitCount < BS_DOJO_MAX) {
                    splits[splitCount++] = seconds;
                    if (job.splits && splitCount < job.count) {
                        char heading[64], times[64];
                        int length = snprintf(times, sizeof(times), "%d:%04.1f", (int) seconds / 60, fmod(seconds, 60));
                        if (job.bestCount >= splitCount) snprintf(times + length, sizeof(times) - (size_t) length, " (%+.1f)", seconds - job.best[splitCount - 1]);
                        snprintf(heading, sizeof(heading), "%d won", splitCount);
                        drawInto(&note, 260 * unit, 74 * unit, NULL, paintNote, unit, (const char*[]) { heading, times });
                        noteUntil = time + 3;
                    }
                }
                ended = done == BS_FRAME_EXIT || (job.hits > 0 && hits >= job.hits);
                frames++;
            }
            if (owed >= step - slack) owed = 0; // too far behind: never spiral
        } else {
            last = 0;
            if (menuShown != chosen || menu.w != game.w || menu.h != game.h) drawPause(&menu, &game, menuShown = chosen, unit);
        }
        if (test) {
            if (frames % 150 == 0) { char path[2048]; snprintf(path, sizeof(path), "%s/%05d.png", result, frames); bs_take_photo(path); }
            if (frames == 700) { paused = true; drawPause(&menu, &game, 1, unit); }
        }
        present(&game, paused ? &menu : NULL, now() < noteUntil ? &note : NULL);
        if (test && frames == 700) { // the window itself, with the menu over it
            uint8_t* pixels = malloc((size_t) width * (size_t) height * 4);
            char path[2048];
            snprintf(path, sizeof(path), "%s/window.rgba", result);
            FILE* out = fopen(path, "wb");
            GLint read;
            glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
            glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
            glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
            glBindFramebuffer(GL_READ_FRAMEBUFFER, (GLuint) read);
            if (out) { fprintf(out, "%d %d\n", width, height); fwrite(pixels, 4, (size_t) width * (size_t) height, out); fclose(out); }
            free(pixels);
            paused = false;
            frames++;
        }
        if (test && glGetError()) fprintf(stderr, "GL error by frame %d\n", frames);
        if (test && frames > (getenv("DOJO_FRAMES") ? atoi(getenv("DOJO_FRAMES")) : 3000)) break;
        eglSwapBuffers(display, surface);
        if (paused || !active) Sleep(15);
        else if (!test) Sleep(1); // where a driver ignores the swap interval
    }
    if (ended && job.count > 1 && won() > splitCount && splitCount < BS_DOJO_MAX) splits[splitCount++] = seconds;
    if (ended && bs_last_error()[0]) error = bs_last_error();
    if (test) { char path[2048]; snprintf(path, sizeof(path), "%s/result.json", result); writeResult(path, ended, error); }
    else writeResult(result, ended, error);
    if (bs_is_running()) bs_stop();
    if (!job.fan) clearFolder(job.scratch);
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglTerminate(display);
    return error[0] ? 1 : 0;
}

int art(int count, char** words); // ../art.c

__declspec(dllexport) int engine(int count, char** words) {
    if (count == 2 && !strcmp(words[0], "mewmew")) return bs_probe_mewmew(words[1]) ? 0 : 1;
    if (count == 4 && (!strcmp(words[0], "icons") || !strcmp(words[0], "sounds"))) return art(count + 1, words - 1); // it does not look at the first
    if (count < 3 || strcmp(words[0], "dojo")) return 2;
    if (count == 3 && !strcmp(words[1], "list")) return list(words[2]);
    bool test = count == 4 && !strcmp(words[1], "test");
    if (count != 4 || (!test && strcmp(words[1], "run"))) return 2;
    if (!readJob(words[2])) { writeResult(words[3], false, "The launcher did not say what to fight."); return 1; }
    return run(GetModuleHandleA(NULL), words[3], test);
}
