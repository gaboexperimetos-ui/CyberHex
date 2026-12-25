//! Provides utility functions used internally.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

/// Error set used when reading a string from stream.
pub const ReadStringError = Reader.StreamDelimiterLimitError || Reader.ReadAllocError;

/// Allocates and reads a length-prefixed Pascal string ("pstring") from the given reader.
///
/// * `allocator` - An allocator to use for the allocating the string.
/// * `reader` - The reader providing the data.
/// * `max_len` - The maximum length the reader may consume.
///
/// Returns the allocated string. Caller owns the returned memory.
pub fn readPString(allocator: Allocator, reader: *Reader, max_len: usize) ReadStringError![]u8 {
    // Peek the length prefix.
    const peek_len = try reader.peekByte();
    // In the real-world, many files encode C-style strings where
    // Pascal strings are supposed to exist, so fallback if the length
    // prefix exceeds the max_len.
    //
    // It might be better to just assume any length not within a byte of max_len is.
    if (peek_len <= max_len) {
        @branchHint(.likely);
        reader.toss(1);

        const string = try allocator.alloc(u8, peek_len);
        errdefer allocator.free(string);
        try reader.readSliceAll(string);
        // Pascal strings pad to even number of bytes
        if ((1 + peek_len) % 2 != 0) try reader.discardAll(1);

        return string;
    }

    // Cross your fingers...
    return readCString(allocator, reader, max_len);
}

/// Allocates and reads a null-terminated string ("cstring") from the given reader.
/// When no null-terminator is present, reads up to the `max_len`.
///
/// * `allocator` - An allocator to use for the allocating the string.
/// * `reader` - The reader providing the data.
/// * `max_len` - The maximum length the reader may consume.
///
/// Returns the allocated string. Caller owns the returned memory.
pub fn readCString(allocator: Allocator, reader: *Reader, max_len: usize) ReadStringError![]u8 {
    if (max_len == 0) {
        return "";
    }

    var allocating = std.Io.Writer.Allocating.init(allocator);
    errdefer allocating.deinit();

    const len = reader.streamDelimiterLimit(&allocating.writer, 0, .limited(max_len)) catch |err| blk: {
        // While strings *should* be null-terminated, in the wild, many are not,
        // so just read the maximum amount according to the payload size.
        if (err == error.StreamTooLong) break :blk max_len;
        return err;
    };
    // Consume the deliminator and/or unconsumed bytes.
    try reader.discardAll(max_len - len);
    return try allocating.toOwnedSlice();
}
