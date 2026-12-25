const std = @import("std");
const assert = std.debug.assert;

/// Performs channel layout transformations on PCM sample buffers.
///
/// Supports conversion between interleaved (frame-major) and planar
/// (channel-major) layouts.
pub fn Interleave(comptime T: type) type {
    return struct {
        /// Converts channel-planar PCM samples into interleaved layout.
        ///
        /// * `channels` - The number of distinct audio channels in the PCM stream.
        /// * `input` - Input samples in channel-major layout (planar)
        /// * `output` - Output buffer in interleaved frame-major layout
        fn processPlanar(channels: usize, noalias input: []const T, noalias output: []T) void {
            assert(channels > 0);
            assert(input.len == output.len);
            assert(input.len % channels == 0);

            switch (channels) {
                0 => unreachable,
                1 => @memcpy(output, input),
                2 => {
                    @branchHint(.likely);
                    const mid = input.len >> 1;
                    interleaveStereo(T, input[0..mid], input[mid..], output);
                },
                else => {
                    const frames = @divExact(input.len, channels);
                    var out_idx: usize = 0;

                    for (0..frames) |frame| {
                        for (0..channels) |ch| {
                            output[out_idx] = input[frame * channels + ch];
                            out_idx += 1;
                        }
                    }
                },
            }
        }

        /// Converts separate per-channel PCM buffers into interleaved layout.
        ///
        /// * `input` - Array of channel buffers in planar layout
        /// * `output` - Output buffer in interleaved frame-major layout
        ///
        /// The number of channels is implied by the length of `input`.
        pub fn processSeparate(noalias input: []const []const T, noalias output: []T) void {
            const channels = input.len;
            assert(channels > 0);
            assert(channels * input[0].len == output.len);
            for (input[1..]) |chan| assert(chan.len == input[0].len);

            switch (channels) {
                0 => unreachable,
                1 => @memcpy(output, input[0]),
                2 => {
                    @branchHint(.likely);
                    assert(input[0].len == input[1].len);
                    interleaveStereo(T, input[0], input[1], output);
                },
                else => {
                    const frames = input[0].len;
                    var out_idx: usize = 0;

                    for (0..frames) |frame_idx| {
                        for (0..channels) |ch| {
                            output[out_idx] = input[ch][frame_idx];
                            out_idx += 1;
                        }
                    }
                },
            }
        }
    };
}

/// Generates a shuffle mask to interleave elements from two vectors at compile time.
///
/// * `size`: The required length of the mask.
/// * `half`: The half to of the vector to create mask for.
///
/// Returns the generated shuffle mask.
fn makeInterleaveMask(comptime size: usize, half: enum { low, high }) @Vector(size, i32) {
    assert(size >= 4 and size % 2 == 0);
    var mask: [size]i32 = undefined;
    const start_offset = if (half == .high) size / 2 else 0;

    inline for (0..size / 2) |i| {
        const src_idx = @as(i32, @intCast(start_offset + i));
        // zig fmt: off
        mask[i * 2    ] =  src_idx; // Select from left vector
        mask[i * 2 + 1] = ~src_idx; // Select from right vector
        // zig fmt: off
    }
    return mask;
}

/// Interleaves slices of samples for left/right channels into a single slice using SIMD.
///
/// * `left`: The sample data for the left channel.
/// * `right`: The sample data for the right channel.
/// * `output`: The output buffer to receive the results.
///
/// Asserts that `output.len >= (left.len + right.len)`
/// Asserts that `left.len == right.len`
fn interleaveStereo(comptime T: type, noalias left: []const T, noalias right: []const T, noalias output: []T) void {
    assert(left.len == right.len);
    assert(output.len >= left.len + right.len);
    // Generate masks for this specific type's ideal vector width
    const vec_size = comptime std.simd.suggestVectorLength(T) orelse @divExact(256, @bitSizeOf(T));
    const mask_lo = comptime makeInterleaveMask(vec_size, .low);
    const mask_hi = comptime makeInterleaveMask(vec_size, .high);

    var i: usize = 0;
    var o: usize = 0;

    // Loop through, using SIMD to interleave the samples
    while (i + vec_size <= left.len) : (i += vec_size) {
        const l: @Vector(vec_size, T) = left[i..][0..vec_size].*;
        const r: @Vector(vec_size, T) = right[i..][0..vec_size].*;

        const chunk_lo = @shuffle(T, l, r, mask_lo);
        const chunk_hi = @shuffle(T, l, r, mask_hi);

        output[o..][0..vec_size].* = chunk_lo;
        output[o + vec_size ..][0..vec_size].* = chunk_hi;

        o += vec_size * 2;
    }

    // Clean up remaining samples scalar-style
    while (i < left.len) : (i += 1) {
        output[o] = left[i];
        output[o + 1] = right[i];
        o += 2;
    }
}

