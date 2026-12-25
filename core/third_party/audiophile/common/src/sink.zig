const std = @import("std");
const Writer = std.Io.Writer;
const Endian = std.builtin.Endian;
const assert = std.debug.assert;

/// A writer for raw PCM audio samples.
///
/// `Sink` wraps a byte-oriented `std.Io.Writer` and accepts native-endian
/// samples of type `T`, writing them to the underlying stream using the
/// specified output endianness.
///
/// The writer operates on complete audio frames. Each frame consists of one
/// sample for every channel in the stream.
///
/// * `T` - A numeric type describing the target PCM representation.
pub fn Sink(comptime T: type) type {
    // Comptime sanity checks
    comptime switch (@typeInfo(T)) {
        .int, .float => {},
        else => @compileError("Output PCM type must be a scalar numeric type, found " ++ @typeName(T)),
    };

    return struct {
        /// Error set used by PCM writer.
        pub const Error = Writer.Error;

        /// The exact bit-width of a single audio sample divided by 8.
        ///
        /// Unlike storage size (@sizeOf), this represents the actual
        /// payload density as it is written to the stream.
        const bytes_per_sample = @divExact(@bitSizeOf(T), 8);
        /// Indicates if `T` is naturally aligned and can be tightly packed
        /// without padding when using its default alignment.
        const is_naturally_aligned = bytes_per_sample == @sizeOf(T);

        /// The target writer where the raw PCM sample data will be written.
        writer: *Writer,
        /// The total number of channels multiplexed within the stream.
        channels: usize,
        /// The endianness of the destination samples.
        endian: Endian,

        /// Writes all samples in `samples` as raw PCM data.
        ///
        /// Samples are written using the configured output endianness. The input slice
        /// must contain a whole number of audio frames, where a frame consists of one
        /// sample for each channel.
        ///
        /// * `samples` - The raw PCM samples to write.
        ///
        /// Asserts that `samples.len` is be evenly divisible by the channel count.
        pub fn write(self: *@This(), samples: []const T) Error!void {
            // Assert that no partial frames are being written
            assert(samples.len % self.channels == 0);

            // Natural width (i.e. 8, 16, 32, and 64 bit)
            if (comptime is_naturally_aligned) {
                if (comptime @typeInfo(T) == .float) {
                    // Zig has to be difficult about writing floats...
                    try self.writer.writeSliceEndian(@Int(.unsigned, @bitSizeOf(T)), @ptrCast(samples), self.endian);
                } else {
                    try self.writer.writeSliceEndian(T, samples, self.endian);
                }
            } else {
                // writeSliceEndian just @ptrCast's the buffer to bytes and dumps it,
                // including any padding for non-naturally aligned integers like i24
                for (samples) |sample| {
                    if (comptime @typeInfo(T) == .float) {
                        try self.writer.writeInt(T, sample, self.endian);
                    } else {
                        try self.writer.writeInt(@Int(.unsigned, @bitSizeOf(T)), @bitCast(sample), self.endian);
                    }
                }
            }
        }
    };
}
