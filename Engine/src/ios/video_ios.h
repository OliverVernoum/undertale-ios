// For the bridging header, so it must not pull in engine headers.
#ifndef VIDEO_IOS_H
#define VIDEO_IOS_H

// For debug builds: makes a one-second clip in the temporary folder, plays it through the decoder and deletes it.
// Returns "pass" or a text that starts with "FAIL". Takes a second or two. Does not touch a running game, but call it without one.
const char* _Nonnull bs_video_self_test(void);

#endif
