const std = @import("std");
const Endian = std.builtin.Endian;
const Writer = std.Io.Writer;
const expectEqual = std.testing.expectEqual;

const FourCC = @import("FourCC.zig");

/// Describes common variants of the RIFF container type.
pub const Container = enum {
    /// Original Microsoft Resource Interchange File Format (RIFF).
    ///
    /// Endian: little
    /// ID: "RIFF"
    riff,
    /// Same as Microsoft RIFF, but big-endian.
    ///
    /// Endian: big
    /// ID: "RIFX"
    rifx,
    /// Apple's Audio Interchange File Format (AIFF).
    ///
    /// Endian: big
    /// ID: "FORM"
    form,
    /// Backwards-compatible variant of RIFF developed by the European Broadcasting Union
    /// to provide 64-bit support and sub-chunks with payloads over 4 gigabytes.
    ///
    /// Endian: little
    /// ID: "RF64"
    rf64,
    /// Sony Wave64 that provides 64-bit support.
    ///
    /// Endian: little
    /// ID: 128-bit GUID that starts with ASCII bytes "riff"
    w64,

    /// Provides custom format implementation which can be used by `std.fmt`.
    ///
    /// * `writer` - The writer instance to use for output.
    pub fn format(self: Container, w: *Writer) Writer.Error!void {
        return w.writeAll(switch (self) {
            .riff => "Microsoft RIFF (LE)",
            .rifx => "Microsoft RIFX (BE)",
            .form => "Amiga IFF/Apple AIFF (BE)",
            .rf64 => "European Broadcasting Union RF64 (LE)",
            .w64 => "Sony Wave64 (LE)",
        });
    }

    /// Returns the FourCC tag representation of the container.
    pub fn toTag(self: Container) FourCC {
        return switch (self) {
            .riff => .parse("RIFF"),
            .rifx => .parse("RIFX"),
            .form => .parse("FORM"),
            .rf64 => .parse("RF64"),
            .w64 => .parse("riff"),
        };
    }

    /// Returns the container for the given FourCC tag.
    pub fn fromTag(tag: FourCC) error{UnknownFormat}!Container {
        return switch (tag.toInt()) {
            // zig fmt: off
            FourCC.pack("RIFF"),
            FourCC.pack("LIST") => .riff,
            FourCC.pack("RIFX") => .rifx,
            FourCC.pack("FORM"),
            FourCC.pack("CAT ") => .form,
            FourCC.pack("RF64") => .rf64,
            FourCC.pack("riff") => .w64,
            else => error.UnknownFormat,
            // zig fmt: on
        };
    }

    /// Returns the endianness used by the container format.
    pub inline fn endian(self: Container) Endian {
        return switch (self) {
            .riff, .rf64, .w64 => .little,
            .rifx, .form => .big,
        };
    }
};

test "Container.fromTag" {
    try expectEqual(.riff, try Container.fromTag(.parse("RIFF")));
    try expectEqual(.rifx, try Container.fromTag(.parse("RIFX")));
    try expectEqual(.form, try Container.fromTag(.parse("FORM")));
    try expectEqual(.rf64, try Container.fromTag(.parse("RF64")));
    try expectEqual(.w64, try Container.fromTag(.parse("riff")));

    const unknown: FourCC = .parse("rf32");
    try std.testing.expectError(error.UnknownFormat, Container.fromTag(unknown));
}

test "Container.fromEndian" {
    try expectEqual(.little, Container.riff.endian());
    try expectEqual(.big, Container.rifx.endian());
    try expectEqual(.big, Container.form.endian());
    try expectEqual(.little, Container.rf64.endian());
    try expectEqual(.little, Container.w64.endian());
}
