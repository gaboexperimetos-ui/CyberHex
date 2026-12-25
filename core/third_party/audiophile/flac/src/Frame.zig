//! Architectural representation of a decoded FLAC audio frame.
//!
//! A FLAC bitstream is divided into independent, sequentially decodable blocks
//! of audio data called frames. Each frame consists of a strict header (containing
//! sample rate, block size, and channel assignment), followed by a series of
//! independent subframes (one per encoded channel), and terminates with a 16-bit CRC.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const build_options = @import("build_options");

const BitReader = @import("root.zig").BitReader;
const ChannelLayout = @import("channel_layout.zig").ChannelLayout;
const StreamInfo = @import("StreamInfo.zig");
const Subframe = @import("Subframe.zig");

const Frame = @This();

/// The maximum number of distinct audio channels supported by FLAC.
pub const max_channels = 8;
/// The maximum possible block size.
pub const max_block_size = 65535;
/// Sync code for frame headers.
const sync_code = 0b111111111111100;

/// Error set used when reading/decoding a complete FLAC frame header and its payload.
pub const ReadError = error{
    /// The sample rate specified in the frame header is invalid, uses a reserved
    /// bit pattern, or cannot be resolved by the decoder.
    InvalidSampleRate,
    /// The channel assignment or channel layout bits represent an invalid,
    /// reserved, or unsupported configuration.
    InvalidChannelLayout,
    /// The number of channels in the frame differs from what is defined in
    /// the STREAMINFO metadata block.
    InvalidChannelCount,
    /// The actual number of bytes in a frame or less/more than the min/max
    /// specified in the STREAMINFO metadata block;
    InvalidFrameSize,
    /// The calculated 8-bit CRC of the frame header or the 16-bit CRC of the
    /// entire frame footer does not match the checksum stored within the stream,
    /// indicating data corruption.
    ///
    /// This error is impossible when checksums are disabled.
    ChecksumMismatch,
} || Subframe.ReadError || BitReader.ReadUt8Error;

/// Describes how to interpret the block size.
const BlockingStrategy = enum(u1) {
    /// Fixed block size, number is the FLAC frame number.
    fixed,
    /// Variable block size, number is the sample number.
    variable,
};

/// A heap allocated buffer for decoding and mixing.
///
/// This buffer is subdivided and used for each subframe, but is owned
/// by the parent frame to remain contiguous and reduce memory fragmentation.
buffer: []i32,
/// An array of subframe slots, one used for each channel in the stream.
subframes: [max_channels]Subframe,
/// The metadata block, required by all FLAC files.
/// May not be present for FLAC used by other container formats.
info: StreamInfo,
/// The sampling rate, in Hertz (Hz).
sample_rate: u32,
/// The current block size of the frame.
/// This is the number of samples in each subframe.
block_size: u32,
/// Describes the channel layout of the frame.
channels: ChannelLayout,
/// The base number of bits used per sample.
sample_bits: u6,
/// Enforce strict compliance with the FLAC Stream Subset profile.
strict: bool,
/// Current frame or sample number encoded into the frame.
number: union(BlockingStrategy) {
    /// The FLAC frame number.
    fixed: u64,
    /// The first sample number in the block.
    variable: u64,
},

/// Initializes a Frame and allocates enough storage to contain the
/// maximum fully decoded frame in the stream.
///
/// * `allocator` - The memory allocator used for heap allocations.
/// * `info` - The STREAMINFO metadata block read from the stream.
/// * `strict` - Enforce strict compliance with the FLAC Stream Subset profile.
pub fn init(allocator: Allocator, info: StreamInfo, strict: bool) Allocator.Error!Frame {
    assert(info.channels > 0 and info.channels <= max_channels);

    // When using traditional subset, the maximum memory is known up-front.
    // Otherwise, the maximums need to be assumed, as it can change between frames.
    const buffer_len: usize, const stride: usize, const num_chans = if (strict)
        .{ @as(usize, info.max_block_size) * info.channels, info.max_block_size, info.channels }
    else
        .{ max_channels * max_block_size, max_block_size, max_channels };

    var frame: Frame = .{
        .buffer = try allocator.alloc(i32, buffer_len),
        .subframes = undefined,
        .info = info,
        .block_size = 0,
        .channels = .none,
        .sample_bits = 0,
        .sample_rate = 0,
        .strict = strict,
        .number = .{ .fixed = 0 },
    };

    // Portion out sub-slices of the buffer memory to subframes.
    for (frame.subframes[0..num_chans], 0..) |*subframe, channel| {
        subframe.* = .init(channel);
        subframe.buffer = frame.buffer[channel * stride ..][0..stride];
    }

    // Explicitly set unused channels to undefined.
    if (num_chans < frame.subframes.len) {
        for (frame.subframes[num_chans..]) |*sub| sub.* = undefined;
    }

    return frame;
}

/// Release all resources used by the FLAC frame.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: Frame, allocator: Allocator) void {
    allocator.free(self.buffer);
}

/// Reads the underlying stream and decodes the results into `self`.
/// Any subframes or data from the previous read are invalidated.
///
/// * `br` - A bit reader for the FLAC stream.
///
/// Returns the number of multi-channel samples (block size) in this frame.
pub fn read(self: *Frame, br: *BitReader) ReadError!usize {
    // Reset byte count
    br.byte_count = 0;
    // Parse the header
    self.readHeader(br) catch |err| {
        // EOF can be valid here
        if (err == error.EndOfStream) return 0;
        return err;
    };
    const channels = self.channels.count();
    // First subframe should always start byte-aligned if previous logic is correct
    assert(br.count == 0);
    // Loop through each subframe, one per channel
    for (self.subframes[0..channels]) |*subframe| {
        // Read the subframe header
        try subframe.read(br, self);
    }

    br.alignToByte();
    if (comptime build_options.checksums) {
        try br.child.discardAll(2);
    } else {
        const actual = br.crc16.final();
        const expect = try br.child.takeInt(u16, .big);
        if (actual != expect) return error.ChecksumMismatch;
    }
    // Checksum skips the bit-reader, so add manually
    br.byte_count += 2;

    // Validate frame bytes read.
    if (self.strict and (br.byte_count < self.info.min_frame_size or
        (self.info.max_frame_size > 0 and br.byte_count > self.info.max_frame_size)))
    {
        // std.debug.print("frame read: min={}, max={}, actual={}\n", .{
        //     self.info.min_frame_size,
        //     self.info.max_frame_size,
        //     br.byte_count,
        // });
        return error.InvalidFrameSize;
    }

    // Decorrelate side channels
    if (self.channels.isSideLayout()) {
        self.decorrelate();
    }

    return self.block_size;
}

/// Computes the required bits-per-sample for decoding the given channel.
///
/// * `channel` - The index of the channel (subframe).
/// * `wasted` - The number of wasted bits per sample, from the subframe header.
///
/// Returns the number of bits per sample.
pub fn bitsPerSample(self: *const Frame, channel: u8, wasted: u5) error{InvalidBitDepth}!u6 {
    var bps = self.sample_bits;
    const extra = switch (self.channels) {
        .left_side, .mid_side => channel == 1,
        .right_side => channel == 0,
        else => false,
    };
    // Side channels use an extra bit
    if (extra) bps += 1;
    if (wasted > bps) return error.InvalidBitDepth;
    bps -= wasted;
    return bps;
}

/// Decorrelates interchannel stereo streams to their final values.
///
/// The encoder will create mid and side signals based on the average and difference
/// (respectively) of the left and right channels. The encoder will then pass the best
/// form of the signal to the next stage.
fn decorrelate(self: *Frame) void {
    @setRuntimeSafety(false);
    const chan0 = self.subframes[0].buffer[0..self.block_size];
    const chan1 = self.subframes[1].buffer[0..self.block_size];

    switch (self.channels) {
        .left_side => {
            // Right = Left - Side
            for (chan0, chan1) |left, *side| {
                side.* = left -% side.*;
            }
        },
        .right_side => {
            // Left = Side + Right
            for (chan0, chan1) |*side, right| {
                side.* = side.* +% right;
            }
        },
        .mid_side => {
            for (chan0, chan1) |*mid, *side| {
                const m = mid.*;
                const s = side.*;

                // Shift arithmetic down cleanly first
                const left = m +% (s >> 1);
                const right = left -% s;

                // Write them out safely without stepping on your variables
                mid.* = left;
                side.* = right;
            }
        },
        else => unreachable,
    }
}

pub fn peekSampleNumber(self: *Frame, r: *Reader) !@Tuple(&.{ u64, u32 }) {
    // Peek 12 bytes and create a new reader over the bytes
    const peeked = try r.peek(12);
    var fixed: Reader = .fixed(peeked);
    var br: BitReader = .{ .child = &fixed };

    // Ensure reader is still in sync.
    if (sync_code != br.takeBits(u16, 15) catch unreachable) {
        return error.OutOfSync;
    }

    // Read blocking strategy, which determines if the number represents a sample or a frame.
    const blocking_stategy: BlockingStrategy = @enumFromInt(br.takeBits(u1, 1) catch unreachable);
    const block_size_bits: u4 = br.takeBits(u4, 4) catch unreachable;

    // Read 16 bits so far, bit buffer should be empty
    br.discardBits(12) catch unreachable;
    assert(br.count == 0);

    // Should be positioned to read sample/frame number
    const number = switch (blocking_stategy) {
        .fixed => try br.takeUtf8Int(31) * self.info.min_block_size,
        .variable => try br.takeUtf8Int(36),
    };

    // Calculate the block size depending on previously read value.
    const block_size = switch (block_size_bits) {
        0b0000 => return error.InvalidBlockSize,
        0b0001 => 192,
        // 0b0010...0b0101 => |n| 576 * std.math.pow(u16, 2, n - 2),
        0b0010...0b0101 => |n| @as(u32, 576) << (n - 2),
        0b0110 => @as(u32, br.takeByte() catch unreachable) + 1,
        0b0111 => @as(u32, br.takeInt(u16) catch unreachable) + 1,
        // 0b1000...0b1111 => |n| 256 * std.math.pow(u16, 2, n - 8),
        0b1000...0b1111 => |n| @as(u32, 256) << (n - 8),
    };

    return .{ number, block_size };
}

/// Reads and decodes a FLAC frame header from the stream, updating the values of this frame.
///
/// * `br` - A bit reader for the FLAC stream.
fn readHeader(self: *Frame, br: *BitReader) !void {
    // Initialize empty header and reset bit reader
    if (comptime build_options.checksums) {
        br.resetChecksum();
        br.crc8_enabled = true;
    }
    br.alignToByte();

    // Ensure reader is still in sync.
    if (sync_code != try br.takeBits(u16, 15)) {
        return error.OutOfSync;
    }

    // Read blocking strategy, which determines if the number represents a sample or a frame.
    const blocking_stategy: BlockingStrategy = @enumFromInt(try br.takeBits(u1, 1));

    // Just read raw for now, parse values at end of header
    // where more may need read depending on value.
    const block_size: u4 = try br.takeBits(u4, 4);
    const sample_rate: u4 = try br.takeBits(u4, 4);

    // Parse and validate channel assignments.
    switch (try br.takeBits(u4, 4)) {
        0b1011...0b1111 => {
            @branchHint(.cold);
            return error.InvalidChannelLayout;
        },
        else => |chan| {
            @branchHint(.likely);
            self.channels = @enumFromInt(1 + chan);
        },
    }
    if (self.strict and self.channels.count() != self.info.channels) {
        return error.InvalidChannelCount;
    }

    // Read and parse the sample bit depth.
    self.sample_bits = switch (try br.takeBits(u3, 3)) {
        // get from STREAMINFO metadata block
        0b000 => self.info.bits_per_sample,
        0b001 => 8,
        0b010 => 12,
        0b011 => {
            @branchHint(.cold);
            return error.InvalidBitDepth;
        },
        0b100 => 16,
        0b101 => 20,
        0b110 => 24,
        0b111 => 32,
    };
    if (self.strict and self.sample_bits != self.info.bits_per_sample) {
        return error.InvalidBitDepth;
    }

    // Should be byte-aligned after reserve bit if prior logic is correct
    assert(br.count == 1);
    try br.discardBits(1); // reserved bit
    assert(br.count == 0);

    // Read UTF-8 coded sample/frame number depending on block strategy
    self.number = switch (blocking_stategy) {
        .fixed => .{ .fixed = try br.takeUtf8Int(31) },
        .variable => .{ .variable = try br.takeUtf8Int(36) },
    };

    // Calculate the block size depending on previously read value.
    self.block_size = switch (block_size) {
        0b0000 => return error.InvalidBlockSize,
        0b0001 => 192,
        // 0b0010...0b0101 => |n| 576 * std.math.pow(u16, 2, n - 2),
        0b0010...0b0101 => |n| @as(u32, 576) << (n - 2),
        0b0110 => @as(u32, try br.takeByte()) + 1,
        0b0111 => @as(u32, try br.takeInt(u16)) + 1,
        // 0b1000...0b1111 => |n| 256 * std.math.pow(u16, 2, n - 8),
        0b1000...0b1111 => |n| @as(u32, 256) << (n - 8),
    };

    // Ensure block size is within bounds
    if (self.info.max_block_size > 0 and self.block_size > self.info.max_block_size) {
        return error.InvalidBlockSize;
    }

    // Calculate the sample rate depending on previously read value.
    self.sample_rate = switch (sample_rate) {
        // zig fmt: off
        // get from STREAMINFO metadata block
        0b0000 => self.info.sample_rate,
        0b0001 => 88200,  // 88.2kHz
        0b0010 => 176400, // 176.4kHz
        0b0011 => 192000, // 192kHz
        0b0100 => 8000,   // 8kHz
        0b0101 => 16000,  // 16kHz
        0b0110 => 22050,  // 22.05kHz
        0b0111 => 24000,  // 24kHz
        0b1000 => 32000,  // 32kHz
        0b1001 => 44100,  // 44.1kHz
        0b1010 => 48000,  // 48kHz
        0b1011 => 96000,  // 96kHz
        // get 8 bit sample rate (in kHz) from end of header
        0b1100 => @as(u32, try br.takeByte()) * 1000,
        // get 16 bit sample rate (in Hz) from end of header
        0b1101 => @as(u32, try br.takeInt(u16)),
        // get 16 bit sample rate (in tens of Hz) from end of header
        0b1110 => @as(u32, try br.takeInt(u16)) * 10,
        // invalid, to prevent sync-fooling string of 1s
        0b1111 => return error.InvalidSampleRate,
        // zig fmt: on
    };

    // Validate checksum, or discard byte if checksums are disabled.
    if (comptime build_options.checksums) {
        const actual = br.crc8.final();
        const expect = try br.child.takeByte();
        if (expect != actual) return error.ChecksumMismatch;
        // CRC-8 is only used for frame header
        br.crc8_enabled = false;
    } else {
        try br.child.discardAll(1);
    }
    // Checksum skips the bit-reader, so add one
    br.byte_count += 1;
}
