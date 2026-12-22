// miniaudio's Core Audio backend uses AVAudioSession on iOS, so it must be compiled as Objective-C.
// Compile this file INSTEAD of src/audio/miniaudio/ma_audio_system.c.
// The import comes first because stb_vorbis defines the macros L, C and R, which break Apple's headers.
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#include "../audio/miniaudio/ma_audio_system.c"
