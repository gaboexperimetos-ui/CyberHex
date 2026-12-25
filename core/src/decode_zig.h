#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Backend Zig basado en audiophile (FLAC/WAV/AIFF). */
typedef struct ch_zig_decoder ch_zig_decoder;

ch_zig_decoder* ch_zig_decode_open(const char* path, uint32_t out_rate, uint32_t out_channels);
uint64_t ch_zig_decode_read(ch_zig_decoder* decoder, float* out, uint64_t frames);
int32_t ch_zig_decode_seek_frame(ch_zig_decoder* decoder, uint64_t frame);
double ch_zig_decode_duration(ch_zig_decoder* decoder);
const char* ch_zig_decode_title(ch_zig_decoder* decoder);
const char* ch_zig_decode_artist(ch_zig_decoder* decoder);
const char* ch_zig_decode_album(ch_zig_decoder* decoder);
const char* ch_zig_decode_tag(ch_zig_decoder* decoder, const char* key);
const uint8_t* ch_zig_decode_cover(ch_zig_decoder* decoder, uint64_t* size);
uint32_t ch_zig_decode_cover_count(ch_zig_decoder* decoder);
const uint8_t* ch_zig_decode_cover_at(ch_zig_decoder* decoder, uint32_t index, uint64_t* size);
void ch_zig_decode_close(ch_zig_decoder* decoder);
const char* ch_zig_decode_last_error(void);

#ifdef __cplusplus
}
#endif
