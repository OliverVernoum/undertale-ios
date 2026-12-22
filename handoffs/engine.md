# engine: ready (Linux-verified; never compiled with Xcode or run on iOS)

## Files
- `Engine/src/ios/bs_bridge.c`: the bs_* API (header unchanged). Also holds the stb_image / stb_image_write implementations.
- `Engine/src/ios/ma_audio_ios.m`: miniaudio as Objective-C; listed instead of `src/audio/miniaudio/ma_audio_system.c`. Never compile both.
- `Engine/include-ios/GLES3/gl3.h`: forwards to `<OpenGLES/ES3/gl.h>`. The only shim needed.
- `Engine/sources.txt`: 96 files, then `[include]` and `[defines]`.
- `Engine/linux-harness/{Makefile,main.c}`: `make OUT=/tmp/x [SAN=1]`, usage at the top of main.c.
- Edits to existing sources:
  - `src/gl/gl_renderer.{c,h}`, `src/gl_common/{gl_common.c,gl_common.h,gl_wrappers.h}`: 8 guards `__ANDROID__` -> `ENABLE_GLES`. No source read ENABLE_GLES, so iOS would have fallen through to desktop glad. Android's CMake defines both.
  - `src/audio/miniaudio/ma_audio_system.c`: `ma_device_init_ex` with a context config, see Audio.

## Xcode settings for the lead
- Everything in sources.txt. `GCC_C_LANGUAGE_STANDARD=gnu17`. The `.m` passes the stub syntax check with and without ARC.
- Add define `GLES_SILENCE_DEPRECATION`. Add `OTHER_CFLAGS=-ffp-contract=off` (what the harness was tested with). Do not add `-ffast-math`.
- Suggested `USE_HEADERMAP=NO` (many short header names: log.h, random.h, core.h).
- Frameworks: OpenGLES, AVFoundation, AudioToolbox, CoreAudio, Foundation. No ffmpeg, glad or tinyfd.

## Rules for the shell
- Keep the SAME FBO id for the whole bs_start...bs_stop; on resize reallocate only its renderbuffer. It must be single-sample RGBA8 (the frame arrives by glBlitFramebuffer).
- Activate the AVAudioSession before bs_start and before bs_audio_resume: miniaudio no longer does, and a failed device start is silent.
- miniaudio itself stops the device when an interruption begins but does not restart it: call bs_audio_resume when it ends.
- BS_FRAME_EXIT (Escape held about 20 steps in play, at once in the name menu; game_end; game_change): call bs_stop.
- bs_target_hz returns 30 when nothing runs. bs_set_master_volume works before bs_start and survives restarts.

## Findings
- os_type: the engine only reports it to GML. In this data.win the script code compares it with 0 (Windows), 12 (Vita) and 14 (PS4). Windows gives `global.osflavor=1`, Vita/PS4 give 4, anything else 2. We report Windows.
- Host FBO: no hard-coded `glBindFramebuffer(..., 0)` on the compiled paths; all use hostFramebuffer or a saved binding.
- GL: only ES 3.0 core functions are referenced (sources compile against gl3.h alone). No glPolygonMode, GL_BGRA or swizzle. This data.win has 0 shaders, so only the engine's `#version 300 es` highp shader is used. Pages loaded in testing were at most 1024x2048.
- Audio: there is no MA_NO_AVFOUNDATION macro in miniaudio 0.11.25; the switches are runtime fields (sessionCategory none, noAudioSessionActivate, noAudioSessionDeactivate). Plain ma_device_init(NULL) forces Playback and activates the session on iOS.
- Master volume is set on the ma_device, because the game can overwrite the engine gain with audio_master_gain.
- Forbidden APIs: no fork/exec/system/popen/JIT. miniaudio's dlopen wrappers are compiled but its iOS Core Audio branch does not call them.
- bs_probe walks the whole chunk table because DataWin_parse calls exit()/abort() on bad files; bs_start refuses whatever the probe refuses.
- Fixed versus Android: null check before use in step, and OverlayFileSystem freed on stop (Android leaks it).

## Evidence (outputs in /tmp/engine, nothing from the game is in the project)
- `harness probe data.win dir`: passes, also under ASan/UBSan (missing, directory, 9 truncations, non-FORM, 2000 garbage files, wild name pointer/length, all calls without a runner).
- base.txt keys, 640x480, 900 frames: same rooms as desktop build-gl; frames 100/800/899 pixel-identical. Other frames differ in jittering letters, a one-character offset in the intro text and a fade level: the bridge does not set the seed that the desktop run does. Checked by eye.
- 2556x1179, 1179x2556, 1333x751: centred letterbox. 0 GL errors in every run, in a surfaceless ES context (nothing behind FBO 0), host FBO id 8.
- Played to the first SAVE point: file0, file9 and undertale.ini written to savesPath. New process: Continue loads room_ruins1; same after bs_stop and a second bs_start, with a suspend/resume in each. A 3x start/stop run also ended cleanly.
- Audio through a PulseAudio null sink: RMS about 3300 at volume 1, 830 at 0.25, 0 at 0; silent during a 1 s suspend, back after resume.
- ASan/UBSan over the Flowey battle and the save, and a 2x start/stop: no memory errors. UBSan reports 2 upstream items, left alone: qsort(NULL, 0) runner.c:2482 and a negative left shift opword.h:35. LSan: 96 bytes, no engine frame in the stacks.
- `clang -target arm64-apple-ios17.0 -fsyntax-only`: 96/96 pass, BUT against musl libc headers, Khronos gl3.h and hand-written stubs for Foundation/AVFoundation/AudioToolbox/mach (/tmp/engine/stub).

## NOT tested
- Apple's real SDK headers, linking, Apple's GL driver and shader compiler, Core Audio output, interruptions and route changes, device speed and memory.
- Game content past the first save point. A file with valid chunk headers but corrupt contents can still abort the app, as can a GML show_error.
- The Android, web and console builds after the guard and audio edits.
