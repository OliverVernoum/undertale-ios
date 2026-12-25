#include <stdlib.h>
#include <string.h>
#include "wav.h"
#include "stb_vorbis.c"

uint8_t *wav_from_ogg(const uint8_t *ogg, int size, size_t *length) {
    int channels = 0, rate = 0;
    short *samples = NULL;
    int count = stb_vorbis_decode_memory(ogg, size, &channels, &rate, &samples);
    if (count <= 0 || channels < 1) { if (count >= 0) free(samples); return NULL; }
    size_t bytes = (size_t) count * channels * 2;
    uint8_t *wav = bytes < UINT32_MAX - 44 ? realloc(samples, bytes + 44) : NULL;
    if (wav == NULL) { free(samples); return NULL; }
    memmove(wav + 44, wav, bytes);
    uint32_t head[11] = { 0, (uint32_t) bytes + 36, 0, 0, 16, 1 | (uint32_t) channels << 16, (uint32_t) rate, (uint32_t) (rate * channels * 2), (uint32_t) channels * 2 | 16u << 16, 0, (uint32_t) bytes };
    memcpy(&head[0], "RIFF", 4); memcpy(&head[2], "WAVE", 4); memcpy(&head[3], "fmt ", 4); memcpy(&head[9], "data", 4);
    memcpy(wav, head, 44);
    *length = bytes + 44;
    return wav;
}
