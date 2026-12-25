//! Provides parsing functions or WAVE formatted files.

const std = @import("std");
const Endian = std.builtin.Endian;
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const assert = std.debug.assert;

const riff = @import("riff");
const Chunk = riff.Chunk;
const FourCC = riff.FourCC;

const CuePoint = @import("CuePoint.zig");
const Decoder = @import("Decoder.zig");
const Format = @import("Format.zig");
const Metadata = @import("Metadata.zig");
const util = @import("util.zig");

/// An entry in an associated data list in the wave file format is a LIST chunk of type "adtl".
/// It defines text labels and names for cue points.
const DataEntry = struct {
    cue_point: u32,
    entry: union(enum) {
        label: []const u8,
        note: []const u8,
        /// The labeled text sub-chunk associates some portion of the
        /// audio data with text and serves as a marker.
        labeled_text: struct {
            /// The number of samples in the segment of audio data described by this chunk.
            sample_length: u32,
            /// The purpose of the text. Common IDs are "scrp" for script and "capt" for closed captioning.
            purpose: FourCC,
            /// The country of the text.
            country: u16,
            /// The language of the text.
            language: u16,
            /// The dialect of the text
            dialect: u16,
            /// The code page for the text.
            code_page: u16,
            /// ASCII text.
            text: []const u8,
        },
    },

    /// Release all resources used by the entry.
    ///
    /// * `allocator` - The original allocator used during initialization.
    pub fn deinit(self: DataEntry, allocator: Allocator) void {
        switch (self.entry) {
            .label, .note => |str| allocator.free(str),
            .labeled_text => |ltxt| allocator.free(ltxt.text),
        }
    }
};

/// Initializes a decoder with WAVE format.
///
/// * `dec` - The decoder to update.
/// * `allocator` - The allocator to use for heap allocations.
/// * `buffer` - Buffer to use for child readers.
pub fn initDecoder(dec: *Decoder, allocator: Allocator, buffer: []u8) !void {
    const endian = dec.demuxer.endian;
    var meta: std.ArrayList(Metadata) = .empty;
    var adtl: std.ArrayList(DataEntry) = .empty;
    var cue: std.ArrayList(CuePoint) = .empty;

    errdefer {
        for (meta.items) |item| allocator.free(item.value);
        meta.deinit(allocator);
        for (cue.items) |item| item.deinit(allocator);
        cue.deinit(allocator);
    }

    defer {
        for (adtl.items) |item| item.deinit(allocator);
        adtl.deinit(allocator);
    }

    while (try dec.demuxer.next()) |chunk| {
        var limited = chunk.payload(dec.demuxer.reader, buffer);
        var reader = &limited.interface;

        var lower = chunk.id.toLower() orelse chunk.id;
        switch (lower.toInt()) {
            FourCC.pack("fmt ") => dec.format = try parseFmt(allocator, reader, endian, chunk.payload_size),
            FourCC.pack("data") => {
                // Unless already set via ds64 chunk, set data size now
                if (dec.data_len == 0) dec.data_len = chunk.payload_size;
                // Set data size
                if (dec.format.total_frames == 0 and dec.data_len > 0) switch (dec.format.encoding) {
                    .pcm_linear, .pcm_float => {
                        const bytes_per_frame = dec.format.channels * @divFloor(dec.format.bits_per_sample, 8);
                        dec.format.total_frames = dec.data_len / bytes_per_frame;
                    },
                    else => {},
                };
                dec.data = chunk;
                // If seeking is not possible, break now while stream is positioned at sample data
                if (!dec.canSeek()) break;
            },
            FourCC.pack("fact") => dec.format.total_frames = try reader.takeInt(u32, endian),
            FourCC.pack("ds64") => try parseDs64(dec, reader, endian),
            FourCC.pack("list") => {
                if (chunk.payload_size < FourCC.size) return error.InvalidChunkSize;
                const kind = try FourCC.read(reader);
                switch (kind.toInt()) {
                    // Parse metadata unless skipping
                    FourCC.pack("INFO") => if (!dec.options.skip_metadata) {
                        try parseInfoList(dec, allocator, reader, &meta);
                    },
                    // Parse associated data list unless seeking is disabled
                    FourCC.pack("adtl") => if (dec.canSeek()) {
                        try parseAdtlList(dec, allocator, reader, &adtl);
                    },
                    else => {}, // ignore unknown
                }
            },
            FourCC.pack("cue ") => if (dec.canSeek()) {
                try parseCue(dec, allocator, reader, &cue);
            },
            // FourCC.pack("id3 ") => {}, // TODO: Implement id3 package and add support
            else => {}, // ignore anything else
        }

        // Discard any unconsumed data from the chunk, advancing the underlying stream
        _ = try reader.discardRemaining();
        // Advance the base stream by any padding.
        if (chunk.padding > 0) try dec.demuxer.reader.discardAll(chunk.padding);
    }

    dec.metadata = try meta.toOwnedSlice(allocator);
    dec.cue_points = try processCuePoints(allocator, &cue, &adtl);
}

fn computeTotalFrames(dec: *Decoder, data_len: usize) void {
    _ = data_len; // autofix
    switch (dec.format.encoding) {}
}

/// Parses the "ds64" chunk of RF64 containers.
///
/// * `dec` - The decoder to update.
/// * `reader` - The reader providing the data.
/// * `endian` - The endianness of the underlying data.
fn parseDs64(dec: *Decoder, reader: *Reader, endian: Endian) !void {
    // total_bytes is already peeked and set my demuxer
    try reader.discardAll(@sizeOf(u64));
    dec.data_len = try reader.takeInt(u64, endian);
    dec.format.total_frames = try reader.takeInt(u64, endian);

    const table_size = try reader.takeInt(u32, endian);
    if (table_size != 0) {
        @branchHint(.cold);
        std.log.scoped(.wav).warn("Non-data chunks greater than 4 GiB are not supported", .{});
    }
}

/// Parses the mandatory "fmt " chunk of a WAVE file.
///
/// * `allocator` - The allocator to use for heap allocations.
/// * `reader` - The reader providing the data.
/// * `endian` - The endianness of the underlying data.
/// * `payload_size` - The total payload size of the chunk.
fn parseFmt(allocator: Allocator, reader: *Reader, endian: Endian, payload_size: usize) !Format {
    assert(payload_size >= 16);

    const WaveEncoding = enum(u16) {
        unknown = 0x0000,
        pcm = 0x0001,
        adpcm = 0x0002,
        ieee_float = 0x0003,
        alaw = 0x0006,
        mulaw = 0x0007,
        ima_adpcm = 0x0011,
        extensible = 0xFFFE,
        _,
    };

    var wave_encoding: WaveEncoding = @enumFromInt(try reader.takeInt(u16, endian));

    var format: Format = .{
        .endian = endian,
        .signedness = .signed,
        .encoding = .unknown,
        .channels = try reader.takeInt(u16, endian),
        .total_frames = 0, // Not defined in "fmt " chunk
        .sample_rate = try reader.takeInt(u32, endian),
        .byte_rate = try reader.takeInt(u32, endian),
        .block_align = try reader.takeInt(u16, endian),
        .bits_per_sample = try reader.takeInt(u16, endian),
        .extra = null,
    };

    if (wave_encoding != .pcm and payload_size > 16) {
        assert(payload_size >= 18);
        const size = try reader.takeInt(u16, endian);

        if (wave_encoding == .extensible) {
            assert(payload_size >= 40);
            const extended: Format.Extended = .{
                .samples = try reader.takeInt(u16, endian),
                .channel_mask = @bitCast(try reader.takeInt(u32, endian)),
                .sub_format_guid = (try reader.takeArray(16)).*,
            };
            format.extra = .{ .extended = extended };
            wave_encoding = @enumFromInt(std.mem.readInt(u16, extended.sub_format_guid[0..2], endian));
        } else {
            assert(payload_size >= 18 + size);
            const data = try allocator.alloc(u8, size);
            errdefer allocator.free(data);
            format.extra = .{ .payload = data };
        }
    }

    format.encoding = switch (wave_encoding) {
        .unknown, .pcm => .pcm_linear,
        .adpcm => .ms_adpcm,
        .ieee_float => .pcm_float,
        .alaw => .alaw,
        .mulaw => .mulaw,
        .ima_adpcm => .ima_adpcm,
        else => return error.UnsupportedEncoding,
    };

    return format;
}

/// Parses the "LIST" chunk with a sub-type of "INFO" from a WAVE file.
///
/// * `dec` - The decoder to update.
/// * `allocator` - The allocator to use for heap allocations.
/// * `reader` - The reader providing the data.
/// * `metadata` - List where new metadata will be stored.
fn parseInfoList(dec: *Decoder, allocator: Allocator, reader: *Reader, metadata: *std.ArrayList(Metadata)) !void {
    while (true) {
        const header = Chunk.Header.read(reader, dec.demuxer.container) catch |err| {
            if (err == error.EndOfStream) break;
            return err;
        };

        const value = try util.readCString(allocator, reader, header.payload_size);
        const info: Metadata = .{
            .type = Metadata.Type.fromTag(header.id),
            .value = value,
        };
        try reader.discardAll(header.padding);
        try metadata.append(allocator, info);
    }
}

/// Parses the "adtl" chunk from a WAVE file.
///
/// * `dec` - The decoder to update.
/// * `allocator` - The allocator to use for heap allocations.
/// * `reader` - The reader providing the data.
/// * `adtl` - List where new entries will be stored.
fn parseAdtlList(dec: *Decoder, allocator: Allocator, reader: *Reader, adtl: *std.ArrayList(DataEntry)) !void {
    const endian = dec.demuxer.endian;
    while (true) {
        // EOF is a terminating condition here, as reader is limited to list payload.
        const header = Chunk.Header.read(reader, dec.demuxer.container) catch |err| {
            if (err == error.EndOfStream) break;
            return err;
        };

        // Payload size minus the length of the cue point.
        const payload_size = header.payload_size - @sizeOf(u32);
        const entry: DataEntry = .{
            .cue_point = try reader.takeInt(u32, dec.demuxer.endian),
            .entry = switch (header.id.toInt()) {
                FourCC.pack("labl") => .{
                    .label = try util.readCString(allocator, reader, payload_size),
                },
                FourCC.pack("note") => .{
                    .note = try util.readCString(allocator, reader, payload_size),
                },
                FourCC.pack("ltxt") => .{
                    .labeled_text = .{
                        .sample_length = try reader.takeInt(u32, endian),
                        .purpose = try FourCC.read(reader),
                        .country = try reader.takeInt(u16, endian),
                        .language = try reader.takeInt(u16, endian),
                        .dialect = try reader.takeInt(u16, endian),
                        .code_page = try reader.takeInt(u16, endian),
                        .text = try util.readCString(allocator, reader, payload_size - 16),
                    },
                },
                else => {
                    // Discard anything that is not recognized
                    try reader.discardAll(payload_size + header.padding);
                    continue;
                },
            },
        };

        // Discard any padding and add to the list
        errdefer entry.deinit(allocator);
        try reader.discardAll(header.padding);
        try adtl.append(allocator, entry);
    }
}

/// Parses the "cue " chunk from a WAVE file.
///
/// * `dec` - The decoder to update.
/// * `allocator` - The allocator to use for heap allocations.
/// * `reader` - The reader providing the data.
/// * `points` - List where new points will be stored.
fn parseCue(dec: *Decoder, allocator: Allocator, reader: *Reader, points: *std.ArrayList(CuePoint)) !void {
    const endian = dec.demuxer.endian;
    var n = try reader.takeInt(u32, endian);
    try points.ensureUnusedCapacity(allocator, n);

    while (n > 0) : (n -= 1) {
        const id = try reader.takeInt(u32, endian);
        const position = try reader.takeInt(u32, endian);
        const chunk_id = try FourCC.read(reader);
        const chunk_start = try reader.takeInt(u32, endian);
        const block_start = try reader.takeInt(u32, endian);
        const sample_offset = try reader.takeInt(u32, endian);

        // TODO: discard instead of read
        _ = position;
        _ = chunk_id;
        _ = chunk_start;

        // Calculate total byte offset inside the audio payload
        const total_byte_offset = block_start + sample_offset;

        // Normalize to absolute audio frames.
        const absolute_frame = switch (dec.format.encoding) {
            // Ensure block_align is valid to prevent division by zero
            .pcm_linear, .alaw, .mulaw => if (dec.format.block_align > 0)
                total_byte_offset / dec.format.block_align
            else
                0,

            .ms_adpcm, .ima_adpcm => blk: {
                const extra = dec.format.extra orelse break :blk 0;
                const samples_per_block = switch (extra) {
                    .extended => |extended| extended.samples,
                    .payload => |data| std.mem.readInt(u16, data[0..2], endian),
                    else => unreachable, // compression is only for FORM (AIFF/AIFC) containers
                };

                const block_idx = block_start / dec.format.block_align;
                break :blk (block_idx * samples_per_block) + sample_offset;
            },
            else => 0,
        };

        points.appendAssumeCapacity(.{
            .id = id,
            .frame = absolute_frame,
        });
    }
}

/// Annotates cue-points from any associated data list ("atdl") chunks that were encountered.
///
/// * `allocator` - The allocator managing the lists.
/// * `points` - List of parsed cue points.
/// * `entries` - List of entries from "atdl" chunks.
///
/// Returns the finalized slice of cue points.
fn processCuePoints(allocator: Allocator, points: *std.ArrayList(CuePoint), entries: *std.ArrayList(DataEntry)) ![]CuePoint {
    for (points.items) |*marker| {
        for (entries.items, 0..) |entry, i| {
            if (entry.cue_point == marker.id) {
                _ = entries.swapRemove(i);

                switch (entry.entry) {
                    .label => |label| marker.name = label,
                    .note => |note| marker.note = note,
                    .labeled_text => |ltex| marker.name = ltex.text,
                }
                break;
            }
        }
    }
    return points.toOwnedSlice(allocator);
}
