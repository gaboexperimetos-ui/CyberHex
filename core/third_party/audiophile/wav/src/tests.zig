const std = @import("std");
const testing = std.testing;
const File = std.Io.File;
const Endian = std.builtin.Endian;
const Signedness = std.builtin.Signedness;
const Decoder = @import("Decoder.zig");

fn testAiff(path: []const u8, endian: Endian, signedness: Signedness) !void {
    const io = testing.io;
    const allocator = testing.allocator;
    var buffer: [16384]u8 = undefined;

    const cwd = std.Io.Dir.cwd();

    const file = try cwd.openFile(io, path, .{});
    defer file.close(io);
    var reader = file.reader(io, &buffer);

    const dec = try Decoder.init(allocator, &reader.interface, .{
        .seek_impl = .file,
        .skip_metadata = false,
    });
    defer dec.deinit(allocator);

    if (dec.format.extra) |extra| {
        try testing.expectEqual(.compression, std.meta.activeTag(extra));
        try testing.expectEqual(endian, dec.format.endian);
        try testing.expectEqual(signedness, dec.format.signedness);
    } else {
        try testing.expectEqual(null, dec.format.extra);
        try testing.expectEqual(.pcm_linear, dec.format.encoding);
    }
}

pub const aiff = struct {
    test "aiff-channels-10" {
        try testAiff("aiff/tests/aiff/aiff-channels-10.aiff", .big, .signed);
    }

    test "aiff-channels-1" {
        try testAiff("aiff/tests/aiff/aiff-channels-1.aiff", .big, .signed);
    }

    test "aiff-channels-2" {
        try testAiff("aiff/tests/aiff/aiff-channels-2.aiff", .big, .signed);
    }

    test "aiff-channels-2-bei16" {
        try testAiff("aiff/tests/aiff/aiff-channels-2-bei16.aiff", .big, .signed);
    }

    test "aiff-channels-4" {
        try testAiff("aiff/tests/aiff/aiff-channels-4.aiff", .big, .signed);
    }

    test "aiff-chunk-aesd" {
        try testAiff("aiff/tests/aiff/aiff-chunk-aesd.aiff", .big, .signed);
    }

    test "aiff-chunk-anno" {
        try testAiff("aiff/tests/aiff/aiff-chunk-anno.aiff", .big, .signed);
    }

    test "aiff-chunk-anno-two" {
        try testAiff("aiff/tests/aiff/aiff-chunk-anno-two.aiff", .big, .signed);
    }

    test "aiff-chunk-appl" {
        try testAiff("aiff/tests/aiff/aiff-chunk-appl.aiff", .big, .signed);
    }

    test "aiff-chunk-appl-two" {
        try testAiff("aiff/tests/aiff/aiff-chunk-appl-two.aiff", .big, .signed);
    }

    test "aiff-chunk-auth" {
        try testAiff("aiff/tests/aiff/aiff-chunk-auth.aiff", .big, .signed);
    }

    test "aiff-chunk-chan" {
        try testAiff("aiff/tests/aiff/aiff-chunk-chan.aiff", .big, .signed);
    }

    test "aiff-chunk-comments-one" {
        try testAiff("aiff/tests/aiff/aiff-chunk-comments-one.aiff", .big, .signed);
    }

    test "aiff-chunk-comments-ref-marker" {
        try testAiff("aiff/tests/aiff/aiff-chunk-comments-ref-marker.aiff", .big, .signed);
    }

    test "aiff-chunk-comments-two" {
        try testAiff("aiff/tests/aiff/aiff-chunk-comments-two.aiff", .big, .signed);
    }

    test "aiff-chunk-comments-zero" {
        try testAiff("aiff/tests/aiff/aiff-chunk-comments-zero.aiff", .big, .signed);
    }

    test "aiff-chunk-copy" {
        try testAiff("aiff/tests/aiff/aiff-chunk-copy.aiff", .big, .signed);
    }

    test "aiff-chunk-fllr" {
        try testAiff("aiff/tests/aiff/aiff-chunk-fllr.aiff", .big, .signed);
    }

    test "aiff-chunk-hash" {
        try testAiff("aiff/tests/aiff/aiff-chunk-hash.aiff", .big, .signed);
    }

    test "aiff-chunk-inst" {
        try testAiff("aiff/tests/aiff/aiff-chunk-inst.aiff", .big, .signed);
    }

    test "aiff-chunk-markers" {
        try testAiff("aiff/tests/aiff/aiff-chunk-markers.aiff", .big, .signed);
    }

    test "aiff-chunk-markers-zero" {
        try testAiff("aiff/tests/aiff/aiff-chunk-markers-zero.aiff", .big, .signed);
    }

    test "aiff-chunk-midi" {
        try testAiff("aiff/tests/aiff/aiff-chunk-midi.aiff", .big, .signed);
    }

    test "aiff-chunk-midi-two" {
        try testAiff("aiff/tests/aiff/aiff-chunk-midi-two.aiff", .big, .signed);
    }

    test "aiff-chunk-name" {
        try testAiff("aiff/tests/aiff/aiff-chunk-name.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-before-comm" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-before-comm.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-blocksize" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-blocksize.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-missing" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-missing.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-offset" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-offset.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-offset-blocksize" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-offset-blocksize.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-samples-one" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-samples-one.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-samples-zero" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-samples-zero.aiff", .big, .signed);
    }

    test "aiff-chunk-ssnd-vs-sampleframes" {
        try testAiff("aiff/tests/aiff/aiff-chunk-ssnd-vs-sampleframes.aiff", .big, .signed);
    }

    test "aiff-samplerate-0" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-0.01.aiff", .big, .signed);
    }

    test "aiff-samplerate-11025" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-11025.aiff", .big, .signed);
    }

    test "aiff-samplerate-1" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-1.aiff", .big, .signed);
    }

    test "aiff-samplerate-22050" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-22050.aiff", .big, .signed);
    }

    test "aiff-samplerate-2900000" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-2900000.aiff", .big, .signed);
    }

    test "aiff-samplerate-384000" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-384000.aiff", .big, .signed);
    }

    test "aiff-samplerate-44100" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-44100.aiff", .big, .signed);
    }

    test "aiff-samplerate-5298" {
        try testAiff("aiff/tests/aiff/aiff-samplerate-5298.25.aiff", .big, .signed);
    }

    test "aiff-samplesize-12" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-12.aiff", .big, .signed);
    }

    test "aiff-samplesize-16" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-16.aiff", .big, .signed);
    }

    test "aiff-samplesize-1" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-1.aiff", .big, .signed);
    }

    test "aiff-samplesize-20" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-20.aiff", .big, .signed);
    }

    test "aiff-samplesize-24" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-24.aiff", .big, .signed);
    }

    test "aiff-samplesize-29" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-29.aiff", .big, .signed);
    }

    test "aiff-samplesize-32" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-32.aiff", .big, .signed);
    }

    test "aiff-samplesize-4" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-4.aiff", .big, .signed);
    }

    test "aiff-samplesize-8" {
        try testAiff("aiff/tests/aiff/aiff-samplesize-8.aiff", .big, .signed);
    }
};

pub const aifc = struct {
    test "aifc-channels-2-fl32" {
        // Linear PCM, 32 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-channels-2-fl32.aifc", .big, .signed);
    }

    test "aifc-channels-4" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-channels-4.aifc", .big, .signed);
    }

    test "aifc-chunk-fllr" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-chunk-fllr.aifc", .big, .signed);
    }

    test "aifc-chunk-ssnd-before-comm-fver" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-chunk-ssnd-before-comm-fver.aifc", .big, .signed);
    }

    test "aifc-chunk-unknown" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-chunk-unknown.aifc", .big, .signed);
    }

    test "aifc-chunk-unknown-size-zero" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-chunk-unknown-size-zero.aifc", .big, .signed);
    }

    test "aifc-samplerate-8912" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-samplerate-8912.75.aifc", .big, .signed);
    }

    test "aifc-type-23ni" {
        // Linear PCM, 32 bit little-endian signed integer
        try testAiff("aiff/tests/aifc/aifc-type-23ni.aifc", .little, .signed);
    }

    test "aifc-type-fl32" {
        // Linear PCM, 32 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl32.aifc", .big, .signed);
    }

    test "aifc-type-fl32-nan-inf" {
        // Linear PCM, 32 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl32-nan-inf.aifc", .big, .signed);
    }

    test "aifc-type-fl32-uppercase" {
        // Linear PCM, 32 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl32-uppercase.aifc", .big, .signed);
    }

    test "aifc-type-fl32-wide-range" {
        // Linear PCM, 32 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl32-wide-range.aifc", .big, .signed);
    }

    test "aifc-type-fl64" {
        // Linear PCM, 64 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl64.aifc", .big, .signed);
    }

    test "aifc-type-fl64-nan-inf" {
        // Linear PCM, 64 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl64-nan-inf.aifc", .big, .signed);
    }

    test "aifc-type-fl64-uppercase" {
        // Linear PCM, 64 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl64-uppercase.aifc", .big, .signed);
    }

    test "aifc-type-fl64-wide-range" {
        // Linear PCM, 64 bit big-endian floating point
        try testAiff("aiff/tests/aifc/aifc-type-fl64-wide-range.aifc", .big, .signed);
    }

    test "aifc-type-in24" {
        // Linear PCM, 24 bit big-endian signed integer
        try testAiff("aiff/tests/aifc/aifc-type-in24.aifc", .big, .signed);
    }

    test "aifc-type-in32" {
        // Linear PCM, 32 bit big-endian signed integer
        try testAiff("aiff/tests/aifc/aifc-type-in32.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-12" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-12.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-16" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-16.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-23" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-23.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-24" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-24.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-31" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-31.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-32" {
        // not compressed
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-32.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-5" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-5.aifc", .big, .signed);
    }

    test "aifc-type-none-samplesize-8" {
        // Linear PCM, 8 bit signed integer
        try testAiff("aiff/tests/aifc/aifc-type-none-samplesize-8.aifc", .big, .signed);
    }

    test "aifc-type-raw-u8" {
        // Linear PCM, 8 bit unsigned integer
        try testAiff("aiff/tests/aifc/aifc-type-raw-u8.aifc", .big, .unsigned);
    }

    test "aifc-type-sowt" {
        // Linear PCM, 16 bit little-endian signed integer
        try testAiff("aiff/tests/aifc/aifc-type-sowt.aifc", .little, .signed);
    }

    test "aifc-type-twos" {
        // Linear PCM, 16 bit big-endian signed integer
        try testAiff("aiff/tests/aifc/aifc-type-twos.aifc", .big, .signed);
    }
};

pub const wave = struct {
    fn testWave(path: []const u8) !void {
        const io = testing.io;
        const allocator = testing.allocator;
        var buffer: [16384]u8 = undefined;

        const cwd = std.Io.Dir.cwd();

        const file = try cwd.openFile(io, path, .{});
        defer file.close(io);
        var reader = file.reader(io, &buffer);

        const dec = try Decoder.init(allocator, &reader.interface, .{});
        defer dec.deinit(allocator);
    }

    test "16bit-16kHz-2markers-mono" {
        try testWave("wave/test/files/16bit-16kHz-2markers-mono.wav");
    }

    test "16bit-16kHz-markers-mono" {
        try testWave("wave/test/files/16bit-16kHz-markers-mono.wav");
    }

    test "16bit-44100Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/16bit-44100Hz-mono-chirp-1-22050-linear.wav");
    }

    test "16bit-44100Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/16bit-44100Hz-mono-chirp-1-22050-log.wav");
    }

    test "16bit-8kHz-1c-reaper-region" {
        try testWave("wave/test/files/16bit-8kHz-1c-reaper-region.wav");
    }

    test "16bit-8kHz-1c-reaper-utf8cue-issue13" {
        try testWave("wave/test/files/16bit-8kHz-1c-reaper-utf8cue-issue13.wav");
    }

    test "16bit-8kHz-1c-reaper-utf8cue" {
        try testWave("wave/test/files/16bit-8kHz-1c-reaper-utf8cue.wav");
    }

    test "16bit-8khz-bext-mono" {
        try testWave("wave/test/files/16bit-8khz-bext-mono.wav");
    }

    test "16-bit-8kHz-noBext-mono" {
        try testWave("wave/test/files/16-bit-8kHz-noBext-mono.wav");
    }

    test "16bit-8kHz-stereo" {
        try testWave("wave/test/files/16bit-8kHz-stereo.wav");
    }

    test "16bit-9khz-1c-1region-reaper" {
        try testWave("wave/test/files/16bit-9khz-1c-1region-reaper.wav");
    }

    test "24bit-16kHz-bext-mono" {
        try testWave("wave/test/files/24bit-16kHz-bext-mono.wav");
    }

    test "27bit-8kHz-noBext-mono" {
        try testWave("wave/test/files/27bit-8kHz-noBext-mono.wav");
    }

    test "32bit-48kHz-noBext-mono" {
        try testWave("wave/test/files/32bit-48kHz-noBext-mono.wav");
    }

    test "32bitIEEE-16kHz-bext-mono" {
        try testWave("wave/test/files/32bitIEEE-16kHz-bext-mono.wav");
    }

    test "32fp-44100Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/32fp-44100Hz-mono-chirp-1-22050-linear.wav");
    }

    test "32fp-44100Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/32fp-44100Hz-mono-chirp-1-22050-log.wav");
    }

    test "32IEEE-meta" {
        try testWave("wave/test/files/32IEEE-meta.wav");
    }

    test "4bit-imaadpcm-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/4bit-imaadpcm-8kHz-noBext-mono-encoded.wav");
    }

    test "4-bit-imaadpcm-8kHz-noBext-mono-reaper" {
        try testWave("wave/test/files/4-bit-imaadpcm-8kHz-noBext-mono-reaper.wav");
    }

    test "4bit-imaadpcm-8kHz-noBext-mono" {
        try testWave("wave/test/files/4bit-imaadpcm-8kHz-noBext-mono.wav");
    }

    test "64bit-48kHz-noBext-mono-overflow" {
        try testWave("wave/test/files/64bit-48kHz-noBext-mono-overflow.wav");
    }

    test "64bit-48kHz-noBext-mono" {
        try testWave("wave/test/files/64bit-48kHz-noBext-mono.wav");
    }

    test "8bit-16kHz-bext-mono" {
        try testWave("wave/test/files/8bit-16kHz-bext-mono.wav");
    }

    test "8bit-alaw-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/8bit-alaw-8kHz-noBext-mono-encoded.wav");
    }

    test "8bit-mulaw-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/8bit-mulaw-8kHz-noBext-mono-encoded.wav");
    }

    test "Audacity-16bit-17-MARKERS" {
        try testWave("wave/test/files/Audacity-16bit-17-MARKERS.wav");
    }

    test "Audacity-16bit-lots-of-markers" {
        try testWave("wave/test/files/Audacity-16bit-lots-of-markers.wav");
    }

    test "Audacity-16bit" {
        try testWave("wave/test/files/Audacity-16bit.wav");
    }

    test "ima22m" {
        try testWave("wave/test/files/ima22m.wav");
    }

    test "M1F1-int12WE-AFsp-2-MARKERS-LIST" {
        try testWave("wave/test/files/M1F1-int12WE-AFsp-2-MARKERS-LIST.wav");
    }

    test "M1F1-int12WE-AFsp-NEW-TAGS" {
        try testWave("wave/test/files/M1F1-int12WE-AFsp-NEW-TAGS.wav");
    }

    test "M1F1-int12WE-AFsp" {
        try testWave("wave/test/files/M1F1-int12WE-AFsp.wav");
    }

    test "out/10-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/10-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/11-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/11-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/12-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/12-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/13-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/13-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/14-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/14-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/15-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/15-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/16bit-16kHz-2markers-mono-LIST" {
        try testWave("wave/test/files/out/16bit-16kHz-2markers-mono-LIST.wav");
    }

    test "out/16bit-16kHz-2markers-mono" {
        try testWave("wave/test/files/out/16bit-16kHz-2markers-mono.wav");
    }

    test "out/16bit-16kHz-markers-mono" {
        try testWave("wave/test/files/out/16bit-16kHz-markers-mono.wav");
    }

    test "out/16-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/16-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/16-bit-48kHz-mono-RIFX-fromScratch" {
        try testWave("wave/test/files/out/16-bit-48kHz-mono-RIFX-fromScratch.wav");
    }

    test "out/16bit-8kHz-1c-reaper-region-out" {
        try testWave("wave/test/files/out/16bit-8kHz-1c-reaper-region-out.wav");
    }

    test "out/16-bit-8kHz-mono-fromScratch-WITH-TAGS" {
        try testWave("wave/test/files/out/16-bit-8kHz-mono-fromScratch-WITH-TAGS.wav");
    }

    test "out/16-bit-8kHz-noBext-mono-add-bext-loudnessValue" {
        try testWave("wave/test/files/out/16-bit-8kHz-noBext-mono-add-bext-loudnessValue.wav");
    }

    test "out/16-bit-8kHz-noBext-mono-add-bext-timeReference" {
        try testWave("wave/test/files/out/16-bit-8kHz-noBext-mono-add-bext-timeReference.wav");
    }

    test "out/16-bit-8kHz-noBext-mono-add-bext" {
        try testWave("wave/test/files/out/16-bit-8kHz-noBext-mono-add-bext.wav");
    }

    test "out/16bit-8kHz-noBext-mono-decoded-alaw" {
        try testWave("wave/test/files/out/16bit-8kHz-noBext-mono-decoded-alaw.wav");
    }

    test "out/16bit-8kHz-noBext-mono-decoded-mulaw" {
        try testWave("wave/test/files/out/16bit-8kHz-noBext-mono-decoded-mulaw.wav");
    }

    test "out/16bit-8kHz-noBext-mono-decoded-reaper" {
        try testWave("wave/test/files/out/16bit-8kHz-noBext-mono-decoded-reaper.wav");
    }

    test "out/16bit-8kHz-noBext-mono-decoded-source2" {
        try testWave("wave/test/files/out/16bit-8kHz-noBext-mono-decoded-source2.wav");
    }

    test "out/16bit-8kHz-noBext-mono-decoded" {
        try testWave("wave/test/files/out/16bit-8kHz-noBext-mono-decoded.wav");
    }

    test "out/16-bit-8kHz-noBext-mono" {
        try testWave("wave/test/files/out/16-bit-8kHz-noBext-mono.wav");
    }

    test "out/17-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/17-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/20-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/20-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/24bit-16kHz-bext-mono" {
        try testWave("wave/test/files/out/24bit-16kHz-bext-mono.wav");
    }

    test "out/24-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/24-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/24bit-8kHz-noBext-mono-decoded-alaw" {
        try testWave("wave/test/files/out/24bit-8kHz-noBext-mono-decoded-alaw.wav");
    }

    test "out/24bit-8kHz-noBext-mono-decoded-mulaw" {
        try testWave("wave/test/files/out/24bit-8kHz-noBext-mono-decoded-mulaw.wav");
    }

    test "out/24bit-8kHz-noBext-mono-decoded-source2" {
        try testWave("wave/test/files/out/24bit-8kHz-noBext-mono-decoded-source2.wav");
    }

    test "out/25-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/25-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/32bit-48kHz-noBext-mono" {
        try testWave("wave/test/files/out/32bit-48kHz-noBext-mono.wav");
    }

    test "out/32bit-8kHz-markers-1c-encoded-clear-headers" {
        try testWave("wave/test/files/out/32bit-8kHz-markers-1c-encoded-clear-headers.wav");
    }

    test "out/32bit-from-16bit-smpl-clear-headers" {
        try testWave("wave/test/files/out/32bit-from-16bit-smpl-clear-headers.wav");
    }

    test "out/32bit-from-24bit-bext-clear-headers" {
        try testWave("wave/test/files/out/32bit-from-24bit-bext-clear-headers.wav");
    }

    test "out/32bit-from-M1F1-int12WE-clear-headers" {
        try testWave("wave/test/files/out/32bit-from-M1F1-int12WE-clear-headers.wav");
    }

    test "out/32bitIEEE-16kHz-bext-mono" {
        try testWave("wave/test/files/out/32bitIEEE-16kHz-bext-mono.wav");
    }

    test "out/32-bitIEEE-441kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/32-bitIEEE-441kHz-mono-fromScratch.wav");
    }

    test "out/32-bitPCM-441kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/32-bitPCM-441kHz-mono-fromScratch.wav");
    }

    test "out/32IEEE-meta" {
        try testWave("wave/test/files/out/32IEEE-meta.wav");
    }

    test "out/48-bitPCM-441kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/48-bitPCM-441kHz-mono-fromScratch.wav");
    }

    test "out/4bit-8000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/4bit-8000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/4bit-8kHz-mono-imaadpcm-encoded-from-alaw" {
        try testWave("wave/test/files/out/4bit-8kHz-mono-imaadpcm-encoded-from-alaw.wav");
    }

    test "out/4bitADPCM-8kHz-1c-1region-reaper-encoded-clear-headers" {
        try testWave("wave/test/files/out/4bitADPCM-8kHz-1c-1region-reaper-encoded-clear-headers.wav");
    }

    test "out/4bitADPCM-8kHz-markers-1c-encoded-clear-headers" {
        try testWave("wave/test/files/out/4bitADPCM-8kHz-markers-1c-encoded-clear-headers.wav");
    }

    test "out/4bit-imaadpcm-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/out/4bit-imaadpcm-8kHz-noBext-mono-encoded.wav");
    }

    test "out/4-bit-imaadpcm-8kHz-noBext-mono-reaper" {
        try testWave("wave/test/files/out/4-bit-imaadpcm-8kHz-noBext-mono-reaper.wav");
    }

    test "out/4bit-imaadpcm-8kHz-noBext-mono" {
        try testWave("wave/test/files/out/4bit-imaadpcm-8kHz-noBext-mono.wav");
    }

    test "out/4-channel-16-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/4-channel-16-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/64-bit-441kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/64-bit-441kHz-mono-fromScratch.wav");
    }

    test "out/64bit-48kHz-noBext-mono-overflow-edge" {
        try testWave("wave/test/files/out/64bit-48kHz-noBext-mono-overflow-edge.wav");
    }

    test "out/64bit-48kHz-noBext-mono" {
        try testWave("wave/test/files/out/64bit-48kHz-noBext-mono.wav");
    }

    test "out/6-channel-16-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/6-channel-16-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/8bit-16kHz-bext-mono" {
        try testWave("wave/test/files/out/8bit-16kHz-bext-mono.wav");
    }

    test "out/8-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/8-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/8bit-8kHz-mono-alaw-encoded-from-ADPCM" {
        try testWave("wave/test/files/out/8bit-8kHz-mono-alaw-encoded-from-ADPCM.wav");
    }

    test "out/8bit-8kHz-mono-alaw-encoded-from-mulaw" {
        try testWave("wave/test/files/out/8bit-8kHz-mono-alaw-encoded-from-mulaw.wav");
    }

    test "out/8bit-8kHz-mono-mulaw-encoded-from-alaw" {
        try testWave("wave/test/files/out/8bit-8kHz-mono-mulaw-encoded-from-alaw.wav");
    }

    test "out/8bit-alaw-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/out/8bit-alaw-8kHz-noBext-mono-encoded.wav");
    }

    test "out/8bit-alaw-8kHz-stereo-encoded" {
        try testWave("wave/test/files/out/8bit-alaw-8kHz-stereo-encoded.wav");
    }

    test "out/8bit-mulaw-16kHz-mono-encoded-fom-24-bit" {
        try testWave("wave/test/files/out/8bit-mulaw-16kHz-mono-encoded-fom-24-bit.wav");
    }

    test "out/8bit-mulaw-8kHz-noBext-mono-encoded" {
        try testWave("wave/test/files/out/8bit-mulaw-8kHz-noBext-mono-encoded.wav");
    }

    test "out/8bit-mulaw-8kHz-stereo-encoded" {
        try testWave("wave/test/files/out/8bit-mulaw-8kHz-stereo-encoded.wav");
    }

    test "out/8-channel-16-bit-48kHz-mono-fromScratch" {
        try testWave("wave/test/files/out/8-channel-16-bit-48kHz-mono-fromScratch.wav");
    }

    test "out/ADPCM-from-16bit-8khz-bext-mono-clear-headers" {
        try testWave("wave/test/files/out/ADPCM-from-16bit-8khz-bext-mono-clear-headers.wav");
    }

    test "out/A-Law-8kHz-1c-1region-reaper-encoded-clear-headers" {
        try testWave("wave/test/files/out/A-Law-8kHz-1c-1region-reaper-encoded-clear-headers.wav");
    }

    test "out/A-Law-8kHz-markers-1c-encoded-clear-headers" {
        try testWave("wave/test/files/out/A-Law-8kHz-markers-1c-encoded-clear-headers.wav");
    }

    test "out/A-Law-from-16bit-8khz-bext-mono-clear-headers" {
        try testWave("wave/test/files/out/A-Law-from-16bit-8khz-bext-mono-clear-headers.wav");
    }

    test "out/Audacity-16bit-17-MARKERS-out" {
        try testWave("wave/test/files/out/Audacity-16bit-17-MARKERS-out.wav");
    }

    test "out/Audacity-16bit-lots-of-markers-out" {
        try testWave("wave/test/files/out/Audacity-16bit-lots-of-markers-out.wav");
    }

    test "out/Audacity-16bit" {
        try testWave("wave/test/files/out/Audacity-16bit.wav");
    }

    test "out/fromScratch-CUE10" {
        try testWave("wave/test/files/out/fromScratch-CUE10.wav");
    }

    test "out/fromScratch-CUE11" {
        try testWave("wave/test/files/out/fromScratch-CUE11.wav");
    }

    test "out/fromScratch-CUE12" {
        try testWave("wave/test/files/out/fromScratch-CUE12.wav");
    }

    test "out/fromScratch-CUE13" {
        try testWave("wave/test/files/out/fromScratch-CUE13.wav");
    }

    test "out/fromScratch-CUE2" {
        try testWave("wave/test/files/out/fromScratch-CUE2.wav");
    }

    test "out/fromScratch-CUE3" {
        try testWave("wave/test/files/out/fromScratch-CUE3.wav");
    }

    test "out/fromScratch-CUE4" {
        try testWave("wave/test/files/out/fromScratch-CUE4.wav");
    }

    test "out/fromScratch-CUE5" {
        try testWave("wave/test/files/out/fromScratch-CUE5.wav");
    }

    test "out/fromScratch-CUE6" {
        try testWave("wave/test/files/out/fromScratch-CUE6.wav");
    }

    test "out/fromScratch-CUE7" {
        try testWave("wave/test/files/out/fromScratch-CUE7.wav");
    }

    test "out/fromScratch-CUE8" {
        try testWave("wave/test/files/out/fromScratch-CUE8.wav");
    }

    test "out/fromScratch-CUE9" {
        try testWave("wave/test/files/out/fromScratch-CUE9.wav");
    }

    test "out/fromScratch-CUE" {
        try testWave("wave/test/files/out/fromScratch-CUE.wav");
    }

    test "out/fromScratch-REGION1" {
        try testWave("wave/test/files/out/fromScratch-REGION1.wav");
    }

    test "out/ima22m-JUST-READ" {
        try testWave("wave/test/files/out/ima22m-JUST-READ.wav");
    }

    test "out/ima22m" {
        try testWave("wave/test/files/out/ima22m.wav");
    }

    test "out/M1F1-int12WE-AFsp-2-MARKERS-LIST" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-2-MARKERS-LIST.wav");
    }

    test "out/M1F1-int12WE-AFsp-LIST-NEW-TAGS" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-LIST-NEW-TAGS.wav");
    }

    test "out/M1F1-int12WE-AFsp-LIST" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-LIST.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-12bit" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-12bit.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-14TAGS" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-14TAGS.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-set-get-tag-1" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-set-get-tag-1.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-set-get-tag-2" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-set-get-tag-2.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-set-get-tag-3" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-set-get-tag-3.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-set-get-tag-UTF8-invalid" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-set-get-tag-UTF8-invalid.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-set-get-tag-UTF8" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-set-get-tag-UTF8.wav");
    }

    test "out/M1F1-int12WE-AFsp-out" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out.wav");
    }

    test "out/M1F1-int12WE-AFsp-out-wav3" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-out-wav3.wav");
    }

    test "out/M1F1-int12WE-AFsp-recreated" {
        try testWave("wave/test/files/out/M1F1-int12WE-AFsp-recreated.wav");
    }

    test "out/mu-Law-8kHz-1c-1region-reaper-encoded-clear-headers" {
        try testWave("wave/test/files/out/mu-Law-8kHz-1c-1region-reaper-encoded-clear-headers.wav");
    }

    test "out/mu-Law-8kHz-markers-1c-encoded-clear-headers" {
        try testWave("wave/test/files/out/mu-Law-8kHz-markers-1c-encoded-clear-headers.wav");
    }

    test "out/mu-Law-from-16bit-8khz-bext-mono-clear-headers" {
        try testWave("wave/test/files/out/mu-Law-from-16bit-8khz-bext-mono-clear-headers.wav");
    }

    test "out/RF64-16-bit-8kHz-stereo-reaper" {
        try testWave("wave/test/files/out/RF64-16-bit-8kHz-stereo-reaper.wav");
    }

    test "out/RIFF-16bit-8kHz-stereo-from-RF64" {
        try testWave("wave/test/files/out/RIFF-16bit-8kHz-stereo-from-RF64.wav");
    }

    test "out/RIFF-to-RIFX-16bit-mono" {
        try testWave("wave/test/files/out/RIFF-to-RIFX-16bit-mono.wav");
    }

    test "out/RIFF-to-RIFX-4bit-imaadpcm-8kHz-noBext-mono" {
        try testWave("wave/test/files/out/RIFF-to-RIFX-4bit-imaadpcm-8kHz-noBext-mono.wav");
    }

    test "out/RIFX-16bit-8kHz-stereo-fromRF64" {
        try testWave("wave/test/files/out/RIFX-16bit-8kHz-stereo-fromRF64.wav");
    }

    test "out/RIFX-16bit-mono" {
        try testWave("wave/test/files/out/RIFX-16bit-mono.wav");
    }

    test "out/RIFX-to-RIFF-16bit-mono" {
        try testWave("wave/test/files/out/RIFX-to-RIFF-16bit-mono.wav");
    }

    test "out/smpl_cue-out" {
        try testWave("wave/test/files/out/smpl_cue-out.wav");
    }

    test "out/to-bit-depth/16-bit-fromScratch-CUE" {
        try testWave("wave/test/files/out/to-bit-depth/16-bit-fromScratch-CUE.wav");
    }

    test "out/to-bit-depth/16-to-10" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-10.wav");
    }

    test "out/to-bit-depth/16-to-11" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-11.wav");
    }

    test "out/to-bit-depth/16-to-12" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-12.wav");
    }

    test "out/to-bit-depth/16-to-13" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-13.wav");
    }

    test "out/to-bit-depth/16-to-14" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-14.wav");
    }

    test "out/to-bit-depth/16-to-15" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-15.wav");
    }

    test "out/to-bit-depth/16-to-24-stereo" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-24-stereo.wav");
    }

    test "out/to-bit-depth/16-to-24" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-24.wav");
    }

    test "out/to-bit-depth/16-to-27" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-27.wav");
    }

    test "out/to-bit-depth/16-to-32IEEE" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-32IEEE.wav");
    }

    test "out/to-bit-depth/16-to-32" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-32.wav");
    }

    test "out/to-bit-depth/16-to-48" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-48.wav");
    }

    test "out/to-bit-depth/16-to-64" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-64.wav");
    }

    test "out/to-bit-depth/16-to-8" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-8.wav");
    }

    test "out/to-bit-depth/16-to-9" {
        try testWave("wave/test/files/out/to-bit-depth/16-to-9.wav");
    }

    test "out/to-bit-depth/24-to-15" {
        try testWave("wave/test/files/out/to-bit-depth/24-to-15.wav");
    }

    test "out/to-bit-depth/24-to-16" {
        try testWave("wave/test/files/out/to-bit-depth/24-to-16.wav");
    }

    test "out/to-bit-depth/24-to-17" {
        try testWave("wave/test/files/out/to-bit-depth/24-to-17.wav");
    }

    test "out/to-bit-depth/27-to-11" {
        try testWave("wave/test/files/out/to-bit-depth/27-to-11.wav");
    }

    test "out/to-bit-depth/32IEEE-to-16" {
        try testWave("wave/test/files/out/to-bit-depth/32IEEE-to-16.wav");
    }

    test "out/to-bit-depth/32IEEE-to-64-changeResolutionFALSE" {
        try testWave("wave/test/files/out/to-bit-depth/32IEEE-to-64-changeResolutionFALSE.wav");
    }

    test "out/to-bit-depth/32IEEE-to-64" {
        try testWave("wave/test/files/out/to-bit-depth/32IEEE-to-64.wav");
    }

    test "out/to-bit-depth/32IEEE-to-8" {
        try testWave("wave/test/files/out/to-bit-depth/32IEEE-to-8.wav");
    }

    test "out/to-bit-depth/32-to-16" {
        try testWave("wave/test/files/out/to-bit-depth/32-to-16.wav");
    }

    test "out/to-bit-depth/64-to-16" {
        try testWave("wave/test/files/out/to-bit-depth/64-to-16.wav");
    }

    test "out/to-bit-depth/64-to-32IEEE" {
        try testWave("wave/test/files/out/to-bit-depth/64-to-32IEEE.wav");
    }

    test "out/to-bit-depth/64-to-8-overflow" {
        try testWave("wave/test/files/out/to-bit-depth/64-to-8-overflow.wav");
    }

    test "out/to-bit-depth/64-to-8" {
        try testWave("wave/test/files/out/to-bit-depth/64-to-8.wav");
    }

    test "out/to-bit-depth/8-to-16" {
        try testWave("wave/test/files/out/to-bit-depth/8-to-16.wav");
    }

    test "out/to-bit-depth/8-to-32IEEE" {
        try testWave("wave/test/files/out/to-bit-depth/8-to-32IEEE.wav");
    }

    test "out/to-bit-depth/8-to-64" {
        try testWave("wave/test/files/out/to-bit-depth/8-to-64.wav");
    }

    test "out/to-sample-rate/cubic-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-16-bit-16001kHz-noBext-mono" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-16-bit-16001kHz-noBext-mono.wav");
    }

    test "out/to-sample-rate/cubic-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-IIR-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-IIR-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-IIR-16-bit-16001kHz-noBext-mono" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-16-bit-16001kHz-noBext-mono.wav");
    }

    test "out/to-sample-rate/cubic-IIR-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-IIR-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-IIR-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-IIR-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-IIR-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/cubic-IIR-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/cubic-IIR-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-song1-16kHz.wav");
    }

    test "out/to-sample-rate/cubic-IIR-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-IIR-song1-96kHz.wav");
    }

    test "out/to-sample-rate/cubic-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-song1-16kHz.wav");
    }

    test "out/to-sample-rate/cubic-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/cubic-song1-96kHz.wav");
    }

    test "out/to-sample-rate/linear-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/linear-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/linear-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/linear-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/linear-16-bit-16001kHz-noBext-mono" {
        try testWave("wave/test/files/out/to-sample-rate/linear-16-bit-16001kHz-noBext-mono.wav");
    }

    test "out/to-sample-rate/linear-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/linear-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/linear-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/linear-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/linear-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/linear-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/linear-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/linear-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/linear-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/linear-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/linear-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/linear-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/linear-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/linear-song1-16kHz.wav");
    }

    test "out/to-sample-rate/linear-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/linear-song1-96kHz.wav");
    }

    test "out/to-sample-rate/M1F1-int12WE-AFsp-CLI" {
        try testWave("wave/test/files/out/to-sample-rate/M1F1-int12WE-AFsp-CLI.wav");
    }

    test "out/to-sample-rate/point-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-16-bit-16001kHz-noBext-mono" {
        try testWave("wave/test/files/out/to-sample-rate/point-16-bit-16001kHz-noBext-mono.wav");
    }

    test "out/to-sample-rate/point-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-no-LPF-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-no-LPF-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-no-LPF-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-no-LPF-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-no-LPF-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-no-LPF-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-no-LPF-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/point-no-LPF-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/point-no-LPF-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-song1-16kHz.wav");
    }

    test "out/to-sample-rate/point-no-LPF-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/point-no-LPF-song1-96kHz.wav");
    }

    test "out/to-sample-rate/point-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/point-song1-16kHz.wav");
    }

    test "out/to-sample-rate/point-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/point-song1-96kHz.wav");
    }

    test "out/to-sample-rate/point-song1-mirror-mono" {
        try testWave("wave/test/files/out/to-sample-rate/point-song1-mirror-mono.wav");
    }

    test "out/to-sample-rate/sinc-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-16-bit-16001kHz-noBext-mono" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-16-bit-16001kHz-noBext-mono.wav");
    }

    test "out/to-sample-rate/sinc-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-IIR-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-IIR-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-IIR-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-IIR-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-IIR-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-IIR-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-IIR-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-IIR-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-IIR-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-song1-16kHz.wav");
    }

    test "out/to-sample-rate/sinc-IIR-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-IIR-song1-96kHz.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-16bit-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-16bit-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-16bit-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-16bit-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-16bit-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-16bit-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-16bit-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-16bit-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-32fp-16000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-32fp-16000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-32fp-16000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-32fp-16000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-32fp-96000Hz-mono-chirp-1-22050-linear" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-32fp-96000Hz-mono-chirp-1-22050-linear.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-32fp-96000Hz-mono-chirp-1-22050-log" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-32fp-96000Hz-mono-chirp-1-22050-log.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-song1-16kHz.wav");
    }

    test "out/to-sample-rate/sinc-no-LPF-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-no-LPF-song1-96kHz.wav");
    }

    test "out/to-sample-rate/sinc-song1-16kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-song1-16kHz.wav");
    }

    test "out/to-sample-rate/sinc-song1-96kHz" {
        try testWave("wave/test/files/out/to-sample-rate/sinc-song1-96kHz.wav");
    }

    test "RF64-16bit-8kHz-stereo-reaper" {
        try testWave("wave/test/files/RF64-16bit-8kHz-stereo-reaper.wav");
    }

    test "RF64-64-bit-8kHz--mono-bext" {
        try testWave("wave/test/files/RF64-64-bit-8kHz--mono-bext.wav");
    }

    test "RIFX-16bit-mono" {
        try testWave("wave/test/files/RIFX-16bit-mono.wav");
    }

    test "smpl_cue" {
        try testWave("wave/test/files/smpl_cue.wav");
    }

    test "song1" {
        try testWave("wave/test/files/song1.wav");
    }

    test "test-cue-reaper" {
        try testWave("wave/test/files/test-cue-reaper.wav");
    }
};
