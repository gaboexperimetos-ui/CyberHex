const std = @import("std");
const expectError = std.testing.expectError;
const Decoder = @import("Decoder.zig");

fn decodeFull(filename: []const u8, options: Decoder.Options) !void {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const cwd = std.Io.Dir.cwd();
    const file = try cwd.openFile(io, filename, .{});
    defer file.close(io);

    var buffer: [32768]u8 = undefined;
    var reader = file.reader(io, &buffer);

    var decoder = try Decoder.init(allocator, &reader.interface, options);
    defer decoder.deinit(allocator);

    var sample_buffer: [8192]i16 = undefined;
    while (true) {
        const samples = try decoder.read(i16, &sample_buffer);
        if (samples.len == 0) break;
    }
}

/// Baseline tests for general decoder capabilities.
///
/// Consult the README in the "subset" directory for details.
pub const subset = struct {
    test "blocksize 4096" {
        try decodeFull("subset/01 - blocksize 4096.flac", .{});
    }

    test "blocksize 4608" {
        try decodeFull("subset/02 - blocksize 4608.flac", .{});
    }

    test "blocksize 16" {
        try decodeFull("subset/03 - blocksize 16.flac", .{});
    }

    test "blocksize 192" {
        try decodeFull("subset/04 - blocksize 192.flac", .{});
    }

    test "blocksize 254" {
        try decodeFull("subset/05 - blocksize 254.flac", .{});
    }

    test "blocksize 512" {
        try decodeFull("subset/06 - blocksize 512.flac", .{});
    }

    test "blocksize 725" {
        try decodeFull("subset/07 - blocksize 725.flac", .{});
    }

    test "blocksize 1000" {
        try decodeFull("subset/08 - blocksize 1000.flac", .{});
    }

    test "blocksize 1937" {
        try decodeFull("subset/09 - blocksize 1937.flac", .{});
    }

    test "blocksize 2304" {
        try decodeFull("subset/10 - blocksize 2304.flac", .{});
    }

    test "partition order 8" {
        try decodeFull("subset/11 - partition order 8.flac", .{});
    }

    test "qlp precision 15 bit" {
        try decodeFull("subset/12 - qlp precision 15 bit.flac", .{});
    }

    test "qlp precision 2 bit" {
        try decodeFull("subset/13 - qlp precision 2 bit.flac", .{});
    }

    test "wasted bits" {
        try decodeFull("subset/14 - wasted bits.flac", .{});
    }

    test "only verbatim subframes" {
        try decodeFull("subset/15 - only verbatim subframes.flac", .{});
    }

    test "partition order 8 containing escaped partitions" {
        try decodeFull("subset/16 - partition order 8 containing escaped partitions.flac", .{});
    }

    test "all fixed orders" {
        try decodeFull("subset/17 - all fixed orders.flac", .{});
    }

    test "precision search" {
        try decodeFull("subset/18 - precision search.flac", .{});
    }

    test "samplerate 35467Hz" {
        try decodeFull("subset/19 - samplerate 35467Hz.flac", .{});
    }

    test "samplerate 39kHz" {
        try decodeFull("subset/20 - samplerate 39kHz.flac", .{});
    }

    test "samplerate 22050Hz" {
        try decodeFull("subset/21 - samplerate 22050Hz.flac", .{});
    }

    test "12 bit per sample" {
        try decodeFull("subset/22 - 12 bit per sample.flac", .{});
    }

    test "8 bit per sample" {
        try decodeFull("subset/23 - 8 bit per sample.flac", .{});
    }

    test "variable blocksize file created with flake revision 264" {
        try decodeFull("subset/24 - variable blocksize file created with flake revision 264.flac", .{});
    }

    test "variable blocksize file created with flake revision 264, modified to create smaller blocks" {
        try decodeFull("subset/25 - variable blocksize file created with flake revision 264, modified to create smaller blocks.flac", .{});
    }

    test "variable blocksize file created with CUETools.Flake 2.1.6" {
        try decodeFull("subset/26 - variable blocksize file created with CUETools.Flake 2.1.6.flac", .{});
    }

    test "old format variable blocksize file created with Flake 0.11" {
        try decodeFull("subset/27 - old format variable blocksize file created with Flake 0.11.flac", .{});
    }

    test "high resolution audio, default settings" {
        try decodeFull("subset/28 - high resolution audio, default settings.flac", .{});
    }

    test "high resolution audio, blocksize 16384" {
        try decodeFull("subset/29 - high resolution audio, blocksize 16384.flac", .{});
    }

    test "high resolution audio, blocksize 13456" {
        try decodeFull("subset/30 - high resolution audio, blocksize 13456.flac", .{});
    }

    test "high resolution audio, using only 32nd order predictors" {
        try decodeFull("subset/31 - high resolution audio, using only 32nd order predictors.flac", .{});
    }

    test "high resolution audio, partition order 8 containing escaped partitions" {
        try decodeFull("subset/32 - high resolution audio, partition order 8 containing escaped partitions.flac", .{});
    }

    test "samplerate 192kHz" {
        try decodeFull("subset/33 - samplerate 192kHz.flac", .{});
    }

    test "samplerate 192kHz, using only 32nd order predictors" {
        try decodeFull("subset/34 - samplerate 192kHz, using only 32nd order predictors.flac", .{});
    }

    test "samplerate 134560Hz" {
        try decodeFull("subset/35 - samplerate 134560Hz.flac", .{});
    }

    test "samplerate 384kHz" {
        try decodeFull("subset/36 - samplerate 384kHz.flac", .{});
    }

    test "20 bit per sample" {
        try decodeFull("subset/37 - 20 bit per sample.flac", .{});
    }

    test "3 channels (3.0)" {
        try decodeFull("subset/38 - 3 channels (3.0).flac", .{});
    }

    test "4 channels (4.0)" {
        try decodeFull("subset/39 - 4 channels (4.0).flac", .{});
    }

    test "5 channels (5.0)" {
        try decodeFull("subset/40 - 5 channels (5.0).flac", .{});
    }

    test "6 channels (5.1)" {
        try decodeFull("subset/41 - 6 channels (5.1).flac", .{});
    }

    test "7 channels (6.1)" {
        try decodeFull("subset/42 - 7 channels (6.1).flac", .{});
    }

    test "8 channels (7.1)" {
        try decodeFull("subset/43 - 8 channels (7.1).flac", .{});
    }

    test "8-channel surround, 192kHz, 24 bit, using only 32nd order predictors" {
        try decodeFull("subset/44 - 8-channel surround, 192kHz, 24 bit, using only 32nd order predictors.flac", .{});
    }

    test "no total number of samples set" {
        try decodeFull("subset/45 - no total number of samples set.flac", .{});
    }

    test "no min-max framesize set" {
        try decodeFull("subset/46 - no min-max framesize set.flac", .{});
    }

    test "only STREAMINFO" {
        try decodeFull("subset/47 - only STREAMINFO.flac", .{});
    }

    test "Extremely large SEEKTABLE" {
        try decodeFull("subset/48 - Extremely large SEEKTABLE.flac", .{});
    }

    test "Extremely large PADDING" {
        try decodeFull("subset/49 - Extremely large PADDING.flac", .{});
    }

    test "Extremely large PICTURE" {
        try decodeFull("subset/50 - Extremely large PICTURE.flac", .{});
    }

    test "Extremely large VORBISCOMMENT" {
        try decodeFull("subset/51 - Extremely large VORBISCOMMENT.flac", .{});
    }

    test "Extremely large APPLICATION" {
        try decodeFull("subset/52 - Extremely large APPLICATION.flac", .{});
    }

    test "CUESHEET with very many indexes" {
        try decodeFull("subset/53 - CUESHEET with very many indexes.flac", .{});
    }

    test "1000x repeating VORBISCOMMENT" {
        try decodeFull("subset/54 - 1000x repeating VORBISCOMMENT.flac", .{});
    }

    test "file 48-53 combined" {
        try decodeFull("subset/55 - file 48-53 combined.flac", .{});
    }

    test "JPG PICTURE" {
        try decodeFull("subset/56 - JPG PICTURE.flac", .{});
    }

    test "PNG PICTURE" {
        try decodeFull("subset/57 - PNG PICTURE.flac", .{});
    }

    test "GIF PICTURE" {
        try decodeFull("subset/58 - GIF PICTURE.flac", .{});
    }

    test "AVIF PICTURE" {
        try decodeFull("subset/59 - AVIF PICTURE.flac", .{});
    }

    test "mono audio" {
        try decodeFull("subset/60 - mono audio.flac", .{});
    }

    test "predictor overflow check, 16-bit" {
        try decodeFull("subset/61 - predictor overflow check, 16-bit.flac", .{});
    }

    test "predictor overflow check, 20-bit" {
        try decodeFull("subset/62 - predictor overflow check, 20-bit.flac", .{});
    }

    test "predictor overflow check, 24-bit" {
        try decodeFull("subset/63 - predictor overflow check, 24-bit.flac", .{});
    }

    test "rice partitions with escape code zero" {
        try decodeFull("subset/64 - rice partitions with escape code zero.flac", .{});
    }
};

/// Tests with malformed, corrupted, or malicious data.
/// The decoder must handle them gracefully with errors and not panic.
///
/// Consult the README in the "faulty" directory for details.
pub const faulty = struct {
    test "wrong max blocksize" {
        try expectError(error.InvalidBlockSize, decodeFull("faulty/01 - wrong max blocksize.flac", .{}));
    }

    test "wrong maximum framesize" {
        try expectError(error.InvalidFrameSize, decodeFull("faulty/02 - wrong maximum framesize.flac", .{}));
    }

    test "wrong bit depth" {
        try expectError(error.InvalidBitDepth, decodeFull("faulty/03 - wrong bit depth.flac", .{}));
    }

    test "wrong number of channels" {
        try expectError(error.InvalidChannelCount, decodeFull("faulty/04 - wrong number of channels.flac", .{}));
    }

    test "wrong total number of samples" {
        try expectError(error.EndOfStream, decodeFull("faulty/05 - wrong total number of samples.flac", .{}));
    }

    test "missing streaminfo metadata block" {
        try expectError(error.MissingStreamInfo, decodeFull("faulty/06 - missing streaminfo metadata block.flac", .{}));
    }

    test "other metadata blocks preceding streaminfo metadata block" {
        try expectError(error.MissingStreamInfo, decodeFull("faulty/07 - other metadata blocks preceding streaminfo metadata block.flac", .{}));
    }

    test "blocksize 65536" {
        try expectError(error.InvalidBlockSize, decodeFull("faulty/08 - blocksize 65536.flac", .{}));
    }

    test "blocksize 1" {
        try expectError(error.InvalidBlockSize, decodeFull("faulty/09 - blocksize 1.flac", .{}));
    }

    test "invalid vorbis comment metadata block" {
        try expectError(error.IncorrectDataLength, decodeFull("faulty/10 - invalid vorbis comment metadata block.flac", .{}));
    }

    test "incorrect metadata block length" {
        try expectError(error.IncorrectDataLength, decodeFull("faulty/11 - incorrect metadata block length.flac", .{}));
    }
};

pub const uncommon = struct {
    test "changing samplerate" {
        try decodeFull("uncommon/01 - changing samplerate.flac", .{ .strict = false });
    }

    test "increasing number of channels" {
        try decodeFull("uncommon/02 - increasing number of channels.flac", .{ .strict = false });
    }

    test "decreasing number of channels" {
        try decodeFull("uncommon/03 - decreasing number of channels.flac", .{ .strict = false });
    }

    test "changing bitdepth" {
        try decodeFull("uncommon/04 - changing bitdepth.flac", .{ .strict = false });
    }

    test "32bps audio" {
        try decodeFull("uncommon/05 - 32bps audio.flac", .{ .strict = false });
    }

    test "samplerate 768kHz" {
        try decodeFull("uncommon/06 - samplerate 768kHz.flac", .{ .strict = false });
    }

    test "15 bit per sample" {
        try decodeFull("uncommon/07 - 15 bit per sample.flac", .{ .strict = false });
    }

    test "blocksize 65535" {
        try decodeFull("uncommon/08 - blocksize 65535.flac", .{ .strict = false });
    }

    test "Rice partition order 15" {
        try decodeFull("uncommon/09 - Rice partition order 15.flac", .{ .strict = false });
    }

    test "file starting at frame header" {
        try decodeFull("uncommon/10 - file starting at frame header.flac", .{ .strict = false });
    }

    test "file starting with unparsable data" {
        try decodeFull("uncommon/11 - file starting with unparsable data.flac", .{ .strict = false });
    }
};

/// Tests for specific issues/bugs.
///
/// Consult the issue tracker on Codeberg.
pub const issues = struct {
    test "issue #1" {
        // https://codeberg.org/audiophile/flac/issues/1
        // Summary: error.OutOfSync when skipping metadata

        try decodeFull("issues/001.flac", .{
            .strict = true,
            .skip_metadata = false,
        });

        try decodeFull("issues/001.flac", .{
            .strict = true,
            .skip_metadata = true,
        });
    }
};
