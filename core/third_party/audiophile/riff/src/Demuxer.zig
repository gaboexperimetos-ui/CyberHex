//! `Demuxer` is the top-level stream coordinator and layout engine. It parses
//! the root file header to determine the structural flavor and byte-ordering
//! profile (e.g., RIFF, RIFX, RF64, Wave64, or FORM) and drives the initial
//! master-level chunk iteration sequence over the input stream.

const std = @import("std");
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

const Chunk = @import("Chunk.zig");
const Header = @import("ChunkHeader.zig");
const Container = @import("container.zig").Container;
const FourCC = @import("FourCC.zig");

const Demuxer = @This();

/// Error set that can be returned when initializing the demuxer.
pub const InitError = error{
    /// The format of the container cannot be determined.
    UnknownFormat,
    /// Only for RF64 containers, indicates that the required "ds64" chunk was not present.
    MissingDataSize,
} || ReadError;

/// Error set that can be returned when iterating chunks.
pub const ReadError = Header.ReadError;

/// A pointer to the reader providing the data.
reader: *Reader,
/// The endianness of the data in the container.
endian: Endian,
/// Indicates the type of data in the container (e.g. "WAVE", "AIFF", "AIFC", etc).
format: FourCC,
/// The container type.
container: Container,
/// The absolute offset from the start of the file/data to the first chunk.
next_chunk_offset: usize,
/// The total number of bytes in the top-level container.
total_bytes: u64,
/// Reference to the current chunk.
current: Chunk = .empty,

/// Initializes the demuxer for a container from the given reader.
///
/// * `reader` - A pointer to the reader providing the data.
pub fn init(reader: *Reader) InitError!Demuxer {
    // Peek the first 4 bytes to determine the container
    const id: FourCC = try .read(reader);
    const container = try Container.fromTag(id);
    const endian = container.endian();

    // Sony Wave64 uses 128-bit GUI, so discard unused bytes
    if (container == .w64) {
        try reader.discardAll(12);
    }
    // Read total bytes of the RIFF, excluding header size.
    var total_bytes: u64 = switch (container) {
        .w64 => try reader.takeInt(u64, endian),
        else => try reader.takeInt(u32, endian),
    };

    // Read the form tag indicating the general type of data in the container
    const form_tag: FourCC = try .read(reader);
    // Sony Wave64 uses 128-bit GUI, so discard unused bytes
    if (container == .w64) {
        try reader.discardAll(12);
    }

    // RF64 stored the 64-bit size in "ds64" chunk immediately following,
    // so peek the stream to acquire it for the container field.
    if (container == .rf64) {
        total_bytes = try peekDs64Size(reader);
    }

    // Calculate the total size of the data in root payload.
    const first_chunk_offset: u64 = switch (container) {
        .w64 => 40,
        else => 12,
    };

    // Return the document with child iterator.
    return .{
        .reader = reader,
        .endian = endian,
        .format = form_tag,
        .container = container,
        .total_bytes = total_bytes,
        .next_chunk_offset = first_chunk_offset,
    };
}

/// Moves to the next chunk in the stream, and returns it.
/// Any previous chunk and/or payload is invalidated.
///
/// Returns `null` when no more chunks are available.
pub fn next(self: *Demuxer) ReadError!?Chunk {
    const chunk = self.readChunk() catch |err| {
        // EOF is terminating condition when "between" chunks
        if (err == error.EndOfStream) {
            // Add one in case chunk is an odd number and has a byte of padding
            if (self.next_chunk_offset + 1 < self.total_bytes) {
                @branchHint(.unlikely);
                // TODO:
                std.log.scoped(.riff).warn("Incorrect number of bytes reported in header", .{});
            }
            return null;
        }

        return err;
    };

    // Store the offset where the next chunk begins
    self.next_chunk_offset += chunk.total_size;
    return chunk;
}

/// Reads a chunk from the current position in the stream.
pub fn readChunk(self: *Demuxer) ReadError!Chunk {
    const header = try Header.read(self.reader, self.container);
    const header_size: usize = if (self.container == .w64) 24 else 8;

    return .{
        .id = header.id,
        .padding = header.padding,
        .payload_size = header.payload_size,
        .absolute_offset = self.next_chunk_offset,
        .payload_offset = self.next_chunk_offset + header_size,
        .total_size = header_size +
            header.payload_size +
            @as(u64, header.padding),
    };
}

/// Peeks the stream and reads the total bytes size from the "ds64"
/// chunk found in RF64 containers.
///
/// * `reader` - A pointer to the reader providing the data.
fn peekDs64Size(reader: *Reader) InitError!u64 {
    const endian = comptime Container.rf64.endian();
    const header_size = 8;
    const base_chunk_size = 28;

    // Peek the bytes for the chunk and create a sub-reader over them
    const peeked = try reader.peek(header_size + base_chunk_size);
    var fixed: Reader = .fixed(peeked);

    // Parse the header out of the peek buffer
    const header: Header = try .read(&fixed, .rf64);

    // Verify that it is a "ds64" chunk and correct size
    if (!header.id.isTag("ds64")) return error.MissingDataSize;
    if (header.payload_size < base_chunk_size) return error.InvalidChunkSize;

    // Read first field only to get the total size for top-level container.
    return fixed.takeInt(u64, endian);
}
