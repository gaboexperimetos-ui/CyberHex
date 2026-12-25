const std = @import("std");
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;
const ImaAdpcm = @import("ImaAdpcm.zig");
const MsAdpcm = @import("MsAdpcm.zig");

/// Union providing a common interface to ADPCM state types.
pub const AdpcmState = union(enum) {
    /// No state-based ADPCM encoding is used.
    none,
    /// Array of structures holding the internal state of an IMA-ADPCM decoding,
    /// one for each channel.
    ima: [8]ImaAdpcm,
    /// Array of structures holding the internal state of an MS-ADPCM decoding,
    /// one for each channel. Note that MS-ADPCM only supports mono/stereo configurations.
    ms: [2]MsAdpcm,

    /// Updates the predictors/coefficients from the underlying stream.
    /// Assumes stream is positioned at the start of a block.
    ///
    /// * `reader` - The reader providing the data.
    /// * `endian` - The endianness of the data.
    /// * `channels` - The number of channels within the audio data.
    ///
    /// Returns the total number of bytes read.
    pub fn update(self: *AdpcmState, reader: *Reader, endian: Endian, channels: usize) Reader.Error!usize {
        return switch (self.*) {
            .none => 0,
            .ima => ImaAdpcm.update(self.ima[0..channels], reader, endian),
            .ms => MsAdpcm.update(self.ms[0..channels], reader, endian),
        };
    }

    /// Resets the state to initial values.
    pub fn reset(self: *AdpcmState) void {
        switch (self.*) {
            .none => {},
            .ima => self.ima = @splat(.empty),
            .ms => self.ms = @splat(.empty),
        }
    }
};
