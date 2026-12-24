// The game's videos through Android's own decoders: pictures from an AImageReader, the sound written to a WAV file that the engine's mixer plays.
// The same as src/ios/video_ios.m, INSTEAD of src/video/null_video.c. What is due when is decided in video_player.c. GL thread only.
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <media/NdkImageReader.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include "video.h"
#include "video_player.h"
#include "gettime.h"
#include "log.h"
#include "utils.h"

#define TRIES 200 // of 10 ms: a decoder that says nothing for so long is stuck

typedef struct {
    AMediaExtractor* extractor;
    AMediaCodec* codec;
    bool inputDone;
} Track;

typedef struct {
    char path[1024];
    Track video;
    AImageReader* images;
    AImage* next;    // decoded, not on show yet
    uint8_t* pixels; // the picture on show, RGBA from the top left
    int32_t width, height;
    int32_t standard, range; // Android's COLOR_STANDARD_ and COLOR_RANGE_, 0 = not said
    double from;     // earlier pictures only lead up to the one that was asked for
    double duration;
    VideoPlayer player;
    char audioPath[1024];
} AndroidVideo;

// ===[ One track of the file ]===

static void closeTrack(Track* t) {
    if (t->codec != nullptr) { AMediaCodec_stop(t->codec); AMediaCodec_delete(t->codec); }
    if (t->extractor != nullptr) AMediaExtractor_delete(t->extractor);
    memset(t, 0, sizeof(*t));
}

// kind: "video/" or "audio/". The caller gets the format of the track and deletes it. Null: there is none, or it cannot be decoded.
static AMediaFormat* openTrack(Track* t, const char* path, const char* kind, ANativeWindow* window) {
    int file = open(path, O_RDONLY | O_CLOEXEC);
    struct stat info;
    if (file < 0) return nullptr;
    t->extractor = AMediaExtractor_new();
    media_status_t status = fstat(file, &info) == 0 ? AMediaExtractor_setDataSourceFd(t->extractor, file, 0, info.st_size) : AMEDIA_ERROR_IO;
    close(file); // the extractor has its own
    size_t count = status == AMEDIA_OK ? AMediaExtractor_getTrackCount(t->extractor) : 0;
    for (size_t i = 0; i < count; i++) {
        AMediaFormat* format = AMediaExtractor_getTrackFormat(t->extractor, i);
        const char* mime = nullptr;
        if (AMediaFormat_getString(format, AMEDIAFORMAT_KEY_MIME, &mime) && strncmp(mime, kind, 6) == 0) {
            t->codec = AMediaCodec_createDecoderByType(mime);
            if (t->codec != nullptr && AMediaExtractor_selectTrack(t->extractor, i) == AMEDIA_OK
                && AMediaCodec_configure(t->codec, format, window, nullptr, 0) == AMEDIA_OK && AMediaCodec_start(t->codec) == AMEDIA_OK) return format;
            logWarn("Video: no decoder for %s\n", mime);
        }
        AMediaFormat_delete(format);
        if (t->codec != nullptr) break;
    }
    closeTrack(t);
    return nullptr;
}

static void feed(Track* t) {
    while (!t->inputDone) {
        ssize_t index = AMediaCodec_dequeueInputBuffer(t->codec, 0);
        if (index < 0) return;
        size_t room;
        uint8_t* buffer = AMediaCodec_getInputBuffer(t->codec, (size_t) index, &room);
        ssize_t size = buffer != nullptr ? AMediaExtractor_readSampleData(t->extractor, buffer, room) : -1;
        t->inputDone = size < 0;
        AMediaCodec_queueInputBuffer(t->codec, (size_t) index, 0, size < 0 ? 0 : (size_t) size, size < 0 ? 0 : (uint64_t) AMediaExtractor_getSampleTime(t->extractor),
                                     size < 0 ? AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM : 0);
        if (!t->inputDone) AMediaExtractor_advance(t->extractor);
    }
}

// The index of the next decoded buffer, or -1 if the decoder failed
static ssize_t decode(Track* t, AMediaCodecBufferInfo* info) {
    repeat(TRIES, i) {
        feed(t);
        ssize_t index = AMediaCodec_dequeueOutputBuffer(t->codec, info, 10000);
        if (index >= 0) return index;
        if (index != AMEDIACODEC_INFO_TRY_AGAIN_LATER && index != AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED && index != AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) return -1;
    }
    return -1;
}

// ===[ Pictures ]===

static void dropNext(AndroidVideo* v) {
    if (v->next != nullptr) AImage_delete(v->next);
    v->next = nullptr;
}

static bool sourceStart(void* source, double seconds) {
    AndroidVideo* v = (AndroidVideo*) source;
    dropNext(v);
    closeTrack(&v->video);
    ANativeWindow* window;
    AImage* old;
    while (AImageReader_acquireNextImage(v->images, &old) == AMEDIA_OK) AImage_delete(old);
    if (AImageReader_getWindow(v->images, &window) != AMEDIA_OK) return false;
    AMediaFormat* format = openTrack(&v->video, v->path, "video/", window);
    if (format == nullptr) return false;
    AMediaFormat_delete(format);
    v->from = seconds;
    if (seconds > 0) AMediaExtractor_seekTo(v->video.extractor, (int64_t) (seconds * 1e6), AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC);
    return true;
}

static VideoSourceResult sourceFetch(void* source, double* seconds) {
    AndroidVideo* v = (AndroidVideo*) source;
    dropNext(v);
    if (v->video.codec == nullptr) return VIDEO_SOURCE_ERROR;
    AMediaCodecBufferInfo info;
    for (ssize_t index; (index = decode(&v->video, &info)) >= 0;) {
        double time = (double) info.presentationTimeUs / 1e6;
        bool end = (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0, wanted = info.size > 0 || !end;
        if (time < v->from - 0.001) wanted = false;
        if (AMediaCodec_releaseOutputBuffer(v->video.codec, (size_t) index, wanted) != AMEDIA_OK) return VIDEO_SOURCE_ERROR;
        if (wanted) {
            // The picture takes its own way to the reader
            repeat(500, i) {
                if (AImageReader_acquireNextImage(v->images, &v->next) == AMEDIA_OK) {
                    *seconds = time;
                    return VIDEO_SOURCE_OK;
                }
                v->next = nullptr;
                nanosleep(&(struct timespec) { .tv_nsec = 1000000 }, nullptr);
            }
            logWarn("Video: a picture got lost\n");
            return VIDEO_SOURCE_ERROR;
        }
        if (end) return VIDEO_SOURCE_END;
    }
    return VIDEO_SOURCE_ERROR;
}

static uint8_t clamp8(int32_t value) { return value < 0 ? 0 : value > 255 ? 255 : (uint8_t) value; }

static void sourceShow(void* source) {
    AndroidVideo* v = (AndroidVideo*) source;
    uint8_t* plane[3];
    int length[3];
    int32_t row[3], step[3];
    AImageCropRect crop = {0};
    bool good = v->next != nullptr;
    repeat(3, i) good = good && AImage_getPlaneData(v->next, (int) i, &plane[i], &length[i]) == AMEDIA_OK
        && AImage_getPlaneRowStride(v->next, (int) i, &row[i]) == AMEDIA_OK && AImage_getPlanePixelStride(v->next, (int) i, &step[i]) == AMEDIA_OK;
    if (good && AImage_getCropRect(v->next, &crop) != AMEDIA_OK) crop.left = crop.top = 0;
    // The last pixel of each plane must be inside of it
    if (good) repeat(3, i) {
        int32_t x = (crop.left + v->width - 1) >> (i > 0), y = (crop.top + v->height - 1) >> (i > 0);
        good = good && crop.left >= 0 && crop.top >= 0 && (int64_t) y * row[i] + (int64_t) x * step[i] < length[i];
    }
    if (good) {
        // Without a word on it: small pictures are BT.601, HD ones BT.709, and black is 16
        bool hd = v->standard != 0 ? v->standard == 1 : v->height >= 720, full = v->range == 1;
        float scale = full ? 1 : 255.0f / 219, chroma = full ? 1 : 255.0f / 224;
        int32_t luma = (int32_t) (scale * 65536), red = (int32_t) ((hd ? 1.5748f : 1.402f) * chroma * 65536), blue = (int32_t) ((hd ? 1.8556f : 1.772f) * chroma * 65536);
        int32_t greenU = (int32_t) ((hd ? 0.1873f : 0.3441f) * chroma * 65536), greenV = (int32_t) ((hd ? 0.4681f : 0.7141f) * chroma * 65536);
        repeat(v->height, line) {
            int32_t y = (int32_t) line + crop.top;
            const uint8_t* ys = plane[0] + (size_t) y * row[0], * us = plane[1] + (size_t) (y / 2) * row[1], * vs = plane[2] + (size_t) (y / 2) * row[2];
            uint8_t* to = v->pixels + (size_t) line * v->width * 4;
            for (int32_t x = crop.left; x < crop.left + v->width; x++, to += 4) {
                int32_t l = (ys[x * step[0]] - (full ? 0 : 16)) * luma + 32768, cb = us[x / 2 * step[1]] - 128, cr = vs[x / 2 * step[2]] - 128;
                to[0] = clamp8((l + cr * red) >> 16);
                to[1] = clamp8((l - cb * greenU - cr * greenV) >> 16);
                to[2] = clamp8((l + cb * blue) >> 16);
                to[3] = 255;
            }
        }
    }
    dropNext(v);
}

static const VideoSource androidSource = { sourceStart, sourceFetch, sourceShow };

// ===[ Decoder ]===

static bool androidInit(void) { return true; }
static void androidQuit(VideoDecoder* decoder) {}

static void androidClose(VideoDecoder* decoder) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    dropNext(v);
    closeTrack(&v->video); // before the window it draws into
    if (v->images != nullptr) AImageReader_delete(v->images);
    free(v->pixels);
    v->images = nullptr;
    v->pixels = nullptr;
    v->width = v->height = v->standard = v->range = 0;
    v->duration = 0;
    VideoPlayer_init(&v->player, &androidSource, v, 0, 0);
}

static bool openFile(AndroidVideo* v, const char* path) {
    if (path == nullptr || (size_t) snprintf(v->path, sizeof(v->path), "%s", path) >= sizeof(v->path)) return false;
    // Once without a window, for the size
    Track probe = {0};
    AMediaFormat* format = openTrack(&probe, path, "video/", nullptr);
    if (format == nullptr) {
        logWarn("Video: no such file, or no picture that this device can decode\n");
        return false;
    }
    int64_t micros = 0;
    int32_t rate = 0;
    bool sized = AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_WIDTH, &v->width) && AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_HEIGHT, &v->height);
    AMediaFormat_getInt64(format, AMEDIAFORMAT_KEY_DURATION, &micros);
    AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_FRAME_RATE, &rate);
    AMediaFormat_getInt32(format, "color-standard", &v->standard);
    AMediaFormat_getInt32(format, "color-range", &v->range);
    AMediaFormat_delete(format);
    closeTrack(&probe);
    if (!sized || 1 > v->width || 1 > v->height || v->width > 8192 || v->height > 8192) return false;
    if (AImageReader_new(v->width, v->height, AIMAGE_FORMAT_YUV_420_888, 3, &v->images) != AMEDIA_OK) { v->images = nullptr; return false; }
    v->pixels = (uint8_t*) safeCalloc((size_t) v->width * (size_t) v->height, 4);
    VideoPlayer_init(&v->player, &androidSource, v, (double) micros / 1e6, rate > 0 ? 1.0 / rate : 0);
    v->duration = v->player.endSeconds;
    // The first picture tells whether the file can be played at all
    if (!sourceStart(v, 0) || sourceFetch(v, &v->player.nextSeconds) != VIDEO_SOURCE_OK) return false;
    v->player.hasNext = true;
    return true;
}

static bool androidOpen(VideoDecoder* decoder, const char* path) {
    if (openFile((AndroidVideo*) decoder->impl, path)) return true;
    androidClose(decoder);
    return false;
}

// Decodes the whole sound at once, always as two channels.
// shortcut: this blocks the frame that opens the video, stream it if a long video makes the start hang
static bool writeSound(AndroidVideo* v, FILE* file) {
    Track sound = {0};
    AMediaFormat* format = openTrack(&sound, v->path, "audio/", nullptr);
    if (format == nullptr) return false; // a silent video
    int32_t rate = VIDEO_WAV_RATE, channels = 2;
    AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_SAMPLE_RATE, &rate);
    AMediaFormat_getInt32(format, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &channels);
    AMediaFormat_delete(format);
    uint8_t header[44] = {0};
    bool ok = fwrite(header, 1, sizeof(header), file) == sizeof(header), end = false;
    uint32_t total = 0;
    AMediaCodecBufferInfo info;
    while (ok && !end) {
        ssize_t index = decode(&sound, &info);
        if (index < 0) { logWarn("Video: the sound breaks off\n"); break; }
        // The decoder has the last word on what it gives
        AMediaFormat* given = AMediaCodec_getOutputFormat(sound.codec);
        AMediaFormat_getInt32(given, AMEDIAFORMAT_KEY_SAMPLE_RATE, &rate);
        AMediaFormat_getInt32(given, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &channels);
        AMediaFormat_delete(given);
        size_t size;
        uint8_t* data = AMediaCodec_getOutputBuffer(sound.codec, (size_t) index, &size);
        if (data != nullptr && info.size > 0 && channels > 0) {
            const int16_t* samples = (const int16_t*) (data + info.offset);
            int32_t frames = info.size / 2 / channels;
            int16_t* pair = (int16_t*) safeCalloc((size_t) frames + 1, 4);
            repeat(frames, i) {
                pair[i * 2] = samples[i * channels];
                pair[i * 2 + 1] = samples[i * channels + (channels > 1)];
            }
            ok = fwrite(pair, 4, (size_t) frames, file) == (size_t) frames;
            total += (uint32_t) frames * 4;
            free(pair);
        }
        end = (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) != 0;
        AMediaCodec_releaseOutputBuffer(sound.codec, (size_t) index, false);
    }
    closeTrack(&sound);
    VideoPlayer_wavHeader(header, total);
    uint32_t rates[2] = { (uint32_t) rate, (uint32_t) rate * 4 };
    memcpy(header + 24, rates, sizeof(rates)); // the file's own rate, the mixer converts
    return ok && total > 0 && fseek(file, 0, SEEK_SET) == 0 && fwrite(header, 1, sizeof(header), file) == sizeof(header);
}

static bool androidExtractAudio(VideoDecoder* decoder, Runner* runner, const char* path) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    const char* folder = getenv("TMPDIR"); // set by MainActivity
    if (v->pixels == nullptr || folder == nullptr) return false;
    snprintf(v->audioPath, sizeof(v->audioPath), "%s/bs_video.wav", folder);
    FILE* file = fopen(v->audioPath, "wb");
    bool ok = file != nullptr && writeSound(v, file);
    if (file != nullptr && fclose(file) != 0) ok = false;
    if (!ok) remove(v->audioPath);
    return ok;
}

static bool androidIsRunning(VideoDecoder* decoder) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    return v->pixels != nullptr && !v->player.finished;
}

static bool androidIsPaused(VideoDecoder* decoder) { return ((AndroidVideo*) decoder->impl)->player.paused; }
static void androidPause(VideoDecoder* decoder) { ((AndroidVideo*) decoder->impl)->player.paused = true; }
static void androidResume(VideoDecoder* decoder) { ((AndroidVideo*) decoder->impl)->player.paused = false; }
static void androidSetLoop(VideoDecoder* decoder, bool loop) { ((AndroidVideo*) decoder->impl)->player.loop = loop; }
static void androidSetMasterClock(VideoDecoder* decoder, double seconds) { ((AndroidVideo*) decoder->impl)->player.sound = seconds; }

static int32_t androidUpdate(VideoDecoder* decoder) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    return v->pixels != nullptr ? VideoPlayer_update(&v->player, nowNanos()) : VIDEO_FRAME_NONE;
}

static void androidDraw(VideoDecoder* decoder, Runner* runner, int32_t surfaceId) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    if (v->pixels == nullptr || runner->renderer == nullptr || runner->renderer->vtable->surfaceUploadPixels == nullptr) return;
    runner->renderer->vtable->surfaceUploadPixels(runner->renderer, surfaceId, v->width, v->height, v->pixels);
}

static void androidSeek(VideoDecoder* decoder, double seconds) {
    AndroidVideo* v = (AndroidVideo*) decoder->impl;
    if (v->pixels != nullptr) VideoPlayer_seek(&v->player, seconds);
}

static double androidDuration(VideoDecoder* decoder) { return ((AndroidVideo*) decoder->impl)->duration; }
static double androidPosition(VideoDecoder* decoder) { return ((AndroidVideo*) decoder->impl)->player.shownSeconds; }
static int32_t androidWidth(VideoDecoder* decoder) { return ((AndroidVideo*) decoder->impl)->width; }
static int32_t androidHeight(VideoDecoder* decoder) { return ((AndroidVideo*) decoder->impl)->height; }

static VideoDecoderVtable androidVtable = {
    .init = androidInit, .quit = androidQuit, .open = androidOpen, .close = androidClose, .extractAudio = androidExtractAudio,
    .isRunning = androidIsRunning, .isPaused = androidIsPaused, .pause = androidPause, .resume = androidResume, .setLoop = androidSetLoop,
    .setMasterClock = androidSetMasterClock, .update = androidUpdate, .draw = androidDraw, .duration = androidDuration, .position = androidPosition,
    .width = androidWidth, .height = androidHeight, .seek = androidSeek,
};

VideoDecoder* VideoDecoder_createBackend(void) {
    VideoDecoder* decoder = (VideoDecoder*) safeCalloc(1, sizeof(VideoDecoder));
    AndroidVideo* v = (AndroidVideo*) safeCalloc(1, sizeof(AndroidVideo));
    decoder->vtable = &androidVtable;
    decoder->impl = v;
    decoder->audioPath = v->audioPath;
    return decoder;
}

// ===[ Self-test, with the clip that Android/tools/clip.sh makes: one second, the top red, the bottom blue and then green, a 440 Hz tone ]===

static int32_t testUpdate(VideoDecoder* d, double seconds) {
    d->vtable->setMasterClock(d, seconds);
    return d->vtable->update(d);
}

static bool testColour(AndroidVideo* v, bool bottom, int channel) {
    const uint8_t* p = v->pixels + ((size_t) (bottom ? v->height - 20 : 20) * v->width + v->width / 2) * 4;
    return p[channel] > 200 && p[(channel + 1) % 3] < 40 && p[(channel + 2) % 3] < 40 && p[3] == 255;
}

static const char* playTest(VideoDecoder* d, const char* path, bool hasSound) {
    const VideoDecoderVtable* t = d->vtable;
    AndroidVideo* v = (AndroidVideo*) d->impl;
    if (!t->open(d, path)) return "the clip does not open";
    if (fabs(t->duration(d) - 1) > 0.1) return "wrong duration";
    if (testUpdate(d, 0) != VIDEO_FRAME_READY) return "no first picture";
    if (!testColour(v, false, 0) || !testColour(v, true, 2)) return "wrong colours at the start";
    if (testUpdate(d, 0.75) != VIDEO_FRAME_READY || !testColour(v, true, 1)) return "wrong picture at 0.75 s";
    if (fabs(t->position(d) - 0.75) > 0.1) return "wrong position";
    t->pause(d);
    if (testUpdate(d, 0.9) != VIDEO_FRAME_HELD) return "does not pause";
    t->seek(d, 0.2);
    if (testUpdate(d, 0.2) != VIDEO_FRAME_READY || !testColour(v, true, 2) || fabs(t->position(d) - 0.2) > 0.1) return "wrong picture after seeking";
    t->resume(d);
    t->setLoop(d, true);
    testUpdate(d, 0.2);
    if (testUpdate(d, 2) != VIDEO_FRAME_LOOPED || !testColour(v, true, 2) || !t->isRunning(d)) return "does not loop";
    t->setLoop(d, false);
    testUpdate(d, 0);
    testUpdate(d, 2);
    if (t->isRunning(d)) return "does not end";
    if (t->extractAudio(d, nullptr, path) != hasSound) return "wrong about the sound";
    if (hasSound) {
        FILE* file = fopen(d->audioPath, "rb");
        int16_t samples[4096];
        int peak = 0;
        long bytes = 0;
        if (file == nullptr || fseek(file, 44, SEEK_SET) != 0) return "no sound file";
        for (size_t n; (n = fread(samples, 2, 4096, file)) > 0; bytes += (long) n * 2) repeat(n, i) if (abs(samples[i]) > peak) peak = abs(samples[i]);
        fclose(file);
        remove(d->audioPath);
        if (labs(bytes - VIDEO_WAV_RATE * 4) > VIDEO_WAV_RATE / 2 || 2000 > peak || peak > 20000) return "wrong sound";
    }
    t->close(d);
    return t->isRunning(d) || t->update(d) != VIDEO_FRAME_NONE ? "still running after close" : nullptr;
}

const char* bs_video_self_test(const char* small, const char* large) {
    VideoDecoder* d = VideoDecoder_createBackend();
    const char* problem = playTest(d, small, true);
    if (problem == nullptr) problem = playTest(d, large, false);
    if (problem == nullptr && d->vtable->open(d, "/nonexistent.mp4")) problem = "opens a missing file";
    if (problem == nullptr && d->vtable->open(d, "/system/build.prop")) problem = "opens junk";
    d->vtable->close(d);
    free(d->impl);
    free(d);
    return problem == nullptr ? "pass" : problem;
}
