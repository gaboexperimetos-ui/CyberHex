//! Represents a normalized, format-agnostic timestamp marker within an audio stream.
//!
//! This type serves as a unified abstraction layer, allowing both RIFF WAVE (via `cue `
//! and `LIST -> adtl` chunks) and AIFF (via `MARK` and `COMT` chunks) tracking structures
//! to map onto a standardized timeline.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;
const CuePoint = @This();

/// A unique identifier for this cue point.
id: u32,
/// The absolute position in audio frames (samples) from the start of the file.
frame: u64,
/// Human-readable label (e.g., "Verse 1").
name: ?[]const u8 = null,
/// Detailed notes or commentary associated with this point.
note: ?[]const u8 = null,

/// Sorts a slice of cue points in-place in ascending order of their `frame`.
///
/// * `points` - The cue points to sort.
pub fn sort(points: []CuePoint) void {
    const lessThanFn = comptime struct {
        fn lessThan(_: void, a: CuePoint, b: CuePoint) bool {
            return a.frame < b.frame;
        }
    }.lessThan;
    std.mem.sort(CuePoint, points, {}, lessThanFn);
}

/// Provides custom format implementation which can be used by `std.fmt`.
///
/// * `writer` - The writer instance to use for output.
pub fn format(self: CuePoint, writer: *Writer) Writer.Error!void {
    try writer.print("{s} #{d} ({d})", .{
        @typeName(CuePoint),
        self.id,
        self.frame,
    });
    if (self.name) |name| if (name.len > 0) {
        try writer.print("\n  -> name: \"{s}\"", .{name});
    };
    if (self.note) |note| if (note.len > 0) {
        try writer.print("\n  -> note: \"{s}\"", .{note});
    };
}

/// Release all resources used by the cue point.
///
/// * `allocator` - The original allocator used during initialization.
pub fn deinit(self: CuePoint, allocator: Allocator) void {
    if (self.name) |str| allocator.free(str);
    if (self.note) |str| allocator.free(str);
}
