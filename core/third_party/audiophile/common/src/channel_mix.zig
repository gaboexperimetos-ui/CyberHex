const std = @import("std");
const assert = std.debug.assert;

const ChannelLayout = @import("channel_layout.zig").ChannelLayout;

pub fn ChannelMix(comptime Float: type) type {
    comptime if (@typeInfo(Float) != .float) {
        @compileError("DSP effects require floating-point input/output");
    };

    const Canonical = struct {
        fl: Float = 0,
        fr: Float = 0,
        fc: Float = 0,
        lfe: Float = 0,
        bl: Float = 0,
        br: Float = 0,
        bc: Float = 0,
        sl: Float = 0,
        sr: Float = 0,
    };

    return struct {
        const sqrt_half: Float = 0.7071067811865475;

        src_layout: ChannelLayout,
        dst_layout: ChannelLayout,

        pub fn process(
            self: @This(),
            noalias input: []const f32,
            noalias output: []f32,
        ) void {
            const in_channels = self.src_layout.count();
            const out_channels = self.dst_layout.count();

            std.debug.assert(input.len % in_channels == 0);
            std.debug.assert(output.len % out_channels == 0);

            const frames = @min(
                input.len / in_channels,
                output.len / out_channels,
            );

            for (0..frames) |frame| {
                const in_frame = input[frame * in_channels ..][0..in_channels];
                const out_frame = output[frame * out_channels ..][0..out_channels];

                var canonical = load(self.src_layout, in_frame);
                // Pliegue mínimo de laterales (SL/SR) y canal central trasero (BC)
                // hacia BL/BR cuando el destino no los lleva: sin él el downmix
                // 7.1→estéreo pierde los laterales (silencio).
                const dst_keeps_sides = switch (self.dst_layout) {
                    .surround_6_1, .surround_7_1 => true,
                    else => false,
                };
                if (!dst_keeps_sides) {
                    if (canonical.sl != 0 or canonical.sr != 0) {
                        canonical.bl += canonical.sl * sqrt_half;
                        canonical.br += canonical.sr * sqrt_half;
                        canonical.sl = 0;
                        canonical.sr = 0;
                    }
                    if (canonical.bc != 0) {
                        const half = canonical.bc * 0.5;
                        canonical.bl += half;
                        canonical.br += half;
                        canonical.bc = 0;
                    }
                }
                store(self.dst_layout, canonical, out_frame);
            }
        }

        fn load(layout: ChannelLayout, input: []const Float) Canonical {
            var c = Canonical{};

            switch (layout) {
                .mono => {
                    c.fl = input[0];
                    c.fr = input[0];
                },

                .stereo => {
                    c.fl = input[0];
                    c.fr = input[1];
                },

                .lcr => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.fc = input[2];
                },

                .quad => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.bl = input[2];
                    c.br = input[3];
                },

                .surround_5_0 => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.fc = input[2];
                    c.bl = input[3];
                    c.br = input[4];
                },

                .surround_5_1 => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.fc = input[2];
                    c.lfe = input[3];
                    c.bl = input[4];
                    c.br = input[5];
                },

                .surround_6_1 => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.fc = input[2];
                    c.lfe = input[3];
                    c.bc = input[4];
                    c.sl = input[5];
                    c.sr = input[6];
                },

                .surround_7_1 => {
                    c.fl = input[0];
                    c.fr = input[1];
                    c.fc = input[2];
                    c.lfe = input[3];
                    c.bl = input[4];
                    c.br = input[5];
                    c.sl = input[6];
                    c.sr = input[7];
                },
            }

            return c;
        }

        fn normalize(c: *Canonical) void {
            // fold side channels into rears
            c.bl += c.sl * sqrt_half;
            c.br += c.sr * sqrt_half;

            // center reinforcement if missing in stereo-ish layouts
            if (c.fc == 0) {
                c.fc = (c.fl + c.fr) * 0.5;
            }

            // stereo spread of mono-like content
            if (c.fl == c.fr and c.fc != 0) {
                c.fl += c.fc * sqrt_half;
                c.fr += c.fc * sqrt_half;
            }
        }

        fn store(layout: ChannelLayout, c: Canonical, output: []Float) void {
            switch (layout) {
                .mono => {
                    output[0] = (c.fl + c.fr) * 0.5;
                },
                .stereo => {
                    output[0] = c.fl + c.fc * sqrt_half + c.bl * sqrt_half;
                    output[1] = c.fr + c.fc * sqrt_half + c.br * sqrt_half;
                },

                .lcr => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.fc;
                },

                .quad => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.bl;
                    output[3] = c.br;
                },

                .surround_5_0 => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.fc;
                    output[3] = c.bl;
                    output[4] = c.br;
                },

                .surround_5_1 => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.fc;
                    output[3] = c.lfe;
                    output[4] = c.bl;
                    output[5] = c.br;
                },

                .surround_6_1 => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.fc;
                    output[3] = c.lfe;
                    output[4] = c.bc;
                    output[5] = c.sl;
                    output[6] = c.sr;
                },

                .surround_7_1 => {
                    output[0] = c.fl;
                    output[1] = c.fr;
                    output[2] = c.fc;
                    output[3] = c.lfe;
                    output[4] = c.bl;
                    output[5] = c.br;
                    output[6] = c.sl;
                    output[7] = c.sr;
                },
            }
        }
    };
}

/// Specialized down-mix transform for stereo to mono that uses SIMD,
/// and does not require any transformation to floating-point values.
///
///
pub fn StereoToMono(comptime T: type) type {
    return struct {
        ///
        pub fn process(input: []const T, output: []T) void {
            const Scalar, const is_float = comptime switch (@typeInfo(T)) {
                // Float-point numbers remain as they are.
                .float => .{ T, true },
                // Integers get promoted a suitable width to avoid overflow,
                // while also not defaulting to the highest, which reduces the vector length.
                .int => |int| switch (int.bits) {
                    0...15 => .{ @Int(int.signedness, 16), false },
                    16...31 => .{ @Int(int.signedness, 32), false },
                    else => .{ @Int(int.signedness, 64), false },
                },
                else => unreachable,
            };

            const vec_size = std.simd.suggestVectorLength(Scalar) orelse @divExact(256, @bitSizeOf(Scalar));
            const Vec = @Vector(vec_size, Scalar);
            const step = vec_size * 2;

            var i: usize = 0;
            var o: usize = 0;

            while (i + step <= input.len) : (i += step) {

                // Load interleaved block into SIMD register
                const block: @Vector(step, Scalar) = if (comptime is_float)
                    input[i..][0..step].*
                else
                    // Read native and promote to avoid overflow
                    @intCast(@as(@Vector(step, T), input[i..][0..step].*));

                // Build masks once per comptime vec_size
                const l_mask: [vec_size]i32 = comptime blk: {
                    var m: [vec_size]i32 = undefined;
                    for (0..vec_size) |k| m[k] = @intCast(k * 2);
                    break :blk m;
                };

                const r_mask: [vec_size]i32 = comptime blk: {
                    var m: [vec_size]i32 = undefined;
                    for (0..vec_size) |k| m[k] = @intCast(k * 2 + 1);
                    break :blk m;
                };

                const l: Vec = @shuffle(Scalar, block, undefined, l_mask);
                const r: Vec = @shuffle(Scalar, block, undefined, r_mask);
                const sum = l + r;

                if (comptime is_float) {
                    const half: Vec = @splat(0.5);
                    output[o..][0..vec_size].* = sum * half;
                } else {
                    const avg: @Vector(vec_size, T) = @intCast(sum >> @splat(1));
                    output[o..][0..vec_size].* = avg;
                }

                o += vec_size;
            }

            // scalar tail (safe for odd buffers)
            while (i + 1 < input.len) : (i += 2) {
                const l = input[i];
                const r = input[i + 1];

                if (comptime is_float) {
                    output[o] = (l + r) * 0.5;
                } else {
                    output[o] = @intCast((@as(i64, l) + @as(i64, r)) >> 1);
                }

                o += 1;
            }
        }
    };
}
