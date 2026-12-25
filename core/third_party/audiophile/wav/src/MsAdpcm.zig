//! Describes the decoding state for Microsoft ADPCM.
//!
//! [Reference](https://wiki.multimedia.cx/index.php/Microsoft_ADPCM)

const std = @import("std");
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

const MsAdpcm = @This();

/// Fixed values used to adjust the quantizer step size based on the previous code.
const adaptation_table = [16]i32{
    230, 230, 230, 230, 307, 409, 512, 614,
    768, 614, 512, 409, 307, 230, 230, 230,
};

/// An empty `MsAdpcm` struct initialized to all zero values.
pub const empty: MsAdpcm = .{
    .delta = 0,
    .coeff1 = 0,
    .coeff2 = 0,
    .sample1 = 0,
    .sample2 = 0,
};

/// The delta between current and previous sample.
delta: i32,
/// Coefficient 1 for the current block.
coeff1: i32,
/// Coefficient 2 for the current block.
coeff2: i32,
/// Immediate previous sample.
sample1: i32,
// Two-samples-ago sample.
sample2: i32,

/// Decodes a 16-bit sample from the given 4-bit nibble.
///
/// * `nibble` - The 4-bit nibble to decode.
///
/// Returns the decoded sample.
pub fn decodeNibble(self: *MsAdpcm, nibble: u4) i16 {
    // Convert unsigned u4 nibble to signed 4-bit (-8 to +7)
    const signed_nibble: i32 = if (nibble >= 8)
        @as(i32, nibble) - 16
    else
        @as(i32, nibble);

    // Compute the linear prediction (division by 256 acts as the scaling step)
    const prediction = @divFloor(((self.sample1 * self.coeff1) + (self.sample2 * self.coeff2)), 256);
    var current_sample: i32 = prediction + (signed_nibble * self.delta);
    // Clamp to signed 16-bit boundaries
    current_sample = std.math.clamp(current_sample, -32768, 32767);

    // Rotate history registers
    self.sample2 = self.sample1;
    self.sample1 = current_sample;

    // Update adaptation delta for next iteration
    self.delta = @divFloor((self.delta * adaptation_table[nibble]), 256);
    if (self.delta < 16) self.delta = 16;

    return @intCast(current_sample);
}

/// Reads the block header from the given reader and updates the block state.
///
/// * `states` - Slice of states, 1 for each channel.
/// * `reader` - The reader providing the data.
/// * `endian` - The endianness of the data.
///
/// Returns the total number of bytes read.
pub fn update(states: []MsAdpcm, reader: *Reader, endian: Endian) Reader.Error!usize {
    const ms_coeff_table = [7][2]i16{
        .{ 256, 0 },
        .{ 512, -256 },
        .{ 0, 0 },
        .{ 192, 64 },
        .{ 240, 0 },
        .{ 460, -208 },
        .{ 392, -232 },
    };

    // Read coefficient indices
    for (states) |*state| {
        const index: u8 = @min(try reader.takeByte(), 6);
        state.coeff1 = ms_coeff_table[index][0];
        state.coeff2 = ms_coeff_table[index][1];
    }

    // Read initial deltas
    for (states) |*state| {
        state.delta = try reader.takeInt(i16, endian);
    }

    // Read sample 1 history
    for (states) |*state| {
        state.sample1 = try reader.takeInt(i16, endian);
    }

    // Read sample 2 history
    for (states) |*state| {
        state.sample2 = try reader.takeInt(i16, endian);
    }

    // A block header takes up exactly (channels * 7) bytes of space total
    return states.len * 7;
}
