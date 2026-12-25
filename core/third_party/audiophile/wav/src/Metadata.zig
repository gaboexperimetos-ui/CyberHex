//! Describes a WAVE/AIFF metadata value.
//!
//! Reflects the standard INFO chunk types found in LIST blocks.
//! AIFF's standalone chunks map to the WAVE equivalent.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const riff = @import("riff");
const FourCC = riff.FourCC;
const Chunk = riff.Chunk;

const Metadata = @This();

/// Describes the metadata type.
///
/// This enum is non-exhaustive, and only includes the standardized/common values,
/// but the specification permits for any unique 4-byte identifier.
pub const Type = enum(u32) {
    /// Archival Location.
    ///
    /// Indicates where the subject of the file is archived.
    archive_location = FourCC.pack("IARL"),
    /// Artist.
    ///
    /// Lists the artist of the original subject of the file.
    /// For example, "Michaelangelo."
    artist = FourCC.pack("IART"),
    /// Commissioned.
    ///
    /// Lists the name of the person or organization that commissioned the subject of the file.
    /// For example, "Pope Julian II."
    commissioned = FourCC.pack("ICMS"),
    /// Comments.
    ///
    /// Provides general comments about the file or the subject of the file.
    /// If the comment is several sentences long, end each sentence with a period.
    /// Do not include newline characters.
    comments = FourCC.pack("ICMT"),
    /// Copyright.
    ///
    /// Records the copyright information for the file.
    /// For example, "Copyright Encyclopedia International 1991."
    ///
    /// If there are multiple copyrights, separate them by a semicolon followed by a space.
    copyright = FourCC.pack("ICOP"),
    /// Creation date.
    ///
    /// Specifies the date the subject of the file was created.
    /// List dates in year-month-day format, padding one-digit months and days with a zero
    /// on the left.
    /// For example, "1553-05-03" for May 3, 1553.
    creation_date = FourCC.pack("ICRD"),
    /// Cropped.
    ///
    /// Describes whether an image has been cropped and, if so, how it was cropped.
    /// For example, "lower right corner."
    cropped = FourCC.pack("ICRP"),
    /// Dimensions.
    ///
    /// Specifies the size of the original subject of the file.
    /// For example, "8.5 in h, 11 in w."
    dimensions = FourCC.pack("IDIM"),
    /// Dots Per Inch.
    ///
    /// Stores dots per inch setting of the digitizer used to produce the file, such as "300."
    dpi = FourCC.pack("IDPI"),
    /// Engineer.
    ///
    /// Stores the name of the engineer who worked on the file.
    /// If there are multiple engineers, separate the names by a semicolon and a blank.
    /// For example, "Smith, John; Adams, Joe."
    engineer = FourCC.pack("IENG"),
    /// Genre.
    ///
    /// Describes the original work, such as, "landscape," "portrait," "still life," etc.
    genre = FourCC.pack("IGNR"),
    /// Keywords.
    ///
    /// Provides a list of keywords that refer to the file or subject of the file.
    /// Separate multiple keywords with a semicolon and a blank.
    /// For example, "Seattle; aerial view; scenery."
    keywords = FourCC.pack("IKEY"),
    /// Lightness.
    ///
    /// Describes the changes in lightness settings on the digitizer required to produce
    /// the file. Note that the format of this information depends on hardware used.
    lightness = FourCC.pack("ILGT"),
    /// Medium.
    ///
    /// Describes the original subject of the file, such as, "computer image," "drawing," "lithograph," and so forth.
    medium = FourCC.pack("IMED"),
    /// Name.
    ///
    /// Stores the title of the subject of the file, such as, "Seattle From Above."
    name = FourCC.pack("INAM"),
    /// Palette Setting.
    ///
    /// Specifies the number of colors requested when digitizing an image, such as "256."
    palette = FourCC.pack("IPLT"),
    /// Product.
    ///
    /// Specifies the name of the title the file was originally intended for,
    /// such as "Encyclopedia of Pacific Northwest Geography."
    product = FourCC.pack("IPRD"),
    /// Subject.
    ///
    /// Describes the conbittents of the file, such as "Aerial view of Seattle."
    subject = FourCC.pack("ISBJ"),
    /// Software.
    ///
    /// Identifies the name of the software package used to create the file,
    /// such as "Microsoft WaveEdit."
    software = FourCC.pack("ISFT"),
    /// Sharpness.
    ///
    /// Identifies the changes in sharpness for the digitizer required to produce
    /// the file (the format depends on the hardware used).
    sharpness = FourCC.pack("ISHP"),
    /// Source.
    ///
    /// Identifies the name of the person or organization who supplied the original
    /// subject of the file. For example, "Trey Research."
    source = FourCC.pack("ISRC"),
    /// Source Form.
    ///
    /// Identifies the original form of the material that was digitized, such as "slide," "paper," "map," and so forth.
    /// This is not necessarily the same as IMED.
    source_form = FourCC.pack("ISRF"),
    /// Technician.
    ///
    /// Identifies the technician who digitized the subject file.
    /// For example, "Smith, John."
    technician = FourCC.pack("ITCH"),

    _,

    /// Returns a `Type` mapped from a WAVE/AIFF identifier.
    ///
    /// * `tag` - The identifier to convert from.
    pub fn fromTag(tag: FourCC) Type {
        return switch (tag.toInt()) {
            FourCC.pack("NAME") => .name,
            FourCC.pack("AUTH") => .artist,
            FourCC.pack("(c) ") => .copyright,
            FourCC.pack("ANNO") => .comments,
            else => |n| @enumFromInt(n),
        };
    }

    /// Returns the `Type` represented as 4-character identifier.
    pub fn toTag(self: Type) FourCC {
        var tag: FourCC = .none;
        std.mem.writeInt(u32, &tag.bytes, @intFromEnum(self), .big);
        return tag;
    }

    /// Provides custom format implementation which can be used by `std.fmt`.
    ///
    /// * `writer` - The writer instance to use for output.
    pub fn format(self: Type, w: *Writer) Writer.Error!void {
        return w.print("{f}", .{self.toTag()});
    }
};

/// Describes the metadata type.
type: Type,
/// The text payload of the metadata.
value: []const u8,

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: Metadata, writer: *Writer) Writer.Error!void {
    try writer.print("{f}: {s}", .{ self.type, self.value });
}

test "Metadata.Type - explicit tag conversion" {
    // Test a sample of well-known standard metadata tags
    const test_cases = .{
        .{ "IART", Type.artist },
        .{ "INAM", Type.name },
        .{ "ICOP", Type.copyright },
        .{ "ICRD", Type.creation_date },
        .{ "ISFT", Type.software },
        .{ "ITCH", Type.technician },
    };

    inline for (test_cases) |case| {
        const tag_str = case[0];
        const expected_enum = case[1];

        const tag = FourCC.parse(tag_str);

        // Tag -> Enum
        const actual_enum = Type.fromTag(tag);
        try std.testing.expectEqual(expected_enum, actual_enum);

        // Enum -> Tag
        const actual_tag = actual_enum.toTag();
        try std.testing.expect(actual_tag.isTag(tag_str));
    }
}

test "Metadata.Type - non-exhaustive fallback parsing" {
    // Test that a custom vendor "INFO" tag doesn't panic
    const custom_tag = FourCC.parse("IXMP");
    const info_enum = Type.fromTag(custom_tag);

    // Should match the integer value exactly despite not being explicitly named
    try std.testing.expectEqual(@intFromEnum(info_enum), custom_tag.toInt());

    // It should still preserve and round-trip its custom identity
    const round_trip_tag = info_enum.toTag();
    try std.testing.expect(round_trip_tag.isTag("IXMP"));
}

test "Metadata.Type - toTag endianness" {
    // Ensure that mapping back to FourCC bytes respects the layout
    // of your container's byte-ordering mechanics.
    const tag = Type.artist.toTag();
    try std.testing.expectEqualStrings("IART", &tag.bytes);
}

test "Metadata.Type - formatting output" {
    var buf: [4]u8 = undefined;

    var written = try std.fmt.bufPrint(&buf, "{f}", .{Type.artist});
    try std.testing.expectEqualStrings("IART", written);

    const unknown: Type = @enumFromInt(FourCC.parse("ZIG ").toInt());
    written = try std.fmt.bufPrint(&buf, "{f}", .{unknown});
    try std.testing.expectEqualStrings("ZIG ", written);
}
