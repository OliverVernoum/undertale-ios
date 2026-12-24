// Sound for the app's own menus while no game runs: a looping .ogg and the game's two menu blips, read from the user's data.win.
// Same rule as the game's audio: the app owns the AVAudioSession.
#include "bs_bridge.h"
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "miniaudio.h"
#include "log.h"

#define RATE 48000

static ma_device gDevice;
static bool gOpen;          // the device; everything the callback reads changes only while it is closed, or is atomic, or is not in use (see load)
static ma_decoder gMusic;
static bool gHaveMusic;
static _Atomic float gMusicVolume;

static struct { float* pcm; ma_uint64 frames; _Atomic uint64_t at; _Atomic float volume; } gBlips[3];

static void fill(ma_device* device, void* output, const void* input, ma_uint32 frames) {
    (void) device; (void) input;
    float* out = output; // starts silent
    if (gHaveMusic) {
        ma_data_source_read_pcm_frames(&gMusic, out, frames, NULL);
        float volume = gMusicVolume;
        for (ma_uint32 i = 0; i < frames * 2; i++) out[i] *= volume;
    }
    for (int b = 0; b < 3; b++) {
        uint64_t at = gBlips[b].at, left = at < gBlips[b].frames ? gBlips[b].frames - at : 0, n = left < frames ? left : frames;
        float volume = gBlips[b].volume;
        for (uint64_t i = 0; i < n * 2; i++) out[i] += gBlips[b].pcm[at * 2 + i] * volume;
        uint64_t expected = at; // a blip restarted meanwhile keeps its new position
        if (n > 0) atomic_compare_exchange_strong(&gBlips[b].at, &expected, at + n);
    }
}

static bool openDevice(void) {
    if (gOpen) return true;
    if (bs_is_running()) return false;
    ma_context_config context = ma_context_config_init();
    context.coreaudio.sessionCategory = ma_ios_session_category_none;
    context.coreaudio.noAudioSessionActivate = MA_TRUE;
    context.coreaudio.noAudioSessionDeactivate = MA_TRUE;
    ma_device_config config = ma_device_config_init(ma_device_type_playback);
    config.playback.format = ma_format_f32;
    config.playback.channels = 2;
    config.sampleRate = RATE;
    config.periodSizeInMilliseconds = 10;
    config.dataCallback = fill;
    if (ma_device_init_ex(NULL, 0, &context, &config, &gDevice) != MA_SUCCESS) return false;
    if (ma_device_start(&gDevice) != MA_SUCCESS) {
        ma_device_uninit(&gDevice);
        logWarn("Menu sound: the audio device did not start\n");
        return false;
    }
    return gOpen = true;
}

void bs_menu_audio_stop(void) {
    if (gOpen) ma_device_uninit(&gDevice); // waits for the callback
    gOpen = false;
    if (gHaveMusic) ma_decoder_uninit(&gMusic);
    gHaveMusic = false;
    for (int b = 0; b < 3; b++) gBlips[b].at = UINT64_MAX;
}

bool bs_menu_music_start(const char* oggPath, float volume) {
    bs_menu_audio_stop();
    if (bs_is_running()) return false;
    ma_decoder_config format = ma_decoder_config_init(ma_format_f32, 2, RATE);
    if (ma_decoder_init_file(oggPath, &format, &gMusic) != MA_SUCCESS) return false;
    ma_data_source_set_looping(&gMusic, MA_TRUE);
    gHaveMusic = true;
    bs_menu_music_volume(volume);
    if (openDevice()) return true;
    bs_menu_audio_stop();
    return false;
}

static float clampVolume(float volume) { return volume > 1 ? 1 : volume > 0 ? volume : 0; }
void bs_menu_music_volume(float volume) { gMusicVolume = clampVolume(volume); }

// ===[ Blips ]===

static bool readAt(FILE* file, uint64_t offset, void* out, size_t size) { return fseeko(file, (off_t) offset, SEEK_SET) == 0 && fread(out, 1, size, file) == size; }
static bool u32At(FILE* file, uint64_t offset, uint32_t* out) { return readAt(file, offset, out, 4); } // little endian, like every target

// Where the AUDO chunk of a group starts: 0 is in the data.win itself, the others are files beside it.
static FILE* openGroup(const char* dataWinPath, uint32_t group, uint64_t* files) {
    char path[1200];
    const char* slash = strrchr(dataWinPath, '/');
    if (group > 99 || slash == NULL || snprintf(path, sizeof(path), "%.*s/audiogroup%u.dat", (int) (slash - dataWinPath), dataWinPath, group) >= (int) sizeof(path)) return NULL;
    FILE* file = fopen(path, "rb");
    char name[4];
    if (file != NULL && readAt(file, 8, name, 4) && memcmp(name, "AUDO", 4) == 0) { *files = 16; return file; }
    if (file != NULL) fclose(file);
    return NULL;
}

static float* decode(FILE* file, uint64_t files, uint32_t index, ma_uint64* frames) {
    uint32_t count, data, size;
    if (!u32At(file, files, &count) || index >= count || !u32At(file, files + 4 + 4 * (uint64_t) index, &data) || !u32At(file, data, &size) || size > 1000000) return NULL;
    void* wav = malloc(size + 1);
    void* pcm = NULL;
    ma_decoder_config format = ma_decoder_config_init(ma_format_f32, 2, RATE);
    if (wav == NULL || !readAt(file, (uint64_t) data + 4, wav, size) || ma_decode_memory(wav, size, &format, frames, &pcm) != MA_SUCCESS) pcm = NULL;
    free(wav);
    return pcm;
}

// `names` in BSMenuSound order; null = leave that one alone. The music goes on.
static bool load(const char* dataWinPath, const char* const names[3]) {
    float* pcm[3] = { NULL };
    ma_uint64 frames[3] = { 0 };
    FILE* file = bs_probe(dataWinPath, NULL, 0) != 0 ? fopen(dataWinPath, "rb") : NULL; // the probe has walked the chunk table
    uint32_t head[2], soundCount = 0;
    uint64_t sounds = 0, files = 0;
    if (file != NULL) for (uint64_t at = 8; readAt(file, at, head, 8); at += 8 + (uint64_t) head[1]) {
        if (memcmp(head, "SOND", 4) == 0) sounds = at + 8;
        if (memcmp(head, "AUDO", 4) == 0) files = at + 8;
    }
    if (sounds != 0 && files != 0) u32At(file, sounds, &soundCount);
    for (uint32_t i = 0; i < soundCount && i < 100000; i++) {
        uint32_t entry, name, group, index; // SOND entry: name, flags, type, file, effects, volume, pitch, group, index in AUDO
        char text[32];
        if (!u32At(file, sounds + 4 + 4 * (uint64_t) i, &entry) || !u32At(file, entry, &name) || !readAt(file, name, text, sizeof(text))) break;
        text[sizeof(text) - 1] = 0;
        for (int b = 0; b < 3; b++) {
            if (names[b] == NULL || pcm[b] != NULL || strcmp(text, names[b]) != 0 || !u32At(file, (uint64_t) entry + 28, &group) || !u32At(file, (uint64_t) entry + 32, &index)) continue;
            uint64_t at = files;
            FILE* from = group == 0 ? file : openGroup(dataWinPath, group, &at);
            if (from != NULL) pcm[b] = decode(from, at, index, &frames[b]);
            if (from != NULL && from != file) fclose(from);
        }
    }
    if (file != NULL) fclose(file);

    bool all = true, wait = false;
    for (int b = 0; b < 3; b++) if (names[b] != NULL) {
        wait = wait || gBlips[b].pcm != NULL;
        gBlips[b].at = UINT64_MAX;
        all = all && pcm[b] != NULL;
    }
    if (gOpen && wait) usleep(30000); // three periods: the callback is done with the old ones
    for (int b = 0; b < 3; b++) if (names[b] != NULL) {
        ma_free(gBlips[b].pcm, NULL);
        gBlips[b].pcm = pcm[b];
        gBlips[b].frames = frames[b];
    }
    return all;
}

bool bs_menu_sounds_load(const char* dataWinPath, const char* move, const char* select) { return load(dataWinPath, (const char* const[3]) { move, select, NULL }); }
bool bs_menu_call_load(const char* dataWinPath, const char* sound) { return load(dataWinPath, (const char* const[3]) { NULL, NULL, sound }); }

void bs_menu_sound(BSMenuSound sound, float volume) {
    if ((unsigned) sound > 2 || gBlips[sound].pcm == NULL || !openDevice()) return;
    gBlips[sound].volume = clampVolume(volume);
    gBlips[sound].at = 0;
}
