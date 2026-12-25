//! The core FLAC stream decoder and lifecycle coordinator.
//!
//! This type maintains the state machine for the bitstream parser, manages transient
//! heap allocations for decoded subframe buffers, tracks the read cursor position,
//! and orchestrates the transition from metadata block streaming into raw audio
//! frame playback.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const assert = std.debug.assert;
const Log2Int = std.math.Log2Int;

const common = @import("common");
pub const SeekImpl = common.SeekImpl;
pub const ByteSeekError = SeekImpl.Error;

pub const SeekError = error{
    SynchronizationFailed,
} || ByteSeekError || ReadError;

const BitReader = @import("root.zig").BitReader;
const Frame = @import("Frame.zig");
pub const ReadError = Frame.ReadError;

const Metadata = @import("metadata.zig").Metadata;
const SeekPoint = @import("SeekPoint.zig");
const StreamInfo = @import("StreamInfo.zig");

const Decoder = @This();

/// Error set used for initialization operations.
pub const OpenError = error{
    /// The metadata stream is malformed because it did not begin with a
    /// `STREAMINFO` block, which is strictly mandatory as the first block.
    MissingStreamInfo,
    /// Encountered a second `STREAMINFO` block later in the metadata chain;
    /// the FLAC specification strictly forbids more than one per stream.
    DuplicateStreamInfo,
    /// The magic bytes of the stream were incorrect.
    InvalidSignature,
    /// The decoder failed to synchronize by finding a frame in the stream.
    SynchronizationFailed,
} || Metadata.ReadError;

/// Function type for event callbacks.
///
/// * `decoder` - The decoder implementation.
/// * `event` - The event payload.
pub const EventFn = *const fn (decoder: ?*Decoder, event: Event) void;

/// Describes significant events that can occur during decoding.
pub const Event = union(enum) {
    /// Called when a metadata block is parsed.
    metadata: Metadata,
    /// Called when a seek operation moves the current position.
    seek: u64,
    /// Called when the decoder has reached the end of the data.
    done: void,
};

/// Configuration parameters for customizing the FLAC decoder's
/// initialization  and parsing behavior.
pub const Options = struct {
    /// When set to `true`, the decoder skips parsing non-essential metadata blocks.
    ///
    /// The STREAMINFO block is always parsed, regardless of this value.
    skip_metadata: bool = false,
    /// Enforce strict compliance with the FLAC Stream Subset profile.
    ///
    /// Do not disable this unless you understand the implications, and are
    /// prepared to handle them accordingly. Under normal circumstances,
    /// parameters such as bit-depth, channel count, sample rate, etc, all
    /// remain fixed throughout the entire stream.
    ///
    /// When disabled, it is then legal for these to change between frames.
    ///
    /// Requires ~2MiB of memory to be allocated for internal buffers, as
    /// no fixed size can be determined, and maximum limits must be assumed.
    strict: bool = true,
    /// When a seek table is not present, seeking falls back to a brute
    /// force implementation. Depending on the parameters of the stream,
    /// this can take multiple attempts to locate the correct frame.
    ///
    /// This value dictates how many attempts are made before the operation fails.
    /// Setting to `0` disables brute-force seeking.
    brute_force_attempts: usize = 32,
    /// Provides the implementation for seeking the underlying FLAC stream
    /// to a specified byte offset.
    ///
    /// When `null`, seek functionality is disabled, but otherwise has no effect.
    seek_impl: ?SeekImpl = null,
    /// Callback to be alerted to some significant events that can
    /// occurs during the decoding process.
    eventCallback: ?EventFn = null,
};

/// The "magic" signature of a FLAC container.
pub const magic_bytes = "fLaC";

/// The bit reader used for decoding.
reader: BitReader,
/// The current frame containing each channels data in subframes.
frame: Frame,
/// Metadata found in the stream.
/// Even if skipped, there will always be one item for stream info.
metadata: []const Metadata,
/// A list of seek points sorted by offset.
seek_points: []const SeekPoint,
/// The total number of frames read since the start of the stream.
frame_offset: u64,
/// Byte offset to where the sync code of the first frame.
first_frame_offset: u64,
/// The playback frequency of the audio stream in frames per second (Hz).
sample_rate: u32,
/// The number of samples read from the current frame.
block_offset: u32,
/// User-defined decoding parameters.
options: Options,
/// The number of discrete audio channels multiplexed within the data.
channels: u8,

/// Initializes a new FLAC decoder instance, parsing the stream header and metadata blocks.
///
/// Upon execution, this function validates the mandatory 4-byte `"fLaC"` stream
/// magic marker, processes the initial `STREAMINFO` block to resolve the audio topology,
/// and loops through all subsequent metadata blocks according to the provided `options`.
///
/// Once initialization returns successfully, the underlying stream pointer is
/// positioned exactly at the byte boundary of the first audio `Frame`.
///
/// * `allocator` - The memory allocator utilized for backing metadata and internal buffers.
/// * `reader` - A pointer to a `std.Io.Reader` providing the FLAC data.
/// * `options` - Custom decoding parameters.
pub fn init(allocator: Allocator, reader: *Reader, options: Options) OpenError!Decoder {
    var br: BitReader = .{ .child = reader };
    const peeked = try reader.peek(magic_bytes.len);
    var info: StreamInfo = .empty;
    var metadata: []Metadata = &.{};
    errdefer {
        for (metadata) |meta| meta.deinit(allocator);
        allocator.free(metadata);
    }

    var first_frame_offset: usize = 0;

    if (!std.mem.eql(u8, magic_bytes, peeked)) {
        // If not strict, attempt to synchronize and parse
        if (options.strict) {
            return error.InvalidSignature;
        }
        // First check if this STREAMINFO, and just missing magic bytes
        if (try probeStreamInfo(reader)) {
            metadata = try readMetadata(allocator, &br, &options, &first_frame_offset);
            info = metadata[0].stream_info;
        } else {
            // Otherwise, assume we are in the middle of garbage.
            // Use "worst-case" for STREAMINFO, and fine a sync code
            info = .streamless;
            first_frame_offset += try syncToNextFrame(reader);
        }
    } else {
        // Normal file with magic bytes
        @branchHint(.likely);
        reader.toss(magic_bytes.len);
        first_frame_offset += magic_bytes.len;
        metadata = try readMetadata(allocator, &br, &options, &first_frame_offset);
        info = metadata[0].stream_info;
    }

    // Get the slice of seek points (if any), excluding placeholder points.
    const seek_points = for (metadata) |item| {
        switch (item) {
            .seek_table => |points| break for (points, 0..) |point, i| {
                // Placeholders can only follow valid points
                if (point.isPlaceholder()) break points[0..i];
            } else points,
            else => continue,
        }
    } else &.{};

    return .{
        .reader = br,
        .frame = try Frame.init(allocator, info, options.strict),
        .metadata = metadata,
        .block_offset = 0,
        .frame_offset = 0,
        .channels = info.channels,
        .sample_rate = info.sample_rate,
        .options = options,
        .seek_points = seek_points,
        .first_frame_offset = @intCast(first_frame_offset),
    };
}

/// Release all resources used by the decoder, including metadata.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: *Decoder, allocator: Allocator) void {
    self.frame.deinit(allocator);
    for (self.metadata) |meta| meta.deinit(allocator);
    allocator.free(self.metadata);
}

/// Returns a flag indicating if seek operations are supported.
pub fn canSeek(self: *const Decoder) bool {
    return if (self.options.seek_impl) |seek_impl| switch (seek_impl) {
        .file, .fixed => true,
        .virtual => |vio| vio.seekTo != null,
    } else false;
}

/// Decodes a full FLAC frame.
///
/// Returns the block size of the new frame.
inline fn readFrame(self: *Decoder) ReadError!usize {
    return self.frame.read(&self.reader);
}

/// Tests is the next data in the stream is a STREAMINFO metadata block.
///
/// * `r` - The reader supplied during initialization.
///
/// The read position will not be moved.
fn probeStreamInfo(r: *Reader) OpenError!bool {
    const stream_info_size = 34;
    const peeked = try r.peek(stream_info_size);

    const allocator = Allocator.failing;
    var fixed: Reader = .fixed(peeked);
    var br: BitReader = .{ .child = &fixed };

    const result = Metadata.parse(allocator, &br, false) catch {
        return false;
    };
    return result.value == .stream_info;
}

/// Reads the metadata blocks that proceed the audio data.
///
/// * `allocator` - The memory allocator utilized for backing the metadata.
/// * `br` - A bit reader for the FLAC stream.
/// * `skip` - Flag indicating if non-essential metadata will be skipped.
fn readMetadata(allocator: Allocator, br: *BitReader, options: *const Options, total_size: *usize) OpenError![]Metadata {
    var list: std.ArrayList(Metadata) = try .initCapacity(allocator, 1);
    errdefer {
        for (list.items) |metadata| metadata.deinit(allocator);
        list.deinit(allocator);
    }

    // Ensure first metadata is STREAMINFO block.
    var result = try Metadata.parse(allocator, br, options.strict);
    if (result.value != .stream_info) {
        result.value.deinit(allocator);
        return error.MissingStreamInfo;
    }
    total_size.* += result.size;
    list.appendAssumeCapacity(result.value);
    // Fire metadata callback if defined
    if (options.eventCallback) |func| {
        func(null, .{ .metadata = result.value });
    }

    if (options.skip_metadata) {
        // If skip, just consume the metadata blocks without allocating
        try Metadata.skipAll(br);
    } else {
        // Otherwise parse and add to list
        while (!result.last) {
            result = try Metadata.parse(allocator, br, options.strict);
            if (result.value == .stream_info) {
                // Only one STREAMINFO is permitted
                return error.DuplicateStreamInfo;
            }
            total_size.* += result.size;
            try list.append(allocator, result.value);
            // Fire metadata callback if defined
            if (options.eventCallback) |func| {
                func(null, .{ .metadata = result.value });
            }
        }
    }
    // Return the completed list
    return list.toOwnedSlice(allocator);
}

/// Reads audio data into the provided buffer, decoding frames on-demand from the stream.
/// The returned sub-slice represents the exact window of valid, interleaved audio data.
///
/// * `T` - The target sample data type (`i16`, `i24`, `i32`, `f32`, or `f64`).
/// * `buffer` - The destination slice to fill with processed audio frames.
///
/// Returns: A sub-slice of `buffer` pointing to the decoded multi-channel frames.
pub fn read(self: *Decoder, comptime T: type, buffer: []T) ReadError![]T {
    const num_channels = self.frame.info.channels;
    if (buffer.len < num_channels) {
        if (self.options.eventCallback) |func| func(self, .done);
        return buffer[0..0];
    }

    // Align the requested capacity to full frames right up front.
    const total_samples = @divFloor(buffer.len, num_channels) * num_channels;
    var out_idx: usize = 0;
    var eof: bool = false;

    while (out_idx < total_samples) {
        if (self.block_offset >= self.frame.block_size) {
            if (try self.readFrame() == 0) {
                eof = true;
                break;
            }
            self.block_offset = 0;
        }

        // Calculate frame headroom, then scale to max available samples
        const available_frames = self.frame.block_size - self.block_offset;
        const requested_frames = (total_samples - out_idx) / num_channels;
        const n_frames = @min(requested_frames, available_frames);
        const n_samples = n_frames * num_channels;

        // Advance the slice pointer forward to prevent overwriting previous data
        const output = buffer[out_idx..][0..n_samples];

        switch (num_channels) {
            1 => self.postProcessMono(T, output),
            2 => self.postProcessStereo(T, n_frames, output),
            else => self.postProcess(T, n_frames, output),
        }

        // Increment number of frames read
        self.frame_offset += n_frames;
        self.block_offset += @intCast(n_frames);
        out_idx += n_samples;
    }

    // If EOF and total number of frames is defined and does not match
    if (eof and
        self.frame.info.sample_count > 0 and
        self.frame_offset != self.frame.info.sample_count)
    {
        return error.EndOfStream;
    }

    return buffer[0..out_idx];
}

/// Processes a single channel of audio data by applying alignment corrections,
/// scaling bit-depth boundaries, and converting raw `i32` data to the requested
/// destination type.
///
/// * `T` - The destination sample type (`i16`, `i24`, `i32`, `f32`, or `f64`).
/// * `output` - The destination slice to fill with processed mono audio samples.
///
/// Caller guarantees that the remaining unconsumed samples in the frame
/// will be able to fill the output buffer to its capacity.
fn postProcessMono(self: *Decoder, comptime T: type, output: []T) void {
    // Initialize data for a fixed single channel layout
    const mono: ChannelData = .init(T, &self.frame, 0, self.block_offset, output.len);

    // Early out if requesting 32-bit and source BPS is 32-bit
    if (T == i32 and self.frame.info.bits_per_sample == 32) {
        @memcpy(output, mono.data);
        return;
    }

    // Use optimal vector size for source input.
    const vec_size = std.simd.suggestVectorLength(i32) orelse 8;

    // Pre-compute scale factor for floating point output.
    // This is a no-op for integer output.
    const scale_factor = scaleFactor(T, self.frame.info.bits_per_sample);
    const scale_vec: @Vector(vec_size, T) = @splat(scale_factor);

    const shift_vec = mono.shiftVec(vec_size);
    var i: usize = 0;

    // SIMD loop
    while (i + vec_size < output.len) : (i += vec_size) {
        // Shift based on sum of wasted bits, conversion, and source BPS.
        var src_vec: @Vector(vec_size, i32) = mono.data[i..][0..vec_size].*;
        src_vec = if (mono.widen)
            src_vec << shift_vec
        else
            src_vec >> shift_vec;

        // Create final result vector
        const result: @Vector(vec_size, T) = switch (T) {
            i16, i24 => @truncate(src_vec),
            i32 => src_vec,
            f32, f64 => |F| @as(@Vector(vec_size, F), @floatFromInt(src_vec)) * scale_vec,
            else => unreachable,
        };

        // Store the values in the output buffer
        output[i..][0..vec_size].* = result;
    }

    // Scalar cleanup for remaining odd frames.
    // Same as above, just using scalar values.
    while (i < output.len) : (i += 1) {
        const result = if (mono.widen)
            mono.data[i] << mono.shift
        else
            mono.data[i] >> mono.shift;

        output[i] = switch (T) {
            i16, i24 => @truncate(result),
            i32 => result,
            f32, f64 => |F| @as(F, @floatFromInt(result)) * scale_factor,
            else => unreachable,
        };
    }
}

/// Processes a single channel of audio data by applying alignment corrections,
/// scaling bit-depth boundaries, and converting raw `i32` data to the requested
/// destination type.
///
/// * `T` - The destination sample type (`i16`, `i24`, `i32`, `f32`, or `f64`).
/// * `total_frames` - The number of multi-channel audio frames to interleave and format.
/// * `output` - The destination slice to fill with processed mono audio samples.
///
/// Caller guarantees that the remaining unconsumed samples in the frame
/// will be able to fill the output buffer to its capacity.
fn postProcessStereo(self: *Decoder, comptime T: type, total_frames: usize, output: []T) void {
    // Initialize data for a fixed two channel layout
    assert(output.len % 2 == 0);
    const stereo = [_]ChannelData{
        .init(T, &self.frame, 0, self.block_offset, total_frames),
        .init(T, &self.frame, 1, self.block_offset, total_frames),
    };

    // Use optimal vector size for source input.
    const vec_size = std.simd.suggestVectorLength(i32) orelse 8;

    // Pre-compute scale factor for floating point output.
    // This is a no-op for integer output.
    const scale_factor = scaleFactor(T, self.frame.info.bits_per_sample);
    const scale_vec: @Vector(vec_size, T) = @splat(scale_factor);

    // Create the shift vectors that account for both wasted bits and BPS conversion
    const l_shift = stereo[0].shiftVec(vec_size);
    const r_shift = stereo[1].shiftVec(vec_size);

    // Create masks for interleaving with SIMD shuffles
    const mask_lo = comptime makeInterleaveMask(vec_size, .low);
    const mask_hi = comptime makeInterleaveMask(vec_size, .high);

    var i: usize = 0;
    var out_idx: usize = 0;

    // SIMD multi-channel loop
    while (i + vec_size <= total_frames) : (i += vec_size) {
        // Load raw subframe slices and apply channel-specific bit-shifts
        var l_vec: @Vector(vec_size, i32) = stereo[0].data[i..][0..vec_size].*;
        var r_vec: @Vector(vec_size, i32) = stereo[1].data[i..][0..vec_size].*;
        // Shift left/right based on sum of wasted bits, conversion, and source BPS.
        l_vec = if (stereo[0].widen) l_vec << l_shift else l_vec >> l_shift;
        r_vec = if (stereo[1].widen) r_vec << r_shift else r_vec >> r_shift;

        // Interleave channels directly from SIMD registers
        const chunk_lo = @shuffle(i32, l_vec, r_vec, mask_lo);
        const chunk_hi = @shuffle(i32, l_vec, r_vec, mask_hi);

        // Create final result vector for left channel
        const l_result: @Vector(vec_size, T) = switch (T) {
            i16, i24 => @truncate(chunk_lo),
            i32 => chunk_lo,
            f32, f64 => |F| @as(@Vector(vec_size, F), @floatFromInt(chunk_lo)) * scale_vec,
            else => unreachable,
        };

        // Create final result vector for right channel
        const r_result: @Vector(vec_size, T) = switch (T) {
            i16, i24 => @truncate(chunk_hi),
            i32 => chunk_hi,
            f32, f64 => |F| @as(@Vector(vec_size, F), @floatFromInt(chunk_hi)) * scale_vec,
            else => unreachable,
        };

        // Store the values in the output buffer
        // zig fmt: off
        output[out_idx..            ][0..vec_size].* = l_result;
        output[out_idx + vec_size ..][0..vec_size].* = r_result;
        // zig fmt: on
        out_idx += vec_size * stereo.len;
    }

    // Scalar cleanup for remaining odd frames.
    // Same as above, just using scalar values and naive interleaving with a loop.
    while (i < total_frames) : (i += 1) {
        for (stereo, 0..) |chan, c| {
            const result = if (chan.widen)
                chan.data[i] << chan.shift
            else
                chan.data[i] >> chan.shift;

            output[out_idx + c] = switch (T) {
                i16, i24 => @truncate(result),
                i32 => result,
                f32, f64 => |F| @as(F, @floatFromInt(result)) * scale_factor,
                else => unreachable,
            };
        }
        out_idx += stereo.len;
    }
}

/// Reads contiguous left and right subframe channels, recovers wasted bits,
/// interleaves the channels on-demand using SIMD registers, and formats the
/// result directly into the output slice.
///
/// * `T` - The destination sample type (`i16`, `i24`, `i32`, `f32`, or `f64`).
/// * `total_frames` - The number of multi-channel audio frames to interleave and format.
/// * `output` - The interleaved destination slice to fill with processed stereo audio samples.
///
/// Caller guarantees that the remaining unconsumed samples in the frame
/// will be able to fill the output buffer to its capacity.
fn postProcess(self: *Decoder, comptime T: type, total_frames: usize, output: []T) void {
    assert(output.len % total_frames == 0);

    // Pre-compute scale factor for floating point types.
    // This is a no-op for integer types.
    const scale_factor = scaleFactor(T, self.frame.info.bits_per_sample);

    var chan_buffer: [Frame.max_channels]ChannelData = undefined;
    const channels = chan_buffer[0..self.channels];

    for (channels, 0..) |*chan, i| {
        chan.* = .init(T, &self.frame, i, self.block_offset, total_frames);
    }

    var out_idx: usize = 0;
    // Scalar fallback for remaining odd frames
    for (0..total_frames) |i| {
        for (channels, 0..) |chan, c| {
            const result = if (chan.widen)
                chan.data[i] << chan.shift
            else
                chan.data[i] >> chan.shift;

            output[out_idx + c] = switch (T) {
                i16, i24 => @truncate(result),
                i32 => result,
                f32, f64 => |F| @as(F, @floatFromInt(result)) * scale_factor,
                else => unreachable,
            };
        }
        out_idx += channels.len;
    }
}

/// Computes the scale factor required to convert an integer
/// with the given bits per sample to a floating point value.
///
/// * `T`: The output sample type.
/// * `source_bps`: The bits per sample of the source data.
///
/// The scale factor as type of `T`.
/// Always returns `0` when `T` is an integer.
fn scaleFactor(comptime T: type, source_bps: u6) T {
    return switch (T) {
        f32, f64 => |F| blk: {
            const shift_amt: u5 = @intCast(source_bps - 1);
            const max_val = @as(F, @floatFromInt(@as(u32, 1) << shift_amt));
            break :blk 1.0 / max_val;
        },
        else => 0,
    };
}

/// Generates a shuffle mask to interleave elements from two vectors at compile time.
///
/// * `size` - The required length of the mask.
/// * `half` - The half to of the vector to create mask for.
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

/// Internal type used for describing channel-specific shift operations.
const ChannelData = struct {
    /// A slice containing the channel samples.
    data: []const i32,
    /// The amount of shift to apply to the sample data.
    shift: Log2Int(i32),
    /// Flag indicating if the shift is narrowing or widening the sample.
    ///
    /// When true, sample the needs left-shift by the `shift` amount.
    /// When false, sample the needs right-shift by the `shift` amount.
    widen: bool,

    /// Initializes the channel and computes the required shift based on BPS and `T`.
    ///
    /// * `T` - The target sample type the data is being converted to.
    /// * `frame` - The parent frame containing the subframes.
    /// * `index` - The channel (subframe) index.
    /// * `offset` - An offset into the subframes data block.
    /// * `len` - The required block size of the sample data.
    pub fn init(comptime T: type, frame: *const Frame, index: usize, offset: usize, len: usize) ChannelData {
        const target_bps: i8 = switch (T) {
            i16, i24, i32 => @bitSizeOf(T),
            f32, f64 => frame.info.bits_per_sample,
            else => unreachable,
        };

        const sub = &frame.subframes[index];
        const diff = target_bps - @as(i8, frame.info.bits_per_sample) + sub.wasted_bits;
        return .{
            .data = sub.buffer[offset..][0..len],
            .shift = @intCast(@abs(diff)),
            .widen = diff >= 0,
        };
    }

    /// Returns a vector for shifting sample data using SIMD.
    ///
    /// * `vec_size` - The length of the vector being shifted.
    pub inline fn shiftVec(self: ChannelData, vec_size: comptime_int) @Vector(vec_size, Log2Int(i32)) {
        return @splat(self.shift);
    }
};

/// Advances the stream until either EOF or the sync code of a frame header is found.
/// 
/// * `r` - The base reader providing the stream data.
///
/// Returns the number of bytes read.
fn syncToNextFrame(r: *Reader) error{SynchronizationFailed, ReadFailed, EndOfStream}!usize {
    // The 14-bit sync code shifted to the top of a 16-bit space:
    // 1111 1111 1111 1000 -> 0xFFF8
    const sync_code = 0b1111111111111000; 
    // A mask to isolate only the top 14 bits:
    // 1111 1111 1111 1100 -> 0xFFFC
    const sync_mask = 0b1111111111111100;
    // Frame headers are always byte aligned
    var count: usize = 0;
    while (true) : (count += 1) {
        const peeked = try r.peekInt(u16, .big);
        // Mask off the lower 2 dynamic bits and check the sync code
        if ((peeked & sync_mask) == sync_code) {
            // Found a potential match
            return count;
        }
        // Move forward 1 byte and scan again
        r.toss(1);
    }
    return error.SynchronizationFailed;
}

/// Seeks the underlying stream to the absolute byte offset.
///
/// * `offset` - The absolute byte offset to seek to.
fn seekToByte(self: *Decoder, offset: u64) ByteSeekError!void {
    if (self.options.seek_impl) |impl| {
        // Clear buffers bits and ensure an invalid offset to trigger a new read
        self.reader.alignToByte();
        self.block_offset = std.math.maxInt(u32);
        return impl.seekTo(self.reader.child, offset);
    }
    return error.Unsupported;
}

/// Returns the current number of bytes read since the decoder was initialized..
pub fn getBytePos(self: *Decoder) ByteSeekError!u64 {
    if (self.options.seek_impl) |impl| {
        return impl.getPos(self.reader.child);
    }
    return error.Unsupported;
}

/// Returns the total number of bytes in the stream.
pub fn getEndBytePos(self: *Decoder) ByteSeekError!u64 {
    if (self.options.seek_impl) |impl| {
        return impl.getEndPos(self.reader.child);
    }
    return error.Unsupported;
}

/// Performs a binary search to find the seek point whose sample_number is less
/// than or equal to target_sample.
fn findClosestSeekPoint(seek_points: []const SeekPoint, target_sample: u64) ?SeekPoint {
    if (seek_points.len == 0) return null;

    var low: usize = 0;
    var high: usize = seek_points.len - 1;
    var best_match: ?SeekPoint = null;

    // Handle the boundary case where the target is earlier than the very first seek point
    if (target_sample < seek_points[0].sample_number) return null;

    while (low <= high) {
        const mid = low + (high - low) / 2;
        const point = seek_points[mid];

        if (point.sample_number == target_sample) {
            return point; // Exact match found!
        } else if (point.sample_number < target_sample) {
            best_match = point; // Best candidate so far
            low = mid + 1;      // Keep searching right to see if a closer one exists
        } else {
            if (mid == 0) break;
            high = mid - 1;     // Too far right, search left
        }
    }
    return best_match;
}

/// Seeks to the specified multi-channel frame offset.
///
/// * `frame_offset` - The absolute frame offset to seek to.
pub fn seekTo(self: *Decoder, frame_offset: u64) SeekError!void {
    // Early-out if no seek implementation is defined
    if (self.options.seek_impl == null) return error.Unsupported;

    // If seek points are present, do binary search to find closest point
    // that precedes the target sample.
    if (findClosestSeekPoint(self.seek_points, frame_offset)) |point| {
        try self.seekToByte(point.offset + self.first_frame_offset);
        self.frame_offset = point.sample_number;
        while (true) {
            // Read the frame header and subframes
            const block_size = self.readFrame() catch {
                return error.SeekFailed;
            };
            // Check if our target sample falls within this specific frame
            if (frame_offset >= self.frame_offset and frame_offset < self.frame_offset + block_size) {
                const diff = frame_offset - self.frame_offset;
                self.block_offset = @intCast(diff);
                self.frame_offset += diff;
                if (self.options.eventCallback) |func| {
                    func(self, .{ .seek = frame_offset });
                }
                break;
            }
            // Target is further ahead, advance our sample cursor and read the next frame
            self.frame_offset += block_size;
        }
    } else if (self.options.brute_force_attempts > 0) {
        self.seekToBruteForce(frame_offset) catch return error.SeekFailed;
    } else {
        return error.Unsupported;
    }
}

/// Seeks to the specified multi-channel frame offset using brute-force
/// to find the correct offset without a seek table.
///
/// * `frame_offset` - The absolute frame offset to seek to.
pub fn seekToBruteForce(self: *Decoder, frame_offset: u64) SeekError!void {
    // Early out of if total number of samples if not known
    const total_samples: u64 = self.frame.info.sample_count;
    if (total_samples == 0) return error.Unsupported;
    // Define the extents of the search area
    var low_byte: u64 = self.first_frame_offset;
    var high_byte: u64 = try self.getEndBytePos();
    
    // Compute rough ratio based on file size and total samples
    const total_audio_bytes = high_byte - low_byte;
    const bytes_per_sample = @as(f64, @floatFromInt(total_audio_bytes)) / @as(f64, @floatFromInt(total_samples));

    // Initialize a best guess as a starting location
    var best_match_byte: u64 = low_byte;
    var best_match_sample: u64 = 0;
    var current_guess_byte = low_byte + @as(u64, @intFromFloat(@as(f64, @floatFromInt(frame_offset)) * bytes_per_sample));
    
    // Loop until found, 
    var attempts: usize = 0;
    while (low_byte <= high_byte and attempts < self.options.brute_force_attempts) : (attempts += 1) {
        current_guess_byte = std.math.clamp(current_guess_byte, low_byte, high_byte);
        // Seek the stream to our best guess
        try self.seekToByte(current_guess_byte);
        // Sync the stream to the next frame header
        const bytes_skipped = syncToNextFrame(self.reader.child) catch |err| {
            // Hit EOF, shift window back and try again
            if (err == error.EndOfStream) {
                if (current_guess_byte <= low_byte) break;
                high_byte = current_guess_byte - 1;
                current_guess_byte = low_byte + (high_byte - low_byte) / 2;
                continue;
            }
            return err;
        };

        const actual_frame_byte = current_guess_byte + bytes_skipped;
        // Peek at the frame header to get its start sample and block size
        const frame_sample, const block_size = self.frame.peekSampleNumber(self.reader.child) catch {
            // False positive, skip past the fake 0xFFF8 sequence and resume scanning.
            current_guess_byte = actual_frame_byte + 2;
            continue;
        };

        if (frame_offset >= frame_sample and frame_offset < frame_sample + block_size) {
            // Sample is within this frame
            best_match_byte = actual_frame_byte;
            best_match_sample = frame_sample;
            break;
        } else if (frame_sample < frame_offset) {
            // Target is after this frame, shift window right
            if (frame_sample >= best_match_sample) {
                best_match_byte = actual_frame_byte;
                best_match_sample = frame_sample;
            }
            low_byte = actual_frame_byte + 1;
        } else {
            // Target is before this frame, shift window left
            if (actual_frame_byte == 0) break;
            high_byte = actual_frame_byte - 1;
        }

        // Adjust the scanning window
        current_guess_byte = low_byte + (high_byte - low_byte) / 2;
    }

    try self.seekToByte(best_match_byte);

    // Update block size tracking
    var current_block_size = try self.readFrame();
    var current_frame_sample = best_match_sample;

    // Loop until we reach the exact sample
    while (true) {
        if (frame_offset >= current_frame_sample and frame_offset < current_frame_sample + current_block_size) {
            // Update offset variables
            self.block_offset = @intCast(frame_offset - current_frame_sample);
            self.frame_offset += self.block_offset;
            // Fire event callback if defined
            if (self.options.eventCallback) |func| {
                func(self, .{ .seek = self.frame_offset });
            }
            break;
        }
        // Decode the frame
        current_frame_sample += current_block_size;
        current_block_size = try self.readFrame();
    }
}

