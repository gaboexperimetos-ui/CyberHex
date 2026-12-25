//! Represents a single target record entry within a FLAC SEEKTABLE block.
//!
//! A seek point maps a specific absolute sample marker directly to a physical
//! stream byte offset. This allows decoders to perform fast binary search
//! seeking operations without parsing the entire file linearly.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const BitReader = @import("root.zig").BitReader;
const SeekPoint = @This();

pub const Error = error{
    /// The number of seek points is less than one, or the number of
    /// bytes in the block are not evenly divisible by the size of a point.
    IncorrectDataLength,
    /// A placeholder point is followed by a normal point.
    InvalidPlaceholderPoint,
    /// Seek points in the table are not in ascending order.
    UnorderedSeekTable,
} || BitReader.Error || Allocator.Error;

/// The size of a seek point in a FLAC stream.
const seek_point_size = 18;

/// The numerical value representing a placeholder point (2^64 - 1).
pub const placeholder: u64 = std.math.maxInt(u64);

/// First sample number in the target frame.
sample_number: u64,
/// /// Offset in bytes from the first byte of the first frame header to the first byte of the target frame's header.
offset: u64,
/// Number of samples contained within the target frame.
sample_count: u16,

/// Returns whether this seek point is a placeholder.
pub inline fn isPlaceholder(self: SeekPoint) bool {
    return self.sample_number == placeholder;
}

/// Parses a SEEKTABLE metadata block from the stream.
///
/// * `allocator` - The memory allocator used to provision heap space for seek points.
/// * `br` - A bit reader for the FLAC stream.
/// * `size` - An accumulator for adding number of bytes read to for validation.
/// * `max_length` - The required length this metadata must read.
///
/// Returns the parsed metadata block.
pub fn parseTable(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) Error![]SeekPoint {

    // Determine count by total data length divided by size of a single point
    const count = std.math.divExact(usize, max_length, seek_point_size) catch {
        return error.IncorrectDataLength;
    };
    if (count == 0) {
        return error.IncorrectDataLength;
    }
    size.* = max_length;

    // Initialize memory and parse the points
    const points = try allocator.alloc(SeekPoint, count);
    errdefer allocator.free(points);
    for (points) |*point| {
        point.* = .{
            .sample_number = try br.child.takeInt(u64, .big),
            .offset = 0,
            .sample_count = 0,
        };
        if (point.sample_number != placeholder) {
            point.offset = try br.child.takeInt(u64, .big);
            point.sample_count = try br.child.takeInt(u16, .big);
        } else {
            // For placeholder points, the second and third field values are undefined.
            try br.child.discardAll(@sizeOf(u64) + @sizeOf(u16));
        }
    }

    // * For placeholder points, the second and third field values are undefined.
    // * Seek points within a table must be sorted in ascending order by sample number.
    // * Seek points within a table must be unique by sample number, with the exception of placeholder points.
    // * The previous two notes imply that there may be any number of placeholder points, but they must all occur at the end of the table.

    if (count > 1) {
        for (points[0 .. count - 1], points[1..]) |a, b| {
            // A placeholder cannot be followed by a normal point
            if (a.isPlaceholder() and !b.isPlaceholder()) {
                return error.InvalidPlaceholderPoint;
            }

            // If both are normal points, they must be strictly ascending (no duplicates, no regressions)
            if (!a.isPlaceholder() and !b.isPlaceholder() and a.sample_number >= b.sample_number) {
                return error.UnorderedSeekTable;
            }
        }
    }

    return points;
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: SeekPoint, writer: *Writer) Writer.Error!void {
    if (self.isPlaceholder()) {
        return writer.writeAll("placeholder");
    }
    try writer.print("sample offset {d} (byte {d})", .{
        self.sample_number,
        self.offset,
    });
}
