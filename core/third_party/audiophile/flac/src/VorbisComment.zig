//! Parses and encapsulates a FLAC `VORBIS_COMMENT` metadata block.
//!
//! The Vorbis Comment mechanism handles human-readable metadata text key/value pairs
//! (frequently referenced as tags, such as TITLE, ARTIST, ALBUM). Keys are
//! case-insensitive ASCII, while values are encoded as standard UTF-8 text strings.

const std = @import("std");
const Writer = std.Io.Writer;
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;

const BitReader = @import("root.zig").BitReader;
const util = @import("util.zig");
const validateAndAdd = util.validateAndAdd;

const VorbisComment = @This();

/// Error set used when parsing Vorbis comments.
pub const Error = error{
    /// An entry is missing the `=` delimiter.
    MissingDelimiter,
    /// A key contains non-printable ASCII characters, or a value contains invalid
    /// UTF-8 encoding.
    InvalidTextEncoding,
} || BitReader.Error || Allocator.Error || util.DataLengthError;

/// An iterator used to traverse and automatically parse raw comment
/// lines into structured keys and values.
///
/// The lifetime of the iterator is bound to the lifetime of the parent comment.
pub const Iterator = struct {
    pub const Entry = struct {
        key: []const u8,
        value: []const u8,
    };

    /// The internal tracking offset.
    index: usize,
    /// The raw comment values.
    list: []const []const u8,

    /// Retrieves the next entry inside the comment, or `null` when list is exhausted.
    pub fn next(self: *Iterator) ?Entry {
        if (self.index >= self.list.len) return null;
        defer self.index += 1;

        const item = self.list[self.index];
        if (std.mem.indexOfScalar(u8, item, '=')) |idx| {
            @branchHint(.likely);
            return .{
                .key = item[0..idx],
                .value = item[idx + 1 ..],
            };
        }

        return .{
            .key = item,
            .value = "",
        };
    }

    /// Rewinds the execution tracker of the iterator back to the beginning of the list.
    pub fn reset(self: *Iterator) void {
        self.index = 0;
    }
};

/// A dynamically allocated heap string identifying the library or
/// application responsible for encoding the audio stream.
vendor: []const u8,
/// A dynamically allocated array of raw text comments, where each item
/// is formatted as a single heap-allocated string containing a KEY=VALUE
/// pattern sequence.
entries: []const []const u8,

/// Reads and memory-allocates a complete Vorbis Comment header segment
/// directly out of a FLAC bitstream.
///
/// * `allocator` - The primary heap allocator context utilized to reserve heap
/// * `br` - A bit reader for the FLAC stream.
/// * `size` - An accumulator for adding number of bytes read to for validation.
/// * `max_length` - The required length this metadata must read.
pub fn parse(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) Error!VorbisComment {
    // Ensure byte-alignment
    assert(br.count == 0);

    const vendor_length = try br.child.takeInt(u32, .little);
    try validateAndAdd(size, @sizeOf(u32) + vendor_length, max_length);
    const vendor = try allocator.alloc(u8, vendor_length);
    errdefer allocator.free(vendor);
    try br.child.readSliceAll(vendor);

    const count = try br.child.takeInt(u32, .little);
    try validateAndAdd(size, @sizeOf(u32), max_length);
    var list: std.ArrayList([]const u8) = try .initCapacity(allocator, count);
    errdefer {
        for (list.items) |item| allocator.free(item);
        list.deinit(allocator);
    }

    for (0..count) |_| {
        const len = try br.child.takeInt(u32, .little);
        try validateAndAdd(size, @sizeOf(u32) + len, max_length);
        const item = try allocator.alloc(u8, len);
        errdefer allocator.free(item);
        try br.child.readSliceAll(item);
        try validateEntry(item);
        list.appendAssumeCapacity(item);
    }

    return .{
        .vendor = vendor,
        .entries = try list.toOwnedSlice(allocator),
    };
}

/// Validates an entry to ensure it conforms with the Vorbis
/// comment [specification](https://www.xiph.org/vorbis/doc/v-comment.html).
fn validateEntry(item: []const u8) error{ InvalidTextEncoding, MissingDelimiter }!void {
    const key = std.mem.sliceTo(item, '=');

    // If the slice length matches the item length, no '=' delimiter was found
    if (key.len == item.len) return error.MissingDelimiter;

    for (key) |b| switch (b) {
        0x20...0x7D => continue,
        else => return error.InvalidTextEncoding,
    };

    // Safely grab everything after the '=', even if it's an empty slice
    const value = item[key.len + 1 ..];
    if (!std.unicode.utf8ValidateSlice(value)) {
        return error.InvalidTextEncoding;
    }
}

/// Returns an iterator for enumerating the comment entries as key/value pairs.
pub fn iterator(self: VorbisComment) Iterator {
    return .{
        .index = 0,
        .list = self.entries,
    };
}

/// Release all resources used by the metadata block.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: VorbisComment, allocator: Allocator) void {
    allocator.free(self.vendor);
    for (self.entries) |entry| allocator.free(entry);
    allocator.free(self.entries);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: VorbisComment, writer: *Writer) Writer.Error!void {
    try writer.print("VORBIS_COMMENT ({s})", .{self.vendor});
    var iter = self.iterator();
    const space_buffer: [32]u8 = @splat(' ');

    while (iter.next()) |entry| {
        try writer.print("\n  -> {s}: ", .{entry.key});
        var lines = std.mem.splitScalar(u8, entry.value, '\n');

        var i: usize = 0;
        while (lines.next()) |line| : (i += 1) {
            if (i > 0) {
                try writer.writeByte('\n');
                var num_spaces = 7 + entry.key.len;
                // Align multiline values with spaces
                while (num_spaces > 0) {
                    const spaces = space_buffer[0..@min(num_spaces, space_buffer.len)];
                    try writer.writeAll(spaces);
                    num_spaces -= spaces.len;
                }
            }
            try writer.print("{s}", .{line});
        }
    }
}
