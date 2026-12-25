//! Provides functionality for decoding μ-law samples.

const is_release_small = @import("builtin").mode == .small;

/// Lookup table for fast decoding of μ-law data.
/// When building for ReleaseSmall, the table is not compiled and the sample is computed at runtime.
pub const table = if (is_release_small) void{} else generate: {
    var array: [256]i16 = undefined;
    for (&array, 0..) |*sample, i| {
        sample.* = decode(@intCast(i));
    }
    break :generate array;
};

/// Decodes a single 8-bit μ-law encoded sample.
///
/// * `byte` - The 8-bit sample value.
///
/// Returns the decoded 16-bit sample value.
pub fn decode(mulaw_byte: u8) i16 {
    // Flip all bits (μ-law transmits fully inverted octets)
    const input = ~mulaw_byte;

    // Extract components
    const sign = input & 0x80;
    const exponent = (input & 0x70) >> 4;
    const mantissa = input & 0x0F;

    // Reconstruct magnitude using the G.711 integer scaling
    const base_magnitude = (@as(i16, mantissa | 0x10) << @intCast(exponent + 1)) - 33;
    // Scale up the 14-bit magnitude to full 16-bit linear PCM space
    const sample = base_magnitude << 2;

    // Apply sign
    return if (sign != 0) sample else -sample;
}
