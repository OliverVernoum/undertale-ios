#include <stddef.h>
#include <stdint.h>
/// The songs of the games are Ogg Vorbis, which WebKit plays only on the newest macOS. The result is a wave file to free(), or NULL.
uint8_t *wav_from_ogg(const uint8_t *ogg, int size, size_t *length);
