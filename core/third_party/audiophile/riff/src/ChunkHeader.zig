//! Represents the unpacked wire-format prefix of an IFF block.
//! It contains the 4-byte signature and the normalized 64-bit payload size,
//! abstracted across standard 32-bit, RF64, or Wave64 sizing constraints.

const std = @import("std");
const testing = std.testing;
const Reader = std.Io.Reader;

const Container = @import("container.zig").Container;
const FourCC = @import("FourCC.zig");

const ChunkHeader = @This();

/// Error set used when parsing chunk headers.
pub const ReadError = error{
    /// An invalid chunk size was read.
    InvalidChunkSize,
} || Reader.Error;

/// An empty chunk header initialized to all zero values.
pub const empty: ChunkHeader = .{
    .payload_size = 0,
    .id = .none,
    .padding = 0,
};

/// The total size of the payload.
payload_size: u64,
/// Identifier for the chunk.
id: FourCC,
/// The number of padding bytes that should be discarded after the payload.
padding: u32,

/// Reads a sub-chunk header from the stream.
///
/// * `reader` - A pointer to the reader providing the data.
/// * `container` - Indicates the variant of the RIFF container being read.
///
/// Returns the parsed header.
pub fn read(reader: *Reader, container: Container) ReadError!ChunkHeader {
    // Parse header, using special handling for Wave64 containers.
    switch (container) {
        .w64 => {
            // Assume reader is unbuffered and use one on stack
            const header_size = 24;
            var buffer: [header_size]u8 = undefined;
            try reader.readSliceAll(&buffer);

            // Read the Identifier and 32-bit payload size.
            const id: FourCC = .{ .bytes = buffer[0..4].* };
            // Skip the next 12 bytes, which are remainder of GUID
            const total_size = std.mem.readInt(u64, buffer[16..24], .little);

            // Wave64 includes the header size, so must be subtracted
            if (total_size < header_size) {
                @branchHint(.cold);
                return error.InvalidChunkSize;
            }
            // Wave64 padding bytes are accounted for inside total_size,
            // so the stream is naturally aligned once total_size is satisfied.
            return .{
                .payload_size = total_size - header_size,
                .id = id,
                .padding = 0,
            };
        },
        else => {
            // Assume reader is unbuffered and use one on stack
            const header_size = 8;
            var buffer: [header_size]u8 = undefined;
            try reader.readSliceAll(&buffer);

            // Read the Identifier and 32-bit payload size.
            // RF64 still uses 32-bit here, and 64-bit later in "ds64" sub-chunk.
            const id: FourCC = .{ .bytes = buffer[0..4].* };
            const payload_size = std.mem.readInt(u32, buffer[4..8], container.endian());
            return .{
                .payload_size = payload_size,
                .id = id,
                .padding = if (payload_size % 2 != 0) 1 else 0,
            };
        },
    }
}

test "ChunkHeader.read - RIFF Little Endian (Even Payload)" {
    // Layout: 4 bytes FourCC ("data") + 4 bytes u32 size (4 in Little Endian)
    const input_bytes = "data".* ++ [_]u8{ 4, 0, 0, 0 };
    var reader: Reader = .fixed(&input_bytes);

    const header = try ChunkHeader.read(&reader, .riff);

    try testing.expectEqualStrings("data", &header.id.bytes);
    try testing.expectEqual(@as(u64, 4), header.payload_size);
    try testing.expectEqual(@as(u32, 0), header.padding); // Even size -> no padding
}

test "ChunkHeader.read - RIFF Little Endian (Odd Payload with Padding)" {
    // Layout: 4 bytes FourCC ("fmt ") + 4 bytes u32 size (17 in Little Endian)
    const input_bytes = "fmt ".* ++ [_]u8{ 17, 0, 0, 0 };
    var reader: Reader = .fixed(&input_bytes);

    const header = try ChunkHeader.read(&reader, .riff);

    try testing.expectEqualStrings("fmt ", &header.id.bytes);
    try testing.expectEqual(@as(u64, 17), header.payload_size);
    try testing.expectEqual(@as(u32, 1), header.padding); // 17 % 2 != 0 -> 1 padding byte expected
}

test "ChunkHeader.read - RIFX Big Endian" {
    // Layout: 4 bytes FourCC ("data") + 4 bytes u32 size (4 in Big Endian)
    const input_bytes = "data".* ++ [_]u8{ 0, 0, 0, 4 };
    var reader: Reader = .fixed(&input_bytes);

    const header = try ChunkHeader.read(&reader, .rifx);

    try testing.expectEqualStrings("data", &header.id.bytes);
    try testing.expectEqual(@as(u64, 4), header.payload_size);
    try testing.expectEqual(@as(u32, 0), header.padding);
}

test "ChunkHeader.read - Wave64 Valid Header" {
    // Layout: 16-byte GUID (First 4 bytes are "fmt ", trailing 12 are zero)
    // + 8-byte u64 total size (40 in Little Endian)
    const input_bytes = "fmt ".* ++ @as([12]u8, @splat(0)) ++ [_]u8{ 40, 0, 0, 0, 0, 0, 0, 0 };
    var reader: Reader = .fixed(&input_bytes);

    const header = try ChunkHeader.read(&reader, .w64);

    try testing.expectEqualStrings("fmt ", &header.id.bytes);
    // payload_size = total_size (40) - header_size (24) = 16
    try testing.expectEqual(@as(u64, 16), header.payload_size);
    try testing.expectEqual(@as(u32, 0), header.padding); // Wave64 handles stream alignment directly
}

test "ChunkHeader.read - Wave64 Invalid Size Guard" {
    // Layout: 16-byte GUID + 8-byte u64 total size (20 in Little Endian, which is < 24)
    const input_bytes = "data".* ++ @as([12]u8, @splat(0)) ++ [_]u8{ 20, 0, 0, 0, 0, 0, 0, 0 };
    var reader: Reader = .fixed(&input_bytes);

    const result = ChunkHeader.read(&reader, .w64);
    try testing.expectError(error.InvalidChunkSize, result);
}
