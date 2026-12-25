#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Implementacion interna del decodificador C (FFmpeg o miniaudio). */
typedef struct ch_inner_decoder ch_inner_decoder;

ch_inner_decoder* ch_inner_decode_open(const char* path, uint32_t out_rate, uint32_t out_channels);
uint64_t ch_inner_decode_read(ch_inner_decoder* decoder, float* out, uint64_t frames);
int32_t ch_inner_decode_seek_frame(ch_inner_decoder* decoder, uint64_t frame);
double ch_inner_decode_duration(ch_inner_decoder* decoder);
const char* ch_inner_decode_title(ch_inner_decoder* decoder);
const char* ch_inner_decode_artist(ch_inner_decoder* decoder);
const char* ch_inner_decode_album(ch_inner_decoder* decoder);
const char* ch_inner_decode_tag(ch_inner_decoder* decoder, const char* key);
const uint8_t* ch_inner_decode_cover(ch_inner_decoder* decoder, uint64_t* size);
uint32_t ch_inner_decode_cover_count(ch_inner_decoder* decoder);
const uint8_t* ch_inner_decode_cover_at(ch_inner_decoder* decoder, uint32_t index, uint64_t* size);
void ch_inner_decode_close(ch_inner_decoder* decoder);
const char* ch_inner_decode_last_error(void);

#ifdef __cplusplus
}
#endif
