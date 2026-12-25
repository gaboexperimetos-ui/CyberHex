const std = @import("std");
const Writer = std.Io.Writer;

/// Standard audio channel layouts and speaker configurations.
pub const ChannelLayout = enum(u3) {
    /// Single-channel monophonic audio.
    /// - Ch0: Mono (C)
    mono = 0,

    /// Standard stereophonic audio.
    /// - Ch0: Left (L)
    /// - Ch1: Right (R)
    stereo = 1,

    /// Three-channel cinematic front array layout.
    /// - Ch0: Left (L)
    /// - Ch1: Right (R)
    /// - Ch2: Center (C)
    lcr = 2,

    /// Four-channel quadraphonic surround array layout.
    /// - Ch0: Front Left (L)
    /// - Ch1: Front Right (R)
    /// - Ch2: Rear/Back Left (BL)
    /// - Ch3: Rear/Back Right (BR)
    quad = 3,

    /// Five-channel discrete surround sound configuration (No LFE sub-bass).
    /// - Ch0: Front Left (L)
    /// - Ch1: Front Right (R)
    /// - Ch2: Front Center (C)
    /// - Ch3: Rear/Back Left (BL)
    /// - Ch4: Rear/Back Right (BR)
    surround_5_0 = 4,

    /// Standard 5.1 surround sound layout including low-frequency effects.
    /// - Ch0: Front Left (L)
    /// - Ch1: Front Right (R)
    /// - Ch2: Front Center (C)
    /// - Ch3: Low-Frequency Effects / Subwoofer (LFE)
    /// - Ch4: Rear/Back Left (BL)
    /// - Ch5: Rear/Back Right (BR)
    surround_5_1 = 5,

    /// Extended 6.1 surround sound layout with a discrete center-back channel.
    /// - Ch0: Front Left (L)
    /// - Ch1: Front Right (R)
    /// - Ch2: Front Center (C)
    /// - Ch3: Low-Frequency Effects / Subwoofer (LFE)
    /// - Ch4: Rear/Back Center (BC)
    /// - Ch5: Side Left (SL)
    /// - Ch6: Side Right (SR)
    surround_6_1 = 6,

    /// Standard 8-channel theater surround sound layout.
    /// - Ch0: Front Left (L)
    /// - Ch1: Front Right (R)
    /// - Ch2: Front Center (C)
    /// - Ch3: Low-Frequency Effects / Subwoofer (LFE)
    /// - Ch4: Rear/Back Left (BL)
    /// - Ch5: Rear/Back Right (BR)
    /// - Ch6: Side Left (SL)
    /// - Ch7: Side Right (SR)
    surround_7_1 = 7,

    /// Returns the number of channels used by the layout.
    pub inline fn count(self: ChannelLayout) usize {
        return @as(usize, @intFromEnum(self)) + 1;
    }

    /// Provides custom format implementation which can be used by `std.fmt`.
    ///
    /// * `writer` - The writer instance to use for output.
    pub fn format(self: ChannelLayout, writer: *Writer) Writer.Error!void {
        return writer.writeAll(switch (self) {
            .mono => "Mono",
            .stereo => "Stereo",
            .lcr => "LCR (Left-Center-Right)",
            .quad => "Quadraphonic",
            .surround_5_0 => "5.0 Surround",
            .surround_5_1 => "5.1 Surround",
            .surround_6_1 => "6.1 Surround",
            .surround_7_1 => "7.1 Surround",
        });
    }
};
