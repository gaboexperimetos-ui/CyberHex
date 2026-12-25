//! Describes the decoding state for IMA-ADPCM.
//!
//! [Reference](https://wiki.multimedia.cx/index.php/IMA_ADPCM)

const std = @import("std");
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

const ImaAdpcm = @This();

/// Signed integer values that dictate how the step index is updated
/// for each 4-bit nibble in the compressed stream.
const index_table = [_]i8{
    // zig fmt: off
    -1, -1, -1, -1, 2, 4, 6, 8,
    -1, -1, -1, -1, 2, 4, 6, 8,
    // zig fmt: on
};

/// Values that represent possible quantization step sizes, roughly
/// following an exponential curve, starting at 7 and increasing to 32,767.
const step_table = [89]i16{
    // zig fmt: off
    7,     8,     9,     10,    11,    12,    13,    14,    16,    17,
    19,    21,    23,    25,    28,    31,    34,    37,    41,    45,
    50,    55,    60,    66,    73,    80,    88,    97,    107,   118,
    130,   143,   157,   173,   190,   209,   230,   253,   279,   307,
    337,   371,   408,   449,   494,   544,   598,   658,   724,   796,
    876,   963,   1060,  1166,  1282,  1411,  1552,  1707,  1878,  2066,
    2272,  2499,  2749,  3024,  3327,  3660,  4026,  4428,  4871,  5358,
    5894,  6484,  7132,  7845,  8630,  9493,  10442, 11487, 12635, 13899,
    15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
    // zig fmt: on
};

/// An empty `ImaAdpcm` struct initialized to all zero values.
pub const empty: ImaAdpcm = .{
    .predictor = 0,
    .step_index = 0,
};

/// The current predictor value to apply to the next sample.
predictor: i32,
/// The current step index.
step_index: i32,

/// Decodes a 16-bit sample from the given 4-bit nibble.
///
/// * `nibble` - The 4-bit nibble to decode.
///
/// Returns the decoded sample.
pub fn decodeNibble(self: *ImaAdpcm, nibble: u4) i16 {
    const step = step_table[@intCast(self.step_index)];
    // Isolate magnitude (lower 3 bits) and sign (bit 3)
    const delta = nibble & 7;
    const is_negative = (nibble & 8) != 0;

    // Compute the sample difference using basic integer math and bit shifts
    // https://wiki.multimedia.cx/index.php/IMA_ADPCM#Optimization
    var diff: i32 = step >> 3;
    if (delta & 4 != 0) diff += step;
    if (delta & 2 != 0) diff += (step >> 1);
    if (delta & 1 != 0) diff += (step >> 2);

    // Adjust the running predictor position
    if (is_negative) {
        self.predictor -= diff;
    } else {
        self.predictor += diff;
    }

    // Clamp the predictor to 16-bit signed PCM boundaries
    self.predictor = std.math.clamp(self.predictor, -32768, 32767);

    // Update and clamp the step index for the next sample
    self.step_index += index_table[delta];
    self.step_index = std.math.clamp(self.step_index, 0, 88);

    return @intCast(self.predictor);
}

/// Reads the block header from the given reader and updates the block state.
///
/// * `states` - Slice of states, 1 for each channel.
/// * `reader` - The reader providing the data.
/// * `endian` - The endianness of the data.
///
/// Returns the total number of bytes read.
pub fn update(states: []ImaAdpcm, reader: *Reader, endian: Endian) !usize {
    var bytes_read: usize = 0;
    for (states) |*state| {
        state.predictor = try reader.takeInt(i16, endian);
        state.step_index = try reader.takeByte();
        try reader.discardAll(1); // reserved
        bytes_read += 4;
    }
    return bytes_read;
}
