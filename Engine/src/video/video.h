#ifndef _BS_VIDEO_H_
#define _BS_VIDEO_H_

#include "common.h"
#include "runner.h"

typedef struct VideoDecoder VideoDecoder;

typedef enum {
    VIDEO_FRAME_NONE = 0,
    VIDEO_FRAME_READY = 1,
    VIDEO_FRAME_LOOPED = 2,
    VIDEO_FRAME_HELD = 3,
} VideoFrameResult;

typedef struct {
    bool (*init)(void);
    void (*quit)(VideoDecoder* decoder);
    bool (*open)(VideoDecoder* decoder, const char* url);
    void (*close)(VideoDecoder* decoder);
    bool (*extractAudio)(VideoDecoder* decoder, Runner* runner, const char* url);
    bool (*isRunning)(VideoDecoder* decoder);
    bool (*isPaused)(VideoDecoder* decoder);
    void (*pause)(VideoDecoder* decoder);
    void (*resume)(VideoDecoder* decoder);
    void (*setLoop)(VideoDecoder* decoder, bool loop);
    void (*setMasterClock)(VideoDecoder* decoder, double positionSeconds);
    int32_t (*update)(VideoDecoder* decoder);
    void (*draw)(VideoDecoder* decoder, Runner* runner, int32_t surfaceId);
    double (*duration)(VideoDecoder* decoder);
    double (*position)(VideoDecoder* decoder);
    int32_t (*width)(VideoDecoder* decoder);
    int32_t (*height)(VideoDecoder* decoder);
    void (*seek)(VideoDecoder* decoder, double seconds); // may be nullptr: video_seek_to then does nothing
} VideoDecoderVtable;

struct VideoDecoder {
    VideoDecoderVtable* vtable;
    void* impl;
    const char* audioPath; // where extractAudio wrote the sound, nullptr = butterscotch_video_extract.wav
};

VideoDecoder* VideoDecoder_createBackend(void);

void Video_executePendingAsyncEvents(Runner* runner);
// Ends a video without events. The decoder outlives the runner, so call it before the runner's audio and renderer go away.
void Video_close(Runner* runner);

#endif /* _BS_VIDEO_H_ */
