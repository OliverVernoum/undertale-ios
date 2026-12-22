#include "extras.h"
#include "extras_pack.h"

#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "image/image_decoder.h"
#include "log.h"
#include "stb_ds.h"
#include "utils.h"

// ===[ Bounds-checked reader. DataWin_parse exits on bad files, and the mod is whatever the user picked. ]===

#define MAX_PAGES 1024
#define MAX_PAGE_SIDE 4096
#define MAX_SPRITES 65536
#define MAX_NAME 128

typedef struct { uint32_t offset, size; int32_t w, h; } Page; // size 0 = unusable
typedef struct {
    const uint8_t* data;
    size_t size;
    uint32_t sprt, txtr;
    uint32_t pageCount;
    Page* pages;
} Wad;
typedef struct { const char* name; int32_t w, h; uint32_t frames, list; } SpriteInfo;
typedef struct { int32_t srcX, srcY, w, h, x, y, page; } Frame;

static bool inside(const Wad* wad, uint64_t offset, uint64_t length) { return offset + length <= wad->size; }
static uint32_t u16(const Wad* wad, uint64_t offset) {
    return inside(wad, offset, 2) ? (uint32_t) (wad->data[offset] | wad->data[offset + 1] << 8) : 0;
}
static uint32_t u32(const Wad* wad, uint64_t offset) {
    return inside(wad, offset, 4) ? u16(wad, offset) | u16(wad, offset + 2) << 16 : 0;
}
static uint32_t be32(const uint8_t* p) { return (uint32_t) p[0] << 24 | (uint32_t) p[1] << 16 | (uint32_t) p[2] << 8 | p[3]; }

// Number of entries of the pointer list at offset, 0 if it does not fit in the file
static uint32_t listCount(const Wad* wad, uint32_t offset) {
    uint32_t count = u32(wad, offset);
    return offset != 0 && inside(wad, (uint64_t) offset + 4, (uint64_t) count * 4) ? count : 0;
}
static uint32_t listItem(const Wad* wad, uint32_t offset, uint32_t i) { return u32(wad, (uint64_t) offset + 4 + (uint64_t) i * 4); }

static Page readPage(const Wad* wad, uint32_t offset) {
    static const uint8_t magic[8] = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' };
    if (!inside(wad, offset, 33) || memcmp(wad->data + offset, magic, 8) != 0 || memcmp(wad->data + offset + 12, "IHDR", 4) != 0) return (Page) { 0 };
    uint32_t w = be32(wad->data + offset + 16), h = be32(wad->data + offset + 20);
    if (w < 1 || h < 1 || w > MAX_PAGE_SIDE || h > MAX_PAGE_SIDE) return (Page) { 0 };
    for (uint64_t at = (uint64_t) offset + 8; inside(wad, at, 12);) {
        const uint8_t* chunk = wad->data + at;
        at += 12 + (uint64_t) be32(chunk);
        if (memcmp(chunk + 4, "IEND", 4) == 0) return inside(wad, at, 0) ? (Page) { offset, (uint32_t) (at - offset), (int32_t) w, (int32_t) h } : (Page) { 0 };
    }
    return (Page) { 0 };
}

static void closeWad(Wad* wad) {
    if (wad->data != nullptr) munmap((void*) wad->data, wad->size);
    free(wad->pages);
    *wad = (Wad) { 0 };
}

static bool openWad(Wad* wad, const char* path, struct stat* st) {
    *wad = (Wad) { 0 };
    int file = path != nullptr ? open(path, O_RDONLY | O_NONBLOCK) : -1;
    if (0 > file) return false;
    if (fstat(file, st) == 0 && S_ISREG(st->st_mode) && st->st_size >= 64 && st->st_size < INT32_MAX) {
        void* data = mmap(nullptr, (size_t) st->st_size, PROT_READ, MAP_PRIVATE, file, 0);
        if (data != MAP_FAILED) { wad->data = data; wad->size = (size_t) st->st_size; }
    }
    close(file);
    if (wad->data == nullptr) return false;

    uint32_t gen8 = 0;
    if (memcmp(wad->data, "FORM", 4) == 0) {
        for (uint64_t at = 8; inside(wad, at, 8);) {
            const uint8_t* id = wad->data + at;
            uint64_t length = u32(wad, at + 4);
            if (!inside(wad, at + 8, length)) break;
            if (memcmp(id, "GEN8", 4) == 0) gen8 = (uint32_t) at + 8;
            if (memcmp(id, "SPRT", 4) == 0) wad->sprt = (uint32_t) at + 8;
            if (memcmp(id, "TXTR", 4) == 0) wad->txtr = (uint32_t) at + 8;
            at += 8 + length;
        }
    }
    uint32_t version = gen8 != 0 && inside(wad, gen8, 2) ? wad->data[gen8 + 1] : 0;
    // 14 to 16 (GameMaker Studio 1) share these layouts, and every Undertale is one of them
    if (version >= 14 && 16 >= version) wad->pageCount = listCount(wad, wad->txtr);
    if (wad->pageCount == 0 || wad->pageCount > MAX_PAGES || listCount(wad, wad->sprt) == 0 || listCount(wad, wad->sprt) > MAX_SPRITES) { closeWad(wad); return false; }
    wad->pages = safeCalloc(wad->pageCount, sizeof(Page));
    repeat(wad->pageCount, i) {
        uint32_t entry = listItem(wad, wad->txtr, i);
        repeat(2, k) if (wad->pages[i].size == 0) wad->pages[i] = readPage(wad, u32(wad, (uint64_t) entry + 4 + k * 4)); // one more field from 16 on
    }
    return true;
}

static bool readSprite(const Wad* wad, uint32_t offset, SpriteInfo* out) {
    if (offset == 0 || !inside(wad, offset, 60)) return false;
    uint32_t name = u32(wad, offset);
    if (name == 0 || !inside(wad, name, MAX_NAME) || memchr(wad->data + name, 0, MAX_NAME) == nullptr) return false;
    // A special sprite (Spine, vector) has -1 here, which listCount turns into 0
    *out = (SpriteInfo) { (const char*) wad->data + name, (int32_t) u32(wad, (uint64_t) offset + 4), (int32_t) u32(wad, (uint64_t) offset + 8), listCount(wad, offset + 56), offset + 56 };
    return out->frames > 0 && out->w > 0 && out->h > 0 && MAX_PAGE_SIDE >= out->w && MAX_PAGE_SIDE >= out->h;
}

static bool readFrame(const Wad* wad, const SpriteInfo* sprite, uint32_t index, Frame* out) {
    uint64_t at = listItem(wad, sprite->list, index);
    if (at == 0 || !inside(wad, at, 22)) return false;
    int32_t v[11];
    repeat(11, i) v[i] = (int32_t) u16(wad, at + i * 2);
    *out = (Frame) { v[0], v[1], v[2], v[3], v[4], v[5], v[10] };
    if (v[2] != v[6] || v[3] != v[7] || v[8] != sprite->w || v[9] != sprite->h) return false; // stored scaled, see frameHidden
    if (out->page >= (int32_t) wad->pageCount) return false;
    const Page* page = &wad->pages[out->page];
    return page->size != 0 && page->w >= v[0] + v[2] && page->h >= v[1] + v[3] && sprite->w >= v[4] + v[2] && sprite->h >= v[5] + v[3];
}

// Undertale 1.08 shrinks the first picture of a dozen monsters to one pixel, because their moving parts are drawn on top of it.
// Older versions still have it in full: such a frame must stay as the game has it.
static bool frameHidden(const Wad* game, const SpriteInfo* sprite, uint32_t index) {
    Frame frame;
    return !readFrame(game, sprite, index, &frame);
}

// ===[ Which sprites to take ]===

typedef struct {
    int32_t index; // in the game's data.win
    SpriteInfo game, mod;
    bool take;
    int64_t opaque, changed, gameColour, modColour, coded; // pixels; sums over the changed pixels
} Pair;
typedef struct { Frame game, mod; int32_t pair; } Job;

// Things that hurt, where colour is a rule of the game: blue = do not move, orange = move, green = heals or blocks.
// Every sprite of an object that damages the player in Undertale 1.08, without the monsters' own bodies.
static const char ATTACKS[] =
    " amalgam_tooth amalgam_toothd asgore_swipe_spear asriel_gunbolt asriel_swordextend_shatter asriel_swordsmear barkbullet"
    " blackbox_pl blackboxbl bluespear bluesword bombd bombexplosion bonebottom bonetop bulletgenmd bulletmd bulletsm butterfly_bullet2 butterflybllt"
    " butterflybullet carrotbullet carrotbullet_gr carrotbullet_snake carrotbullet_snake_gr carrotshot circlebullet_noc circlebulletb circlebulletlarge_ex"
    " circlebulletmd1 circlebulletmed2 circlebulletmed_ex circlebulletsm circlebulletsm_ex clawbullet coolbus croissantr crosszap dirbullet discoball_invert_pl"
    " discoball_pl dogmissle dogspear donutbullet doodlebullet dummybullet dummybullet_red dummyknife dummymissle_sh dummymissle_shot dummyshot firebullet"
    " firebullet_center_generous firebullet_noc flybullet followspear_2 freakbullet frogbullet_go frogbullet_stop gasterblaster glitterbul glydeshot handbullet"
    " hatbullet hg_debris_small hotlandmissle iciclebullet incendiarybomb incendiaryflame kissbullet knighthammer lavaflame lavaside megaflybullet melonbullet"
    " melontooth metthand_pl metthand_r mettlegbullet_l mettlegbullet_r mettlightning_pl moonmeteor musbul_1 muscbul1 muscbul1_r muscbul2 muscbul2_r"
    " orangefire parasolmett plusbomb plusbomb_coreblast plusbomb_horblast plusbomb_verblast rainbowbolt regstar risespearbullet roachbullet roachdance ropebul"
    " rotclawbullet s_bonebul_bottom s_bonebul_top s_boneloop s_boneloop_out s_bonestab_h_tall s_bonestab_v_wide s_bonewall s_bonewall_wide sideplanebullet skymoon"
    " skyorb sleepdog smallfrogbullet smheartbullet smheartbulletb soapbul sorrytail_vert sorrytail_vsolid sorrytrashball spiderbullet1 spinbullet_outline2 stardrop"
    " streambullet sunbullet sunmoon superbone teardrop temfoot temhand tinypombark tinypomjump tinypomsad tinypomsadbark tinypomwag tinypomwalk tobydogscoot"
    " ultimabullet upbox uspearbul vegbullet vegbullet_snake vertplane vertplanegreen vulkincloudbul vulkinlightning wakedog waterbul whiteax2 whitespear"
    " whitespearbullet wizard_orb2 wizard_orb3 wormbul xbullet yellowtrigger_off_pl yellowtrigger_pl ";

static bool isAttack(const char* name) {
    char key[64];
    if (strncmp(name, "spr_", 4) != 0 || (size_t) snprintf(key, sizeof(key), " %s ", name + 4) >= sizeof(key)) return false;
    return strstr(ATTACKS, key) != nullptr;
}

static int32_t colourfulness(const int32_t* c) {
    int32_t high = c[0] > c[1] ? c[0] : c[1], low = c[0] < c[1] ? c[0] : c[1];
    return (c[2] > high ? c[2] : high) - (c[2] < low ? c[2] : low);
}

static bool isCodedColour(const int32_t* c) {
    int32_t range = colourfulness(c);
    if (64 > range) return false;
    float r = (float) c[0], g = (float) c[1], b = (float) c[2], hue;
    if (c[0] >= c[1] && c[0] >= c[2]) hue = 60 * (g - b) / (float) range;
    else if (c[1] >= c[2]) hue = 120 + 60 * (b - r) / (float) range;
    else hue = 240 + 60 * (r - g) / (float) range;
    return (hue >= 12 && 50 >= hue) || (hue >= 80 && 160 >= hue) || (hue >= 170 && 250 >= hue);
}

static const uint8_t* pixelAt(const uint8_t* page, int32_t pageWidth, const Frame* f, int32_t x, int32_t y) {
    static const uint8_t nothing[4] = { 0 };
    x -= f->x; y -= f->y;
    if (0 > x || 0 > y || x >= f->w || y >= f->h) return nothing;
    return page + ((size_t) (f->srcY + y) * (size_t) pageWidth + (size_t) (f->srcX + x)) * 4;
}

static void comparePixels(Pair* pair, const Job* job, const uint8_t* gamePage, int32_t gameWidth, const uint8_t* modPage, int32_t modWidth) {
    for (int32_t y = 0; y < pair->game.h; y++) for (int32_t x = 0; x < pair->game.w; x++) {
        const uint8_t* p = pixelAt(gamePage, gameWidth, &job->game, x, y);
        const uint8_t* q = pixelAt(modPage, modWidth, &job->mod, x, y);
        if (p[3] == 0 && q[3] == 0) continue;
        int32_t a[3], b[3], high = 0, difference = 0;
        repeat(3, i) {
            a[i] = p[i] * p[3] / 255; // as seen on black: colour under zero alpha is invisible and must not count
            b[i] = q[i] * q[3] / 255;
            if (a[i] > high) high = a[i];
            if (b[i] > high) high = b[i];
            if (abs(a[i] - b[i]) > difference) difference = abs(a[i] - b[i]);
        }
        if (high > 16) pair->opaque++;
        if (16 >= difference) continue;
        pair->changed++;
        pair->gameColour += colourfulness(a);
        pair->modColour += colourfulness(b);
        pair->coded += isCodedColour(b);
    }
}

static bool judge(const Pair* p) {
    if (p->changed == 0 || p->gameColour > p->changed * 10) return false; // the original has its own colours there: another version, or a coded attack
    // Repainted: a tenth of the picture or more. Greys count too (Asgore's armour, Muffet's hair), or half a monster would stay white.
    // Version changes of line art are a few loose pixels, and those only count when they are vividly coloured (a red mouth).
    bool repainted = p->changed * 10 >= p->opaque;
    bool detail = p->changed >= 8 && p->modColour - p->gameColour >= p->changed * 80;
    if (!repainted && !detail) return false;
    if (p->coded * 10 >= p->changed && isAttack(p->game.name)) {
        logInfo("Colour mod: %s keeps its original colour, it is an attack\n", p->game.name);
        return false;
    }
    return true;
}

// Decoded pages, least recently used first out. One order of the jobs and this much memory decode few pages twice.
#define PAGE_CACHE_BYTES (128u << 20)
typedef struct { const Wad* wad; int32_t page; uint8_t* pixels; size_t bytes; } Decoded;

static const uint8_t* decodePage(Decoded** cache, const Wad* wad, int32_t page) {
    repeat(arrlen(*cache), i) {
        Decoded hit = (*cache)[i];
        if (hit.wad != wad || hit.page != page) continue;
        arrdel(*cache, i);
        arrput(*cache, hit);
        return hit.pixels;
    }
    const Page* source = &wad->pages[page];
    size_t bytes = (size_t) source->w * (size_t) source->h * 4, total = bytes;
    repeat(arrlen(*cache), i) total += (*cache)[i].bytes;
    while (total > PAGE_CACHE_BYTES && arrlen(*cache) > 1) { // the last one is the other page of this job
        total -= (*cache)[0].bytes;
        free((*cache)[0].pixels);
        arrdel(*cache, 0);
    }
    int w = 0, h = 0;
    uint8_t* pixels = ImageDecoder_decodeToRgba(wad->data + source->offset, source->size, false, &w, &h);
    if (pixels != nullptr && (w != source->w || h != source->h)) { free(pixels); pixels = nullptr; }
    arrput(*cache, ((Decoded) { wad, page, pixels, pixels != nullptr ? bytes : 0 }));
    return pixels;
}

static int compareJobs(const void* a, const void* b) {
    const Job* x = a; const Job* y = b;
    return x->mod.page != y->mod.page ? x->mod.page - y->mod.page : x->game.page - y->game.page;
}

static void judgeAll(const Wad* game, const Wad* mod, Pair* pairs) {
    Job* jobs = nullptr;
    repeat(arrlen(pairs), i) {
        pairs[i].take = true;
        repeat(pairs[i].game.frames, f) {
            Job job = { .pair = (int32_t) i };
            if (!readFrame(game, &pairs[i].game, f, &job.game)) continue;
            pairs[i].take = readFrame(mod, &pairs[i].mod, f, &job.mod);
            if (!pairs[i].take) break;
            arrput(jobs, job);
        }
    }
    if (arrlen(jobs) > 0) qsort(jobs, (size_t) arrlen(jobs), sizeof(Job), compareJobs);
    Decoded* cache = nullptr;
    repeat(arrlen(jobs), i) {
        Pair* pair = &pairs[jobs[i].pair];
        if (!pair->take) continue;
        const uint8_t* modPage = decodePage(&cache, mod, jobs[i].mod.page);
        const uint8_t* gamePage = decodePage(&cache, game, jobs[i].game.page);
        if (modPage == nullptr || gamePage == nullptr) { pair->take = false; continue; }
        comparePixels(pair, &jobs[i], gamePage, game->pages[jobs[i].game.page].w, modPage, mod->pages[jobs[i].mod.page].w);
    }
    repeat(arrlen(cache), i) free(cache[i].pixels);
    arrfree(cache);
    arrfree(jobs);
    repeat(arrlen(pairs), i) pairs[i].take = pairs[i].take && judge(&pairs[i]);
}

// Sprites with the same name, size and number of frames in both files
static Pair* pairSprites(const Wad* game, const Wad* mod) {
    struct { char* key; uint32_t value; }* byName = nullptr;
    uint32_t count = listCount(mod, mod->sprt);
    repeat(count, i) {
        SpriteInfo sprite;
        uint32_t offset = listItem(mod, mod->sprt, i);
        if (readSprite(mod, offset, &sprite)) shput(byName, (char*) sprite.name, offset);
    }
    Pair* pairs = nullptr;
    count = listCount(game, game->sprt);
    repeat(count, i) {
        Pair pair = { .index = (int32_t) i };
        if (!readSprite(game, listItem(game, game->sprt, i), &pair.game)) continue;
        ptrdiff_t slot = shgeti(byName, (char*) pair.game.name);
        if (0 > slot || !readSprite(mod, byName[slot].value, &pair.mod)) continue;
        if (pair.game.w == pair.mod.w && pair.game.h == pair.mod.h && pair.game.frames == pair.mod.frames) arrput(pairs, pair);
    }
    shfree(byName);
    return pairs;
}

// The verdicts are kept in a text file beside the mod: a line that names both files and the rules, then one 0 or 1 per pair.
#define RULES_VERSION 2

static bool loadVerdicts(const char* path, const char* key, Pair* pairs) {
    FILE* file = fopen(path, "rb");
    if (file == nullptr) return false;
    size_t keyLength = strlen(key), length = keyLength + (size_t) arrlen(pairs);
    char* text = safeMalloc(length + 1);
    bool good = fread(text, 1, length + 1, file) == length && memcmp(text, key, keyLength) == 0;
    fclose(file);
    repeat(good ? arrlen(pairs) : 0, i) if (text[keyLength + i] != '0' && text[keyLength + i] != '1') good = false;
    repeat(good ? arrlen(pairs) : 0, i) pairs[i].take = text[keyLength + i] == '1';
    free(text);
    return good;
}

static void saveVerdicts(const char* path, const char* key, const Pair* pairs) {
    char temporary[1100];
    if ((size_t) snprintf(temporary, sizeof(temporary), "%s.tmp", path) >= sizeof(temporary)) return;
    FILE* file = fopen(temporary, "wb");
    if (file == nullptr) return; // a read-only folder only costs time
    bool good = fputs(key, file) >= 0;
    repeat(arrlen(pairs), i) good = good && fputc(pairs[i].take ? '1' : '0', file) != EOF;
    good = fclose(file) == 0 && good;
    if (!good || rename(temporary, path) != 0) unlink(temporary);
}

// Opens both files and returns the pairs with `take` set, null when there is nothing to use. The names point into the files.
static Pair* choose(const char* dataWinPath, const char* modPath, Wad* game, Wad* mod) {
    struct stat gameStat, modStat;
    *game = (Wad) { 0 };
    if (!openWad(mod, modPath, &modStat)) return nullptr;
    if (!openWad(game, dataWinPath, &gameStat)) { closeWad(mod); return nullptr; }
    Pair* pairs = pairSprites(game, mod);
    char path[1024], key[160];
    snprintf(key, sizeof(key), "colours %d %lld %lld %lld %lld\n", RULES_VERSION, (long long) gameStat.st_size, (long long) gameStat.st_mtime, (long long) modStat.st_size, (long long) modStat.st_mtime);
    bool named = sizeof(path) > (size_t) snprintf(path, sizeof(path), "%s.list", modPath);
    if (arrlen(pairs) > 0 && (!named || !loadVerdicts(path, key, pairs))) {
        judgeAll(game, mod, pairs);
        if (named) saveVerdicts(path, key, pairs);
    }
    return pairs;
}

int32_t bs_probe_colour_mod(const char* modPath, const char* dataWinPath) {
    Wad game, mod;
    int32_t count = 0;
    Pair* pairs = choose(dataWinPath, modPath, &game, &mod);
    repeat(arrlen(pairs), i) count += pairs[i].take;
    arrfree(pairs);
    closeWad(&game);
    closeWad(&mod);
    return count;
}

// ===[ Drawing. Every draw call finds its picture through Sprite.tpagIndices, so exchanging that list is the whole swap. ]===

typedef struct { int32_t sprite; int32_t* original; int32_t* coloured; } Swap;
static Swap* gSwaps = nullptr;
static bool* gCovered = nullptr;      // by sprite
static int32_t* gTpagSprite = nullptr; // by texture page item, from gFirstTpag on
static uint32_t gFirstTpag = 0;
static uint32_t gSpriteCount = 0;
static bool gShown = false;
static DataWin* gDataWin = nullptr;
static Wad gMod;                      // stays mapped: the renderer decodes a page when it first draws from it

static void show(bool coloured) {
    repeat(arrlen(gSwaps), i) gDataWin->sprt.sprites[gSwaps[i].sprite].tpagIndices = coloured ? gSwaps[i].coloured : gSwaps[i].original;
    gShown = coloured;
}

void ExtrasPack_start(DataWin* dataWin, const char* dataWinPath) {
    const char* slash = strrchr(dataWinPath, '/');
    char modPath[1024];
    int folder = slash != nullptr ? (int) (slash - dataWinPath) + 1 : 0;
    if ((size_t) snprintf(modPath, sizeof(modPath), "%.*scolour_mod.win", folder, dataWinPath) >= sizeof(modPath)) return;

    Wad game;
    Pair* pairs = choose(dataWinPath, modPath, &game, &gMod);
    gDataWin = dataWin;
    gFirstTpag = dataWin->tpag.count;
    gSpriteCount = dataWin->sprt.count;
    gCovered = safeCalloc(gSpriteCount, sizeof(bool));
    int32_t* pageIds = safeMalloc((gMod.pageCount + 1) * sizeof(int32_t)); // the mod's page -> the renderer's
    repeat(gMod.pageCount, i) pageIds[i] = -1;
    TexturePageItem* items = nullptr;
    Texture* textures = nullptr;

    repeat(arrlen(pairs), i) {
        const Pair* pair = &pairs[i];
        if (!pair->take || pair->index >= (int32_t) gSpriteCount) continue;
        Sprite* sprite = &dataWin->sprt.sprites[pair->index];
        if (sprite->name == nullptr || strcmp(sprite->name, pair->game.name) != 0 || sprite->textureCount != pair->mod.frames) continue;
        bool good = true;
        Frame frame;
        uint32_t frames = pair->mod.frames;
        repeat(frames, f) good = good && (frameHidden(&game, &pair->game, f) || readFrame(&gMod, &pair->mod, f, &frame));
        if (!good || dataWin->txtr.count + (uint32_t) arrlen(textures) + frames > INT16_MAX) continue;

        Swap swap = { pair->index, sprite->tpagIndices, safeMalloc(frames * sizeof(int32_t)) };
        repeat(frames, f) {
            swap.coloured[f] = sprite->tpagIndices[f];
            if (frameHidden(&game, &pair->game, f)) continue;
            readFrame(&gMod, &pair->mod, f, &frame);
            if (0 > pageIds[frame.page]) {
                const Page* page = &gMod.pages[frame.page];
                pageIds[frame.page] = (int32_t) (dataWin->txtr.count + (uint32_t) arrlen(textures));
                Texture texture = { .present = true, .mapped = true, .blobOffset = page->offset, .blobSize = page->size, .blobData = (uint8_t*) gMod.data + page->offset };
                arrput(textures, texture);
            }
            swap.coloured[f] = (int32_t) (gFirstTpag + (uint32_t) arrlen(items));
            TexturePageItem item = {
                .present = true, .texturePageId = (int16_t) pageIds[frame.page],
                .sourceX = (uint16_t) frame.srcX, .sourceY = (uint16_t) frame.srcY, .sourceWidth = (uint16_t) frame.w, .sourceHeight = (uint16_t) frame.h,
                .targetX = (uint16_t) frame.x, .targetY = (uint16_t) frame.y, .targetWidth = (uint16_t) frame.w, .targetHeight = (uint16_t) frame.h,
                .boundingWidth = (uint16_t) pair->mod.w, .boundingHeight = (uint16_t) pair->mod.h,
            };
            arrput(items, item);
            arrput(gTpagSprite, pair->index);
        }
        arrput(gSwaps, swap);
        gCovered[pair->index] = true;
    }

    if (arrlen(items) > 0) {
        uint32_t itemCount = (uint32_t) arrlen(items), textureCount = (uint32_t) arrlen(textures);
        dataWin->tpag.items = safeRealloc(dataWin->tpag.items, (gFirstTpag + itemCount) * sizeof(TexturePageItem));
        memcpy(dataWin->tpag.items + gFirstTpag, items, itemCount * sizeof(TexturePageItem));
        dataWin->tpag.count += itemCount;
        dataWin->txtr.textures = safeRealloc(dataWin->txtr.textures, (dataWin->txtr.count + textureCount) * sizeof(Texture));
        memcpy(dataWin->txtr.textures + dataWin->txtr.count, textures, textureCount * sizeof(Texture));
        dataWin->txtr.count += textureCount;
        logInfo("Colour mod: %d sprites on %u texture pages\n", (int) arrlen(gSwaps), textureCount);
    }
    arrfree(items);
    arrfree(textures);
    arrfree(pairs);
    free(pageIds);
    closeWad(&game);
    show(gExtras.coloredSprites);
}

void ExtrasPack_beginStep(void) {
    if (gShown != gExtras.coloredSprites) show(gExtras.coloredSprites);
}

void ExtrasPack_stop(void) {
    show(false); // DataWin_free frees the original lists
    repeat(arrlen(gSwaps), i) free(gSwaps[i].coloured);
    arrfree(gSwaps);
    arrfree(gTpagSprite);
    free(gCovered);
    gCovered = nullptr;
    gSpriteCount = 0;
    gDataWin = nullptr;
    closeWad(&gMod);
}

bool ExtrasPack_covers(int32_t spriteIndex) {
    return gShown && spriteIndex >= 0 && gSpriteCount > (uint32_t) spriteIndex && gCovered[spriteIndex];
}

int32_t ExtrasPack_spriteOfTpag(int32_t tpagIndex) {
    int64_t i = (int64_t) tpagIndex - gFirstTpag;
    return i >= 0 && i < arrlen(gTpagSprite) ? gTpagSprite[i] : -1;
}
