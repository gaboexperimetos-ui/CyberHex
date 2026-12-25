//! `riff` is a zero-allocation, stream-oriented parser for the Interchange File
//! Format (IFF) family of structural containers—including RIFF, RIFX, RF64,
//! WAVE64, and FORM profiles.
//!
//! The library decouples layout parsing from semantic schema logic. It treats
//! files as a hierarchy of un-opinionated "chunks" containing identifiers,
//! data windows, or sub-chunk iterators, allowing application code (like audio
//! decoders) to stream audio frames or extract metadata with zero heap allocation.

pub const Chunk = @import("Chunk.zig");
pub const FourCC = @import("FourCC.zig");
pub const Container = @import("container.zig").Container;
pub const Demuxer = @import("Demuxer.zig");

test {
    _ = @import("FourCC.zig");
    _ = @import("container.zig");
    _ = @import("Demuxer.zig");
    _ = @import("Chunk.zig");
    _ = @import("ChunkHeader.zig");
    _ = @import("tests.zig");
}
