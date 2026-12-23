# dr-video: ready on Linux. The iOS decoder has NEVER been compiled with Xcode or run. Nothing is tested with DELTARUNE.

## The lead must do (I left these files alone)
1. `tools/make_xcodeproj.py`: add `'CoreMedia', 'CoreVideo'` to `FRAMEWORKS`, run it again. Without this, expect undefined `_CM...`/`_CV...` symbols (the Engine target has modules off, so nothing links them by itself).
2. `Engine/src/ios/bs_bridge.c` (bridge owner): `#include "video.h"` and `Video_close(runner);` in `bs_stop`, before the audio system is destroyed. Video state is global: without it a chapter switch during a video keeps a dead decoder. It may be called with no video open.
3. `App/Shell/Undertale-Bridging-Header.h`: `#import "video_ios.h"`, then in a `#if DEBUG` launch argument: `print("VIDEO SELF-TEST:", String(cString: bs_video_self_test()))`. Run it in the cloud Simulator with no game running. It must print `pass`; otherwise the text after `FAIL:` names the step.

`bs_audio_suspend`/`bs_audio_resume` need NO video call: the picture follows the sound position, a gap longer than 0.1 s counts as 0.1 s, and a reader that iOS killed in the background is reopened at the same place (30 tries, then the end event).

## Done
- `tools/inspect_game.py` (+ `shader_check.c`, `test_inspect_game.py`): `python3 -I tools/inspect_game.py <data.win or game folder> [--shaders folder]`. When his files arrive, run this first.
- Built-ins in `vm_builtins.c`: `json_stringify` (prettify, filter), `texturegroup_load/get_names/get_sprites/get_fonts/get_tilesets`, `texture_is_ready`, `shader_set_uniform_matrix(_array)`, `video_seek_to`.
- iOS video: `src/ios/video_ios.m` replaces `null_video.c` in `sources.txt`; `BUTTERSCOTCH_VIDEO_NULL` is gone there (no source reads it). Timing, end, loop, seek and retry are in `src/video/video_player.c`, plain C, tested here. The sound goes to a temporary WAV that the engine's mixer plays as a stream, so the app's volumes apply.
- Missing or unreadable video: `video_start` then `video_end` are still sent, as with the null decoder.
- Fixed on the way: each video leaked a surface; opening a second video over a first one that fails left the first "running".

## No-ops: registered, log "Stubbed" once per caller, do nothing
- All 14 effect functions: `fx_create` and `layer_get_fx` give -1, `fx_get_parameter(_names/s)` give undefined / [] / {}, `layer_fx_is_enabled` and `fx_get_single_layer` false; `fx_get_name`, `fx_set_*`, `layer_set_fx`, `layer_clear_fx`, `layer_enable_fx` undefined. Filters are not drawn.
- `gamepad_set_vibration`: needs a rumble call from Swift through the bridge.
- `texturegroup_unload`, `texturegroup_set_mode`: pages stay loaded. For the GL owner: a "drop this page" call in the renderer would make unload real.
- `texturegroup_load` does not log: it only checks the name, because pages load on first draw (a possible hitch there).

## Evidence
- `make -C Engine/linux-harness OUT=/tmp/drs SAN=1 /tmp/drs/builtins && /tmp/drs/builtins data.win /abs/saves /abs/out`: "all passed", no ASan/UBSan report. Uses a made-up decoder: 1 s clip ends after 1.09 s, upright, sound at 790 ms when the picture is at 767, plus seek, pause, loop, reopen, broken file.
- `python3 tools/test_inspect_game.py /tmp/drv/builtins /tmp/g/data.win`: the made-up WAD 17 file reads the same in the tool and in the engine's parser; on Undertale the tool and the VM list the same 9 missing functions; 4000 damaged files, no crash.
- Undertale, 400 frames, old and new build: frames 50 and 150 identical, same unknown functions, 0 GL errors. Frame 399 differs, but it also differs between two runs of the new build, so it proves nothing.
- `video_ios.m` passes a clang ARC type check against stubs I wrote, not Apple's headers.

## Not tested or not certain
- Everything Apple: compiling, linking, decoding, sync on a device, background and phone calls. Checked in Apple's pages: AVAssetReader, its timeRange and copyNextSampleBuffer, loadTracks, the writer calls, the CMBlockBuffer and CMAudioSampleBuffer creators. CoreVideo calls, CMAudioFormatDescriptionCreate and the settings keys are from memory.
- The whole sound is decoded when the video opens: a long video may hitch at the start.
- File names are case-sensitive on iPhones: `Vid.mp4` versus `vid.mp4` in the code would be "missing".
- The GameMaker manual was only partly reachable. Confirmed: json_stringify and its data table, group status values, video_seek_to, layer_get_fx = -1; vibration and shader_set_uniform_matrix in copies of older manuals. From memory: the 0/-1 of texturegroup_load/unload, `fx_create` = -1, the other effect functions.
- `video_get_status` (not mine, unchanged) answers 0 playing / 1 not. I remember GameMaker's constants as 0 closed, 1 preparing, 2 playing, 3 paused. If Chapter 3 or 5 hangs or skips at a video, look there first.
- `json_stringify`: an int64 beyond 2^53 is a plain number, not GameMaker's `@i64@` form; `json_parse` does not turn `@@nan$$` back into NaN.
- Still unregistered (GameMaker functions I remember, not looked up): `video_get_volume`, `video_is_looping`, `texture_prefetch`, `texture_flush`. The inspector lists them if the game uses them.
