//! Provides parsing functions or AIFF/AIFF-C formatted files.

const std = @import("std");
const Endian = std.builtin.Endian;
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;

const riff = @import("riff");
const Chunk = riff.Chunk;
const FourCC = riff.FourCC;

const Decoder = @import("Decoder.zig");
const CuePoint = @import("CuePoint.zig");
const Format = @import("Format.zig");
const Metadata = @import("Metadata.zig");
const util = @import("util.zig");

/// Describes a "COMT" chunk associated with a marker.
const Comment = struct {
    /// Timestamp of the comment.
    timestamp: u32,
    /// Associated marker for this comment.
    /// A value of zero indicates this is a global metadata comment.
    marker_id: u32,
    /// Text value of the comment.
    text: []const u8,
};

/// Initializes a decoder with AIFF/AIFC format.
///
/// * `dec` - The decoder to update.
/// * `allocator` - The allocator to use for heap allocations.
/// * `buffer` - Buffer to use for child readers.
/// * `compressed` - Indicates if the data is compressed (AIFF-C).
pub fn initDecoder(dec: *Decoder, allocator: Allocator, buffer: []u8, compressed: bool) !void {
    var fver: ?u32 = null;

    var meta: std.ArrayList(Metadata) = .empty;
    var mark: std.ArrayList(CuePoint) = .empty;
    var comt: std.ArrayList(Comment) = .empty;

    errdefer {
        for (meta.items) |item| allocator.free(item.value);
        meta.deinit(allocator);
        for (mark.items) |item| item.deinit(allocator);
        mark.deinit(allocator);
    }

    defer {
        for (comt.items) |item| allocator.free(item.text);
        comt.deinit(allocator);
    }

    while (try dec.demuxer.next()) |chunk| {
        // Initialize a limited reader wrapping the payload portion of the chunk.
        var limited = Reader.Limited.init(dec.demuxer.reader, .limited64(chunk.payload_size), buffer);
        var reader = &limited.interface;

        switch (chunk.id.toInt()) {
            FourCC.pack("FVER") => fver = try reader.takeInt(u32, .big),
            FourCC.pack("COMM") => dec.format = try parseComm(allocator, reader, .big, compressed),
            FourCC.pack("SSND") => {
                dec.data = chunk;
                const offset: usize = try reader.takeInt(u32, .big);
                try reader.discardAll(@sizeOf(u32)); // skip the unused block_size field
                // Offset the position of the data by the size of offset/block_size fields, and offset value.
                dec.data.payload_offset += offset + (@sizeOf(u32) * 2);
                if (dec.data_len == 0) dec.data_len = chunk.payload_size - offset + (@sizeOf(u32) * 2);
                // If seeking is not possible, break now while stream is positioned at sample data
                if (!dec.canSeek()) break;
            },
            FourCC.pack("MARK") => if (dec.canSeek()) {
                // Skip cue points unless seeking is supported
                try parseMark(allocator, reader, &mark);
            },
            // Map assorted metadata chunks to WAVE equivalent
            FourCC.pack("NAME"),
            FourCC.pack("AUTH"),
            FourCC.pack("ANNO"),
            FourCC.pack("(c) "),
            => if (!dec.options.skip_metadata) {
                try meta.ensureUnusedCapacity(allocator, 1);
                meta.appendAssumeCapacity(.{
                    .type = .fromTag(chunk.id),
                    .value = try util.readPString(allocator, reader, chunk.payload_size),
                });
            },
            FourCC.pack("COMT") => if (dec.canSeek() or !dec.options.skip_metadata) {
                // Only parse cue points if either seeking or metadata is supported
                try parseComt(dec, allocator, reader, &comt, &meta);
            },
            else => {}, // ignore anything else
        }

        // Discard any unconsumed data from the chunk, advancing the underlying stream
        _ = try reader.discardRemaining();
        // Advance the base stream by any padding.
        if (chunk.padding > 0) try dec.demuxer.reader.discardAll(chunk.padding);
    }

    if (compressed) {
        const apple = 0xA2805140;
        const version = fver orelse return error.MissingFormatChunk;
        std.debug.assert(apple == version); // // TODO:
    }

    if (meta.items.len > 0) {
        dec.metadata = try meta.toOwnedSlice(allocator);
    }

    dec.cue_points = try processCuePoints(allocator, &mark, &comt);
}

/// Parses the mandatory "COMM" chunk of an AIFF/AIFF-C file.
///
/// * `allocator` - The allocator managing the lists.
/// * `reader` - The reader providing the data.
/// * `endian` - The endianness of the underlying data.
/// * `compressed` - Indicates if the data is compressed (AIFF-C).
fn parseComm(allocator: Allocator, reader: *Reader, endian: Endian, compressed: bool) !Format {
    var format: Format = .{
        .endian = endian,
        .signedness = .signed,
        .encoding = .pcm_linear,
        .channels = try reader.takeInt(u16, endian),
        .total_frames = try reader.takeInt(u32, endian),
        .bits_per_sample = try reader.takeInt(u16, endian),
        .sample_rate = @intFromFloat(@as(f80, @bitCast(try reader.takeInt(u80, endian)))),
        .byte_rate = 0,
        .block_align = 0,
        .extra = null,
    };

    const bytes_per_sample = (format.bits_per_sample + 7) / 8;
    format.block_align = bytes_per_sample * format.channels;
    format.byte_rate = format.sample_rate * format.block_align;

    if (compressed) {
        // assert(chunk.payload_size > 18);
        const aifc_encoding = try FourCC.read(reader);
        // Many encoders seem to have their own opinions about
        // capitalization that disagrees with the specification.
        const lowercase = aifc_encoding.toLower() orelse aifc_encoding;
        // zig fmt: off
        format.encoding = switch (lowercase.toInt()) {
            // Integer PCM (big-endian)
            FourCC.pack("raw ") => blk: {
                format.signedness = .unsigned;
                break :blk .pcm_linear;
            },
            FourCC.pack("none"),
            FourCC.pack("twos"),
            FourCC.pack("in16"),
            FourCC.pack("in24"),
            FourCC.pack("in32") => .pcm_linear,
            // Integer PCM (little endian)
            FourCC.pack("sowt"),
            FourCC.pack("61ni"),
            FourCC.pack("42ni"),
            FourCC.pack("23ni") => blk: {
                format.endian = .little;
                break :blk .pcm_linear;
            },
            // Float PCM (big-endian)
            FourCC.pack("fl32"),
            FourCC.pack("fl64") => .pcm_float,
            // Float PCM (little-endian)
            FourCC.pack("23lf"),
            FourCC.pack("46lf") => blk: {
                format.endian = .little;
                break :blk .pcm_float;
            },
            FourCC.pack("alaw") => .alaw,
            FourCC.pack("ulaw") => .mulaw,
            FourCC.pack("ima4") => .ima_adpcm,
            else => return error.UnsupportedEncoding,
        };
        // zig fmt: on

        const len = try reader.takeByte();
        const desc = try allocator.alloc(u8, len);
        errdefer allocator.free(desc);
        try reader.readSliceAll(desc);

        format.extra = .{
            .compression = .{
                .kind = aifc_encoding,
                .desc = desc,
            },
        };
    }

    return format;
}

/// Parses a "MARK" chunk.
///
/// * `allocator` - The allocator managing the lists.
/// * `reader` - The reader providing the data.
/// * `points` - List where new cue-points will be stored.
fn parseMark(allocator: Allocator, reader: *Reader, points: *std.ArrayList(CuePoint)) !void {
    const count = try reader.takeInt(u16, .big);
    try points.ensureUnusedCapacity(allocator, count);

    const max_len: usize = comptime std.math.maxInt(usize);
    for (0..count) |_| points.appendAssumeCapacity(.{
        .id = try reader.takeInt(u16, .big),
        .frame = try reader.takeInt(u32, .big),
        .name = try util.readPString(allocator, reader, max_len),
    });
}

/// Parses a "COMT" chunk.
///
/// * `allocator` - The allocator managing the lists.
/// * `reader` - The reader providing the data.
/// * `comments` - List where new cue-point notes will be stored.
/// * `metadata` - List where new metadata comments will be stored.
fn parseComt(dec: *const Decoder, allocator: Allocator, reader: *Reader, comments: *std.ArrayList(Comment), metadata: *std.ArrayList(Metadata)) !void {
    // Read the number of comments
    var n = try reader.takeInt(u16, .big);
    // Parse each comment
    while (n > 0) : (n -= 1) {
        // Read the comment structure
        const timestamp = try reader.takeInt(u32, .big);
        const marker_id = try reader.takeInt(u16, .big);
        const text_len = try reader.takeInt(u16, .big);
        const has_padding = n > 1 and text_len % 2 != 0;

        if ((marker_id == 0 and dec.options.skip_metadata) or (marker_id > 1 and !dec.canSeek())) {
            try reader.discardAll(text_len + @as(u16, if (has_padding) 1 else 0));
            continue;
        }

        const text = try allocator.alloc(u8, text_len);
        errdefer allocator.free(text);

        try reader.readSliceAll(text);
        if (has_padding) try reader.discardAll(1);

        if (marker_id == 0) {
            try metadata.append(allocator, .{
                .type = .comments,
                .value = text,
            });
        } else {
            try comments.append(allocator, .{
                .timestamp = timestamp,
                .marker_id = marker_id,
                .text = text,
            });
        }
    }
}

/// Annotates cue-points from any comment ("COMT") chunks that were encountered.
///
/// * `allocator` - The allocator managing the lists.
/// * `points` - List of parsed cue points.
/// * `comments` - List of comments from "COMT" chunks.
///
/// Returns the finalized slice of cue points.
fn processCuePoints(allocator: Allocator, markers: *std.ArrayList(CuePoint), comments: *std.ArrayList(Comment)) ![]CuePoint {
    for (markers.items) |*marker| {
        for (comments.items, 0..) |record, i| {
            if (record.marker_id == marker.id) {
                _ = comments.swapRemove(i);
                marker.note = record.text;
                break;
            }
        }
    }
    return markers.toOwnedSlice(allocator);
}
