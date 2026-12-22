// Checks the choice of pictures on the made-up files, then damages them and probes the result. Build with SAN=1: make OUT=/tmp/x SAN=1 mods
//   mods_fuzz folder-from-mods_sample.py rounds seed
#include "bs_bridge.h"
#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char* slurp(const char* path, size_t* size) {
    FILE* f = fopen(path, "rb");
    assert(f && fseek(f, 0, SEEK_END) == 0);
    *size = (size_t) ftell(f);
    rewind(f);
    unsigned char* data = malloc(*size);
    assert(fread(data, 1, *size, f) == *size);
    fclose(f);
    return data;
}

int main(int argc, char** argv) {
    assert(argc == 4);
    char game[600], mod[600], bad[600], list[600];
    snprintf(game, sizeof(game), "%s/game.win", argv[1]);
    snprintf(mod, sizeof(mod), "%s/mod.win", argv[1]);
    snprintf(bad, sizeof(bad), "%s/bad.win", argv[1]);
    snprintf(list, sizeof(list), "%s/colour_mod.list", argv[1]);
    setenv("TMPDIR", argv[1], 1);
    remove(list);
    assert(bs_probe_colour_mod(mod, game) == 2);
    assert(bs_probe_colour_mod(mod, game) == 2); // from the list
    setenv("TMPDIR", "/nonexistent", 1);
    assert(bs_probe_colour_mod(mod, game) == 2); // nowhere to keep it
    setenv("TMPDIR", argv[1], 1);
    assert(bs_probe_colour_mod(game, game) == 0 && bs_probe_colour_mod(NULL, NULL) == 0 && bs_probe_colour_mod("/tmp", game) == 0 && bs_probe_colour_mod(mod, "/none") == 0);
    assert(bs_probe_border_mod(mod) == 1 && bs_probe_border_mod(game) == 0 && bs_probe_border_mod(NULL) == 0 && bs_probe_border_mod("/tmp") == 0);

    size_t size;
    unsigned char* good = slurp(mod, &size);
    unsigned char* data = malloc(size);
    int rounds = atoi(argv[2]), usable = 0, borders = 0;
    srand((unsigned) atoi(argv[3]));
    for (int round = 0; round < rounds; round++) {
        size_t length = size;
        memcpy(data, good, size);
        if (round % 10 == 0) length = (size_t) rand() % size; // cut off
        for (int hits = round % 10 == 0 ? 0 : 1 + rand() % 12; hits > 0; hits--) {
            static const unsigned odd[] = { 0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFC, 0xFFFFFFFF, 0x10000, 0x3FFFFFFF };
            size_t at = (size_t) rand() % (size - 4);
            unsigned value = rand() % 3 == 0 ? odd[rand() % 8] : (unsigned) rand() % (unsigned) size;
            if (rand() % 2) data[at] ^= (unsigned char) (1 << rand() % 8);
            else memcpy(data + (at & ~(size_t) 3), &value, 4);
        }
        FILE* f = fopen(bad, "wb");
        assert(f && fwrite(data, 1, length, f) == length && fclose(f) == 0);
        remove(list);
        usable += (round % 3 == 0 ? bs_probe_colour_mod(mod, bad) : bs_probe_colour_mod(bad, game)) > 0;
        borders += bs_probe_border_mod(bad) > 0;
    }
    printf("%d rounds: %d still had sprites, %d still had borders\n", rounds, usable, borders);
    free(good);
    free(data);
    return 0;
}
