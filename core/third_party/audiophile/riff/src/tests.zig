const std = @import("std");

const Demuxer = @import("Demuxer.zig");
const Container = @import("container.zig").Container;

fn testFile(path: []const u8, expected_container: Container) !void {
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    const file = try cwd.openFile(io, path, .{});
    defer file.close(io);

    var file_buffer: [4096]u8 = undefined;
    var reader = file.reader(io, &file_buffer);

    var demuxer = try Demuxer.init(&reader.interface);

    try std.testing.expectEqual(expected_container, demuxer.container);

    while (try demuxer.next()) |chunk| {
        try std.testing.expectEqual(chunk.payload_offset, reader.logicalPos());
        try chunk.skip(&reader.interface);
    }

    try std.testing.expect(demuxer.next_chunk_offset >= demuxer.total_bytes);
}

test "16-bit-8kHz-noBext-mono" {
    try testFile("16-bit-8kHz-noBext-mono.wav", .riff);
}

test "16bit-16kHz-2markers-mono" {
    try testFile("16bit-16kHz-2markers-mono.wav", .riff);
}

test "16bit-16kHz-markers-mono" {
    try testFile("16bit-16kHz-markers-mono.wav", .riff);
}

test "16bit-44100Hz-mono-chirp-1-22050-linear" {
    try testFile("16bit-44100Hz-mono-chirp-1-22050-linear.wav", .riff);
}

test "16bit-44100Hz-mono-chirp-1-22050-log" {
    try testFile("16bit-44100Hz-mono-chirp-1-22050-log.wav", .riff);
}

test "16bit-8kHz-1c-reaper-region" {
    try testFile("16bit-8kHz-1c-reaper-region.wav", .riff);
}

test "16bit-8kHz-1c-reaper-utf8cue-issue13" {
    try testFile("16bit-8kHz-1c-reaper-utf8cue-issue13.wav", .riff);
}

test "16bit-8kHz-1c-reaper-utf8cue" {
    try testFile("16bit-8kHz-1c-reaper-utf8cue.wav", .riff);
}

test "16bit-8kHz-stereo" {
    try testFile("16bit-8kHz-stereo.wav", .riff);
}

test "16bit-8khz-bext-mono" {
    try testFile("16bit-8khz-bext-mono.wav", .riff);
}

test "16bit-9khz-1c-1region-reaper" {
    try testFile("16bit-9khz-1c-1region-reaper.wav", .riff);
}

test "24bit-16kHz-bext-mono" {
    try testFile("24bit-16kHz-bext-mono.wav", .riff);
}

test "27bit-8kHz-noBext-mono" {
    try testFile("27bit-8kHz-noBext-mono.wav", .riff);
}

test "32IEEE-meta" {
    try testFile("32IEEE-meta.wav", .riff);
}

test "32bit-48kHz-noBext-mono" {
    try testFile("32bit-48kHz-noBext-mono.wav", .riff);
}

test "32bitIEEE-16kHz-bext-mono" {
    try testFile("32bitIEEE-16kHz-bext-mono.wav", .riff);
}

test "32fp-44100Hz-mono-chirp-1-22050-linear" {
    try testFile("32fp-44100Hz-mono-chirp-1-22050-linear.wav", .riff);
}

test "32fp-44100Hz-mono-chirp-1-22050-log" {
    try testFile("32fp-44100Hz-mono-chirp-1-22050-log.wav", .riff);
}

test "4-bit-imaadpcm-8kHz-noBext-mono-reaper" {
    try testFile("4-bit-imaadpcm-8kHz-noBext-mono-reaper.wav", .riff);
}

test "4bit-imaadpcm-8kHz-noBext-mono-encoded" {
    try testFile("4bit-imaadpcm-8kHz-noBext-mono-encoded.wav", .riff);
}

test "4bit-imaadpcm-8kHz-noBext-mono" {
    try testFile("4bit-imaadpcm-8kHz-noBext-mono.wav", .riff);
}

test "60315" {
    try testFile("60315.wav", .riff);
}

test "64bit-48kHz-noBext-mono-overflow" {
    try testFile("64bit-48kHz-noBext-mono-overflow.wav", .riff);
}

test "64bit-48kHz-noBext-mono" {
    try testFile("64bit-48kHz-noBext-mono.wav", .riff);
}

test "8bit-16kHz-bext-mono" {
    try testFile("8bit-16kHz-bext-mono.wav", .riff);
}

test "8bit-alaw-8kHz-noBext-mono-encoded" {
    try testFile("8bit-alaw-8kHz-noBext-mono-encoded.wav", .riff);
}

test "8bit-mulaw-8kHz-noBext-mono-encoded" {
    try testFile("8bit-mulaw-8kHz-noBext-mono-encoded.wav", .riff);
}

test "Audacity-16bit-17-MARKERS" {
    try testFile("Audacity-16bit-17-MARKERS.wav", .riff);
}

test "Audacity-16bit-lots-of-markers" {
    try testFile("Audacity-16bit-lots-of-markers.wav", .riff);
}

test "Audacity-16bit" {
    try testFile("Audacity-16bit.wav", .riff);
}

test "M1F1-int12WE-AFsp-2-MARKERS-LIST" {
    try testFile("M1F1-int12WE-AFsp-2-MARKERS-LIST.wav", .rf64);
}

test "M1F1-int12WE-AFsp-NEW-TAGS" {
    try testFile("M1F1-int12WE-AFsp-NEW-TAGS.wav", .riff);
}

test "M1F1-int12WE-AFsp" {
    try testFile("M1F1-int12WE-AFsp.wav", .riff);
}

test "RF64-16bit-8kHz-stereo-reaper" {
    try testFile("RF64-16bit-8kHz-stereo-reaper.wav", .rf64);
}

test "RF64-64-bit-8kHz--mono-bext" {
    try testFile("RF64-64-bit-8kHz--mono-bext.wav", .rf64);
}

test "RIFX-16bit-mono" {
    try testFile("RIFX-16bit-mono.wav", .rifx);
}

test "cc_0101" {
    try testFile("cc_0101.wav", .riff);
}

test "ima22m" {
    try testFile("ima22m.wav", .riff);
}

test "smpl_cue" {
    try testFile("smpl_cue.wav", .riff);
}

test "song1" {
    try testFile("song1.wav", .riff);
}

test "song1_aiff" {
    try testFile("song1_aiff.wav", .form);
}

test "song1_wave64" {
    try testFile("song1_wave64.wav", .w64);
}

test "test-cue-reaper" {
    try testFile("test-cue-reaper.wav", .riff);
}
