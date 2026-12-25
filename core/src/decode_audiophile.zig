const std = @import("std");

const common = @import("common");
const flac = @import("flac");
const wav = @import("wav");

const Allocator = std.mem.Allocator;
const allocator = std.heap.c_allocator;

const CHUNK_FRAMES: usize = 4096;
const READ_BUF_BYTES: usize = 8192;

var error_buf: [256]u8 = @splat(0);
var empty_cstr: [1]u8 = .{0};

fn setError(msg: []const u8) void {
    const n = @min(msg.len, error_buf.len - 1);
    @memcpy(error_buf[0..n], msg[0..n]);
    error_buf[n] = 0;
}

const Tag = struct {
    key: []u8,
    value: []u8,
};

const ChDecoder = struct {
    allocator: Allocator,
    io: std.Io,
    file: std.Io.File = undefined,
    has_file: bool = false,
    file_reader: std.Io.File.Reader = undefined,
    read_buf: [READ_BUF_BYTES]u8 = @splat(0),
    kind: Kind = .flac,
    inner: Inner = undefined,
    has_decoder: bool = false,
    out_rate: u32 = 0,
    out_channels: u32 = 0,
    src_channels: u32 = 0,
    duration: f64 = 0,
    total_frames: u64 = 0,
    pos_frames: u64 = 0,
    tags: std.ArrayListUnmanaged(Tag) = .empty,
    scratch: []f32 = &.{},
    mix: common.pcm.ChannelMix(f32) = undefined,

    const Kind = enum { flac, wav };
    const Inner = union(Kind) {
        flac: flac.Decoder,
        wav: wav.Decoder,
    };

    fn closeResources(self: *ChDecoder) void {
        if (self.has_decoder) {
            self.has_decoder = false;
            switch (self.kind) {
                .flac => self.inner.flac.deinit(self.allocator),
                .wav => self.inner.wav.deinit(self.allocator),
            }
        }
        if (self.scratch.len > 0) {
            self.allocator.free(self.scratch);
            self.scratch = &.{};
        }
        for (self.tags.items) |tag| {
            self.allocator.free(tag.key);
            self.allocator.free(tag.value);
        }
        self.tags.deinit(self.allocator);
        if (self.has_file) {
            self.has_file = false;
            self.file.close(self.io);
        }
    }

    fn addTag(self: *ChDecoder, key: []const u8, value: []const u8) !void {
        if (key.len == 0) return;
        const kb = try self.allocator.alloc(u8, key.len + 1);
        errdefer self.allocator.free(kb);
        @memcpy(kb[0..key.len], key);
        kb[key.len] = 0;

        const vb = try self.allocator.alloc(u8, value.len + 1);
        errdefer self.allocator.free(vb);
        @memcpy(vb[0..value.len], value);
        vb[value.len] = 0;

        try self.tags.append(self.allocator, .{ .key = kb, .value = vb });
    }

    fn findTag(self: *const ChDecoder, key: []const u8) ?[]const u8 {
        for (self.tags.items) |tag| {
            const tk = tag.key[0 .. tag.key.len - 1];
            if (tk.len == key.len and std.ascii.eqlIgnoreCase(tk, key)) {
                return tag.value[0 .. tag.value.len - 1];
            }
        }
        return null;
    }

    fn tagCString(self: *const ChDecoder, key: []const u8) [*c]const u8 {
        const val = self.findTag(key) orelse return @ptrCast(&empty_cstr);
        return @ptrCast(val.ptr);
    }

    fn pictureAt(self: *ChDecoder, index: u32) ?[]const u8 {
        if (!self.has_decoder or self.kind != .flac) return null;
        var i: u32 = 0;
        for (self.inner.flac.metadata) |meta| {
            switch (meta) {
                .picture => |pic| {
                    if (i == index) return pic.data;
                    i += 1;
                },
                else => {},
            }
        }
        return null;
    }

    fn coverCount(self: *ChDecoder) u32 {
        if (!self.has_decoder or self.kind != .flac) return 0;
        var count: u32 = 0;
        for (self.inner.flac.metadata) |meta| {
            if (meta == .picture) count += 1;
        }
        return count;
    }

    fn readSource(self: *ChDecoder, buf: []f32) usize {
        if (buf.len == 0) return 0;
        switch (self.kind) {
            .flac => {
                const got = self.inner.flac.read(f32, buf) catch |err| {
                    if (err != error.EndOfStream) setError("error al decodificar FLAC");
                    return 0;
                };
                return got.len / self.src_channels;
            },
            .wav => {
                const got = self.inner.wav.read(f32, buf) catch {
                    setError("error al decodificar WAV/AIFF");
                    return 0;
                };
                return got.len / self.src_channels;
            },
        }
    }
};

fn hasId3Chunk(file: std.Io.File, io: std.Io, endian: std.builtin.Endian) bool {
    var off: u64 = 12;
    while (true) {
        var hdr: [8]u8 = undefined;
        const n = std.Io.File.readPositionalAll(file, io, &hdr, off) catch return false;
        if (n < 8) return false;
        if (std.ascii.eqlIgnoreCase(hdr[0..4], "id3 ")) return true;
        const size: u64 = std.mem.readInt(u32, hdr[4..8], endian);
        off = std.math.add(u64, off, 8 + size + (size & 1)) catch return false;
    }
}

fn openInternal(path: []const u8, out_rate: u32, out_channels: u32) !*ChDecoder {
    if (path.len == 0 or out_rate == 0 or out_channels == 0 or out_channels > 8) {
        return error.UnsupportedFormat;
    }

    const io = std.Io.Threaded.global_single_threaded.io();
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    var file_owned = true;
    errdefer if (file_owned) file.close(io);

    const d = try allocator.create(ChDecoder);
    errdefer allocator.destroy(d);
    d.* = .{
        .allocator = allocator,
        .io = io,
        .file = file,
        .has_file = true,
    };
    file_owned = false;
    errdefer d.closeResources();

    d.file_reader = file.reader(io, &d.read_buf);
    const peeked = d.file_reader.interface.peek(12) catch {
        setError("archivo demasiado corto o ilegible");
        return error.UnsupportedFormat;
    };

    const is_flac = std.mem.eql(u8, peeked[0..4], "fLaC");
    const is_wave = std.mem.eql(u8, peeked[0..4], "RIFF") and std.mem.eql(u8, peeked[8..12], "WAVE");
    const is_aiff = std.mem.eql(u8, peeked[0..4], "FORM") and
        (std.mem.eql(u8, peeked[8..12], "AIFF") or std.mem.eql(u8, peeked[8..12], "AIFC"));
    if (!is_flac and !is_wave and !is_aiff) return error.UnsupportedFormat;
    if (is_wave and hasId3Chunk(file, io, .little)) return error.UnsupportedFormat;
    if (is_aiff and hasId3Chunk(file, io, .big)) return error.UnsupportedFormat;

    var src_rate: u32 = 0;
    if (is_flac) {
        d.kind = .flac;
        const dec = try flac.Decoder.init(allocator, &d.file_reader.interface, .{
            .seek_impl = .file,
            .strict = true,
        });
        d.inner = .{ .flac = dec };
        d.has_decoder = true;

        const info = dec.metadata[0].stream_info;
        src_rate = info.sample_rate;
        d.src_channels = info.channels;
        d.total_frames = info.sample_count;
        if (src_rate > 0 and info.sample_count > 0) {
            d.duration = @as(f64, @floatFromInt(info.sample_count)) /
                @as(f64, @floatFromInt(src_rate));
        }
        for (dec.metadata) |meta| {
            switch (meta) {
                .vorbis_comment => |vc| {
                    var iter = vc.iterator();
                    while (iter.next()) |entry| {
                        try d.addTag(entry.key, entry.value);
                    }
                },
                else => {},
            }
        }
    } else {
        d.kind = .wav;
        const dec = try wav.Decoder.init(allocator, &d.file_reader.interface, .{
            .seek_impl = .file,
        });
        d.inner = .{ .wav = dec };
        d.has_decoder = true;

        const fmt = dec.format;
        src_rate = fmt.sample_rate;
        d.src_channels = fmt.channels;
        d.total_frames = fmt.total_frames;
        if (src_rate > 0 and fmt.total_frames > 0) {
            d.duration = @as(f64, @floatFromInt(fmt.total_frames)) /
                @as(f64, @floatFromInt(src_rate));
        }
        for (dec.metadata) |item| {
            const key: []const u8 = switch (item.type) {
                .name => "TITLE",
                .artist => "ARTIST",
                .product => "ALBUM",
                .genre => "GENRE",
                .creation_date => "DATE",
                .comments => "COMMENT",
                .copyright => "COPYRIGHT",
                else => continue,
            };
            try d.addTag(key, item.value);
        }
    }

    if (src_rate == 0 or src_rate != out_rate or d.src_channels == 0 or d.src_channels > 8 or d.total_frames == 0) {
        return error.UnsupportedFormat;
    }

    d.out_rate = out_rate;
    d.out_channels = out_channels;

    if (d.src_channels != out_channels) {
        d.scratch = try allocator.alloc(f32, CHUNK_FRAMES * d.src_channels);
        d.mix = .{
            .src_layout = @fromBackingInt(@intCast(@as(u3, @intCast(d.src_channels - 1)))),
            .dst_layout = @fromBackingInt(@intCast(@as(u3, @intCast(out_channels - 1)))),
        };
    }

    return d;
}

export fn ch_zig_decode_open(path: [*c]const u8, out_rate: u32, out_channels: u32) ?*ChDecoder {
    error_buf[0] = 0;
    if (path == null) {
        setError("ruta nula");
        return null;
    }
    return openInternal(std.mem.span(path), out_rate, out_channels) catch |err| {
        switch (err) {
            error.OutOfMemory => setError("sin memoria para el decodificador"),
            error.UnsupportedFormat => setError("formato o tasa no soportados por audiophile"),
            error.FileNotFound => setError("archivo no encontrado"),
            error.AccessDenied => setError("acceso denegado al archivo"),
            else => setError("no se pudo abrir el audio con audiophile"),
        }
        return null;
    };
}

export fn ch_zig_decode_read(decoder: ?*ChDecoder, out: [*c]f32, frames: u64) u64 {
    const d = decoder orelse return 0;
    if (out == null or frames == 0) return 0;
    if (frames > @as(u64, std.math.maxInt(usize)) / @as(u64, d.out_channels)) return 0;
    if (d.pos_frames >= d.total_frames) return 0;

    const total: usize = @intCast(@min(frames, d.total_frames - d.pos_frames));
    const out_ptr: [*]f32 = @ptrCast(out);
    var written: usize = 0;

    if (d.src_channels == d.out_channels) {
        const out_slice = out_ptr[0 .. total * d.out_channels];
        while (written < total) {
            const want = @min(total - written, CHUNK_FRAMES);
            const start = written * d.out_channels;
            const got = d.readSource(out_slice[start..][0 .. want * d.out_channels]);
            if (got == 0) break;
            written += got;
        }
    } else {
        while (written < total) {
            const want = @min(total - written, CHUNK_FRAMES);
            const got = d.readSource(d.scratch[0 .. want * d.src_channels]);
            if (got == 0) break;
            const start = written * d.out_channels;
            const out_slice = out_ptr[start..][0 .. got * d.out_channels];
            d.mix.process(d.scratch[0 .. got * d.src_channels], out_slice);
            written += got;
        }
    }
    d.pos_frames += written;
    return written;
}

export fn ch_zig_decode_seek_frame(decoder: ?*ChDecoder, frame: u64) i32 {
    const d = decoder orelse return -1;
    if (frame >= d.total_frames) {
        d.pos_frames = d.total_frames;
        return 0;
    }
    switch (d.kind) {
        .flac => d.inner.flac.seekTo(frame) catch return -1,
        .wav => d.inner.wav.seekTo(frame) catch return -1,
    }
    d.pos_frames = frame;
    return 0;
}

export fn ch_zig_decode_duration(decoder: ?*ChDecoder) f64 {
    const d = decoder orelse return 0;
    return d.duration;
}

export fn ch_zig_decode_title(decoder: ?*ChDecoder) [*c]const u8 {
    const d = decoder orelse return @ptrCast(&empty_cstr);
    return d.tagCString("TITLE");
}

export fn ch_zig_decode_artist(decoder: ?*ChDecoder) [*c]const u8 {
    const d = decoder orelse return @ptrCast(&empty_cstr);
    return d.tagCString("ARTIST");
}

export fn ch_zig_decode_album(decoder: ?*ChDecoder) [*c]const u8 {
    const d = decoder orelse return @ptrCast(&empty_cstr);
    return d.tagCString("ALBUM");
}

export fn ch_zig_decode_tag(decoder: ?*ChDecoder, key: [*c]const u8) [*c]const u8 {
    const d = decoder orelse return @ptrCast(&empty_cstr);
    if (key == null) return @ptrCast(&empty_cstr);
    return d.tagCString(std.mem.span(key));
}

export fn ch_zig_decode_cover(decoder: ?*ChDecoder, size: ?*u64) ?[*]const u8 {
    const d = decoder orelse {
        if (size) |s| s.* = 0;
        return null;
    };
    const data = d.pictureAt(0) orelse {
        if (size) |s| s.* = 0;
        return null;
    };
    if (data.len == 0) {
        if (size) |s| s.* = 0;
        return null;
    }
    if (size) |s| s.* = data.len;
    return data.ptr;
}

export fn ch_zig_decode_cover_count(decoder: ?*ChDecoder) u32 {
    const d = decoder orelse return 0;
    return d.coverCount();
}

export fn ch_zig_decode_cover_at(decoder: ?*ChDecoder, index: u32, size: ?*u64) ?[*]const u8 {
    const d = decoder orelse {
        if (size) |s| s.* = 0;
        return null;
    };
    const data = d.pictureAt(index) orelse {
        if (size) |s| s.* = 0;
        return null;
    };
    if (data.len == 0) {
        if (size) |s| s.* = 0;
        return null;
    }
    if (size) |s| s.* = data.len;
    return data.ptr;
}

export fn ch_zig_decode_close(decoder: ?*ChDecoder) void {
    const d = decoder orelse return;
    d.closeResources();
    allocator.destroy(d);
}

export fn ch_zig_decode_last_error() [*c]const u8 {
    return @ptrCast(&error_buf);
}

fn writeTestFile(bytes: []const u8, path: [*:0]const u8) !void {
    const f = std.c.fopen(path, "wb") orelse return error.NoCrea;
    defer _ = std.c.fclose(f);
    if (std.c.fwrite(bytes.ptr, 1, bytes.len, f) != bytes.len) return error.NoEscribe;
}

fn cstr(ptr: [*c]const u8) []const u8 {
    return std.mem.span(ptr);
}

test "audiophile: FLAC real con etiquetas, portada, seek y mezcla mono" {
    const path = "/tmp/cyberhex_decode_test.flac";
    try writeTestFile(@embedFile("fixtures/decode_tagged.flac"), path);
    defer _ = std.c.unlink(path);

    const d = ch_zig_decode_open(path, 48000, 2) orelse return error.NoAbre;
    defer ch_zig_decode_close(d);

    try std.testing.expectEqualStrings("Prueba FLAC", cstr(ch_zig_decode_title(d)));
    try std.testing.expectEqualStrings("Artist Z", cstr(ch_zig_decode_artist(d)));
    try std.testing.expectEqualStrings("Album Z", cstr(ch_zig_decode_album(d)));
    try std.testing.expectEqualStrings("-3.5 dB", cstr(ch_zig_decode_tag(d, "REPLAYGAIN_TRACK_GAIN")));
    try std.testing.expectEqualStrings("", cstr(ch_zig_decode_tag(d, "NOEXISTE")));
    try std.testing.expectApproxEqAbs(@as(f64, 0.05), ch_zig_decode_duration(d), 1e-6);

    try std.testing.expectEqual(@as(u32, 1), ch_zig_decode_cover_count(d));
    var cover_size: u64 = 0;
    const cover = ch_zig_decode_cover(d, &cover_size) orelse return error.SinPortada;
    try std.testing.expect(cover_size > 8);
    try std.testing.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", cover[0..8]);
    var at_size: u64 = 0;
    const cover0 = ch_zig_decode_cover_at(d, 0, &at_size) orelse return error.SinPortada;
    try std.testing.expectEqual(cover_size, at_size);
    try std.testing.expectEqualSlices(u8, cover[0..@intCast(cover_size)], cover0[0..@intCast(at_size)]);
    var missing_size: u64 = 1;
    try std.testing.expect(ch_zig_decode_cover_at(d, 9, &missing_size) == null);
    try std.testing.expectEqual(@as(u64, 0), missing_size);

    var stereo: [2400 * 2]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 2400), ch_zig_decode_read(d, &stereo, 2400));
    var left_peak: f32 = 0;
    var right_peak: f32 = 0;
    for (0..2400) |i| {
        left_peak = @max(left_peak, @abs(stereo[i * 2]));
        right_peak = @max(right_peak, @abs(stereo[i * 2 + 1]));
    }
    try std.testing.expect(left_peak > 0.05);
    try std.testing.expect(right_peak > 0.02 and right_peak < left_peak * 0.75);
    try std.testing.expectEqual(@as(u64, 0), ch_zig_decode_read(d, &stereo, 8));

    try std.testing.expectEqual(@as(i32, 0), ch_zig_decode_seek_frame(d, 1200));
    var after: [100 * 2]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 100), ch_zig_decode_read(d, &after, 100));
    for (0..200) |i| {
        try std.testing.expectApproxEqAbs(stereo[1200 * 2 + i], after[i], 1e-6);
    }
    try std.testing.expectEqual(@as(i32, 0), ch_zig_decode_seek_frame(d, 2400));
    try std.testing.expectEqual(@as(u64, 0), ch_zig_decode_read(d, &after, 8));
    try std.testing.expectEqual(@as(i32, 0), ch_zig_decode_seek_frame(d, 0));
    var restart: [4]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 2), ch_zig_decode_read(d, &restart, 2));
    try std.testing.expectEqual(stereo[0], restart[0]);
    try std.testing.expectEqual(stereo[1], restart[1]);

    const mono = ch_zig_decode_open(path, 48000, 1) orelse return error.NoAbre;
    defer ch_zig_decode_close(mono);
    var mono_buf: [16]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 16), ch_zig_decode_read(mono, &mono_buf, 16));
    for (0..16) |i| {
        try std.testing.expectApproxEqAbs((stereo[i * 2] + stereo[i * 2 + 1]) * 0.5, mono_buf[i], 1e-6);
    }

    try std.testing.expect(ch_zig_decode_open(path, 44100, 2) == null);
}

test "audiophile: WAV real con etiquetas y seek" {
    const path = "/tmp/cyberhex_decode_test.wav";
    try writeTestFile(@embedFile("fixtures/decode_tagged.wav"), path);
    defer _ = std.c.unlink(path);

    const d = ch_zig_decode_open(path, 48000, 2) orelse return error.NoAbre;
    defer ch_zig_decode_close(d);

    try std.testing.expectEqualStrings("Prueba WAV", cstr(ch_zig_decode_title(d)));
    try std.testing.expectEqualStrings("Artist W", cstr(ch_zig_decode_artist(d)));
    try std.testing.expectEqualStrings("Album W", cstr(ch_zig_decode_album(d)));
    try std.testing.expectEqualStrings("Test", cstr(ch_zig_decode_tag(d, "GENRE")));
    try std.testing.expectApproxEqAbs(@as(f64, 0.05), ch_zig_decode_duration(d), 1e-6);
    try std.testing.expectEqual(@as(u32, 0), ch_zig_decode_cover_count(d));
    var cover_size: u64 = 1;
    try std.testing.expect(ch_zig_decode_cover(d, &cover_size) == null);
    try std.testing.expectEqual(@as(u64, 0), cover_size);

    var stereo: [2400 * 2]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 2400), ch_zig_decode_read(d, &stereo, 2400));
    var left_peak: f32 = 0;
    var right_peak: f32 = 0;
    for (0..2400) |i| {
        left_peak = @max(left_peak, @abs(stereo[i * 2]));
        right_peak = @max(right_peak, @abs(stereo[i * 2 + 1]));
    }
    try std.testing.expect(left_peak > 0.05);
    try std.testing.expect(right_peak > 0.02 and right_peak < left_peak * 0.75);
    try std.testing.expectEqual(@as(u64, 0), ch_zig_decode_read(d, &stereo, 8));

    try std.testing.expectEqual(@as(i32, 0), ch_zig_decode_seek_frame(d, 1200));
    var after: [100 * 2]f32 = undefined;
    try std.testing.expectEqual(@as(u64, 100), ch_zig_decode_read(d, &after, 100));
    for (0..200) |i| {
        try std.testing.expectApproxEqAbs(stereo[1200 * 2 + i], after[i], 1e-6);
    }
    try std.testing.expectEqual(@as(i32, 0), ch_zig_decode_seek_frame(d, 9999));
    try std.testing.expectEqual(@as(u64, 0), ch_zig_decode_read(d, &after, 8));
}

test "audiophile: detecta chunk id3 en WAV y lo deja al backend C" {
    const path = "/tmp/cyberhex_decode_test_id3.wav";
    const bytes = "RIFF\x24\x00\x00\x00WAVE" ++
        "LIST\x01\x00\x00\x00x\x00" ++
        "id3 \x00\x00\x00\x00";
    try writeTestFile(bytes, path);
    defer _ = std.c.unlink(path);

    const io = std.Io.Threaded.global_single_threaded.io();
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    try std.testing.expect(hasId3Chunk(file, io, .little));
    try std.testing.expect(ch_zig_decode_open(path, 48000, 2) == null);

    const plain = "RIFF\x14\x00\x00\x00WAVE" ++ "LIST\x00\x00\x00\x00";
    try writeTestFile(plain, path);
    const file2 = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file2.close(io);
    try std.testing.expect(!hasId3Chunk(file2, io, .little));
}

test "audiophile: 7.1 con solo laterales no se pierde en estéreo" {
    const mix: common.pcm.ChannelMix(f32) = .{
        .src_layout = .surround_7_1,
        .dst_layout = .stereo,
    };
    var in: [8]f32 = @splat(0);
    in[6] = 1; // SL
    in[7] = 1; // SR
    var out: [2]f32 = @splat(0);
    mix.process(&in, &out);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), out[1], 1e-6);
}
