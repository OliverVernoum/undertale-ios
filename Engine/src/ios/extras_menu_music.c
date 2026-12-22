// One looping .ogg for the app's own menus, played while no game runs. Same rule as the game's audio: the app owns the AVAudioSession.
#include "bs_bridge.h"
#include "miniaudio.h"
#include "log.h"

static ma_device gDevice;
static ma_decoder gDecoder;
static bool gPlaying;

static void fill(ma_device* device, void* output, const void* input, ma_uint32 frames) {
    (void) device; (void) input;
    ma_data_source_read_pcm_frames(&gDecoder, output, frames, NULL); // the buffer starts silent
}

bool bs_menu_music_start(const char* oggPath, float volume) {
    bs_menu_music_stop();
    if (bs_is_running()) return false;
    ma_decoder_config format = ma_decoder_config_init(ma_format_f32, 2, 48000);
    if (ma_decoder_init_file(oggPath, &format, &gDecoder) != MA_SUCCESS) return false;
    ma_data_source_set_looping(&gDecoder, MA_TRUE);

    ma_context_config context = ma_context_config_init();
    context.coreaudio.sessionCategory = ma_ios_session_category_none;
    context.coreaudio.noAudioSessionActivate = MA_TRUE;
    context.coreaudio.noAudioSessionDeactivate = MA_TRUE;
    ma_device_config config = ma_device_config_init(ma_device_type_playback);
    config.playback.format = ma_format_f32;
    config.playback.channels = 2;
    config.sampleRate = 48000;
    config.dataCallback = fill;
    if (ma_device_init_ex(NULL, 0, &context, &config, &gDevice) != MA_SUCCESS) {
        ma_decoder_uninit(&gDecoder);
        return false;
    }
    gPlaying = true;
    bs_menu_music_volume(volume);
    if (ma_device_start(&gDevice) == MA_SUCCESS) return true;
    logWarn("Menu music: the audio device did not start\n");
    bs_menu_music_stop();
    return false;
}

void bs_menu_music_volume(float volume) {
    if (gPlaying) ma_device_set_master_volume(&gDevice, volume < 0 ? 0 : volume > 1 ? 1 : volume);
}

void bs_menu_music_stop(void) {
    if (!gPlaying) return;
    gPlaying = false;
    ma_device_uninit(&gDevice); // waits for the callback
    ma_decoder_uninit(&gDecoder);
}
