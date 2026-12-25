//! The core WAVE/AIFF stream decoder implementation.

const std = @import("std");
const assert = std.debug.assert;
const Endian = std.builtin.Endian;
const Reader = std.Io.Reader;
const Limited = Reader.Limited;
const Allocator = std.mem.Allocator;
const Signedness = std.builtin.Signedness;

const common = @import("common");
const Convert = common.pcm.Convert;
const SeekImpl = common.SeekImpl;
const SeekError = SeekImpl.Error;
const config = @import("config");
const riff = @import("riff");
const Demuxer = riff.Demuxer;
const Chunk = riff.Chunk;
const FourCC = riff.FourCC;

const AdpcmState = @import("adpcm_state.zig").AdpcmState;
const aiff = @import("aiff.zig");
const alaw = @import("alaw.zig");
const CuePoint = @import("CuePoint.zig");
const Encoding = @import("encoding.zig").Encoding;
const Format = @import("Format.zig");
const Metadata = @import("Metadata.zig");
const mulaw = @import("mulaw.zig");
const util = @import("util.zig");
const wave = @import("wave.zig");

const Decoder = @This();

/// The number of bytes used for the internal scratch buffer.
///
/// Values such as 8, 16, or 32 KiB are good, with a diminishing return beyond that.
/// It is recommended to keep this >= 512 to prevent performance degradation.
const buffer_size = config.buffer_size;

/// Indicates if build mode is prioritizing file size over performance.
///
/// This determines if pre-computed look-up tables will be generated
/// for logarithmic encodings or if they will be calculated per-sample.
const is_release_small = @import("builtin").mode == .small;

/// Internal convenience structure to separate 4-bit low/high nibbles of a byte.
const Nibbles = packed struct(u8) {
    /// Low nibble (bits 0..3)
    lo: u4,
    // High nibble (bits 4..7)
    hi: u4,
};

/// Error set used during initialization.
pub const InitError = error{
    /// The format of the audio data is not supported by the decoder.
    UnsupportedFormat,
    /// The encoding of the audio data is not supported by the decoder.
    UnsupportedEncoding,
    /// The mandatory format chunk ("fmt " or "COMM") chunk was missing.
    MissingFormatChunk,
    /// The mandatory data chunk ("data" or "SSND") chunk was missing.
    MissingDataChunk,
    /// The bits-per-sample was 0 or greater than 64.
    InvalidBitsPerSample,
} || riff.Demuxer.InitError || Reader.StreamDelimiterLimitError || Allocator.Error || SeekError;

/// Error set used for read operations.
pub const ReadError = riff.Demuxer.ReadError;

/// Configuration parameters for customizing the WAVE decoder's
/// initialization  and parsing behavior.
pub const Options = struct {
    /// Flag indicating if metadata will be skipped entirely.
    ///
    /// Note that metadata typically comes *after* the primary data payload,
    /// so seek functionality is usually required in order to support it,
    /// regardless of this flag.
    skip_metadata: bool = false,
    /// Provides the implementation for seeking the underlying stream
    /// to a specified byte offset.
    ///
    /// When `null`, seek functionality is disabled, but otherwise has no effect.
    seek_impl: ?SeekImpl = null,
};

/// The demuxer implementation that extracts the chunks from the stream.
demuxer: Demuxer,
/// User-defined con
/// * `options` - Custom decoding parameters.
options: Options,
/// The unified audio stream format for WAVE, AIFF, and AIFF-C files.
format: Format,
/// The chunk providing the audio data.
data: Chunk,
/// The relative byte offset within the data chunk.
data_pos: u64,
/// The total number of bytes in the data chunk.
data_len: u64,
/// The total number of frames read since the start of the stream.
frame_offset: u64,
/// Metadata found in the stream.
metadata: []Metadata,
/// List of cue points defined in the stream.
/// Is always sorted in ascending order according to frame offset.
cue_points: []CuePoint,
/// A scratch buffer used for intermediate sample data.
buffer: [buffer_size]u8 align(8),
/// For ADPCM encoding types, maintains the state between frames.
adpcm_state: AdpcmState,

/// Initializes a new WAVE/AIFF decoder instance, parsing the stream header and metadata blocks.
///
/// Once initialization returns successfully, the underlying stream pointer is
/// positioned exactly at the byte boundary of the audio data.
///
/// * `allocator` - The memory allocator utilized for metadata and some format-dependent structures.
/// * `reader` - A pointer to a `std.Io.Reader` providing the WAVE/AIFF data.
/// * `options` - Custom decoding parameters.
pub fn init(allocator: Allocator, reader: *Reader, options: Options) InitError!Decoder {
    var self: Decoder = .{
        .demuxer = try Demuxer.init(reader),
        .options = options,
        .format = .empty,
        .data = .empty,
        .data_pos = 0,
        .data_len = 0,
        .frame_offset = 0,
        .metadata = &.{},
        .cue_points = &.{},
        .buffer = undefined,
        .adpcm_state = undefined,
    };
    errdefer self.deinit(allocator);

    // A small buffer for reading integer values, headers, etc in limited readers.
    var buffer: [256]u8 = undefined;
    try switch (self.demuxer.format.toInt()) {
        FourCC.pack("WAVE") => wave.initDecoder(&self, allocator, &buffer),
        FourCC.pack("AIFC") => aiff.initDecoder(&self, allocator, &buffer, true),
        FourCC.pack("AIFF") => aiff.initDecoder(&self, allocator, &buffer, false),
        else => error.UnsupportedFormat,
    };

    // Ensure cue points are sorted based on target frame
    CuePoint.sort(self.cue_points);
    // If not seekable, reader will already be in correct position.
    if (self.canSeek()) {
        // Position reader at start of the data.
        try self.seekToByte(self.data.payload_offset);
    }

    // Initialize the ADPCM state (if any)
    self.adpcm_state = switch (self.format.encoding) {
        .ima_adpcm => .{ .ima = @splat(.empty) },
        .ms_adpcm => .{ .ms = @splat(.empty) },
        else => .none,
    };

    // Ensures the data frame is defined
    if (self.data.payload_size == 0) {
        // It is valid if data chunk is missing for metadata only files.
        if (self.data.id.eql(.none) and self.format.total_frames > 0) {
            return error.MissingDataChunk;
        }
    }

    // Validate the encoding was recognized and set
    if (self.format.encoding == .unknown) {
        return error.UnsupportedEncoding;
    }

    // Validate the encoding was recognized, BPS is supported
    switch (self.format.encoding) {
        .unknown => return error.UnsupportedEncoding,
        .pcm_linear => switch (self.format.bits_per_sample) {
            1...64 => {},
            else => return error.InvalidBitsPerSample,
        },
        .pcm_float => switch (self.format.bits_per_sample) {
            32, 64 => {},
            else => return error.InvalidBitsPerSample,
        },
        else => {},
    }

    return self;
}

/// Release all resources used by this decoder.
/// This invalidates all metadata and cue points.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: Decoder, allocator: Allocator) void {
    for (self.metadata) |item| allocator.free(item.value);
    allocator.free(self.metadata);

    for (self.cue_points) |marker| marker.deinit(allocator);
    allocator.free(self.cue_points);

    self.format.deinit(allocator);
}

/// Returns a flag indicating if seek operations are supported.
pub fn canSeek(self: *const Decoder) bool {
    return if (self.options.seek_impl) |seek_impl| switch (seek_impl) {
        .file, .fixed => true,
        .virtual => |vio| vio.seekTo != null,
    } else false;
}

/// Seeks the underlying stream to the absolute byte offset.
///
/// * `offset` - The absolute byte offset to seek to.
fn seekToByte(self: *Decoder, offset: u64) SeekError!void {
    if (self.options.seek_impl) |seek_impl| {
        return seek_impl.seekTo(self.demuxer.reader, offset);
    }
    return error.Unsupported;
}

/// Seeks to the specified multi-channel frame offset.
///
/// * `frame_offset` - The absolute frame offset to seek to.
pub fn seekTo(self: *Decoder, frame_offset: u64) SeekError!void {
    switch (self.format.encoding) {
        .unknown => return error.Unsupported,
        // Raw PCM, just compute offset based on BPS and channel count.
        .pcm_linear, .pcm_float => {
            const bytes_per_sample: u64 = @divFloor(self.format.bits_per_sample + 7, 8);
            const bytes_per_frame = bytes_per_sample * self.format.channels;
            self.data_pos = frame_offset * bytes_per_frame;
            self.frame_offset = frame_offset;
            try self.seekToByte(self.data.payload_offset + self.data_pos);
        },
        // Fixed number of bytes per sample
        .alaw, .mulaw => {
            // Both formats are strictly 1 byte per sample per channel
            const bytes_per_frame = @as(u64, self.format.channels);
            self.data_pos = frame_offset * bytes_per_frame;
            self.frame_offset = frame_offset;
            try self.seekToByte(self.data.payload_offset + self.data_pos);
        },
        // ADPCM is a block-based encoding, so need to account for the framing
        .ima_adpcm, .ms_adpcm => |enc| {
            // Determine how the blocks are structured
            const samples_per_block = switch (enc) {
                .ima_adpcm => blk: {
                    const header_bytes = self.format.channels * 4;
                    const payload_bytes = self.format.block_align - header_bytes;
                    break :blk @divExact(payload_bytes * 2, self.format.channels) + 1;
                },
                .ms_adpcm => blk: {
                    // MS ADPCM: 7 bytes per channel header, 2 samples per byte payload
                    const header_bytes = self.format.channels * 7;
                    const payload_bytes = self.format.block_align - header_bytes;
                    break :blk @divExact(payload_bytes * 2, self.format.channels) + 2;
                },
                else => unreachable,
            };

            // Determine the exact atomic sample count required for one decoding step
            const atomic_step_samples = switch (enc) {
                // 1 sub-block pass (8 samples/ch)
                .ima_adpcm => self.format.channels * 8,
                // 1 packed byte pass (2 samples/ch)
                .ms_adpcm => self.format.channels * 2,
                else => unreachable,
            };

            // Find which block the target frame lands in
            const block_index = frame_offset / samples_per_block;
            const block_byte_offset = block_index * self.format.block_align;

            // Seek exactly to the block header boundary
            // This will also trigger the first read to update the state
            try self.seekToByte(self.data.payload_offset + block_byte_offset);

            // Determine how many frames inside this block must be skipped/decoded
            const frame_remainder = frame_offset % samples_per_block;
            var sample_remainder = frame_remainder * self.format.channels;

            // Update positions to start of the target block.
            // The difference will be incremented in the read functions.
            self.frame_offset = frame_offset - frame_remainder;
            self.data_pos = block_byte_offset;

            // Ensure the buffer is wide enough to hold a meaningful set of frames
            var discard_buffer: [128]i16 = undefined;
            while (sample_remainder > 0) {
                const request_size = if (sample_remainder < atomic_step_samples) atomic_step_samples else @min(discard_buffer.len, sample_remainder);

                const samples = switch (enc) {
                    .ima_adpcm => self.readImaAdpcm(i16, discard_buffer[0..request_size]),
                    .ms_adpcm => self.readMsAdpcm(i16, discard_buffer[0..request_size]),
                    else => unreachable,
                } catch return error.SeekFailed;

                if (samples.len == 0) return error.SeekFailed;

                // Subtract what was actually decoded. If we decoded a bit extra on the final
                // iteration because we rounded up the request size, this will drop below 0 and exit.
                const samples_decoded = samples.len;
                if (sample_remainder <= samples_decoded) {
                    break;
                } else {
                    sample_remainder -= samples_decoded;
                }
            }
        },
    }
}

/// Reads audio data into the provided buffer, decoding frames on-demand from the stream.
/// The returned sub-slice represents the exact window of valid, interleaved audio data.
///
/// * `T` - The target sample data type. Bit-width must be evenly divisible by 8.
/// * `buffer` - The destination slice to fill with processed audio frames.
///
/// Returns: A sub-slice of `buffer` pointing to the decoded multi-channel frames.
pub fn read(self: *Decoder, comptime T: type, samples: []T) ReadError![]T {
    // Ensure no partial frames are being read.
    const max_samples = @divFloor(samples.len, self.format.channels) * self.format.channels;
    const output = samples[0..max_samples];

    return switch (self.format.encoding) {
        .unknown => unreachable,
        .pcm_linear => switch (self.format.bits_per_sample) {
            inline 1...64 => |bps| blk: {
                const container_bits = comptime @divFloor(bps + 7, 8) * 8;
                break :blk switch (self.format.signedness) {
                    .signed => self.readRaw(@Int(.signed, container_bits), T, output),
                    .unsigned => self.readRaw(@Int(.unsigned, container_bits), T, output),
                };
            },
            else => unreachable,
        },
        .pcm_float => switch (self.format.bits_per_sample) {
            32 => try self.readRaw(f32, T, output),
            64 => try self.readRaw(f64, T, output),
            else => unreachable,
        },
        .mulaw => self.readLogarithmic(T, output, mulaw),
        .alaw => self.readLogarithmic(T, output, alaw),
        .ima_adpcm => try self.readImaAdpcm(T, output),
        .ms_adpcm => try self.readMsAdpcm(T, output),
    };
}

/// Reads raw PCM from the underlying stream of type `Src`, and converts it to type of `Dst`.
///
/// * `Src` - The sample type of the source data.
/// * `Dst` - The sample type of the destination buffer.
/// * `samples` - Buffer where decoded samples will be stored.
///
/// Returns a sub-slice of `samples` containing the decoded samples.
fn readRaw(self: *Decoder, comptime Src: type, comptime Dst: type, samples: []Dst) ![]Dst {
    // Interpret the scratch buffer as type of Src
    var buffer = std.mem.bytesAsSlice(Src, &self.buffer);

    // Check if the sample data has any wasted bits to clear.
    const UInt = @Int(.unsigned, @bitSizeOf(Src));
    const shift_amount: std.math.Log2Int(UInt) = if (comptime @typeInfo(Src) == .int) blk: {
        if (self.format.encoding != .pcm_linear or self.format.extra == null) break :blk 0;
        const extra = self.format.extra.?;
        if (extra != .extended or extra.extended.samples == @bitSizeOf(Src)) break :blk 0;
        // Calculate number of bits to shift
        assert(self.format.bits_per_sample > extra.extended.samples);
        break :blk @intCast(self.format.bits_per_sample - extra.extended.samples);
    } else 0;

    // Initialize Source reader for data type
    var src = common.pcm.Source(Src){
        .endian = self.format.endian,
        .channels = self.format.channels,
        .reader = self.demuxer.reader,
    };

    // Loop until samples buffer is full or EOF.
    var output = samples;
    while (output.len > 0) {
        const max = @min(buffer.len, output.len, self.data_len - self.data_pos);
        const input = try src.read(buffer[0..max]);
        if (input.len == 0) break;

        // Apply any necessary shifts.
        if (comptime @typeInfo(Src) == .int) {
            if (shift_amount > 0) {
                shiftSamples(Src, input, shift_amount);
            }
        }

        // Convert samples to destination type
        Convert(Src, Dst).process(input, output[0..input.len]);
        output = output[input.len..];
        self.data_pos += input.len;
    }

    // Update current frame and return sub-slice of decoded samples.
    const total_samples = samples.len - output.len;
    self.frame_offset += @divExact(total_samples, self.format.channels);
    return samples[0..total_samples];
}

/// Left-shifts samples using SIMD.
/// This normalizes values to their container size (e.g. 20-bit samples inside 24-bit integer).
///
/// * `T` - The integer type of the samples being shifted.
/// * `shift_amount` - The number of bits to shift.
fn shiftSamples(comptime T: type, samples: []T, shift_amount: std.math.Log2Int(T)) void {
    comptime assert(@typeInfo(T) == .int);

    const vec_len = std.simd.suggestVectorLength(T) orelse @divExact(128, @bitSizeOf(T));
    const shift_vec: @Vector(vec_len, std.math.Log2Int(T)) = @splat(shift_amount);

    var output = samples;
    while (vec_len <= output.len) : (output = output[vec_len..]) {
        const vec: @Vector(vec_len, T) = output[0..vec_len].*;
        output[0..vec_len].* = vec << shift_vec;
    }

    for (output) |*s| {
        s.* <<= shift_amount;
    }
}

/// Reads 8-bit A-law/μ-law encoded samples from the underlying stream and converts them to type of `T`.
///
/// * `T` - The sample type of the destination buffer.
/// * `samples` - Buffer where decoded samples will be stored.
/// * `namespace` - Namespace providing the decode implementation..
///
/// Returns a sub-slice of `samples` containing the decoded samples.
fn readLogarithmic(self: *Decoder, comptime T: type, samples: []T, comptime namespace: anytype) ![]T {
    var buffer = std.mem.bytesAsSlice(i16, &self.buffer);
    var output = samples;

    if (comptime is_release_small) {
        while (output.len > 0) {
            const max = @min(samples.len, buffer.len, self.data_len - self.data_pos);
            if (max == 0) break;

            for (buffer[0..max]) |*s| {
                s.* = namespace.decode(try self.demuxer.reader.takeByte());
            }
            // Convert 16-bit samples to destination type and increment read/write positions
            Convert(i16, T).process(buffer[0..max], output[0..max]);
            output = output[max..];
            self.data_pos += max;
        }
    } else {
        var byte_buffer: [buffer_size]u8 = undefined;
        while (output.len > 0) {
            const max = @min(output.len, buffer.len, self.data_len - self.data_pos);
            if (max == 0) break;

            const n = try self.demuxer.reader.readSliceShort(byte_buffer[0..max]);
            for (byte_buffer[0..n], buffer[0..n]) |b, *s| {
                s.* = namespace.table[b];
            }

            Convert(i16, T).process(buffer[0..n], output[0..n]);
            output = output[n..];
            self.data_pos += n;
        }
    }

    // Update current frame and return sub-slice of decoded samples.
    const total_samples = samples.len - output.len;
    self.frame_offset += @divExact(total_samples, self.format.channels);
    return samples[0..total_samples];
}

/// Reads IMA-ADPCM encoded samples from the underlying stream and converts them to type of `T`.
///
/// * `T` - The sample type of the destination buffer.
/// * `samples` - Buffer where decoded samples will be stored.
///
/// Returns a sub-slice of `samples` containing the decoded samples.
fn readImaAdpcm(self: *Decoder, comptime T: type, samples: []T) ![]T {
    var output = samples;

    // Use self.buffer as an i16 scratch buffer for direct decoding
    var scratch_buffer = std.mem.bytesAsSlice(i16, &self.buffer);
    // Separate stack allocation for the raw packed nibble bytes coming from the stream
    var nibble_buffer: [buffer_size]Nibbles = undefined;

    // Group processing around the standard 4 bytes per channel (8 samples) step
    const channels = self.format.channels;
    const chunk_bytes_per_channel = 4;
    const stride_bytes = chunk_bytes_per_channel * channels;
    const stride_samples = 8 * channels;

    while (output.len >= stride_samples and self.data_pos < self.data_len) {
        const bytes_read_in_block = self.data_pos % self.format.block_align;

        // Handle block header initialization
        if (bytes_read_in_block == 0) {
            self.data_pos += try self.adpcm_state.update(self.demuxer.reader, self.demuxer.endian, channels);
            continue;
        }

        // Calculate remaining capacity in the current WAV block
        const bytes_left_in_block = self.format.block_align - bytes_read_in_block;

        // Determine how many full interleaved strides can fit across all restrictions.
        // We cap by output capacity, remaining block bytes, nibble_buffer size, and scratch_buffer capacity.
        const max_strides = @min(
            output.len / stride_samples,
            bytes_left_in_block / stride_bytes,
            nibble_buffer.len / stride_bytes,
            scratch_buffer.len / stride_samples,
        );
        if (max_strides == 0) break;

        const bytes_to_read = max_strides * stride_bytes;
        const samples_to_decode = max_strides * stride_samples;

        // Read raw data directly into our nibble slice
        try self.demuxer.reader.readSliceAll(@ptrCast(nibble_buffer[0..bytes_to_read]));

        var src_idx: usize = 0;
        var out_idx: usize = 0;

        // Decode the interleaved segments into our i16 scratch buffer
        for (0..max_strides) |_| {
            var ch: usize = 0;
            while (ch < channels) : (ch += 1) {
                const state = &self.adpcm_state.ima[ch];

                // Decode this channel's consecutive 4-byte chunk
                for (0..chunk_bytes_per_channel) |_| {
                    const value = nibble_buffer[src_idx];
                    src_idx += 1;

                    // Write to scratch positions, skipping over other channels
                    scratch_buffer[out_idx + ch] = state.decodeNibble(value.lo);
                    scratch_buffer[out_idx + ch + channels] = state.decodeNibble(value.hi);
                    out_idx += channels * 2;
                }

                // Rewind out_idx back to the start of this stride, offsetting for the next channel
                out_idx -= (chunk_bytes_per_channel * 2) * channels;
            }

            // Advance out_idx to the start of the next multi-channel stride
            out_idx += stride_samples;
        }

        // Convert the decoded i16 samples out to the destination type T slice
        Convert(i16, T).process(scratch_buffer[0..samples_to_decode], output[0..samples_to_decode]);

        self.data_pos += bytes_to_read;
        output = output[samples_to_decode..];
    }

    // Update current frame and return sub-slice of decoded samples.
    const total_samples = samples.len - output.len;
    self.frame_offset += @divExact(total_samples, channels);
    return samples[0..total_samples];
}

/// Reads MS-ADPCM encoded samples from the underlying stream and converts them to type of `T`.
///
/// * `T` - The sample type of the destination buffer.
/// * `samples` - Buffer where decoded samples will be stored.
///
/// Returns a sub-slice of `samples` containing the decoded samples.
fn readMsAdpcm(self: *Decoder, comptime T: type, samples: []T) ![]T {
    var output = samples;

    // Use self.buffer as an i16 scratch buffer for direct decoding
    var scratch_buffer = std.mem.bytesAsSlice(i16, &self.buffer);
    // Separate stack allocation for the raw packed nibble bytes coming from the stream
    var nibble_buffer: [buffer_size]Nibbles = undefined;

    const channels = self.format.channels;
    assert(channels <= 2);

    const stride_bytes = 1;
    const stride_samples = 2;

    while (output.len >= stride_samples and self.data_pos < self.data_len) {
        const bytes_read_in_block = self.data_pos % self.format.block_align;

        // New block, read headers
        if (bytes_read_in_block == 0) {
            self.data_pos += try self.adpcm_state.update(self.demuxer.reader, self.demuxer.endian, channels);
            continue;
        }

        const bytes_left_in_block = self.format.block_align - bytes_read_in_block;

        // Calculate maximum stride, bounded by output capacity, block constraints,
        // the stack nibble buffer size, and the intermediate scratch buffer capacity.
        const max_strides = @min(
            output.len / stride_samples,
            bytes_left_in_block / stride_bytes,
            nibble_buffer.len / stride_bytes,
            scratch_buffer.len / stride_samples,
        );

        if (max_strides == 0) break;

        const bytes_to_read = max_strides * stride_bytes;
        const samples_to_decode = max_strides * stride_samples;

        try self.demuxer.reader.readSliceAll(@ptrCast(nibble_buffer[0..bytes_to_read]));

        var src_idx: usize = 0;
        var out_idx: usize = 0;

        // Process the samples directly into the i16 scratch buffer
        for (0..max_strides) |_| {
            const nibbles = nibble_buffer[src_idx];
            src_idx += 1;

            if (channels == 2) {
                // Stereo: Split across distinct channel states
                scratch_buffer[out_idx] = self.adpcm_state.ms[0].decodeNibble(nibbles.hi);
                scratch_buffer[out_idx + 1] = self.adpcm_state.ms[1].decodeNibble(nibbles.lo);
            } else {
                // Mono: Sequential time steps fed into channel 0 state
                scratch_buffer[out_idx] = self.adpcm_state.ms[0].decodeNibble(nibbles.hi);
                scratch_buffer[out_idx + 1] = self.adpcm_state.ms[0].decodeNibble(nibbles.lo);
            }

            out_idx += stride_samples;
        }

        // Convert the decoded i16 samples out to the destination type T slice
        Convert(i16, T).process(scratch_buffer[0..samples_to_decode], output[0..samples_to_decode]);

        self.data_pos += bytes_to_read;
        output = output[samples_to_decode..];
    }

    // Update current frame and return sub-slice of decoded samples.
    const total_samples = samples.len - output.len;
    self.frame_offset += @divExact(total_samples, channels);
    return samples[0..total_samples];
}
