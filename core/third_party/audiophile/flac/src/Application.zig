//! Represents a FLAC `APPLICATION` metadata block.
//!
//! This block allows registered third-party software applications to embed
//! proprietary, application-specific metadata directly inside a standard
//! FLAC bitstream container wrapper without breaking standard player decoders.
//! Application IDs are registered centrally through the FLAC project.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const BitReader = @import("root.zig").BitReader;

const Error = BitReader.Error || Allocator.Error;
const Application = @This();

/// FLAC Foreign Metadata / Application Block IDs mapped from RFC 9639.
pub const Id = enum(u32) {
    /// FlacFile
    atch = 0x41544348,
    /// beSolo
    bsol = 0x42534F42,
    /// Bugs Player
    bugs = 0x42554753,
    /// GoldWave cue points
    cues = 0x43756573,
    /// CUE Splitter
    fica = 0x46696361,
    /// flac-tools
    ftol = 0x46746F6C,
    /// MOTB MetaCzar
    motb = 0x4D4F5442,
    /// MP3 Stream Editor
    mpse = 0x4D505345,
    /// MusicML: Music Metadata Language
    muml = 0x4D754D4C,
    /// Sound Devices RIFF chunk storage
    riff_upper = 0x52494646,
    /// Sound Font FLAC
    sffl = 0x5346464C,
    /// Sony Creative Software
    sony = 0x534F4E59,
    /// flacsqueeze
    sqez = 0x5351455A,
    /// TwistedWave
    ttwv = 0x54745776,
    /// UITS Embedding tools
    uits = 0x55495453,
    /// FLAC AIFF chunk storage[foreign-metadata]
    aiff = 0x61696666,
    /// flac-image
    imag = 0x696D6167,
    /// Parseable Embedded Extensible Metadata
    peem = 0x7065656D,
    /// QFLAC Studio
    qfst = 0x71667374,
    /// FLAC RIFF chunk storage[foreign-metadata]
    riff_lower = 0x72696666,
    /// TagTuner
    tune = 0x74756E65,
    /// FLAC Wave64 chunk storage[foreign-metadata]
    w64 = 0x77363420,
    /// XBAT
    xbat = 0x78626174,
    /// xmcd
    xmcd = 0x786D6364,

    // Non-exhaustive marker ensures compatibility with undocumented application IDs
    _,

    /// Provides custom format implementation which can be used by `std.fmt`.
    ///
    /// * `writer` - The writer instance to use for output.
    pub fn format(self: Id, writer: *Writer) Writer.Error!void {
        const bytes = if (std.builtin.Endian.native != .big)
            std.mem.toBytes(@byteSwap(@as(u32, @intFromEnum(self))))
        else
            std.mem.toBytes(self);

        for (bytes) |b| {
            if (std.ascii.isPrint(b)) continue;
            // Non-printable ASCII, just use hexadecimal ID value.
            return writer.print("0x{X:0>8}", .{@as(u32, @intFromEnum(self))});
        }
        // Use the ASCII encoded byte value as a string
        try writer.print("{s}", .{&bytes});
    }
};

/// The unique registered 32-bit application identifier.
///
/// [Registry](https://www.iana.org/assignments/flac/flac.xhtml)
id: Id,
/// The raw byte slice payload containing the application-specific data.
data: []const u8,

/// Parses an APPLICATION metadata block from an upstream FLAC bitstream reader.
///
/// * `allocator` - The memory allocator used to provision heap space for the application payload.
/// * `br` - A bit reader for the FLAC stream.
/// * `length` - The cumulative length in bytes of this metadata block as read from the block header.
pub fn parse(allocator: Allocator, br: *BitReader, length: usize) Error!Application {
    assert(br.count == 0);
    const id: Id = @enumFromInt(try br.child.takeInt(u32, .big));
    var data: []u8 = "";

    if (length > @sizeOf(u32)) {
        data = try allocator.alloc(u8, length - @sizeOf(u32));
        errdefer allocator.free(data);
        try br.child.readSliceAll(data);
    }

    return .{
        .id = id,
        .data = data,
    };
}

/// Release all resources used by the metadata block.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: Application, allocator: Allocator) void {
    allocator.free(self.data);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: Application, writer: *Writer) Writer.Error!void {
    try writer.print("APPLICATION: {f} ({Bi:.2})", .{
        self.id,
        self.data.len,
    });
}
