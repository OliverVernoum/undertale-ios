#ifndef _BS_VIDEO_PLAYER_H_
#define _BS_VIDEO_PLAYER_H_

#include "video.h"

// The part of a decoder that is the same on every platform: which picture is due, keeping to the sound, the end, loops, seeking, and a source that breaks.

typedef enum { VIDEO_SOURCE_OK, VIDEO_SOURCE_END, VIDEO_SOURCE_ERROR } VideoSourceResult;

typedef struct {
    bool (*start)(void* source, double seconds);               // (re)opens at this time and forgets the fetched picture
    VideoSourceResult (*fetch)(void* source, double* seconds); // decodes the next picture and tells its time
    void (*show)(void* source);                                // the fetched picture becomes the one to draw
} VideoSource;

typedef struct {
    const VideoSource* calls;
    void* source;
    double endSeconds;   // the end of the video track, 0 = unknown
    double frameSeconds; // how long a picture lasts at the usual rate
    double nextSeconds;
    double shownSeconds;
    bool hasNext;
    bool hasFrame;
    bool finished;
    bool paused;
    bool loop;
    int32_t failures;

    double seconds;      // where the picture should be
    double sound;        // where the sound is, negative = no sound playing
    double lastSound;
    double stalled;      // how long the sound has stood still
    bool waitingForSound; // after a jump the audio thread still reports the old place for a moment
    uint64_t lastNanos;
} VideoPlayer;

// source must already have been started at 0. A picture fetched by the caller goes into hasNext and nextSeconds.
void VideoPlayer_init(VideoPlayer* player, const VideoSource* calls, void* source, double endSeconds, double frameSeconds);
// Returns a VideoFrameResult.
int32_t VideoPlayer_update(VideoPlayer* player, uint64_t nowNanos);
void VideoPlayer_seek(VideoPlayer* player, double seconds);

// The header of a 16-bit stereo 48 kHz WAV file.
#define VIDEO_WAV_RATE 48000
void VideoPlayer_wavHeader(uint8_t out[44], uint32_t dataBytes);

#endif /* _BS_VIDEO_PLAYER_H_ */
