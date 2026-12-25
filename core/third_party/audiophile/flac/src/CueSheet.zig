//! A CUESHEET block stores a complete cue sheet (often found as a separate .cue file)
//! inside the audio file metadata. It is typically used to define track boundaries,
//! index points, and catalog data for a single CDDA (Compact Disc Digital Audio)
//! image contained within a single audio file.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const BitReader = @import("root.zig").BitReader;
const util = @import("util.zig");
const validateAndAdd = util.validateAndAdd;

const CueSheet = @This();

/// Error set used when parsing a cuesheet.
pub const Error = error{
    /// The media catalog number contains non-printable ASCII characters.
    NonAsciiMediaCatalog,
    /// Reserved bits that explicitly must be 0 were not 0.
    ReservedNotZero,
} || BitReader.Error || Allocator.Error || util.DataLengthError;

/// Describes a track within a cuesheet.
pub const Track = struct {
    /// Describes an index point within a track.
    pub const Index = struct {
        /// Offset in samples, relative to the track offset, of the index point.
        sample_offset: u64,
        /// The track index point number.
        point_number: u8,

        /// Parses an index from the stream.
        ///
        /// * `br` - A bit reader for the FLAC stream.
        fn parse(br: *BitReader) Error!Index {
            const index: Index = .{
                .sample_offset = try br.child.takeInt(u64, .big),
                .point_number = try br.child.takeByte(),
            };

            for (try br.child.takeArray(3)) |b| {
                if (b == 0) continue;
                return error.ReservedNotZero;
            }

            return index;
        }
    };

    /// Track offset of the first index point in samples,
    /// relative to the beginning of the FLAC audio stream.
    sample_offset: u64,
    /// rack number. A track number of 0 is not allowed to avoid conflicting with the CD-DA spec,
    /// which reserves this for the lead-in.
    track_number: u8,
    /// Track ISRC. This is a 12-digit alphanumeric code.
    isrc: [12]u8,
    /// Indicates if this is an non-audio track.
    ///This corresponds to the CD-DA Q-channel control bit 3.
    non_audio: bool,
    /// The pre-emphasis flag.
    /// This corresponds to the CD-DA Q-channel control bit 5.
    pre_emphasis: bool,
    /// The number of track index points.
    ///
    /// There must be at least one index in every track in a CUESHEET except
    /// for the lead-out track, which must have zero.
    ///
    /// For CD-DA, this number may be no more than 100.
    indices: []Index,

    // TODO: comment?
    /// Release all resources used by the metadata block.
    ///
    /// * `allocator` - The original allocator used during initialization.
    /// * `br` - A bit reader for the FLAC stream.
    /// * `size` - An accumulator for adding number of bytes read to for validation.
    /// * `max_length` - The required length this metadata must read.
    fn parse(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) Error!Track {
        const index_size: usize = 12;

        var track: Track = .{
            .sample_offset = try br.child.takeInt(u64, .big),
            .track_number = try br.child.takeInt(u8, .big),
            .isrc = (try br.child.takeArray(12)).*,
            .non_audio = try br.takeBits(u8, 1) == 1,
            .pre_emphasis = try br.takeBits(u8, 1) == 1,
            .indices = &.{},
        };

        br.alignToByte();
        for (try br.child.takeArray(13)) |b| {
            if (b == 0) continue;
            return error.ReservedNotZero;
        }

        const count = try br.child.takeByte();
        try validateAndAdd(size, @as(usize, count) * index_size, max_length);

        track.indices = try allocator.alloc(Index, count);
        errdefer allocator.free(track.indices);

        for (track.indices) |*index| {
            index.* = try Index.parse(br);
        }
        return track;
    }
};

/// Media catalog number, in ASCII printable characters.
catalog_number: []const u8,
/// The number of lead-in samples.
/// This field has meaning only for CD-DA cuesheets; for other uses it should be 0.
lead_in_samples: u64,
/// Indicates if this cuesheet corresponds to a Compact Disc.
compact_disc: bool,
/// One or more tracks.
///
/// A CUESHEET block is required to have a lead-out track; it is always the last track in the CUESHEET
/// For CD-DA, the lead-out track number must be 170 as specified by the Red Book, otherwise is must be 255.
tracks: []Track,

/// Parses a CUESHEET metadata block from an upstream FLAC bitstream reader.
///
/// * `allocator` - The memory allocator used for heap allocations.
/// * `br` - A bit reader for the FLAC stream.
/// * `size` - An accumulator for adding number of bytes read to for validation.
/// * `max_length` - The required length this metadata must read.
pub fn parse(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) Error!CueSheet {
    const sheet_size: usize = 396;
    const track_size: usize = 36;
    try validateAndAdd(size, sheet_size, max_length);

    // Read the media catalog number into fixed buffer.
    var buffer: [258]u8 = undefined;
    try br.child.readSliceAll(buffer[0..128]);
    const catalog = try allocator.dupe(u8, std.mem.sliceTo(buffer[0..128], 0));
    errdefer allocator.free(catalog);
    // Validate that it is all ASCII.
    for (catalog) |b| switch (b) {
        0x20...0x7E => {},
        else => return error.NonAsciiMediaCatalog,
    };

    var cuesheet: CueSheet = .{
        .catalog_number = catalog,
        .lead_in_samples = try br.child.takeInt(u64, .big),
        .compact_disc = try br.takeBits(u8, 1) == 1,
        .tracks = &.{},
    };

    // Skip the next 7+258*8 bits, ensuring all are 0.
    br.alignToByte();
    try br.child.readSliceAll(&buffer);
    for (buffer) |b| {
        if (b == 0) continue;
        return error.ReservedNotZero;
    }

    const count = try br.child.takeByte();
    try validateAndAdd(size, @as(usize, count) * track_size, max_length);
    cuesheet.tracks = try allocator.alloc(Track, count);

    var i: usize = 0;
    errdefer {
        for (cuesheet.tracks[0..i]) |track| allocator.free(track.indices);
        allocator.free(cuesheet.tracks);
    }

    for (cuesheet.tracks) |*track| {
        track.* = try Track.parse(allocator, br, size, max_length);
        i += 1;
    }

    return cuesheet;
}

/// Release all resources used by the metadata block.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: CueSheet, allocator: Allocator) void {
    allocator.free(self.catalog_number);
    for (self.tracks) |track| allocator.free(track.indices);
    allocator.free(self.tracks);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: CueSheet, writer: *Writer) Writer.Error!void {
    try writer.print("CUESHEET: {s} ({d} track{s})", .{
        self.catalog_number,
        self.tracks.len,
        if (self.tracks.len == 1) "" else "s",
    });
    for (self.tracks) |track| {
        try writer.writeByte('\n');
        try writer.print("  -> {d} (sample offset {d})", .{
            track.track_number,
            track.sample_offset,
        });
    }
}
