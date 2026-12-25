//! Provides functionality for decoding A-law samples.

const is_release_small = @import("builtin").mode == .small;

/// Lookup table for fast decoding of A-law data.
/// When building for ReleaseSmall, the table is not compiled and the sample is computed at runtime.
pub const table = if (is_release_small) void{} else generate: {
    var array: [256]i16 = undefined;
    for (&array, 0..) |*sample, i| {
        sample.* = decode(@intCast(i));
    }
    break :generate array;
};

/// Decodes a single 8-bit A-law encoded sample.
///
/// * `byte` - The 8-bit sample value.
///
/// Returns the decoded 16-bit sample value.
pub fn decode(byte: u8) i16 {
    // Undo the even-bit inversion
    const input = byte ^ 0x55;
    // Isolate the components
    const sign = input & 0x80;
    const exponent = (input & 0x70) >> 4;
    const mantissa = input & 0x0F;

    // Reconstruct the magnitude
    var sample: i16 = 0;
    if (exponent == 0) {
        // Linear segment
        sample = (@as(i16, mantissa) << 4) | 0x0008;
    } else {
        // Logarithmic segments
        sample = (@as(i16, mantissa | 0x10) << @intCast(exponent + 3)) | 0x0004;
    }

    // Apply sign
    return if (sign == 0) -sample else sample;
}
