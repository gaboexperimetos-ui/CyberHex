//! A PICTURE block embeds an image (such as album cover art, artist portraits,
//! or band logos) directly within the audio file metadata. This structure is a
//! direct serialization format that closely mirrors the ID3v2 APIC (Attached Picture)
//! frame specification, supporting a wide variety of image formats and positions.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const BitReader = @import("root.zig").BitReader;
const Picture = @This();

const util = @import("util.zig");
const validateAndAdd = util.validateAndAdd;

/// Error set used when parsing pictures.
const Error = BitReader.Error || Allocator.Error || util.DataLengthError;

/// Maps the FLAC / ID3v2 APIC picture type specification.
pub const PictureType = enum(u32) {
    /// Other / Unspecified type.
    other = 0,
    /// 32x32 pixels 'file icon' (This is strictly restricted to PNG format).
    file_icon_32x32 = 1,
    /// Other file icon (non-standard size or format).
    other_file_icon = 2,
    /// The main front cover art of the album or release.
    cover_front = 3,
    /// The back cover art of the album or release.
    cover_back = 4,
    /// Inside leaflet or booklet page.
    leaflet_page = 5,
    /// Media surface illustration (e.g., the label side of a CD or Vinyl).
    media = 6,
    /// Lead artist, lead performer, or soloist.
    lead_artist = 7,
    /// General artist or performer associated with the tracks.
    artist = 8,
    /// Conductor of the performance.
    conductor = 9,
    /// Band, orchestra, or ensemble responsible for the music.
    band_orchestra = 10,
    /// Composer of the pieces.
    composer = 11,
    /// Lyricist or text writer.
    lyricist = 12,
    /// The physical recording location or studio environment.
    recording_location = 13,
    /// Image taken during the actual recording sessions.
    during_recording = 14,
    /// Image taken during a live performance.
    during_performance = 15,
    /// A movie or video screen capture related to the release.
    video_screen_capture = 16,
    /// A bright coloured fish (A canonical quirk preserved from the ID3v2 spec).
    bright_colored_fish = 17,
    /// Editorial or artistic illustration.
    illustration = 18,
    /// The primary logotype or branding of the band/artist.
    band_logo = 19,
    /// The logotype or branding of the publisher or studio.
    publisher_logo = 20,
};

/// The picture type according to the ID3v2 APIC frame.
picture_type: PictureType,
/// The MIME type string, in printable ASCII characters 0x20-0x7e.
///
/// The MIME type may also be --> to signify that the data part is
/// a URL of the picture instead of the picture data itself.
mimetype: ?[]const u8,
/// The description of the picture, in UTF-8.
description: ?[]const u8,
/// The width of the picture in pixels.
width: u32,
/// The height of the picture in pixels.
height: u32,
/// The color depth of the picture in bits-per-pixel.
color_depth: u32,
/// For indexed-color pictures (e.g. GIF), the number of colors used, or 0 for non-indexed pictures.
colors_used: u32,
/// The binary picture data.
data: []const u8,

/// Parses an PICTURE metadata block from an upstream FLAC bitstream reader.
///
/// * `allocator` - The memory allocator used to provision heap space for the application payload.
/// * `br` - A bit reader for the FLAC stream.
/// * `size` - An accumulator for adding number of bytes read to for validation.
/// * `max_length` - The required length this metadata must read.
pub fn parse(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) Error!Picture {
    const base_pic_size = 32;
    try validateAndAdd(size, base_pic_size, max_length);

    const pic_type_raw = try br.child.takeInt(u32, .big);
    const pic_type = std.enums.fromInt(PictureType, pic_type_raw) orelse .other;

    const mimetype = try readBytes(allocator, br, size, max_length);
    errdefer if (mimetype) |bytes| allocator.free(bytes);
    const desc = try readBytes(allocator, br, size, max_length);
    errdefer if (desc) |bytes| allocator.free(bytes);

    return .{
        .picture_type = pic_type,
        .mimetype = mimetype,
        .description = desc,
        .width = try br.child.takeInt(u32, .big),
        .height = try br.child.takeInt(u32, .big),
        .color_depth = try br.child.takeInt(u32, .big),
        .colors_used = try br.child.takeInt(u32, .big),
        .data = try readBytes(allocator, br, size, max_length) orelse &.{},
    };
}

fn readBytes(allocator: Allocator, br: *BitReader, size: *usize, max_length: usize) !?[]const u8 {
    const len = try br.child.takeInt(u32, .big);
    if (len == 0) return null;
    try validateAndAdd(size, len, max_length);

    const bytes = try allocator.alloc(u8, len);
    errdefer allocator.free(bytes);
    try br.child.readSliceAll(bytes);
    return bytes;
}

/// Release all resources used by the metadata block.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: Picture, allocator: Allocator) void {
    if (self.mimetype) |bytes| allocator.free(bytes);
    if (self.description) |bytes| allocator.free(bytes);
    allocator.free(self.data);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: Picture, writer: *Writer) Writer.Error!void {
    try writer.print("PICTURE ({Bi:.1})", .{self.data.len});
    if (self.mimetype) |mimetype| {
        try writer.print("\n  -> mimetype: {s}", .{mimetype});
    }
    if (self.description) |desc| {
        try writer.print("\n  -> description: {s}", .{desc});
    }
    if (self.width > 0 and self.height > 0) {
        try writer.print("\n  -> size: {d}x{d}", .{ self.width, self.height });
    }
    if (self.color_depth > 0) {
        try writer.print("\n  -> color depth: {d}", .{self.color_depth});
    }
    if (self.colors_used > 0) {
        try writer.print("\n  -> colors used: {d}", .{self.colors_used});
    }
}
