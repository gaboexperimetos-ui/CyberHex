const std = @import("std");
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;
const Allocator = std.mem.Allocator;

const VorbisComment = @This();

/// Error set used when reading a VorbisComment from a stream.
pub const ReadError = error{
    /// An entry is missing the `=` delimiter.
    MissingDelimiter,
    /// A key contains non-printable ASCII characters, or a value contains invalid
    /// UTF-8 encoding.
    InvalidTextEncoding,
} || Reader.StreamError || Allocator.Error;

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

/// An empty placeholder instance initialized to zero.
pub const empty: VorbisComment = .{
    .data = "",
    .vendor = "",
    .entries = &.{},
};

/// Contiguous memory containing all of the vendor/entry string data.
data: []const u8,
/// A string identifying the library or application responsible
/// for encoding the audio stream.
vendor: []const u8,
/// The raw text comments, where each item is formatted as a single
/// string containing a `KEY=VALUE` pattern sequence.
entries: [][]const u8,

/// Reads and parses a `VorbisComment` from given `reader`.
///
/// * `allocator` - The allocator to use for the heap-allocated string.
/// * `reader` - A reader providing the data.
/// * `strict` - Flag determining if strict validation will be enforced of text encodings.
///
/// Returns the parsed comment.
pub fn read(allocator: Allocator, reader: *Reader, strict: bool) ReadError!VorbisComment {
    // Write all comment data in contiguous memory.
    var allocating: Writer.Allocating = .init(allocator);
    errdefer allocating.deinit();

    // Read the vendor name, and record its length
    const vendor_len = try streamLengthPrefixed(reader, &allocating.writer);
    const num_entries = try reader.takeInt(u32, .little);

    // Create temporary list to track lengths of each entry written
    const lengths = try allocator.alloc(usize, num_entries);
    defer allocator.free(lengths);
    for (lengths) |*length| {
        length.* = try streamLengthPrefixed(reader, &allocating.writer);
    }

    // Get a slice of the written data and initialize the comment.
    var data = try allocating.toOwnedSlice();
    var comment: VorbisComment = .{
        .data = data,
        .entries = try allocator.alloc([]const u8, num_entries),
        .vendor = data[0..vendor_len],
    };
    errdefer comment.deinit(allocator);

    // Loop through lengths, assigning entries as sub-slices of data.
    data = data[vendor_len..];
    for (lengths, comment.entries) |len, *entry| {
        entry.* = data[0..len];
        try validateEntry(entry.*, strict);
        data = data[len..];
    }

    return comment;
}

/// Returns an iterator for enumerating the comment entries as key/value pairs.
pub fn iterator(self: VorbisComment) Iterator {
    return .{
        .index = 0,
        .list = self.entries,
    };
}

/// Release all resources used by the comment.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: VorbisComment, allocator: Allocator) void {
    allocator.free(self.entries);
    allocator.free(self.data);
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

/// Streams a length-prefixed string from the `reader` to the `writer`.
///
/// * `reader` - The source reader providing the data.
/// * `writer` - The destination writer to write to.
///
/// Returns the number of bytes written.
fn streamLengthPrefixed(reader: *Reader, writer: *Writer) Reader.StreamError!usize {
    const len: usize = try reader.takeInt(u32, .little);
    try reader.streamExact(writer, len);
    return len;
}

/// Validates an entry to ensure it conforms with the Vorbis
/// comment [specification](https://www.xiph.org/vorbis/doc/v-comment.html).
fn validateEntry(item: []const u8, strict: bool) error{ InvalidTextEncoding, MissingDelimiter }!void {
    const key = std.mem.sliceTo(item, '=');

    // If the slice length matches the item length, no '=' delimiter was found
    if (key.len == item.len) return error.MissingDelimiter;
    // Skip text encoding validation unless strict.
    if (!strict) return;

    // Keys must be ASCII-encoded.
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
