const std = @import("std");
const assert = std.debug.assert;
const Endian = std.builtin.Endian;
const Log2Int = std.math.Log2Int;

/// Converts PCM audio samples from `Src` type to `Dst` type in buffered blocks,
/// optionally handling unsigned-to-signed bias normalization.
///
/// Conversion is performed in a vectorized (SIMD-friendly) pipeline with a
/// scalar fallback for remaining elements.
pub fn Convert(comptime Src: type, comptime Dst: type) type {
    // Comptime sanity checks
    comptime {
        switch (@typeInfo(Src)) {
            .int, .float => {},
            else => @compileError("Input PCM type must be a scalar numeric type, found " ++ @typeName(Dst)),
        }
        switch (@typeInfo(Dst)) {
            .int, .float => {},
            else => @compileError("Output PCM type must be a scalar numeric type, found " ++ @typeName(Dst)),
        }
    }

    return struct {
        /// The length of the vectors used for SIMD operations.
        const vec_size = blk: {
            const Wider = if (@bitSizeOf(Src) > @bitSizeOf(Dst)) Src else Dst;
            break :blk std.simd.suggestVectorLength(Wider) orelse @divExact(256, @bitSizeOf(Wider));
        };
        /// The number of bytes per sample of the destination type.
        const dst_bytes_per_sample = @divExact(@bitSizeOf(Dst), 8);
        /// The number of bytes per sample of the source type.
        const src_bytes_per_sample = @divExact(@bitSizeOf(Src), 8);
        /// Indicates if the destination type is unsigned.
        const dst_is_unsigned = isUnsigned(Dst);
        /// Indicates if the source type is unsigned.
        const src_is_unsigned = isUnsigned(Src);
        /// Sign-bit of destination type.
        const dst_sign_bit: Dst = 1 << (@bitSizeOf(Dst) - 1);
        /// Sign-bit of source type.
        const src_sign_bit: Src = 1 << (@bitSizeOf(Src) - 1);

        /// The type of the vector used for input.
        pub const VecSrc: type = @Vector(vec_size, Src);
        /// The type of the vector used for output.
        pub const VecDst: type = @Vector(vec_size, Dst);

        /// Converts a PCM samples of one numeric type to another,
        /// applying any required scaling, widening, or narrowing using SIMD.
        ///
        /// * `input` - A slice containing the input samples to convert.
        /// * `output` - A slice where the processed samples will be stored.
        pub fn process(input: []const Src, output: []Dst) void {
            assert(input.len == output.len);
            var i: usize = 0;

            // SIMD loop
            while (i + vec_size <= input.len) : (i += vec_size) {
                // Comptime branch for unsigned output
                if (comptime !src_is_unsigned and dst_is_unsigned) {
                    const sign_bit: VecDst = @splat(dst_sign_bit);
                    const src_vec: VecSrc = input[i..][0..vec_size].*;
                    const dst_vec: VecDst = @bitCast(convertVector(Src, @Int(.signed, @bitSizeOf(Dst)), vec_size, src_vec));
                    output[i..][0..vec_size].* = dst_vec ^ sign_bit;
                } else if (comptime src_is_unsigned and !dst_is_unsigned) {
                    const sign_bit: VecSrc = @splat(src_sign_bit);
                    const src_vec = @as(VecSrc, input[i..][0..vec_size].*) ^ sign_bit;
                    const dst_vec: VecDst = convertVector(@Int(.signed, @bitSizeOf(Src)), Dst, vec_size, @bitCast(src_vec));
                    output[i..][0..vec_size].* = dst_vec;
                } else {
                    const src_vec: VecSrc = input[i..][0..vec_size].*;
                    const dst_vec: VecDst = convertVector(Src, Dst, vec_size, src_vec);
                    output[i..][0..vec_size].* = dst_vec;
                }
            }

            // Scalar leftovers
            for (input[i..], output[i..]) |src, *dst| {
                if (comptime !src_is_unsigned and dst_is_unsigned) {
                    const result: Dst = @bitCast(convertScalar(Src, @Int(.signed, @bitSizeOf(Dst)), src));
                    dst.* = result ^ dst_sign_bit;
                } else if (comptime src_is_unsigned and !dst_is_unsigned) {
                    const flipped: Src = src ^ src_sign_bit;
                    dst.* = convertScalar(@Int(.signed, @bitSizeOf(Src)), Dst, @bitCast(flipped));
                } else {
                    dst.* = convertScalar(Src, Dst, src);
                }
            }
        }
    };
}

/// Returns a boolean indicating if the given numeric type is an unsigned type.
fn isUnsigned(T: type) bool {
    return switch (@typeInfo(T)) {
        .int => |int| int.signedness == .unsigned,
        .float => false,
        else => unreachable,
    };
}

/// Converts a vector containing PCM samples of one numeric type to another,
/// applying any required scaling, widening, or narrowing using SIMD.
///
/// * `Src` - The scalar type of the input samples.
/// * `Dst` - The scalar type of the desired output samples.
/// * `vec_size` - The length of the input vector.
/// * `src` - A vector containing the input samples to convert.
///
/// Returns the converted samples.
pub inline fn convertVector(Src: type, Dst: type, vec_size: comptime_int, src: @Vector(vec_size, Src)) @Vector(vec_size, Dst) {
    // Equal types
    if (comptime Src == Dst) {
        return src;
    }

    const VecDst = @Vector(vec_size, Dst);
    const src_info = comptime @typeInfo(Src);
    const dst_info = comptime @typeInfo(Dst);

    // INT → INT
    if (comptime src_info == .int and dst_info == .int) {
        if (comptime @bitSizeOf(Src) > @bitSizeOf(Dst)) {
            // Right shift to narrow
            const Shift = @Vector(vec_size, Log2Int(Src));
            const shift: Shift = @splat(@bitSizeOf(Src) - @bitSizeOf(Dst));
            return @intCast(src >> shift);
        }

        // Widen
        if (comptime @bitSizeOf(Src) < @bitSizeOf(Dst)) {
            // Left shift to widen
            const Shift = @Vector(vec_size, Log2Int(Dst));
            const shift: Shift = @splat(@bitSizeOf(Dst) - @bitSizeOf(Src));
            return @as(VecDst, @intCast(src)) << shift;
        }

        return @intCast(src);
    }

    // INT → FLOAT
    if (comptime src_info == .int and dst_info == .float) {
        const scalar = 1.0 / @as(Dst, @floatFromInt(1 << (@bitSizeOf(Src) - 1)));
        return @as(VecDst, @floatFromInt(src)) * @as(VecDst, @splat(scalar));
    }

    // FLOAT → INT
    if (comptime src_info == .float and dst_info == .int) {
        // When integer is over 24 bits, an f32 lacks the precision to represent
        // min/max values, meaning it can still overflow, even when clamping.
        // Promote float type to f64 when doing f32 -> i32, etc.
        const F = comptime if (@bitSizeOf(Dst) > 24) f64 else Src;
        const VecF = @Vector(vec_size, F);
        // Clamp between minInt and maxInt to handle +1.0 overflows safely
        const min: VecF = comptime @splat(std.math.minInt(Dst));
        const max: VecF = comptime @splat(std.math.maxInt(Dst));
        // Get the absolute scaling factor based on minInt (e.g., 32768.0)
        const scale: VecF = comptime @abs(min);
        // Scale up and round to nearest integer to minimize quantization noise
        const scaled: VecF = @round(src * scale);
        // Safe cast down to integer container
        return @intFromFloat(@min(max, @max(min, scaled)));
    }

    // FLOAT → FLOAT
    return @floatCast(src);
}

/// Converts a PCM sample of one numeric type to another,
/// applying any required scaling, widening, or narrowing.
///
/// * `Src` - The scalar type of the input sample.
/// * `Dst` - The scalar type of the desired output sample.
/// * `src` - The input sample value to convert.
///
/// Returns the converted sample value.
pub fn convertScalar(comptime Src: type, comptime Dst: type, src: Src) Dst {
    const src_info = comptime @typeInfo(Src);
    const dst_info = comptime @typeInfo(Dst);

    // INT → INT
    if (comptime src_info == .int and dst_info == .int) {
        // Right shift to narrow
        if (comptime @bitSizeOf(Src) > @bitSizeOf(Dst)) {
            const shift: Log2Int(Src) = @bitSizeOf(Src) - @bitSizeOf(Dst);
            return @intCast(src >> shift);
        }

        // Left shift to widen
        if (comptime @bitSizeOf(Src) < @bitSizeOf(Dst)) {
            const shift: Log2Int(Dst) = @bitSizeOf(Dst) - @bitSizeOf(Src);
            return @as(Dst, @intCast(src)) << shift;
        }

        return @intCast(src);
    }

    // INT → FLOAT
    if (comptime src_info == .int and dst_info == .float) {
        const scale = 1.0 / @as(Dst, @floatFromInt(1 << (@bitSizeOf(Src) - 1)));
        return @as(Dst, @floatFromInt(src)) * scale;
    }

    // FLOAT → INT
    if (comptime src_info == .float and dst_info == .int) {
        // When integer is over 24 bits, an f32 lacks the precision to represent
        // min/max values, meaning it can still overflow, even when clamping.
        // Promote float type to f64 when doing f32 -> i32, etc.
        const F = comptime if (@bitSizeOf(Dst) > 24) f64 else Src;
        // Clamp between minInt and maxInt to handle +1.0 overflows safely
        const min: F = comptime @floatFromInt(std.math.minInt(Dst));
        const max: F = comptime @floatFromInt(std.math.maxInt(Dst));
        // Get the absolute scaling factor based on minInt (e.g., 32768.0)
        const scale: F = comptime @abs(min);
        // Scale up and round to nearest integer to minimize quantization noise
        const scaled: F = @round(src * scale);
        // Safe cast down to integer container
        return @intFromFloat(@min(max, @max(min, scaled)));
    }

    // FLOAT → FLOAT
    return @floatCast(src);
}
