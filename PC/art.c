// Takes the menus' small pictures and sounds out of a data.win of the player's own. It only reads.
//   art icons  list.txt data.win out/     "id sprite frame" on each line, see bs_make_icons
//   art sounds list.txt data.win out/     "id sound" on each line; writes id.snd, an ogg or a wav
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include "bs_bridge.h"
#include "log.h"
#ifndef ENGINE // which has these itself
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

void platformLog(logType type, const char* fmt, va_list va) { (void) type; (void) fmt; (void) va; } // quiet

// The engine's own probe comes with the whole engine; the parser behind this one checks the rest
int32_t bs_probe(const char* path, char* name, int32_t size) {
    (void) name; (void) size;
    char head[4] = { 0 };
    FILE* file = fopen(path, "rb");
    if (file == NULL) return 0;
    size_t got = fread(head, 1, 4, file);
    fclose(file);
    return got == 4 && memcmp(head, "FORM", 4) == 0;
}
#endif

static char* whole(const char* path, size_t* size) {
    FILE* file = fopen(path, "rb");
    if (file == NULL) return NULL;
    fseek(file, 0, SEEK_END);
    long length = ftell(file);
    rewind(file);
    char* text = length >= 0 ? malloc((size_t) length + 1) : NULL;
    if (text != NULL && fread(text, 1, (size_t) length, file) != (size_t) length) { free(text); text = NULL; }
    fclose(file);
    if (text != NULL) { text[length] = 0; if (size != NULL) *size = (size_t) length; }
    return text;
}

typedef struct { char* px; size_t size; uint64_t sounds, files; } Data;
static uint32_t u32(const Data* d, uint64_t at) { uint32_t v = 0; if (at + 4 <= d->size) memcpy(&v, d->px + at, 4); return v; }

static bool load(const char* path, Data* d) {
    memset(d, 0, sizeof(*d));
    d->px = whole(path, &d->size);
    if (d->px == NULL || d->size < 16 || memcmp(d->px, "FORM", 4) != 0) return false;
    for (uint64_t at = 8; at + 8 <= d->size; at += 8 + (uint64_t) u32(d, at + 4)) {
        if (memcmp(d->px + at, "SOND", 4) == 0) d->sounds = at + 8;
        if (memcmp(d->px + at, "AUDO", 4) == 0) d->files = at + 8;
    }
    return true;
}

static bool saveSound(const Data* d, const char* folder, const char* name, const char* id, const char* out) {
    uint32_t count = d->sounds != 0 ? u32(d, d->sounds) : 0;
    for (uint32_t i = 0; i < count && i < 100000; i++) {
        uint32_t entry = u32(d, d->sounds + 4 + 4 * (uint64_t) i), text = u32(d, entry);
        size_t length = strlen(name);
        if (entry == 0 || text == 0 || (uint64_t) text + length + 1 > d->size || memcmp(d->px + text, name, length + 1) != 0) continue;
        uint32_t group = u32(d, (uint64_t) entry + 28), index = u32(d, (uint64_t) entry + 32); // see extras_menu_music.c
        Data other = { 0 };
        const Data* from = d;
        char path[1200];
        if (group != 0) {
            snprintf(path, sizeof(path), "%s/audiogroup%u.dat", folder, group);
            if (group > 99 || !load(path, &other)) { free(other.px); return false; }
            from = &other;
        }
        bool good = false;
        if (from->files != 0 && index < u32(from, from->files)) {
            uint32_t at = u32(from, from->files + 4 + 4 * (uint64_t) index), size = u32(from, at);
            if (at != 0 && size > 4 && size < 5000000 && (uint64_t) at + 4 + size <= from->size) {
                snprintf(path, sizeof(path), "%s/%s.snd", out, id);
                FILE* file = fopen(path, "wb");
                good = file != NULL && fwrite(from->px + at + 4, 1, size, file) == size;
                if (file != NULL) fclose(file);
            }
        }
        free(other.px);
        return good;
    }
    return false;
}

#ifdef ENGINE
#define main art
#endif
int main(int argc, char** argv) {
    if (argc != 5) return 2;
    char* list = whole(argv[2], NULL);
    if (list == NULL) return 1;
    if (strcmp(argv[1], "icons") == 0) {
        int32_t made = bs_make_icons(list, argv[3], argv[4]);
        printf("%d\n", made);
        return made > 0 ? 0 : 1;
    }
    Data data;
    if (!load(argv[3], &data)) return 1;
    char folder[1000];
    snprintf(folder, sizeof(folder), "%s", argv[3]);
    char* slash = strrchr(folder, '/'), *back = strrchr(folder, '\\');
    if (back > slash) slash = back;
    if (slash != NULL) *slash = 0; else strcpy(folder, ".");
    int made = 0, used;
    char id[100], name[100];
    for (const char* at = list; sscanf(at, " %99[a-z0-9_] %99[A-Za-z0-9_]%n", id, name, &used) == 2; at += used) made += saveSound(&data, folder, name, id, argv[4]);
    printf("%d\n", made);
    return made > 0 ? 0 : 1;
}
