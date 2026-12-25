const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const BitReader = @import("root.zig").BitReader;

/// Representation of a FLAC metadata block wrapper and its properties.
///
/// A FLAC file contains one or more metadata blocks preceding the raw audio
/// frames. These blocks store non-audio information such as stream parameters,
/// encoder configurations, seeking tables, and text tags.
pub const Metadata = union(Type) {
    // Describes the metadata type and corresponds to the native FLAC values.
    const Type = enum(u7) {
        stream_info = 0,
        padding = 1,
        application = 2,
        seek_table = 3,
        vorbis_comment = 4,
        cuesheet = 5,
        picture = 6,
    };

    /// Describes the result of parsing a metadata block from a FLAC stream.
    pub const ParseResult = struct {
        /// The parsed metadata value.
        value: Metadata,
        /// Flag indicating if this is the last block in the stream.
        /// When true, is directly followed by the first frame.
        last: bool,
        /// The total number of bytes read to parse the metadata,
        /// including the 32-bit header.
        size: usize,
    };

    pub const StreamInfo = @import("StreamInfo.zig");
    pub const Application = @import("Application.zig");
    pub const SeekPoint = @import("SeekPoint.zig");
    pub const VorbisComment = @import("VorbisComment.zig");
    pub const CueSheet = @import("CueSheet.zig");
    pub const Picture = @import("Picture.zig");

    /// Error set used when parsing FLAC metadata blocks.
    pub const ReadError = error{
        /// Encountered a metadata block header with a type ID greater than 6
        /// that has not been defined or recognized by the FLAC specification.
        UnknownMetadataType,
        /// The length of a metadata block is not equal to its stated size.
        IncorrectDataLength,
    } || StreamInfo.Error || VorbisComment.Error || SeekPoint.Error || CueSheet.Error;

    /// Crucial stream characteristics including sample rate, bit depth,
    /// channel count, total sample count, and the MD5 signature.
    /// This block is mandatory and always appears first in the stream.
    stream_info: StreamInfo,
    /// A blank block of reserved space used to allow in-place tag editing
    /// (such as inserting massive artwork or text comments) without
    /// forcing the encoder to rewrite the entire audio file payload.
    padding: usize,
    /// Third-party application data registered under a unique 32-bit ID.
    /// Used by specific software players or tools to embed custom metadata.
    application: Application,
    /// A look-up array of sample indices and corresponding byte offsets
    /// that allows players to perform instant, precise cueing and seeking
    /// without scanning the entire bitstream linearly.
    seek_table: []SeekPoint,
    /// A collection of human-readable text strings formatted as `KEY=Value`
    /// pairs (e.g., TITLE, ARTIST) conforming to the Vorbis Comment standard.
    vorbis_comment: VorbisComment,
    /// Structured data mapping out compact disc track listings, index positions,
    /// and media catalog numbers, typically used to split a single-file album rip.
    cuesheet: CueSheet,
    /// Front cover art, artist photos, logos, or other graphical assets
    /// embedded alongside their MIME type, description, and raw image payload.
    picture: Picture,

    /// Parses the metadata block from an upstream FLAC bitstream reader.
    ///
    /// * `allocator` - The memory allocator used to provision the application payload.
    /// * `br` - A bit reader for the FLAC stream.
    /// * `strict` - Enforce strict compliance with the FLAC Stream Subset profile.
    pub fn parse(allocator: Allocator, br: *BitReader, strict: bool) ReadError!ParseResult {
        const last = try br.takeBits(u1, 1) == 1;
        const meta_type = std.enums.fromInt(Type, try br.takeBits(u7, 7)) orelse {
            return error.UnknownMetadataType;
        };
        const expected: usize = try br.child.takeInt(u24, .big);
        var actual: usize = 0;

        const value: Metadata = switch (meta_type) {
            .stream_info => blk: {
                actual = 34;
                break :blk .{ .stream_info = try StreamInfo.parse(br, strict) };
            },
            .padding => blk: {
                actual = expected;
                try br.child.discardAll(expected);
                break :blk .{ .padding = expected };
            },
            .application => blk: {
                if (expected < @sizeOf(u32)) return error.IncorrectDataLength;
                actual = expected;
                break :blk .{ .application = try Application.parse(allocator, br, expected) };
            },
            .seek_table => .{ .seek_table = try SeekPoint.parseTable(allocator, br, &actual, expected) },
            .vorbis_comment => .{ .vorbis_comment = try VorbisComment.parse(allocator, br, &actual, expected) },
            .cuesheet => .{ .cuesheet = try CueSheet.parse(allocator, br, &actual, expected) },
            .picture => .{ .picture = try Picture.parse(allocator, br, &actual, expected) },
        };

        if (actual != expected) {
            value.deinit(allocator);
            return error.IncorrectDataLength;
        }

        return .{
            .value = value,
            .last = last,
            .size = actual + @sizeOf(u32), // header size
        };
    }

    /// Consumes all metadata, leaving the reader positioned at the offset of the first frame.
    ///
    /// * `br` - A bit reader for the FLAC stream.
    pub fn skipAll(br: *BitReader) BitReader.Error!void {
        var last = false;
        while (!last) {
            last = (try br.child.takeByte() & 0b10000000) != 0;
            const length: usize = try br.child.takeInt(u24, .big);
            try br.child.discardAll(length);
        }
    }

    /// Release all resources used by the metadata block.
    ///
    /// * `allocator` - The original allocator used during initialization.
    pub fn deinit(self: Metadata, allocator: Allocator) void {
        switch (self) {
            .application => |app| app.deinit(allocator),
            .seek_table => |points| allocator.free(points),
            .vorbis_comment => |comment| comment.deinit(allocator),
            .cuesheet => |cuesheet| cuesheet.deinit(allocator),
            .picture => |pic| pic.deinit(allocator),
            else => {},
        }
    }

    /// Provides custom format implementation which can be used by `std.fmt`.
    ///
    /// * `writer` - The writer instance to use for output.
    pub fn format(self: Metadata, writer: *Writer) Writer.Error!void {
        return switch (self) {
            .padding => |bytes| writer.print("PADDING: {Bi:.2}", .{bytes}),
            .seek_table => |points| {
                try writer.print("SEEKTABLE ({d} points)", .{points.len});
                for (points, 0..) |point, i| {
                    if (point.isPlaceholder()) {
                        const len = points.len - i;
                        try writer.print("\n  -> {d} placeholder{s}", .{
                            len,
                            if (len == 1) "" else "s",
                        });
                        break;
                    }
                    try writer.print("\n  -> {f}", .{point});
                }
            },
            inline else => |metadata| metadata.format(writer),
        };
    }
};
