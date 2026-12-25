//! Describes the audio stream format for WAVE, AIFF, and AIFF-C files.
//!
//! `Format` contains the metadata required to interpret the sample data stored
//! within an audio stream, including its encoding, sample representation,
//! channel count, sample rate, and block layout. It does not own or reference
//! the sample data itself.
//!
//! The structure represents the common properties shared by the supported
//! container formats while exposing container-specific extensions through the
//! `extra` field:
//!
//! - WAVE files may provide a `WAVEFORMATEXTENSIBLE` descriptor containing the
//!   speaker channel assignment, valid bits per sample, and subformat GUID.
//! - AIFF-C files may provide compression information describing the encoded
//!   sample format.
//! - Unknown or application-specific extensions can be preserved as an opaque
//!   payload for use by higher-level decoders.
//!
//! The fields in this structure correspond closely to the format metadata stored
//! in WAVE (`fmt `), AIFF (`COMM`), and AIFF-C (`COMM`) chunks, providing a
//! unified representation regardless of the source container.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Endian = std.builtin.Endian;
const Signedness = std.builtin.Signedness;

const riff = @import("riff");
const FourCC = riff.FourCC;

const ChannelMask = @import("channel_mask.zig").ChannelMask;
const Encoding = @import("encoding.zig").Encoding;

const Format = @This();

/// Represents the `WAVEFORMATEXTENSIBLE` found in WAVE formats.
pub const Extended = struct {
    /// Context dependent field that describes either:
    ///
    /// valid_bits_per_sample:
    /// The precision of the sample in bits.
    /// The value of this member should be less than or equal to the container size
    /// specified in the `decoder.format.bits_per-sample` field.
    ///
    /// samples_per_block:
    /// The number of samples contained in one compressed block.
    /// This value is useful for estimating buffer requirements for compressed formats
    /// that have a fixed number of samples within each block.
    /// Set this member to zero if each block of compressed audio data contains a
    /// variable number of samples. In this case, buffer-estimation and buffer-position
    /// information must be obtained in other ways.
    samples: u16,
    /// The assignment of channels in the multichannel stream to speaker positions.
    channel_mask: ChannelMask,
    /// Specifies the subformat.
    sub_format_guid: [16]u8,
};

/// Provides additional information about the sample data in AIFF-C format.
pub const Compression = struct {
    /// Identifier to describe the sample data type.
    kind: FourCC,
    /// Human-readable description of the data type.
    desc: []const u8,
    /// Flag indicating if seek points can be used with the data.
    can_seek: bool = false,
};

/// An empty `Format` struct initialized to all zero/default values.
pub const empty: Format = .{
    .endian = .native,
    .signedness = .signed,
    .encoding = .unknown,
    .channels = 0,
    .sample_rate = 0,
    .total_frames = 0,
    .byte_rate = 0,
    .block_align = 0,
    .bits_per_sample = 0,
    .extra = null,
};

/// The endianness of the data.
endian: Endian,
/// The signedness of the data.
signedness: Signedness,
/// Describes the encoding type of the data.
encoding: Encoding,
/// The number of distinct audio channels in the data.
channels: u16,
/// The sample rate of the audio, in Hertz (Hz).
sample_rate: u32,
/// The total number of frames (multi-channel samples) in the data.
total_frames: u64,
/// The number of bytes consumed per second.
byte_rate: u32,
/// The block alignment of the data.
block_align: u16,
/// The number of bits per individual sample.
bits_per_sample: u16,
/// Union containing format dependent and extended data.
extra: ?union(enum) {
    /// The raw payload.
    /// Assumes the decoder knows how to parse it depending on the encoding.
    payload: []const u8,
    /// A extensible Wave-format descriptor.
    ///
    /// Only used with WAVE formats.
    extended: Extended,
    /// Provides information about the compression data type.
    ///
    /// Only used with AIFF-C formats.
    compression: Compression,
},

/// Release all resources used by the format struct.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: Format, allocator: Allocator) void {
    if (self.extra) |extra| switch (extra) {
        .payload => |data| allocator.free(data),
        .compression => |comp| allocator.free(comp.desc),
        else => {},
    };
}
