//! Represents an active data window into a specific block payload.
//! It exposes the validated `FourCC` identifier, the available payload size,
//! and a pointer-stable stream reader restricted to the chunk's boundaries.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Limited = Reader.Limited;
const Writer = std.Io.Writer;

const FourCC = @import("FourCC.zig");

pub const Header = @import("ChunkHeader.zig");

const Chunk = @This();

/// An empty chunk initialized to all zero values.
pub const empty: Chunk = .{
    .id = .none,
    .padding = 0,
    .payload_size = 0,
    .total_size = 0,
    .absolute_offset = 0,
    .payload_offset = 0,
};

/// Identifier for the chunk.
id: FourCC,
/// The number of padding bytes that should be discarded.
padding: u32,
/// The total size of the payload.
payload_size: u64,
/// The total size of the chunk, including its header, payload, and padding.
total_size: u64,
/// Absolute byte offset of this chunk from the start of the file.
absolute_offset: usize,
/// Absolute byte offset of the chunk payload from the start of the file.
payload_offset: usize,

/// Returns a reader implementation restricted to the payload of the chunk.
///
/// * `reader` - The parent reader, positioned at the start of the chunk payload.
pub fn payload(self: Chunk, reader: *Reader, buffer: []u8) Limited {
    return Reader.limited(reader, .limited64(self.payload_size), buffer);
}

/// Advances the reader past this chunk.
///
/// * `reader` - The parent reader, positioned at the start of the chunk payload.
pub fn skip(self: Chunk, reader: *Reader) Reader.Error!void {
    try reader.discardAll(self.payload_size + self.padding);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: Chunk, writer: *Writer) Writer.Error!void {
    if (self.id.isAscii()) {
        try writer.print("\"{f}\" ({Bi:>.2})", .{ self.id, self.payload_size });
    } else {
        try writer.print("{f} ({Bi:>.2})", .{ self.id, self.payload_size });
    }
}

test "Chunk.format" {
    const header = Chunk{
        .id = .{ .bytes = "data".* },
        .padding = 0,
        .payload_size = 1024,
        .total_size = 1048,
        .absolute_offset = 0,
        .payload_offset = 0,
    };

    var buffer: [64]u8 = undefined;
    const written = try std.fmt.bufPrint(&buffer, "{f}", .{header});
    try std.testing.expectEqualStrings("\"data\" (1.00KiB)", written);
}
