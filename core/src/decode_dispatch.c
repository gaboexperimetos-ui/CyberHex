#define _DEFAULT_SOURCE 1

#include "decode.h"
#include "decode_inner.h"
#include "decode_zig.h"

#include <stdio.h>
#include <stdlib.h>

/* Enruta FLAC/WAV/AIFF al backend Zig (audiophile) y el resto al decodificador
 * C de siempre. Si el backend Zig no aplica (formato, tasa o canales) se usa
 * FFmpeg o miniaudio sin cambiar la API publica. */
struct ch_decoder {
    int is_zig;
    void* impl;
};

static char decoder_error[256];

static void set_error(const char* message) {
    snprintf(decoder_error, sizeof decoder_error, "%s", message != NULL ? message : "error desconocido");
}

ch_decoder* ch_decode_open(const char* path, uint32_t out_rate, uint32_t out_channels) {
    decoder_error[0] = '\0';
    if (path == NULL || out_rate == 0 || out_channels == 0) {
        set_error("parámetros de decodificación inválidos");
        return NULL;
    }

    struct ch_decoder* d = calloc(1, sizeof *d);
    if (d == NULL) {
        set_error("sin memoria para el decodificador");
        return NULL;
    }

    ch_zig_decoder* zig = ch_zig_decode_open(path, out_rate, out_channels);
    if (zig != NULL) {
        d->is_zig = 1;
        d->impl = zig;
        return d;
    }

    ch_inner_decoder* inner = ch_inner_decode_open(path, out_rate, out_channels);
    if (inner != NULL) {
        d->is_zig = 0;
        d->impl = inner;
        return d;
    }

    const char* msg = ch_inner_decode_last_error();
    if (msg == NULL || msg[0] == '\0') {
        msg = ch_zig_decode_last_error();
    }
    set_error(msg);
    free(d);
    return NULL;
}

uint64_t ch_decode_read(ch_decoder* d, float* out, uint64_t frames) {
    if (d == NULL) {
        return 0;
    }
    if (d->is_zig) {
        return ch_zig_decode_read((ch_zig_decoder*)d->impl, out, frames);
    }
    return ch_inner_decode_read((ch_inner_decoder*)d->impl, out, frames);
}

int32_t ch_decode_seek_frame(ch_decoder* d, uint64_t frame) {
    if (d == NULL) {
        return -1;
    }
    if (d->is_zig) {
        return ch_zig_decode_seek_frame((ch_zig_decoder*)d->impl, frame);
    }
    return ch_inner_decode_seek_frame((ch_inner_decoder*)d->impl, frame);
}

double ch_decode_duration(ch_decoder* d) {
    if (d == NULL) {
        return 0.0;
    }
    if (d->is_zig) {
        return ch_zig_decode_duration((ch_zig_decoder*)d->impl);
    }
    return ch_inner_decode_duration((ch_inner_decoder*)d->impl);
}

const char* ch_decode_title(ch_decoder* d) {
    if (d == NULL) {
        return "";
    }
    if (d->is_zig) {
        return ch_zig_decode_title((ch_zig_decoder*)d->impl);
    }
    return ch_inner_decode_title((ch_inner_decoder*)d->impl);
}

const char* ch_decode_artist(ch_decoder* d) {
    if (d == NULL) {
        return "";
    }
    if (d->is_zig) {
        return ch_zig_decode_artist((ch_zig_decoder*)d->impl);
    }
    return ch_inner_decode_artist((ch_inner_decoder*)d->impl);
}

const char* ch_decode_album(ch_decoder* d) {
    if (d == NULL) {
        return "";
    }
    if (d->is_zig) {
        return ch_zig_decode_album((ch_zig_decoder*)d->impl);
    }
    return ch_inner_decode_album((ch_inner_decoder*)d->impl);
}

const char* ch_decode_tag(ch_decoder* d, const char* key) {
    if (d == NULL || key == NULL) {
        return "";
    }
    if (d->is_zig) {
        return ch_zig_decode_tag((ch_zig_decoder*)d->impl, key);
    }
    return ch_inner_decode_tag((ch_inner_decoder*)d->impl, key);
}

const uint8_t* ch_decode_cover(ch_decoder* d, uint64_t* size) {
    if (d == NULL) {
        if (size != NULL) {
            *size = 0;
        }
        return NULL;
    }
    if (d->is_zig) {
        return ch_zig_decode_cover((ch_zig_decoder*)d->impl, size);
    }
    return ch_inner_decode_cover((ch_inner_decoder*)d->impl, size);
}

uint32_t ch_decode_cover_count(ch_decoder* d) {
    if (d == NULL) {
        return 0;
    }
    if (d->is_zig) {
        return ch_zig_decode_cover_count((ch_zig_decoder*)d->impl);
    }
    return ch_inner_decode_cover_count((ch_inner_decoder*)d->impl);
}

const uint8_t* ch_decode_cover_at(ch_decoder* d, uint32_t index, uint64_t* size) {
    if (d == NULL) {
        if (size != NULL) {
            *size = 0;
        }
        return NULL;
    }
    if (d->is_zig) {
        return ch_zig_decode_cover_at((ch_zig_decoder*)d->impl, index, size);
    }
    return ch_inner_decode_cover_at((ch_inner_decoder*)d->impl, index, size);
}

void ch_decode_close(ch_decoder* d) {
    if (d == NULL) {
        return;
    }
    if (d->is_zig) {
        ch_zig_decode_close((ch_zig_decoder*)d->impl);
    } else {
        ch_inner_decode_close((ch_inner_decoder*)d->impl);
    }
    free(d);
}

const char* ch_decode_last_error(void) {
    return decoder_error;
}
