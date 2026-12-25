pub const Decoder = @import("Decoder.zig");
pub const Format = @import("Format.zig");
pub const CuePoint = @import("CuePoint.zig");
pub const Metadata = @import("Metadata.zig");
pub const Encoding = @import("encoding.zig").Encoding;

test "root" {
    // Reference declarations
    const tests = @import("tests.zig");
    _ = tests.aiff;
    _ = tests.aifc;
    _ = tests.wave;

    _ = @import("Decoder.zig");
    _ = @import("Format.zig");
    _ = @import("CuePoint.zig");
    _ = @import("Metadata.zig");
    _ = @import("encoding.zig");
    _ = @import("aiff.zig");
    _ = @import("wave.zig");
    _ = @import("adpcm_state.zig");
}
