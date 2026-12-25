const std = @import("std");
const assert = std.debug.assert;

/// Performs channel layout transformations on PCM sample buffers.
///
/// Supports conversion between interleaved (frame-major) and planar
/// (channel-major) layouts.
pub fn Deinterleave(comptime T: type) type {
    return struct {
        /// Converts interleaved PCM samples into channel-planar layout.
        ///
        /// * `channels` - The number of distinct audio channels in the PCM stream.
        /// * `input` - Interleaved input samples (frame-major order)
        /// * `output` - Output buffer in planar layout (channel-major order)
        pub fn processPlanar(channels: usize, noalias input: []const T, noalias output: []T) void {
            assert(channels > 0);
            assert(input.len == output.len);
            assert(input.len % channels == 0);

            switch (channels) {
                0 => unreachable,
                1 => @memcpy(output, input),
                else => {
                    const frames = @divExact(input.len, channels);
                    var in_idx: usize = 0;

                    for (0..frames) |frame| {
                        for (0..channels) |ch| {
                            output[ch * frames + frame] = input[in_idx];
                            in_idx += 1;
                        }
                    }
                },
            }
        }

        /// Converts interleaved PCM samples into separate per-channel buffers.
        ///
        /// * `input` - Interleaved input samples (frame-major order)
        /// * `output` - Array of channel buffers, each containing `frames` samples
        ///
        /// The number of channels is implied by the length of `output`.
        pub fn processSeparate(noalias input: []const T, noalias output: []const []T) void {
            const channels = output.len;
            assert(channels > 0);
            assert(input.len % channels == 0);
            for (output[1..]) |chan| assert(chan.len == output[0].len);

            switch (channels) {
                0 => unreachable,
                1 => @memcpy(output[0], input),
                else => {
                    const frames = @divExact(input.len, channels);
                    var in_idx: usize = 0;

                    for (0..frames) |frame| {
                        for (0..channels) |ch| {
                            output[ch][frame] = input[in_idx];
                            in_idx += 1;
                        }
                    }
                },
            }
        }
    };
}
