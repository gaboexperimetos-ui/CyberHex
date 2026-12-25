const time = @import("time.zig");
pub const frameToDuration = time.frameToDuration;
pub const durationToFrame = time.durationToFrame;

pub const SeekImpl = @import("seek_impl.zig").SeekImpl;
pub const ChannelLayout = @import("channel_layout.zig").ChannelLayout;
pub const BitReader = @import("bit_reader.zig").BitReader;
pub const VorbisComment = @import("VorbisComment.zig");

pub const pcm = struct {
    pub const Convert = @import("convert.zig").Convert;
    pub const Interleave = @import("interleave.zig").Interleave;
    pub const Deinterleave = @import("deinterleave.zig").Deinterleave;
    pub const ChannelMix = @import("channel_mix.zig").ChannelMix;
    pub const StereoToMono = @import("channel_mix.zig").StereoToMono;
    pub const Source = @import("source.zig").Source;
    pub const Sink = @import("sink.zig").Sink;
};

test "reference all" {
    _ = @import("bit_reader.zig");
    _ = @import("seek_impl.zig");
    _ = @import("channel_layout.zig");
    _ = @import("convert.zig");
    _ = @import("interleave.zig");
    _ = @import("deinterleave.zig");
    _ = @import("channel_mix.zig");
    _ = @import("source.zig");
    _ = @import("sink.zig");
    _ = @import("time.zig");
    _ = @import("VorbisComment.zig");
}
