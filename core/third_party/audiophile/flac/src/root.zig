const std = @import("std");
const build_options = @import("build_options");

pub const BitReader = @import("bit_reader.zig").BitReader(
    .big,
    build_options.checksums,
);

pub const Metadata = @import("metadata.zig").Metadata;
pub const Frame = @import("Frame.zig");
pub const Subframe = @import("Subframe.zig");
pub const Decoder = @import("Decoder.zig");

pub const max_channels = Frame.max_channels;
pub const max_block_size = Frame.max_block_size;
pub const max_bit_depth = Subframe.max_sample_bits;

test "root" {
    // Reference declarations
    _ = BitReader;
    _ = Metadata;
    _ = Frame;
    _ = Subframe;
    _ = Decoder;

    const test_suite = @import("tests.zig");
    _ = test_suite.subset;
    _ = test_suite.faulty;
    _ = test_suite.uncommon;
    // _ = test_suite.issues;
}
