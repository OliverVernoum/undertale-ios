#ifdef BS_EXTRAS
#include "extras_borders.h"
#include "extras.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "gl/gl_renderer.h"
#include "runner.h"
#include "utils.h"

// Everything is drawn in code on a 480x270 canvas: one canvas pixel is one pixel of the game's own art (4 of 1920x1080).
// The game covers x 80...399, y 15...254. On a phone mostly the two side strips show, so each design lives there.
#define W BORDER_PICTURE_W
#define H BORDER_PICTURE_H
#define SIDE 80
#define EDGE 15

// ===[ Canvas ]===

static uint8_t* gCanvas;
static uint32_t gSeed;
static bool gRight; // draw into the right strip, mirrored: x 0 is always the outer edge and 79 touches the game

static uint32_t rnd(uint32_t n) {
    gSeed = gSeed * 1664525u + 1013904223u;
    return (gSeed >> 12) % n;
}

static uint8_t* at(int32_t x, int32_t y) {
    if (x >= W / 2) return nullptr; // the other half is not ours
    if (gRight) x = W - 1 - x;
    return 0 > x || x >= W || 0 > y || y >= H ? nullptr : gCanvas + (y * W + x) * 4;
}

static void px(int32_t x, int32_t y, uint32_t rgb) {
    uint8_t* p = at(x, y);
    if (p == nullptr) return;
    p[0] = (uint8_t) (rgb >> 16);
    p[1] = (uint8_t) (rgb >> 8);
    p[2] = (uint8_t) rgb;
    p[3] = 255;
}

static uint32_t mix(uint32_t a, uint32_t b, float t) {
    t = t < 0 ? 0 : (t > 1 ? 1 : t);
    uint32_t out = 0;
    for (int32_t shift = 0; shift < 24; shift += 8) {
        float ca = (float) (a >> shift & 255), cb = (float) (b >> shift & 255);
        out |= (uint32_t) (ca + (cb - ca) * t + 0.5f) << shift;
    }
    return out;
}

static void blend(int32_t x, int32_t y, uint32_t rgb, float t) {
    const uint8_t* p = at(x, y);
    if (p != nullptr && t > 0) px(x, y, mix((uint32_t) p[0] << 16 | (uint32_t) p[1] << 8 | p[2], rgb, t));
}

// Ordered dither: true for a share t of the pixels
static bool dither(int32_t x, int32_t y, float t) {
    static const uint8_t bayer[4][4] = { { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 } };
    return t * 16 > bayer[y & 3][x & 3] + 0.5f;
}

static void rect(int32_t x, int32_t y, int32_t w, int32_t h, uint32_t rgb) {
    for (int32_t j = 0; j < h; j++) for (int32_t i = 0; i < w; i++) px(x + i, y + j, rgb);
}

static void disc(float cx, float cy, float r, uint32_t rgb) {
    for (int32_t y = (int32_t) (cy - r); y <= cy + r; y++) {
        for (int32_t x = (int32_t) (cx - r); x <= cx + r; x++) {
            if ((x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r) px(x, y, rgb);
        }
    }
}

static void ring(float cx, float cy, float r, float thick, uint32_t rgb) {
    for (int32_t y = (int32_t) (cy - r); y <= cy + r; y++) {
        for (int32_t x = (int32_t) (cx - r); x <= cx + r; x++) {
            float d = sqrtf((x - cx) * (x - cx) + (y - cy) * (y - cy));
            if (d <= r && d > r - thick) px(x, y, rgb);
        }
    }
}

// Soft light in three flat steps, so that it stays pixel art
static void glow(float cx, float cy, float r, uint32_t rgb, float strength) {
    for (int32_t y = (int32_t) (cy - r); y <= cy + r; y++) {
        for (int32_t x = (int32_t) (cx - r); x <= cx + r; x++) {
            float d = sqrtf((x - cx) * (x - cx) + (y - cy) * (y - cy)) / r;
            if (d < 1) blend(x, y, rgb, strength * ceilf((1 - d) * 3) / 3);
        }
    }
}

static void line(float x0, float y0, float x1, float y1, uint32_t rgb) {
    int32_t steps = (int32_t) fmaxf(fabsf(x1 - x0), fabsf(y1 - y0)) + 1;
    for (int32_t i = 0; i <= steps; i++) px((int32_t) lroundf(x0 + (x1 - x0) * i / steps), (int32_t) lroundf(y0 + (y1 - y0) * i / steps), rgb);
}

// Vertical gradient through n colours, dithered between them. Whole width of the current half.
static void sky(const uint32_t* colors, int32_t n) {
    for (int32_t y = 0; y < H; y++) {
        float f = (float) y * (n - 1) / H;
        int32_t i = (int32_t) f;
        for (int32_t x = 0; x < W / 2; x++) px(x, y, colors[dither(x, y, f - i) ? i + 1 : i]);
    }
}

// A leaf: a small lens from (x, y) in direction a
static void leaf(float x, float y, float a, float length, float width, uint32_t rgb, uint32_t vein) {
    for (float t = 0; t <= length; t += 0.5f) {
        float half = width * sinf(3.14159f * t / length);
        for (float s = -half; s <= half; s += 0.5f) px((int32_t) lroundf(x + cosf(a) * t - sinf(a) * s), (int32_t) lroundf(y + sinf(a) * t + cosf(a) * s), rgb);
    }
    line(x, y, x + cosf(a) * length * 0.8f, y + sinf(a) * length * 0.8f, vein);
}

// Closes the picture off towards the game: a dark gap and one thin line
static void innerFrame(uint32_t color) {
    for (int32_t i = 1; i <= 4; i++) {
        uint32_t c = i == 3 ? color : 0x000000;
        rect(SIDE - i, EDGE - i, 1, H - 2 * (EDGE - i), c);
        rect(SIDE - i, EDGE - i, W / 2 - SIDE + i, 1, c);
        rect(SIDE - i, H - 1 - (EDGE - i), W / 2 - SIDE + i, 1, c);
    }
}

// ===[ Designs, each drawn once per half ]===

static void simple(void) {
    static const uint32_t line1 = 0xB8B8C0, line2 = 0x50505C;
    rect(0, 0, W / 2, H, 0x08080C);
    innerFrame(line1);
    rect(8, 5, W / 2 - 8, 1, line2); // outer frame, cut corners
    rect(8, H - 6, W / 2 - 8, 1, line2);
    rect(5, 8, 1, H - 16, line2);
    line(5, 8, 8, 5, line2);
    line(5, H - 9, 8, H - 6, line2);
    rect(38, 24, 1, 84, line2); // a rule down the strip with a diamond in the middle
    rect(38, H - 108, 1, 84, line2);
    for (int32_t r = 0; r <= 14; r += 7) {
        uint32_t c = r == 7 ? line2 : line1;
        for (int32_t i = 0; i <= r; i++) {
            px(38 - i, 135 - r + i, c);
            px(38 + i, 135 - r + i, c);
            px(38 - i, 135 + r - i, c);
            px(38 + i, 135 + r - i, c);
        }
    }
    disc(38, 24, 2, line1);
    disc(38, H - 25, 2, line1);
}

static void ivy(float x, float y, int32_t length) {
    static const uint32_t greens[] = { 0x1E4A2C, 0x2C6638, 0x3E8246 };
    float drift = 0;
    for (int32_t i = 0; i < length; i++) {
        drift += ((float) rnd(21) - 10) / 60;
        drift *= 0.93f;
        x += drift;
        px((int32_t) x, (int32_t) y + i, 0x16351F);
        if (i % 5 != 2) continue;
        float side = i / 5 % 2 ? 1 : -1;
        uint32_t c = greens[rnd(3)];
        leaf(x + side, y + i, side > 0 ? 0.5f : 2.64f, 4 + rnd(3), 1.8f, c, mix(c, 0x9CCB7A, 0.3f));
    }
}

static void ruins(void) {
    static const uint32_t bricks[] = { 0x3B2348, 0x442A53, 0x4C305C, 0x36203F };
    rect(0, 0, W / 2, H, 0x1C1024);
    for (int32_t row = 0; row * 9 < H; row++) {
        for (int32_t x = -(row % 2) * 10; x < W / 2; x += 20) {
            uint32_t c = bricks[rnd(4)];
            if (rnd(17) == 0) continue; // a missing one
            rect(x + 1, row * 9 + 1, 18, 7, c);
            rect(x + 1, row * 9 + 1, 18, 1, mix(c, 0xA070B8, 0.28f));
            rect(x + 1, row * 9 + 7, 18, 1, mix(c, 0x000000, 0.3f));
            if (rnd(6) == 0) { // cracked
                int32_t cx = x + 5 + (int32_t) rnd(8);
                line(cx, row * 9 + 1, cx + 2, row * 9 + 4, 0x1C1024);
                line(cx + 2, row * 9 + 4, cx + 1, row * 9 + 7, 0x1C1024);
            }
        }
    }
    for (int32_t y = 0; y < H; y++) { // darker towards the outside and the floor
        for (int32_t x = 0; x < SIDE; x++) if (dither(x, y, 0.55f - x / 55.0f) || dither(x, y, (y - 215) / 90.0f)) blend(x, y, 0x0C0612, 0.55f);
    }
    for (int32_t i = 0; i < 6; i++) ivy(6 + i * 12 + rnd(5), -2, 45 + rnd(60) + (i % 3 == 0 ? 80 : 0));
    for (int32_t x = SIDE + 6; x < W / 2; x += 14 + rnd(12)) ivy(x, -3, 12 + rnd(5));
    innerFrame(0x7A5490);
}

static void pine(int32_t cx, int32_t base, int32_t height, uint32_t dark, uint32_t light, uint32_t snow) {
    int32_t tiers = height / 14 + 1;
    rect(cx - 1, base - 4, 3, 6, 0x1C1620);
    for (int32_t t = 0; t < tiers; t++) { // bottom tier first
        int32_t bottom = base - 4 - t * (height - 6) / tiers, h = (height - 6) / tiers + 7;
        float width = height * 0.30f * (1 - t * 0.8f / tiers);
        for (int32_t y = 0; y < h; y++) {
            int32_t half = (int32_t) (width * (h - y) / h + (y % 3 == 0));
            for (int32_t x = -half; x <= half; x++) px(cx + x, bottom - y, x > half / 3 ? light : dark);
            if (y < 2) for (int32_t x = -half; x <= half; x++) if ((x + cx) % 5 != 0 && y < 1 + (x % 3 == 0)) px(cx + x, bottom - y, snow);
        }
    }
    px(cx, base - height - 1, snow);
}

static void tundra(void) {
    static const uint32_t night[] = { 0x070B1C, 0x0C1430, 0x142244, 0x1E3358 };
    static const uint32_t bulbs[] = { 0xE05A5A, 0xE8C050, 0x58B8E0, 0x70C870 };
    sky(night, 4);
    for (int32_t i = 0; i < 60; i++) px(rnd(W / 2), rnd(150), rnd(3) ? 0x3C5080 : 0x8CA0C8);
    for (int32_t i = 0; i < 7; i++) pine(i * 13 - 2 + rnd(5), 205 + rnd(10), 60 + rnd(35), 0x101C38, 0x142444, 0x24365C);
    pine(18, 246, 112, 0x0E2A30, 0x16383C, 0x8FA6C4);
    pine(58, 252, 82, 0x0C262C, 0x143438, 0x9CB2CE);
    for (int32_t x = 0; x < W / 2; x++) { // snow on the ground
        int32_t top = 240 + (int32_t) (4 * sinf(x / 13.0f) + 2 * sinf(x / 5.0f));
        for (int32_t y = top; y < H; y++) px(x, y, y == top ? 0xA8BCD8 : (dither(x, y, (y - top) / 26.0f) ? 0x4A608C : 0x6C84AC));
    }
    for (int32_t rope = 0; rope < 2; rope++) { // strings of lights
        for (int32_t x = 0; x < W / 2; x++) {
            float phase = (float) ((x + rope * 20) % 40) / 40;
            int32_t y = 20 + rope * 30 + (int32_t) (14 * 4 * phase * (1 - phase));
            if (x >= SIDE) y = 3 + (int32_t) (5 * 4 * phase * (1 - phase));
            px(x, y, 0x06080F);
            if (x % 10 != 5) continue;
            uint32_t c = bulbs[(x / 10 + rope) % 4];
            glow(x, y + 2, 7, c, 0.32f);
            rect(x, y + 1, 2, 3, c);
            px(x, y + 1, mix(c, 0xFFFFFF, 0.6f));
        }
    }
    for (int32_t i = 0; i < 70; i++) px(rnd(W / 2), rnd(H), 0xB4C4DC);
    innerFrame(0x7C94BC);
}

static void waterPlant(int32_t x, int32_t base, int32_t height, float size) {
    float lean = ((float) rnd(9) - 4) / 60;
    for (int32_t i = 0; i < height; i++) px(x + (int32_t) (lean * i * i / 12), base - i, 0x1A5470);
    leaf(x, base - height * 0.35f, -0.7f, 7, 1.6f, 0x1A5470, 0x2A7890);
    leaf(x, base - height * 0.2f, -2.4f, 7, 1.6f, 0x174A66, 0x2A7890);
    float fx = x + lean * height * height / 12, fy = base - height;
    glow(fx, fy, size * 4, 0x40C8F0, 0.30f);
    for (int32_t i = 0; i < 5; i++) leaf(fx, fy, -1.571f + (i - 2) * 0.62f, size * 1.7f, size * 0.42f, i % 2 ? 0x3CA0D8 : 0x58C4F0, 0xA8ECFC);
    disc(fx, fy, size * 0.35f, 0xD8FAFF);
}

static void water(void) {
    static const uint32_t deep[] = { 0x04061A, 0x060C2C, 0x081644, 0x0A2458, 0x0C3468 };
    sky(deep, 5);
    for (int32_t i = 0; i < 46; i++) { // crystals in the ceiling, like stars
        int32_t x = rnd(W / 2), y = 4 + rnd(130);
        uint32_t c = rnd(3) ? 0x3C68A8 : 0x90C8F0;
        px(x, y, c);
        if (rnd(4)) continue;
        px(x - 1, y, 0x34589C); px(x + 1, y, 0x34589C); px(x, y - 1, 0x34589C); px(x, y + 1, 0x34589C);
        px(x, y, 0xD0F0FF);
    }
    for (int32_t i = 0; i < 9; i++) { // stalactites
        int32_t x = i * 10 - 2 + rnd(6), length = 12 + rnd(26);
        for (int32_t y = 0; y < length; y++) for (int32_t k = -(length - y) / 7; k <= (length - y) / 7; k++) px(x + k, y, k > 0 ? 0x10204C : 0x0A1438);
    }
    for (int32_t y = 226; y < H; y++) { // still water with broken reflections
        for (int32_t x = 0; x < W / 2; x++) {
            px(x, y, dither(x, y, (y - 226) / 60.0f) ? 0x072048 : 0x0B3060);
            if (y % 4 == 2 && (x * 7 + y * 13) % 23 < 5) px(x, y, 0x2C78A8);
        }
    }
    rect(0, 226, W / 2, 1, 0x2C78A8);
    for (int32_t i = 0; i < 16; i++) { // reeds
        int32_t x = rnd(76), height = 26 + rnd(54);
        for (int32_t k = 0; k < height; k++) px(x + k * k / 900, 234 - k, 0x0C2C48);
        if (i % 3 == 0) rect(x + height * height / 900 - 1, 226 - height, 3, 9, 0x1C3048);
    }
    waterPlant(20, 240, 74, 7);
    waterPlant(56, 246, 48, 6);
    waterPlant(38, 250, 28, 5);
    waterPlant(66, 238, 96, 5);
    innerFrame(0x3C8CC0);
}

static void gear(float cx, float cy, float r, int32_t teeth, uint32_t dark, uint32_t mid, uint32_t light) {
    for (int32_t y = (int32_t) (cy - r - 4); y <= cy + r + 4; y++) {
        for (int32_t x = (int32_t) (cx - r - 4); x <= cx + r + 4; x++) {
            float dx = x - cx, dy = y - cy, d = sqrtf(dx * dx + dy * dy);
            float reach = r + (sinf(atan2f(dy, dx) * teeth) > 0 ? 3.5f : 0);
            if (d > reach || d < r * 0.22f) continue;
            bool spoke = d < r * 0.72f && d > r * 0.36f && fabsf(sinf(atan2f(dy, dx) * 2.5f)) > 0.42f;
            if (spoke) continue;
            px(x, y, d > reach - 1.2f && dx + dy < 0 ? light : (dx + dy > r * 0.5f ? dark : mid));
        }
    }
}

static void drawPipe(int32_t x, int32_t y, int32_t w, int32_t h) {
    static const uint32_t shade[] = { 0x2A1818, 0x5A3430, 0x8A5444, 0x6C4038, 0x482A28, 0x301C1C };
    bool vertical = h > w;
    int32_t thick = vertical ? w : h, length = vertical ? h : w;
    for (int32_t i = 0; i < length; i++) {
        int32_t bulge = i % 46 >= 40; // flanges
        for (int32_t k = -bulge; k < thick + bulge; k++) {
            int32_t s = k < 0 ? 0 : (k >= thick ? 5 : k * 6 / thick);
            uint32_t c = bulge ? mix(shade[s], 0xB07858, i % 46 == 40 ? 0.5f : 0.2f) : shade[s];
            px(vertical ? x + k : x + i, vertical ? y + i : y + k, c);
        }
    }
}

static void fire(void) {
    static const uint32_t heat[] = { 0x120808, 0x1C0C0C, 0x2C100E, 0x481810, 0x7A2810 };
    sky(heat, 5);
    for (int32_t y = 0; y < 230; y += 26) { // rock plates
        for (int32_t x = -(y / 26 % 2) * 14; x < W / 2; x += 34) {
            rect(x, y, 34, 1, 0x0C0606);
            rect(x, y, 1, 26, 0x0C0606);
            px(x + 3, y + 3, 0x4C2822);
            px(x + 31, y + 23, 0x4C2822);
        }
    }
    gear(16, 74, 24, 12, 0x30201E, 0x4A302A, 0x7E5644);
    gear(48, 108, 15, 9, 0x2A1C1C, 0x402A26, 0x6E4A3C);
    drawPipe(57, -6, 12, 176);
    drawPipe(-4, 158, 62, 10);
    drawPipe(8, 164, 9, 80);
    disc(63, 170, 9, 0x482A28); // valve
    ring(63, 170, 9, 2, 0x8A5444);
    disc(63, 170, 3, 0xD87838);
    for (int32_t x = 0; x < W / 2; x++) { // magma
        int32_t top = 238 + (int32_t) (3 * sinf(x / 9.0f) + 2 * sinf(x / 3.7f + 1));
        for (int32_t y = top - 26; y < top; y++) if (dither(x, y, (y - top + 26) / 40.0f)) blend(x, y, 0xE05818, 0.35f);
        for (int32_t y = top; y < H; y++) {
            float t = (float) (y - top) / (H - top);
            px(x, y, y == top ? 0xF8B848 : (dither(x, y, t * 1.3f) ? 0x98300C : 0xD8601C));
        }
        if ((x * 5) % 31 < 9) rect(x, top + 7 + x % 3, 1, 3, 0x541808);
    }
    for (int32_t i = 0; i < 26; i++) { // embers
        int32_t x = rnd(SIDE), y = 120 + rnd(115);
        px(x, y, rnd(2) ? 0xF89838 : 0xC05020);
    }
    innerFrame(0xB05C30);
}

static void screen(int32_t x, int32_t y, int32_t w, int32_t h, int32_t kind) {
    glow(x + w / 2.0f, y + h / 2.0f, w * 0.95f, 0x2C7850, 0.28f);
    rect(x - 3, y - 3, w + 6, h + 7, 0x20282E);
    rect(x - 3, y - 3, w + 6, 1, 0x48565E);
    rect(x - 1, y - 1, w + 2, h + 2, 0x0A0E10);
    for (int32_t j = 0; j < h; j++) rect(x, y + j, w, 1, j % 2 ? 0x0C2A1C : 0x103624);
    if (kind == 0) { // a pulse
        for (int32_t i = 1; i < w - 1; i++) {
            int32_t beat = i % 17, v = beat == 7 ? -7 : (beat == 8 ? 5 : (beat == 6 ? -2 : 0));
            line(x + i - 1, y + h / 2, x + i, y + h / 2 + v, 0x4CB878);
        }
    } else { // lines of text
        for (int32_t j = 3; j < h - 2; j += 4) for (int32_t i = 3; i < 5 + (int32_t) rnd(w - 8); i++) if (rnd(5)) px(x + i, y + j, 0x3C9460);
    }
    px(x + w, y + h + 2, 0x58D088);
}

static void vent(int32_t x, int32_t y, int32_t w, int32_t h) {
    rect(x, y, w, h, 0x141A1E);
    rect(x, y, w, 1, 0x4A585E);
    rect(x, y + h - 1, w, 1, 0x0A0D10);
    for (int32_t j = 4; j < h - 3; j += 4) {
        rect(x + 3, y + j, w - 6, 2, 0x2C383E);
        rect(x + 3, y + j, w - 6, 1, 0x3E4C53);
    }
}

static void truelab(void) {
    rect(0, 0, W / 2, H, 0x0E1316);
    for (int32_t y = 0; y < H; y += 16) {
        for (int32_t x = 0; x < W / 2; x += 16) {
            uint32_t c = mix(0x1E282C, 0x2A383C, rnd(5) / 4.0f);
            if (rnd(30) == 0) continue; // fallen off
            rect(x + 1, y + 1, 15, 15, c);
            rect(x + 1, y + 1, 15, 1, mix(c, 0x90B0B0, 0.18f));
            rect(x + 1, y + 1, 1, 15, mix(c, 0x90B0B0, 0.10f));
            if (rnd(9) == 0) {
                line(x + 3, y + 1, x + 7, y + 8, 0x0E1316);
                line(x + 7, y + 8, x + 5, y + 15, 0x0E1316);
            }
        }
    }
    for (int32_t i = 0; i < 5; i++) { // stains running down
        int32_t x = rnd(SIDE), y = rnd(120), length = 30 + rnd(60);
        for (int32_t k = 0; k < length; k++) for (int32_t j = 0; j < 3; j++) if (dither(x + j, y + k, 0.7f - (float) k / length)) blend(x + j, y + k, 0x0A1412, 0.6f);
    }
    for (int32_t i = 0; i < 3; i++) { // cables
        for (int32_t y = 0; y < H; y++) {
            int32_t x = 6 + i * 4 + (int32_t) (3 * sinf(y / 24.0f + i * 0.4f));
            px(x, y, 0x080B0D);
            px(x + 1, y, i == 1 ? 0x2C4C44 : 0x2A3238);
        }
    }
    vent(26, 20, 42, 26);
    screen(28, 72, 38, 28, 0);
    screen(34, 122, 28, 22, 1);
    vent(24, 166, 46, 18);
    screen(28, 206, 38, 24, 1);
    for (int32_t y = 0; y < H; y++) for (int32_t x = 0; x < SIDE; x++) if (dither(x, y, 0.45f - x / 50.0f)) blend(x, y, 0x040608, 0.6f);
    innerFrame(0x4C7870);
}

static void flower(int32_t x, int32_t y, float r) {
    line(x, y, x + (int32_t) rnd(3) - 1, y + r * 3, 0x3C5C30);
    for (int32_t i = 0; i < 6; i++) disc(x + cosf(i * 1.047f + 0.4f) * r * 0.75f, y + sinf(i * 1.047f + 0.4f) * r * 0.75f, r * 0.5f, i < 3 ? 0xB08428 : 0xD4A838);
    disc(x, y, r * 0.42f, 0x7C5418);
}

static void castle(void) {
    rect(0, 0, W / 2, H, 0x16171C);
    for (int32_t row = 0; row * 15 < H; row++) {
        for (int32_t x = -(row % 2) * 13; x < W / 2; x += 26) {
            uint32_t c = mix(0x2C2E36, 0x3A3D47, rnd(5) / 4.0f);
            rect(x + 1, row * 15 + 1, 25, 14, c);
            rect(x + 1, row * 15 + 1, 25, 1, mix(c, 0xA8ACB8, 0.22f));
            rect(x + 1, row * 15 + 14, 25, 1, mix(c, 0x000000, 0.3f));
        }
    }
    for (int32_t y = 36; y < 236; y++) { // one tall pointed window
        for (int32_t x = 12; x < 68; x++) {
            float dx = fabsf(x - 39.5f), half = 27.5f;
            if (y < 84) { // the point: two circles of twice the half width
                float dy = (float) (84 - y), reach = 4 * half * half - dy * dy;
                half = reach > 0 ? sqrtf(reach) - half : -1;
            }
            if (dx > half) continue;
            if (dx > half - 3) px(x, y, x < 40 ? 0x646874 : 0x4A4D58);
            else if (dx > half - 5) px(x, y, 0x1C1D24);
            else {
                static const uint32_t dusk[] = { 0x23222E, 0x33303A, 0x4C4238, 0x6C5834 };
                float f = (y - 36) / 200.0f * 3;
                int32_t i = f >= 3 ? 2 : (int32_t) f;
                px(x, y, dusk[dither(x, y, f - i) ? i + 1 : i]);
                if (dx < 1 || (y > 84 && (y - 84) % 38 < 2)) px(x, y, 0x24252E); // bars
            }
        }
    }
    rect(6, 236, 68, 5, 0x5A5E6A);
    rect(6, 236, 68, 1, 0x82868F);
    rect(6, 241, 68, 2, 0x1A1B21);
    for (int32_t x = 0; x < W / 2; x++) { // grass
        int32_t top = 256 - (int32_t) rnd(6);
        for (int32_t y = top; y < H; y++) px(x, y, y < top + 2 ? 0x3C5C30 : 0x20341F);
    }
    for (int32_t i = 0; i < 10; i++) flower(5 + i * 8, 250 - (i % 2) * 7 - rnd(4), 3.4f);
    for (int32_t x = SIDE + 4; x < W / 2; x += 11) flower(x, 262 + rnd(3), 2.6f);
    innerFrame(0xA88838);
}

static void sepiaBranch(float x, float y, float angle, float length, int32_t depth) {
    static const uint32_t ink = 0x4E3A24;
    float curl = angle > -1.571f ? -0.018f : 0.018f;
    for (float i = 0; i < length; i++) {
        px((int32_t) lroundf(x), (int32_t) lroundf(y), ink);
        if (depth == 0) px((int32_t) lroundf(x) + 1, (int32_t) lroundf(y), ink);
        x += cosf(angle);
        y += sinf(angle);
        if (depth > 0) angle += curl;
        else angle += 0.012f * cosf(i / 16);
        if ((int32_t) i % 11 == 6) {
            float side = (int32_t) i / 11 % 2 ? 1 : -1;
            leaf(x, y, angle + side * 0.9f, 9 - depth * 2, 2.4f, 0x80663F, ink);
        }
        if (depth == 0 && (int32_t) i % 44 == 30) sepiaBranch(x, y, angle + ((int32_t) i / 44 % 2 ? 0.8f : -0.8f), 30, 1);
    }
    if (depth == 0) return;
    for (int32_t i = 0; i < 6; i++) leaf(x, y, i * 1.047f, 6, 1.9f, 0xA88A58, 0x5E472B);
    disc(x, y, 1.6f, ink);
}

static void sepia(void) {
    rect(0, 0, W / 2, H, 0x6A5434);
    for (int32_t y = 0; y < H; y++) {
        for (int32_t x = 0; x < W / 2; x++) {
            if (rnd(9) == 0) px(x, y, 0x644F31); // grain
            int32_t edge = x < y ? x : y;
            if (H - 1 - y < edge) edge = H - 1 - y;
            if (dither(x, y, 0.8f - edge / 11.0f)) px(x, y, 0x4A3922);
        }
    }
    sepiaBranch(38, 262, -1.571f, 246, 0);
    rect(6, 6, W / 2 - 6, 1, 0x4E3A24); // printed frame
    rect(6, H - 7, W / 2 - 6, 1, 0x4E3A24);
    rect(6, 6, 1, H - 12, 0x4E3A24);
    innerFrame(0x9C8050);
}

static void glam(void) {
    // overlapping scales, every other row in the other colour
    for (int32_t y = 0; y < H; y++) for (int32_t x = 0; x < W / 2; x++) px(x, y, 0x180C22);
    for (int32_t row = -1; row < H / 10 + 3; row++) {
        bool teal = row & 1;
        for (int32_t i = -1; i < 14; i++) {
            float cx = i * 20 + (teal ? 10 : 0), cy = row * 10 + 6;
            disc(cx, cy, 10, teal ? 0x102A34 : 0x34142E);
            ring(cx, cy, 10, 1.2f, teal ? 0x2C8088 : 0xA03C74);
            ring(cx, cy, 6.5f, 1, teal ? 0x1C5058 : 0x68284E);
            disc(cx, cy, 2.4f, teal ? 0x2C8088 : 0xA03C74);
        }
    }
    for (int32_t y = 0; y < H; y++) for (int32_t x = 0; x < SIDE; x++) if (dither(x, y, 0.5f - x / 45.0f)) blend(x, y, 0x0C0614, 0.6f);
    for (int32_t i = 0; i < 9; i++) { // sparkles
        int32_t x = 8 + rnd(62), y = 14 + i * 28 + rnd(12), r = 2 + rnd(4);
        uint32_t c = i % 2 ? 0xF0B8D8 : 0xA8ECE8;
        glow(x, y, r * 2.2f, c, 0.25f);
        for (int32_t k = -r; k <= r; k++) {
            px(x + k, y, mix(c, 0x604878, fabsf((float) k) / (r + 1)));
            px(x, y + k, mix(c, 0x604878, fabsf((float) k) / (r + 1)));
        }
        px(x, y, 0xFFFFFF);
    }
    innerFrame(0xD868A4);
}

// ===[ Pictures for the game's backgrounds ]===

static const struct { const char* background; void (*draw)(void); } styles[] = {
    { "bg_border_line_1080", simple }, { "bg_border_sepia_1080", sepia }, { "bg_border_ruins_1080", ruins },
    { "bg_border_tundra_1080", tundra }, { "bg_border_water1_1080", water }, { "bg_border_fire_1080", fire },
    { "bg_border_castle_1080", castle }, { "bg_border_truelab_1080", truelab }, { "bg_border_rad_1080", glam },
};
#define STYLES ((int32_t) (sizeof(styles) / sizeof(*styles)))

static struct { int32_t background; int32_t tpag; bool wanted; } gPictures[STYLES]; // background -1: no such border, or it has its own picture

void ExtrasBorders_paint(int32_t style, uint8_t* rgba) {
    gCanvas = rgba;
    for (int32_t half = 0; half < 2; half++) {
        gRight = half == 1;
        gSeed = 77u + (uint32_t) style * 1000u + (uint32_t) half * 7u; // the halves mirror each other but are not identical
        styles[style].draw();
    }
}

void ExtrasBorders_start(Runner* runner) {
    repeat(STYLES, i) {
        gPictures[i].background = gPictures[i].tpag = -1;
        gPictures[i].wanted = false;
        repeat(runner->dataWin->bgnd.count, b) {
            const Background* background = &runner->dataWin->bgnd.backgrounds[b];
            if (0 > background->tpagIndex && strcmp(background->name, styles[i].background) == 0) gPictures[i].background = (int32_t) b;
        }
    }
}

void ExtrasBorders_stop(void) { // the textures went with the renderer
    repeat(STYLES, i) gPictures[i].background = gPictures[i].tpag = -1;
}

bool ExtrasBorders_has(Runner* runner, int32_t backgroundIndex) {
    if (0 > backgroundIndex || (uint32_t) backgroundIndex >= runner->dataWin->bgnd.count) return false;
    if (runner->dataWin->bgnd.backgrounds[backgroundIndex].tpagIndex >= 0) return true;
    repeat(STYLES, i) if (gPictures[i].background == backgroundIndex) return true;
    return false;
}

// THE place where a border background without a picture gets one, called for every background whose size the game asks for.
// Order: data.win's own picture, then a border pack (goes at the top of this function, and in ExtrasBorders_has), then ours.
void ExtrasBorders_want(Runner* runner, int32_t backgroundIndex) {
    if (!gExtrasOn) return; // called for every game, and gPictures is only set up for Undertale
    repeat(STYLES, i) {
        if (0 > backgroundIndex || gPictures[i].background != backgroundIndex) continue;
        gPictures[i].wanted = true;
        Background* background = &runner->dataWin->bgnd.backgrounds[backgroundIndex];
        if (background->tpagIndex >= 0) return;
        uint8_t* rgba = safeCalloc(W * H, 4);
        ExtrasBorders_paint((int32_t) i, rgba);
        gPictures[i].tpag = background->tpagIndex = GLRenderer_createPicture((GLRenderer*) runner->renderer, rgba, W, H, 4);
        free(rgba);
        return;
    }
}

void ExtrasBorders_endFrame(Runner* runner) {
    repeat(STYLES, i) {
        if (gPictures[i].tpag >= 0 && !gPictures[i].wanted) {
            GLRenderer_deletePicture((GLRenderer*) runner->renderer, gPictures[i].tpag);
            runner->dataWin->bgnd.backgrounds[gPictures[i].background].tpagIndex = gPictures[i].tpag = -1;
        }
        gPictures[i].wanted = false;
    }
}
#endif
