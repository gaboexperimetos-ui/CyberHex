//! The FourCC struct is an allocation-free, 4-byte identifier wrapper used
//! extensively throughout container formats (such as RIFF, IFF, and Wave64)
//! to identify chunks and form layouts.
//!
//! Rather than using an exhaustive or closed enum, FourCC treats the underlying
//! data as a raw byte array, providing infinite extensibility for custom or
//! proprietary vendor tags.
//!
//! Although not strictly enforced by the format, the underlying bytes are
//! typically printable ASCII characters that convey the purpose of the chunk.
//!
//! [Reference](https://en.wikipedia.org/wiki/FourCC)

const std = @import("std");
const testing = std.testing;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

const FourCC = @This();

/// Compiler message used when non-printable ASCII is used for a tag.
const non_ascii = "Tag may only be printable ASCII characters";

/// A singleton instance of a FourCC initialized with zeroes.
pub const none: FourCC = .{ .bytes = @splat(0) };

/// The size of the is structure, in bytes.
pub const size = 4;

/// The raw byte values, typically printable ASCII characters.
bytes: [4]u8,

/// Reads a FourCC identifier from the stream.
///
/// * `reader` - A pointer to the reader providing the data.
///
/// Only advances the stream upon success.
pub fn read(reader: *Reader) Reader.Error!FourCC {
    var bytes: [4]u8 = undefined;
    try reader.readSliceAll(&bytes);
    return .{ .bytes = bytes };
}

/// Returns a flag indicating if the tag value is printable ASCII characters.
pub fn isAscii(self: FourCC) bool {
    return for (self.bytes) |b| {
        if (std.ascii.isPrint(b)) continue;
        break false;
    } else true;
}

/// Performs an exact binary equality check between two FourCC identifiers.
///
/// * `other` - The FourCC instance to compare against.
///
/// Returns `true` if the binary layouts match perfectly.
pub fn eql(self: FourCC, other: FourCC) bool {
    return @as(u32, @bitCast(self.bytes)) == @as(u32, @bitCast(other.bytes));
}

/// Performs case-insensitive equality check between two FourCC identifiers.
/// Falls back to binary comparison unless both are valid ASCII.
///
/// * `other` - The FourCC instance to compare against.
///
/// Returns `true` if the binary layouts match perfectly.
pub fn eqlIgnoreCase(self: FourCC, other: FourCC) bool {
    if (self.isAscii() and other.isAscii()) {
        @branchHint(.likely);
        return std.ascii.eqlIgnoreCase(&self.bytes, &other.bytes);
    } else return self.eql(other);
}

/// Tests if this value is equal to the given string tag.
/// Comparison is case-insensitive.
///
/// * `tag` - A string literal of printable ASCII characters.
///
/// Returns true if tags are equal, otherwise false.
pub fn isTag(self: FourCC, comptime tag: *const [4]u8) bool {
    comptime for (tag) |b| {
        if (!std.ascii.isPrint(b)) @compileError(non_ascii);
    };
    if (self.isAscii()) {
        @branchHint(.likely);
        return std.ascii.eqlIgnoreCase(&self.bytes, tag);
    } else return false;
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: FourCC, w: *Writer) Writer.Error!void {
    if (self.isAscii()) {
        @branchHint(.likely);
        try w.writeAll(&self.bytes);
    } else {
        try w.print("0x{X:0>8}", .{self.toInt()});
    }
}

/// Creates a FourCC at compile-time from a string literal.
/// Statically asserts that `tag` is only printable ASCII characters.
///
/// * `tag`: The string tag value.
pub fn parse(comptime tag: *const [4]u8) FourCC {
    comptime for (tag) |b| {
        if (!std.ascii.isPrint(b)) @compileError(non_ascii);
    };
    return .{ .bytes = tag.* };
}

/// Returns the 4-byte tag value as an integer value.
/// Statically asserts that `tag` is only printable ASCII characters.
///
/// * `tag`: The string tag value.
pub inline fn pack(comptime tag: *const [4]u8) u32 {
    return parse(tag).toInt();
}

/// Returns the FourCC as u32 value.
pub fn toInt(self: FourCC) u32 {
    return std.mem.readInt(u32, &self.bytes, .big);
}

/// Returns an ASCII FourCC value to an all lowercase variant,
/// or `null` if self contains non-ASCII characters.
pub fn toLower(self: FourCC) ?FourCC {
    var lower: FourCC = .none;
    for (self.bytes, &lower.bytes) |src, *dst| {
        if (!std.ascii.isPrint(src)) return null;
        dst.* = std.ascii.toLower(src);
    }
    return lower;
}

/// Returns an ASCII FourCC value to an all uppercase variant,
/// or `null` if self contains non-ASCII characters.
pub fn toUpper(self: FourCC) ?FourCC {
    var upper: FourCC = .none;
    for (self.bytes, &upper.bytes) |src, *dst| {
        if (!std.ascii.isPrint(src)) return null;
        dst.* = std.ascii.toUpper(src);
    }
    return upper;
}

// NOTE: No need to test invalid lengths or non-ASCII search strings, they are comptime validated.

test "FourCC.isAscii" {
    // Valid printable ASCII
    const wave = FourCC{ .bytes = "WAVE".* };
    const fmt_tag = FourCC{ .bytes = "fmt ".* };
    const numbers = FourCC{ .bytes = "1234".* };

    try testing.expect(wave.isAscii());
    try testing.expect(fmt_tag.isAscii());
    try testing.expect(numbers.isAscii());

    // Non-printable/binary data
    const has_null = FourCC{ .bytes = [_]u8{ 'f', 'm', 't', 0x00 } };
    const all_binary = FourCC{ .bytes = [_]u8{ 0x01, 0x02, 0x03, 0x04 } };
    const high_bit = FourCC{ .bytes = [_]u8{ 'W', 'A', 'V', 0xFF } };

    try testing.expect(!has_null.isAscii());
    try testing.expect(!all_binary.isAscii());
    try testing.expect(!high_bit.isAscii());
}

test "FourCC.eql" {
    const wave1 = FourCC{ .bytes = "WAVE".* };
    const wave2 = FourCC{ .bytes = "WAVE".* };
    const data_tag = FourCC{ .bytes = "data".* };

    // Same bytes should equal
    try testing.expect(wave1.eql(wave2));

    // Different bytes should fail
    try testing.expect(!wave1.eql(data_tag));

    // Case sensitivity matters for exact binary equality
    const wave_lower = FourCC{ .bytes = "wave".* };
    try testing.expect(!wave1.eql(wave_lower));
}

test "FourCC.isTag" {
    const riff = FourCC{ .bytes = "RIFF".* };
    const fmt_tag = FourCC{ .bytes = "fmt ".* };

    // Exact match
    try testing.expect(riff.isTag("RIFF"));

    // Case-insensitive match (common in poorly authored files)
    try testing.expect(riff.isTag("riff"));
    try testing.expect(riff.isTag("RiFf"));

    // Mismatch
    try testing.expect(!fmt_tag.isTag("data"));
    try testing.expect(!riff.isTag("WAVE"));
}

test "FourCC.format (ASCII)" {
    var buf: [16]u8 = undefined;
    const wave = FourCC{ .bytes = "WAVE".* };

    const result = try std.fmt.bufPrint(&buf, "{f}", .{wave});
    try testing.expectEqualStrings("WAVE", result);
}

test "FourCC.format (Binary Fallback)" {
    var buf: [32]u8 = undefined;

    // A tag containing non-printable characters
    const binary_tag = FourCC{ .bytes = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD } };

    // Format the tag
    const result = try std.fmt.bufPrint(&buf, "{f}", .{binary_tag});

    // To test this safely across architectures, we calculate the expected
    // native integer exactly how the struct does it internally.
    const expected_val = std.mem.readInt(u32, &binary_tag.bytes, .big);
    var expected_buf: [32]u8 = undefined;
    const expected_str = try std.fmt.bufPrint(&expected_buf, "0x{X:0>8}", .{expected_val});

    try testing.expectEqualStrings(expected_str, result);
}

test "FourCC.toLower - mixed and uppercase normalization" {
    // Standard mixed and uppercase strings
    const mixed = FourCC.parse("Fl32");
    const upper = FourCC.parse("IMA4");
    const none_upper = FourCC.parse("NONE");

    const normalized_mixed = mixed.toLower() orelse return error.TestFailed;
    const normalized_upper = upper.toLower() orelse return error.TestFailed;
    const normalized_none = none_upper.toLower() orelse return error.TestFailed;

    try testing.expectEqual(FourCC.pack("fl32"), normalized_mixed.toInt());
    try testing.expectEqual(FourCC.pack("ima4"), normalized_upper.toInt());
    try testing.expectEqual(FourCC.pack("none"), normalized_none.toInt());
}

test "FourCC.toUpper - mixed and lowercase normalization" {
    const mixed = FourCC.parse("fl32");
    const lower = FourCC.parse("sowt");

    const normalized_mixed = mixed.toUpper() orelse return error.TestFailed;
    const normalized_lower = lower.toUpper() orelse return error.TestFailed;

    try testing.expectEqual(FourCC.pack("FL32"), normalized_mixed.toInt());
    try testing.expectEqual(FourCC.pack("SOWT"), normalized_lower.toInt());
}

test "FourCC case methods - handle non-alpha symbols and numbers safely" {
    // Characters like space ' ' or numbers shouldn't break or change
    const raw_space = FourCC.parse("RAW ");
    const normalized = raw_space.toLower() orelse return error.TestFailed;

    try testing.expectEqual(FourCC.pack("raw "), normalized.toInt());
}

test "FourCC case methods - reject non-printable characters" {
    // Initialize a FourCC with non-printable control bytes (e.g., 0x01, 0x02)
    const bad_fourcc = FourCC{ .bytes = .{ 'A', 0x01, 'B', 'C' } };

    try testing.expectEqual(@as(?FourCC, null), bad_fourcc.toLower());
    try testing.expectEqual(@as(?FourCC, null), bad_fourcc.toUpper());
}
