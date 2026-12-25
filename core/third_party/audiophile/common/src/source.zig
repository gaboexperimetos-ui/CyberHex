const std = @import("std");
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

/// A reader for raw PCM audio samples.
///
/// `Source` wraps a byte-oriented `std.Io.Reader` and decodes raw PCM
/// samples of type `T` from the underlying stream. Samples are converted from
/// the configured source byte order to the machine's native endianness before
/// being returned.
///
/// The source operates on complete audio frames. A frame consists of one sample
/// for each channel in the stream.
///
/// * `T` - A numeric type supported by the underlying PCM representation.
pub fn Source(comptime T: type) type {
    // Comptime sanity checks
    comptime switch (@typeInfo(T)) {
        .int, .float => {},
        else => @compileError("Input PCM type must be a scalar numeric type, found " ++ @typeName(T)),
    };

    return struct {
        /// Error set used by audio source.
        pub const Error = Reader.Error;

        /// The exact bit-width of a single audio sample divided by 8.
        ///
        /// Unlike storage size (@sizeOf), this represents the actual
        /// payload density as it is read from the stream.
        const bytes_per_sample = @divExact(@bitSizeOf(T), 8);
        /// Indicates if `T` is naturally aligned and can be tightly packed
        /// without padding when using its default alignment.
        const is_naturally_aligned = bytes_per_sample == @sizeOf(T);

        /// The child reader providing the raw PCM sample data
        reader: *Reader,
        /// The total number of channels multiplexed within the stream.
        channels: usize,
        /// The endianness of the source samples.
        endian: Endian,

        /// Reads raw PCM samples into `buffer`.
        ///
        /// Samples are decoded from the configured source endianness and returned in
        /// the machine's native byte order. The returned slice always contains a whole
        /// number of audio frames.
        ///
        /// Asserts that `buffer.len` must be evenly divisible by the channel count.
        ///
        /// * `samples` - The raw PCM samples to write.
        ///
        /// Returns an empty slice if the end of the stream is reached before any
        /// complete frame is read. If the underlying stream ends after only part of a
        /// frame has been read, `error.EndOfStream` is returned.
        pub fn read(self: *@This(), buffer: []T) Error![]T {
            // Compute the maximum number of complete frames that can be read
            const max_frames = @divExact(buffer.len, self.channels);

            // Natural width (i.e. 8, 16, 32, and 64 bit)
            if (comptime is_naturally_aligned) {

                // Compute the total number of bytes in a multi-channel frame.
                const bytes_per_frame: usize = bytes_per_sample * self.channels;
                // Get the buffer as a slice of bytes, restricted to a whole frame boundary
                const bytes: []u8 = std.mem.sliceAsBytes(buffer)[0 .. max_frames * bytes_per_frame];

                const bytes_read = try self.reader.readSliceShort(bytes);
                if (bytes_read % bytes_per_frame != 0) {
                    // Partial frame read is an unexpected EOF
                    return error.EndOfStream;
                }
                // Determine number of samples (number of valid items in the buffer)
                const sample_count = @divExact(bytes_read, bytes_per_sample);
                // Swap the endian of the values if necessary
                if (self.endian != Endian.native) {
                    std.mem.byteSwapAllElements(T, buffer[0..sample_count]);
                }
                // Return the sub-slice of the valid samples
                return buffer[0..sample_count];
            }

            // Non-natural width (i.e. 24 bit)
            // These numbers cannot be just copied to a slice of []T, as they are not tightly packed
            const max_samples = max_frames * self.channels;
            var sample_count: usize = 0;
            for (buffer[0..max_samples]) |*sample| {
                // Read the sample. It is safe to assume integer type here.
                sample.* = self.reader.takeInt(T, self.endian) catch |err| {
                    // EOF is only an error if partial frame is read
                    if (err == error.EndOfStream and sample_count % self.channels == 0) {
                        break;
                    }
                    return err;
                };
                // Increment total number of valid samples in buffer
                sample_count += 1;
            }
            // Return the sub-slice of the valid samples
            return buffer[0..sample_count];
        }
    };
}
