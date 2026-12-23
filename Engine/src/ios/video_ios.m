// The game's videos through AVFoundation: pictures from an AVAssetReader, the sound written to a WAV file that the engine's own mixer plays,
// so the app's volumes, pausing and backgrounding apply to it. What is due when is decided in video_player.c.
// Compile this file INSTEAD of src/video/null_video.c. Everything runs on the main thread, like the rest of the engine.
// The imports come first because the engine's headers define short macro names.
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <math.h>
#include <unistd.h>
#include "video_ios.h"
#include "video.h"
#include "video_player.h"
#include "gettime.h"
#include "log.h"
#include "utils.h"
#include "stdio_compat.h"
#include "string_compat.h"

#if !__has_feature(objc_arc)
#error "video_ios.m needs ARC"
#endif

typedef struct {
    // ARC releases these when they are set to nil, which close() does before the struct is freed
    AVURLAsset* asset;
    AVAssetTrack* track;
    AVAssetReader* reader;
    AVAssetReaderTrackOutput* output;
    CMSampleBufferRef next; // decoded, not on show yet
    uint8_t* pixels;        // the picture on show, RGBA from the top left
    int32_t width;
    int32_t height;
    double duration;
    VideoPlayer player;
    char audioPath[1024];
} AppleVideo;

// ===[ Reading ]===

// nil if there is none, or if the file is not a video at all
static AVAssetTrack* firstTrack(AVURLAsset* asset, AVMediaType type) {
    __block AVAssetTrack* track = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [asset loadTracksWithMediaType:type completionHandler:^(NSArray<AVAssetTrack*>* tracks, NSError* error) {
        track = tracks.firstObject;
        dispatch_semaphore_signal(done);
    }];
    // The game waits for the file, as it does for every other file. The limit is only there so that a broken one cannot hang the app.
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) return nil;
    return track;
}

static AVAssetReader* startedReader(AVURLAsset* asset, AVAssetReaderTrackOutput* output, double seconds) {
    NSError* error = nil;
    AVAssetReader* reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    if (reader != nil && [reader canAddOutput:output]) {
        [reader addOutput:output];
        reader.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(seconds, 60000), kCMTimePositiveInfinity);
        if ([reader startReading]) return reader;
        error = reader.error;
    }
    logWarn("Video: cannot read: %s\n", error != nil ? error.localizedDescription.UTF8String : "unsupported track");
    return nil;
}

static void dropNext(AppleVideo* v) {
    if (v->next != NULL) CFRelease(v->next);
    v->next = NULL;
}

static bool sourceStart(void* source, double seconds) {
    AppleVideo* v = (AppleVideo*) source;
    @autoreleasepool {
        dropNext(v);
        [v->reader cancelReading];
        v->output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:v->track
            outputSettings:@{ (__bridge NSString*) kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA) }];
        v->output.alwaysCopiesSampleData = NO;
        v->reader = startedReader(v->asset, v->output, seconds);
    }
    return v->reader != nil;
}

static VideoSourceResult sourceFetch(void* source, double* seconds) {
    AppleVideo* v = (AppleVideo*) source;
    dropNext(v);
    if (v->reader == nil) return VIDEO_SOURCE_ERROR;
    @autoreleasepool {
        CMSampleBufferRef sample;
        while ((sample = [v->output copyNextSampleBuffer]) != NULL) {
            if (CMSampleBufferGetImageBuffer(sample) != NULL) { // a marker has no picture
                v->next = sample;
                *seconds = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample));
                return VIDEO_SOURCE_OK;
            }
            CFRelease(sample);
        }
        if (v->reader.status == AVAssetReaderStatusCompleted) return VIDEO_SOURCE_END;
        logWarn("Video: reading stopped: %s\n", v->reader.error != nil ? v->reader.error.localizedDescription.UTF8String : "no reason given");
    }
    return VIDEO_SOURCE_ERROR;
}

static void sourceShow(void* source) {
    AppleVideo* v = (AppleVideo*) source;
    CVPixelBufferRef picture = v->next != NULL ? CMSampleBufferGetImageBuffer(v->next) : NULL;
    if (picture != NULL && CVPixelBufferGetPixelFormatType(picture) == kCVPixelFormatType_32BGRA
        && CVPixelBufferGetWidth(picture) == (size_t) v->width && CVPixelBufferGetHeight(picture) == (size_t) v->height
        && CVPixelBufferLockBaseAddress(picture, kCVPixelBufferLock_ReadOnly) == kCVReturnSuccess) {
        const uint8_t* rows = (const uint8_t*) CVPixelBufferGetBaseAddress(picture);
        size_t stride = CVPixelBufferGetBytesPerRow(picture);
        for (int32_t y = 0; y < v->height && rows != NULL; y++) {
            const uint8_t* from = rows + (size_t) y * stride;
            uint8_t* to = v->pixels + (size_t) y * (size_t) v->width * 4;
            for (int32_t x = 0; x < v->width; x++, from += 4, to += 4) {
                to[0] = from[2];
                to[1] = from[1];
                to[2] = from[0];
                to[3] = 255;
            }
        }
        CVPixelBufferUnlockBaseAddress(picture, kCVPixelBufferLock_ReadOnly);
    }
    dropNext(v);
}

static const VideoSource appleSource = { sourceStart, sourceFetch, sourceShow };

// ===[ Decoder ]===

static bool appleInit(void) { return true; }
static void appleQuit(VideoDecoder* decoder) {}

static void appleClose(VideoDecoder* decoder) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    dropNext(v);
    [v->reader cancelReading];
    v->reader = nil;
    v->output = nil;
    v->track = nil;
    v->asset = nil;
    free(v->pixels);
    v->pixels = NULL;
    v->width = 0;
    v->height = 0;
    v->duration = 0;
    VideoPlayer_init(&v->player, &appleSource, v, 0, 0);
}

static bool openFile(AppleVideo* v, const char* path) {
    NSString* name = path != NULL ? [NSString stringWithUTF8String:path] : nil;
    if (name == nil || ![[NSFileManager defaultManager] fileExistsAtPath:name]) {
        logWarn("Video: no such file\n");
        return false;
    }
    v->asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:name] options:nil];
    v->track = firstTrack(v->asset, AVMediaTypeVideo);
    if (v->track == nil) {
        logWarn("Video: no picture that iOS can decode\n");
        return false;
    }
    double end = CMTimeGetSeconds(CMTimeRangeGetEnd(v->track.timeRange));
    double rate = v->track.nominalFrameRate;
    VideoPlayer_init(&v->player, &appleSource, v, end, rate > 0 ? 1 / rate : 0);
    v->duration = v->player.endSeconds;

    // The first picture tells the real size, and whether the file can be played at all
    if (!sourceStart(v, 0) || sourceFetch(v, &v->player.nextSeconds) != VIDEO_SOURCE_OK) return false;
    CVPixelBufferRef picture = CMSampleBufferGetImageBuffer(v->next);
    size_t width = CVPixelBufferGetWidth(picture), height = CVPixelBufferGetHeight(picture);
    if (width == 0 || height == 0 || width > 8192 || height > 8192) return false;
    v->player.hasNext = true;
    v->width = (int32_t) width;
    v->height = (int32_t) height;
    v->pixels = (uint8_t*) safeCalloc(width * height, 4);
    return true;
}

static bool appleOpen(VideoDecoder* decoder, const char* path) {
    @autoreleasepool {
        if (openFile((AppleVideo*) decoder->impl, path)) return true;
    }
    appleClose(decoder);
    return false;
}

// Decodes the whole sound at once.
// shortcut: this blocks the frame that opens the video, stream it if a long video makes the start hang
static bool writeSound(AppleVideo* v, FILE* file) {
    AVAssetTrack* track = firstTrack(v->asset, AVMediaTypeAudio);
    if (track == nil) return false; // a silent video
    AVAssetReaderTrackOutput* output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{
        AVFormatIDKey: @(kAudioFormatLinearPCM), AVSampleRateKey: @(VIDEO_WAV_RATE), AVNumberOfChannelsKey: @2,
        AVLinearPCMBitDepthKey: @16, AVLinearPCMIsFloatKey: @NO, AVLinearPCMIsBigEndianKey: @NO, AVLinearPCMIsNonInterleaved: @NO }];
    output.alwaysCopiesSampleData = NO;
    AVAssetReader* reader = startedReader(v->asset, output, 0);
    if (reader == nil) return false;

    uint8_t header[44] = {0};
    bool ok = fwrite(header, 1, sizeof(header), file) == sizeof(header);
    uint32_t total = 0;
    uint8_t chunk[16384];
    CMSampleBufferRef sample;
    while (ok && (sample = [output copyNextSampleBuffer]) != NULL) {
        CMBlockBufferRef data = CMSampleBufferGetDataBuffer(sample);
        size_t length = data != NULL ? CMBlockBufferGetDataLength(data) : 0;
        for (size_t at = 0; at < length && ok; ) {
            size_t part = length - at < sizeof(chunk) ? length - at : sizeof(chunk);
            ok = CMBlockBufferCopyDataBytes(data, at, part, chunk) == kCMBlockBufferNoErr && fwrite(chunk, 1, part, file) == part;
            at += part;
            total += (uint32_t) part;
        }
        CFRelease(sample);
    }
    if (reader.status == AVAssetReaderStatusFailed) logWarn("Video: the sound breaks off: %s\n", reader.error.localizedDescription.UTF8String);
    [reader cancelReading];
    VideoPlayer_wavHeader(header, total);
    return ok && total > 0 && fseek(file, 0, SEEK_SET) == 0 && fwrite(header, 1, sizeof(header), file) == sizeof(header);
}

static bool appleExtractAudio(VideoDecoder* decoder, Runner* runner, const char* path) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    if (v->asset == nil) return false;
    @autoreleasepool {
        NSString* name = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bs_video.wav"];
        snprintf(v->audioPath, sizeof(v->audioPath), "%s", name.fileSystemRepresentation);
        FILE* file = fopen(v->audioPath, "wb");
        bool ok = file != NULL && writeSound(v, file);
        if (file != NULL && fclose(file) != 0) ok = false;
        if (!ok) remove(v->audioPath);
        return ok;
    }
}

static bool appleIsRunning(VideoDecoder* decoder) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    return v->pixels != NULL && !v->player.finished;
}

static bool appleIsPaused(VideoDecoder* decoder) { return ((AppleVideo*) decoder->impl)->player.paused; }
static void applePause(VideoDecoder* decoder) { ((AppleVideo*) decoder->impl)->player.paused = true; }
static void appleResume(VideoDecoder* decoder) { ((AppleVideo*) decoder->impl)->player.paused = false; }
static void appleSetLoop(VideoDecoder* decoder, bool loop) { ((AppleVideo*) decoder->impl)->player.loop = loop; }
static void appleSetMasterClock(VideoDecoder* decoder, double seconds) { ((AppleVideo*) decoder->impl)->player.sound = seconds; }

static int32_t appleUpdate(VideoDecoder* decoder) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    return v->pixels != NULL ? VideoPlayer_update(&v->player, nowNanos()) : VIDEO_FRAME_NONE;
}

static void appleDraw(VideoDecoder* decoder, Runner* runner, int32_t surfaceId) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    if (v->pixels == NULL || runner->renderer == NULL || runner->renderer->vtable->surfaceUploadPixels == NULL) return;
    runner->renderer->vtable->surfaceUploadPixels(runner->renderer, surfaceId, v->width, v->height, v->pixels);
}

static void appleSeek(VideoDecoder* decoder, double seconds) {
    AppleVideo* v = (AppleVideo*) decoder->impl;
    if (v->pixels != NULL) VideoPlayer_seek(&v->player, seconds);
}

static double appleDuration(VideoDecoder* decoder) { return ((AppleVideo*) decoder->impl)->duration; }
static double applePosition(VideoDecoder* decoder) { return ((AppleVideo*) decoder->impl)->player.shownSeconds; }
static int32_t appleWidth(VideoDecoder* decoder) { return ((AppleVideo*) decoder->impl)->width; }
static int32_t appleHeight(VideoDecoder* decoder) { return ((AppleVideo*) decoder->impl)->height; }

static VideoDecoderVtable appleVtable = {
    .init = appleInit,
    .quit = appleQuit,
    .open = appleOpen,
    .close = appleClose,
    .extractAudio = appleExtractAudio,
    .isRunning = appleIsRunning,
    .isPaused = appleIsPaused,
    .pause = applePause,
    .resume = appleResume,
    .setLoop = appleSetLoop,
    .setMasterClock = appleSetMasterClock,
    .update = appleUpdate,
    .draw = appleDraw,
    .duration = appleDuration,
    .position = applePosition,
    .width = appleWidth,
    .height = appleHeight,
    .seek = appleSeek,
};

VideoDecoder* VideoDecoder_createBackend(void) {
    VideoDecoder* decoder = (VideoDecoder*) safeCalloc(1, sizeof(VideoDecoder));
    AppleVideo* v = (AppleVideo*) safeCalloc(1, sizeof(AppleVideo)); // all zero is a valid nil for ARC
    decoder->vtable = &appleVtable;
    decoder->impl = v;
    decoder->audioPath = v->audioPath;
    return decoder;
}

// ===[ Self-test ]===

#define TEST_W 320
#define TEST_H 240
#define TEST_FRAMES 30
#define TEST_CHUNK (VIDEO_WAV_RATE / TEST_FRAMES)

static bool waitReady(AVAssetWriterInput* input) {
    for (int i = 0; i < 2000 && !input.readyForMoreMediaData; i++) usleep(1000);
    return input.readyForMoreMediaData;
}

// The top half is red. The bottom half is blue in the first half second, then green.
static CVPixelBufferRef testPicture(int frame) {
    CVPixelBufferRef picture = NULL;
    if (CVPixelBufferCreate(kCFAllocatorDefault, TEST_W, TEST_H, kCVPixelFormatType_32BGRA, NULL, &picture) != kCVReturnSuccess) return NULL;
    CVPixelBufferLockBaseAddress(picture, 0);
    uint8_t* rows = (uint8_t*) CVPixelBufferGetBaseAddress(picture);
    size_t stride = CVPixelBufferGetBytesPerRow(picture);
    for (int y = 0; y < TEST_H; y++) {
        for (int x = 0; x < TEST_W; x++) {
            uint8_t* p = rows + (size_t) y * stride + (size_t) x * 4;
            bool top = y < TEST_H / 2, late = frame >= TEST_FRAMES / 2;
            p[0] = !top && !late ? 255 : 0;
            p[1] = !top && late ? 255 : 0;
            p[2] = top ? 255 : 0;
            p[3] = 255;
        }
    }
    CVPixelBufferUnlockBaseAddress(picture, 0);
    return picture;
}

static CMSampleBufferRef testSound(int frame, CMAudioFormatDescriptionRef format) {
    int16_t samples[TEST_CHUNK * 2];
    for (int i = 0; i < TEST_CHUNK; i++) samples[i * 2] = samples[i * 2 + 1] = (int16_t) (8000 * sin((frame * TEST_CHUNK + i) * 2 * M_PI * 440 / VIDEO_WAV_RATE));
    CMBlockBufferRef data = NULL;
    CMSampleBufferRef sound = NULL;
    if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, sizeof(samples), kCFAllocatorDefault, NULL, 0, sizeof(samples), kCMBlockBufferAssureMemoryNowFlag, &data) != kCMBlockBufferNoErr) return NULL;
    if (CMBlockBufferReplaceDataBytes(samples, data, 0, sizeof(samples)) == kCMBlockBufferNoErr)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(kCFAllocatorDefault, data, format, TEST_CHUNK, CMTimeMake((int64_t) frame * TEST_CHUNK, VIDEO_WAV_RATE), NULL, &sound);
    CFRelease(data);
    return sound;
}

static NSString* writeTestClip(NSURL* url) {
    NSError* error = nil;
    AVAssetWriter* writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:&error];
    if (writer == nil) return [NSString stringWithFormat:@"no writer: %@", error];
    AVAssetWriterInput* video = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @TEST_W, AVVideoHeightKey: @TEST_H }];
    AVAssetWriterInput* audio = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:@{
        AVFormatIDKey: @(kAudioFormatMPEG4AAC), AVSampleRateKey: @(VIDEO_WAV_RATE), AVNumberOfChannelsKey: @2, AVEncoderBitRateKey: @128000 }];
    AVAssetWriterInputPixelBufferAdaptor* adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:video sourcePixelBufferAttributes:nil];
    if (![writer canAddInput:video]) return @"the writer takes no H.264";
    [writer addInput:video];
    if (![writer canAddInput:audio]) return @"the writer takes no AAC";
    [writer addInput:audio];
    if (![writer startWriting]) return [NSString stringWithFormat:@"startWriting: %@", writer.error];
    [writer startSessionAtSourceTime:kCMTimeZero];

    AudioStreamBasicDescription pcm = {0};
    pcm.mSampleRate = VIDEO_WAV_RATE;
    pcm.mFormatID = kAudioFormatLinearPCM;
    pcm.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
    pcm.mBytesPerPacket = 4;
    pcm.mFramesPerPacket = 1;
    pcm.mBytesPerFrame = 4;
    pcm.mChannelsPerFrame = 2;
    pcm.mBitsPerChannel = 16;
    CMAudioFormatDescriptionRef format = NULL;
    if (CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &pcm, 0, NULL, 0, NULL, NULL, &format) != noErr) return @"no audio format";

    bool ok = true;
    for (int i = 0; i < TEST_FRAMES && ok; i++) {
        CVPixelBufferRef picture = testPicture(i);
        CMSampleBufferRef sound = testSound(i, format);
        ok = picture != NULL && sound != NULL && waitReady(video) && [adaptor appendPixelBuffer:picture withPresentationTime:CMTimeMake(i, TEST_FRAMES)]
            && waitReady(audio) && [audio appendSampleBuffer:sound];
        if (picture != NULL) CFRelease(picture);
        if (sound != NULL) CFRelease(sound);
    }
    CFRelease(format);
    if (!ok) {
        NSString* text = [NSString stringWithFormat:@"append: %@", writer.error];
        [writer cancelWriting];
        return text;
    }
    [video markAsFinished];
    [audio markAsFinished];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) != 0) return @"finishWriting takes too long";
    return writer.status == AVAssetWriterStatusCompleted ? nil : [NSString stringWithFormat:@"finishWriting: %@", writer.error];
}

// The sound says where the video is. After a seek or a loop it is only believed once it has been near the new place.
static int32_t testUpdate(VideoDecoder* d, double seconds) {
    d->vtable->setMasterClock(d, seconds);
    return d->vtable->update(d);
}

static bool testColour(AppleVideo* v, int y, int channel) {
    const uint8_t* p = v->pixels + ((size_t) y * TEST_W + TEST_W / 2) * 4;
    return p[channel] > 170 && p[(channel + 1) % 3] < 90 && p[(channel + 2) % 3] < 90 && p[3] == 255;
}

static NSString* playTestClip(VideoDecoder* d, const char* path) {
    const VideoDecoderVtable* t = d->vtable;
    AppleVideo* v = (AppleVideo*) d->impl;
    if (!t->open(d, path)) return @"the clip does not open";
    if (t->width(d) != TEST_W || t->height(d) != TEST_H) return [NSString stringWithFormat:@"size %dx%d", t->width(d), t->height(d)];
    if (fabs(t->duration(d) - 1) > 0.1) return [NSString stringWithFormat:@"duration %f", t->duration(d)];
    if (!t->isRunning(d)) return @"not running after open";

    if (testUpdate(d, 0) != VIDEO_FRAME_READY) return @"no first picture";
    if (!testColour(v, 20, 0) || !testColour(v, TEST_H - 20, 2)) return @"wrong colours at the start (top red, bottom blue expected)";
    if (testUpdate(d, 0.75) != VIDEO_FRAME_READY || !testColour(v, TEST_H - 20, 1)) return @"wrong picture at 0.75 s (bottom green expected)";
    if (fabs(t->position(d) - 0.75) > 0.1) return [NSString stringWithFormat:@"position %f instead of 0.75", t->position(d)];
    t->pause(d);
    if (testUpdate(d, 0.9) != VIDEO_FRAME_HELD) return @"does not pause";
    t->seek(d, 0.2);
    if (testUpdate(d, 0.2) != VIDEO_FRAME_READY || !testColour(v, TEST_H - 20, 2)) return @"wrong picture after seeking to 0.2 s (bottom blue expected)";
    t->resume(d);

    t->setLoop(d, true);
    testUpdate(d, 0.2);
    if (testUpdate(d, 2) != VIDEO_FRAME_LOOPED || !testColour(v, TEST_H - 20, 2) || !t->isRunning(d)) return @"does not loop";
    t->setLoop(d, false);
    testUpdate(d, 0);
    testUpdate(d, 2);
    if (t->isRunning(d)) return @"does not end";

    if (!t->extractAudio(d, NULL, path)) return @"no sound";
    NSData* wav = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:d->audioPath]];
    remove(d->audioPath);
    double seconds = ((double) wav.length - 44) / (VIDEO_WAV_RATE * 4);
    if (fabs(seconds - 1) > 0.1) return [NSString stringWithFormat:@"%f s of sound", seconds];
    const int16_t* samples = (const int16_t*) ((const uint8_t*) wav.bytes + 44);
    int peak = 0;
    for (NSUInteger i = 0; i < (wav.length - 44) / 2; i++) if (abs(samples[i]) > peak) peak = abs(samples[i]);
    if (peak < 4000 || peak > 16000) return [NSString stringWithFormat:@"sound peak %d, 8000 expected", peak];
    t->close(d);
    if (t->isRunning(d) || t->update(d) != VIDEO_FRAME_NONE) return @"still running after close";
    return nil;
}

const char* bs_video_self_test(void) {
    static char result[512];
    @autoreleasepool {
        NSString* folder = NSTemporaryDirectory();
        NSString* clip = [folder stringByAppendingPathComponent:@"bs_video_test.mp4"];
        NSString* junk = [folder stringByAppendingPathComponent:@"bs_video_junk.mp4"];
        [[NSFileManager defaultManager] removeItemAtPath:clip error:nil];
        VideoDecoder* d = VideoDecoder_createBackend();

        NSString* problem = writeTestClip([NSURL fileURLWithPath:clip]);
        if (problem == nil) problem = playTestClip(d, clip.fileSystemRepresentation);
        if (problem == nil && d->vtable->open(d, "/nonexistent.mp4")) problem = @"opens a missing file";
        [[@"not a video" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:junk atomically:YES];
        if (problem == nil && d->vtable->open(d, junk.fileSystemRepresentation)) problem = @"opens junk";

        d->vtable->close(d);
        free(d->impl);
        free(d);
        [[NSFileManager defaultManager] removeItemAtPath:clip error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:junk error:nil];
        snprintf(result, sizeof(result), problem == nil ? "pass" : "FAIL: %s", problem.UTF8String);
    }
    return result;
}
