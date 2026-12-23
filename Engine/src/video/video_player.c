#include "video_player.h"

#include <math.h>
#include "string_compat.h"

#define MAX_TICK_SECONDS 0.1  // a longer gap means the app was asleep: go on from the same place
#define SOUND_SNAP_SECONDS 0.1
#define SOUND_STALL_SECONDS 0.5
#define MAX_FAILURES 30

static void jump(VideoPlayer* p, double seconds) {
    p->seconds = seconds;
    p->stalled = 0;
    p->lastSound = -1;
    p->waitingForSound = true;
    p->hasNext = false;
    p->hasFrame = false;
}

void VideoPlayer_init(VideoPlayer* p, const VideoSource* calls, void* source, double endSeconds, double frameSeconds) {
    memset(p, 0, sizeof(*p));
    p->calls = calls;
    p->source = source;
    p->endSeconds = isfinite(endSeconds) && endSeconds > 0 ? endSeconds : 0;
    p->frameSeconds = isfinite(frameSeconds) && frameSeconds > 0 ? frameSeconds : 1.0 / 30;
    p->sound = -1;
    jump(p, 0);
}

static void tick(VideoPlayer* p, uint64_t now) {
    double passed = p->lastNanos != 0 && now > p->lastNanos ? (double) (now - p->lastNanos) / 1e9 : 0;
    if (passed > MAX_TICK_SECONDS) passed = MAX_TICK_SECONDS;
    p->lastNanos = now;
    if (p->paused) return;

    p->stalled = p->sound == p->lastSound ? p->stalled + passed : 0;
    p->lastSound = p->sound;
    if (p->waitingForSound && p->sound >= 0 && fabs(p->sound - p->seconds) < 0.25) p->waitingForSound = false;

    p->seconds += passed;
    // A dead audio device must not freeze the video, so a sound that stands still is ignored after a while
    if (p->sound < 0 || p->waitingForSound || p->stalled > SOUND_STALL_SECONDS) return;
    double behind = p->sound - p->seconds;
    // The sound position moves in steps of one audio buffer: follow it gently, except when far off
    p->seconds = fabs(behind) > SOUND_SNAP_SECONDS ? p->sound : p->seconds + behind * 0.1;
}

int32_t VideoPlayer_update(VideoPlayer* p, uint64_t now) {
    if (p->finished) return VIDEO_FRAME_NONE;
    tick(p, now);
    if (p->paused && p->hasFrame) return VIDEO_FRAME_HELD;

    bool fresh = false, looped = false;
    while (true) {
        if (!p->hasNext) {
            VideoSourceResult result = p->calls->fetch(p->source, &p->nextSeconds);
            if (result == VIDEO_SOURCE_ERROR) {
                // iOS takes the decoder away in the background: start again from here, but not for ever
                if (++p->failures > MAX_FAILURES) p->finished = true;
                else p->calls->start(p->source, p->seconds);
                break;
            }
            if (result == VIDEO_SOURCE_END) {
                double end = p->shownSeconds + p->frameSeconds;
                if (p->endSeconds > end) end = p->endSeconds;
                if (p->hasFrame && p->seconds < end) break; // the last picture gets its time
                if (!p->loop || looped || !p->calls->start(p->source, 0)) {
                    p->finished = true;
                    break;
                }
                looped = true;
                jump(p, 0);
                continue;
            }
            p->hasNext = true;
            p->failures = 0;
        }
        if (p->hasFrame && p->nextSeconds > p->seconds) break;
        p->calls->show(p->source);
        p->shownSeconds = p->nextSeconds;
        p->hasNext = false;
        p->hasFrame = true;
        fresh = true;
    }
    if (fresh) return looped ? VIDEO_FRAME_LOOPED : VIDEO_FRAME_READY;
    return p->hasFrame ? VIDEO_FRAME_HELD : VIDEO_FRAME_NONE;
}

void VideoPlayer_seek(VideoPlayer* p, double seconds) {
    jump(p, seconds);
    p->shownSeconds = seconds;
    p->calls->start(p->source, seconds); // if this fails, fetch reports it
}

static void put32(uint8_t* out, uint32_t value) {
    for (int i = 0; i < 4; i++) out[i] = (uint8_t) (value >> (8 * i));
}

void VideoPlayer_wavHeader(uint8_t out[44], uint32_t dataBytes) {
    memcpy(out, "RIFF....WAVEfmt ....\1\0\2\0........\4\0\20\0data", 40);
    put32(out + 4, 36 + dataBytes);
    put32(out + 16, 16);
    put32(out + 24, VIDEO_WAV_RATE);
    put32(out + 28, VIDEO_WAV_RATE * 4);
    put32(out + 40, dataBytes);
}
