const std = @import("std");
const assert = std.debug.assert;
const expectEqual = std.testing.expectEqual;
const expectError = std.testing.expectError;
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

// Backwards compatibility for breaking changes in 0.16 -> 0.17 transition
const Crc = blk: {
    const version = @import("builtin").zig_version;
    if (version.major < 1 and version.minor < 17) {
        break :blk std.hash.crc.Crc;
    }
    break :blk std.hash.crc.Generic;
};

/// CRC-8 with polynomial used by FLAC.
const Crc8 = Crc(u8, .{
    .initial = 0,
    .polynomial = 0x07,
    .reflect_input = false,
    .reflect_output = false,
    .xor_output = 0,
});

/// CRC-16 with polynomial used by FLAC.
const Crc16 = Crc(u16, .{
    .initial = 0,
    .polynomial = 0x8005,
    .reflect_input = false,
    .reflect_output = false,
    .xor_output = 0,
});

/// Provides a wrapper for a `std.Io.Reader` to read at bit granularity.
///
/// * `endian` - The endianness of the source data being read.
/// * `checksum` - Flag indicating if CRC checksums will be computed.
pub fn BitReader(comptime endian: Endian, comptime checksum: bool) type {
    return struct {
        /// Error set for read operations.
        pub const Error = Reader.Error;

        /// Error set used when reading UTF-8 encoded integers.
        pub const ReadUt8Error = error{
            /// The encoded value is too large to fit in the resulting integer type.
            Utf8OverlongEncoding,
            /// Expected continuation bit to be set.
            Utf8ExpectedContinuation,
        } || Reader.Error;

        /// Error set used when reading unary encoded integers.
        pub const ReadUnaryError = error{
            /// The encoded value is too large to fit in the resulting integer type.
            UnaryOverflow,
        } || Reader.Error;

        /// Reference to this generic BitReader type.
        const Self = @This();

        /// Lookup for table of mask values to isolate buffered bits.
        const low_bit_mask = [9]u8{
            0b00000000,
            0b00000001,
            0b00000011,
            0b00000111,
            0b00001111,
            0b00011111,
            0b00111111,
            0b01111111,
            0b11111111,
        };

        /// The underlying reader providing the source data.
        child: *Reader,
        /// A buffer containing unconsumed bits from last byte read.
        buffer: u8 = 0,
        /// The number of valid bits in the buffer.
        count: u4 = 0,
        /// A running counter for tracking the number of bytes read.
        /// Note that is counter is reset and reused between frames.
        byte_count: usize = 0,
        /// Flag indicating if the CRC-8 will be computed.
        /// The CRC-8 is only used when reading frame headers.
        /// The CRC-16 is used for the entire frame.
        crc8_enabled: bool = false,
        /// The CRC-8 state.
        crc8: Crc8 = .init(),
        /// The CRC-16 state.
        crc16: Crc16 = .init(),

        /// Discards bits in the buffer, leaving the reader aligned on a byte.
        /// Does nothing if already aligned.
        pub inline fn alignToByte(self: *Self) void {
            self.buffer = 0;
            self.count = 0;
        }

        /// Resets the CRC hashes to their initial state, and enables the checks.
        ///
        /// This function is a no-op when when checksums are disabled via a build options.
        pub inline fn resetChecksum(self: *Self) void {
            self.crc8.crc = 0;
            self.crc16.crc = 0;
        }

        /// Returns a single byte from the underlying reader.
        /// Updates CRC states when enabled.
        inline fn takeByteRaw(self: *Self) !u8 {
            // Increment the byte count
            self.byte_count += 1;
            // Only update checksums when enabled via build option.
            if (checksum) {
                // No need to bounds check here
                @setRuntimeSafety(false);
                var array: [1]u8 = undefined;
                array[0] = try self.child.takeByte();
                // Update CRC with value
                if (self.crc8_enabled) {
                    // CRC-8 is only used for frame header
                    self.crc8.update(&array);
                }
                self.crc16.update(&array);
                return array[0];
            } else {
                return self.child.takeByte();
            }
        }

        /// Comptime selects the optimal way to convert an integer of type `Unsigned`
        /// to an integer of type `T`;
        ///
        /// * `T` - Target signed or unsigned integer type to convert to.
        /// * `Unsigned` - An unsigned integer to convert from.
        /// * `value` - The value to convert,
        ///
        /// Returns the value as type of `T`.
        inline fn bitResult(comptime T: type, comptime Unsigned: type, value: Unsigned) T {
            if (comptime T == Unsigned) return value;
            // This uses comptime branching, so this reduces down to only
            // the necessary final branch at comptime.
            if (comptime @typeInfo(T).int.signedness == .signed) {
                if (comptime @bitSizeOf(T) < 8) {
                    return @bitCast(@as(@Int(.unsigned, @bitSizeOf(T)), @truncate(value)));
                } else {
                    return @bitCast(value);
                }
            } else {
                return if (comptime @bitSizeOf(T) < 8) @truncate(value) else value;
            }
        }

        /// Reads the specified number of bits and returns them as an integer of the given type.
        ///
        /// * `T` - The desired integer type of the return value.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `n <= @bitSizeOf(T)`
        ///
        /// Note that for signed integers, the result is merely bit-cast from an
        /// unsigned integer of the same width as `T`, which will likely not
        /// handle the sign bit as expected. See `takeSignExtended` to properly
        /// handle both widening and preserving the sign of the integer.
        pub fn takeBits(self: *Self, comptime T: type, n: u16) Reader.Error!T {
            @setRuntimeSafety(false);
            assert(n <= @bitSizeOf(T));
            // Use an unsigned integer with a minimum bit-width of 8.
            const Unsigned = @Int(.unsigned, @max(8, @bitSizeOf(T)));

            // Check if already enough bits in the buffer.
            if (n <= self.count) {
                const result = self.removeBits(@intCast(n));
                return bitResult(T, Unsigned, result);
            }

            // Drain bits in the buffer first.
            var bits_used: u16 = self.count;
            var result: Unsigned = self.removeBits(self.count);

            // Read all the full bytes possible and put their bits where they belong
            const bytes_remaining = (n - bits_used) / 8;

            for (0..bytes_remaining) |_| {
                const byte = try self.takeByteRaw();
                switch (endian) {
                    .big => {
                        // shifting u8 by 8 is illegal
                        if (Unsigned == u8) result = 0 else result <<= 8;
                        result |= byte;
                    },
                    .little => {
                        const pos = @as(Unsigned, byte) << @intCast(bits_used);
                        result |= pos;
                    },
                }
                bits_used += 8;
            }

            const bits_remaining = n - bits_used;
            const keep = 8 - bits_remaining;

            if (bits_remaining == 0) {
                // Evenly divisible
                return bitResult(T, Unsigned, result);
            }

            // Partial byte
            const final_byte = try self.takeByteRaw();
            switch (endian) {
                .big => {
                    result <<= @intCast(bits_remaining);
                    result |= final_byte >> @intCast(keep);
                    self.buffer = final_byte & low_bit_mask[keep];
                },
                .little => {
                    const pos = @as(Unsigned, final_byte & low_bit_mask[bits_remaining]) << @intCast(bits_used);
                    result |= pos;
                    self.buffer = final_byte >> @intCast(bits_remaining);
                },
            }

            self.count = @intCast(keep);
            return bitResult(T, Unsigned, result);
        }

        /// Convenience function for removing bits from the appropriate part
        /// of the buffer based on the defined endian.
        ///
        /// * `n` - The number of bits to remove.
        ///
        /// Returns the value of the remove bits.
        fn removeBits(self: *Self, n: u4) u8 {
            @setRuntimeSafety(false);
            if (n == 8) {
                self.count = 0;
                return self.buffer;
            }

            const keep = self.count - n;
            const bits = switch (endian) {
                .big => self.buffer >> @intCast(keep),
                .little => self.buffer & low_bit_mask[n],
            };
            switch (endian) {
                .big => self.buffer &= low_bit_mask[keep],
                .little => self.buffer >>= @intCast(n),
            }

            self.count = keep;
            return bits;
        }

        /// Reads a single byte from current bit position.
        pub fn takeByte(self: *Self) Reader.Error!u8 {
            return self.takeBits(u8, 8);
        }

        /// Reads an integer of the given type from current bit position.
        pub fn takeInt(self: *Self, comptime T: type) Reader.Error!T {
            return self.takeBits(T, @bitSizeOf(T));
        }

        /// Reads the specified number of bits, and returns the value as a
        /// sign-extended integer of the given type.
        ///
        /// * `T` - The signed-integer type to return.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `n > 0`
        /// Asserts that `n <= @bitSizeOf(T)`
        /// Asserts that `T` is a signed integer (comptime).
        ///
        /// Returns the signed-extended integer.
        pub fn takeSignExtended(self: *Self, comptime T: type, n: u16) Reader.Error!T {
            comptime {
                assert(@typeInfo(T) == .int);
                assert(@typeInfo(T).int.signedness == .signed);
            }
            assert(n > 0);
            assert(n < 64);

            if (n <= @bitSizeOf(T)) {
                @branchHint(.likely);
                const Unsigned = @Int(.unsigned, @bitSizeOf(T));
                const Shift = std.math.Log2Int(T);

                const value = try self.takeBits(Unsigned, n);
                // Shift the value to the very top of the 32-bit boundary,
                // then arithmetically right shift it back down to sign-extend.
                const shift_amt: Shift = @intCast(@bitSizeOf(T) - n);
                return @as(T, @bitCast(value << shift_amt)) >> shift_amt;
            } else {
                @branchHint(.unlikely);
                const Shift = std.math.Log2Int(i64);

                const value = try self.takeBits(u64, n);
                // Shift the value to the very top of the 64-bit boundary,
                // then arithmetically right shift it back down to sign-extend.
                const shift_amt: Shift = @intCast(64 - n);
                const extended = @as(i64, @bitCast(value << shift_amt)) >> shift_amt;
                return @intCast(extended);
            }
        }

        /// Reads a UTF-8 encoded integer.
        ///
        /// * `max_bits` - The maximum number of bits to consume before value is overlong.
        ///
        /// Returns the decoded integer.
        pub fn takeUtf8Int(self: *Self, max_bits: u6) ReadUt8Error!u64 {
            const first = try self.takeBits(u8, 8);

            var value: u64 = 0;
            var continuation_count: u3 = undefined;

            if ((first & 0x80) == 0) {
                value = first;
                continuation_count = 0;
            } else if ((first & 0xE0) == 0xC0) {
                value = first & 0x1F;
                continuation_count = 1;
            } else if ((first & 0xF0) == 0xE0) {
                value = first & 0x0F;
                continuation_count = 2;
            } else if ((first & 0xF8) == 0xF0) {
                value = first & 0x07;
                continuation_count = 3;
            } else if ((first & 0xFC) == 0xF8) {
                value = first & 0x03;
                continuation_count = 4;
            } else if ((first & 0xFE) == 0xFC) {
                value = first & 0x01;
                continuation_count = 5;
            } else if (first == 0xFE) {
                value = 0;
                continuation_count = 6;
            } else {
                return error.Utf8OverlongEncoding;
            }

            for (0..continuation_count) |_| {
                const b = try self.takeBits(u8, 8);

                if ((b & 0xC0) != 0x80)
                    return error.Utf8ExpectedContinuation;

                value = (value << 6) | (b & 0x3F);
            }

            // Enforce FLAC limits.
            if (value >= (@as(u64, 1) << max_bits))
                return error.Utf8OverlongEncoding;

            return value;
        }

        /// Reads bits one at a time until the given sentinel is reached,
        /// and returns the number of non-sentinel bits read.
        ///
        /// * `T` - The desired integer type to return the count as.
        /// * `sentinel` - The terminating value.
        ///
        /// Returns the number of leading bits that were not the sentinel.
        pub fn takeUnary(self: *Self, comptime T: type, comptime sentinel: u1) ReadUnaryError!T {
            var count: T = 0;

            while (try self.takeBits(u1, 1) != sentinel) : (count += 1) {
                if (count == std.math.maxInt(T)) {
                    return error.UnaryOverflow;
                }
            }
            return count;
        }

        /// Discards the given number of bits and advanced the read position.
        ///
        /// * `n` - The number of bits to discard.
        pub fn discardBits(self: *Self, n: u16) Reader.Error!void {
            if (n <= self.count) {
                _ = self.removeBits(@intCast(n));
                return;
            }

            var total_bits = n - self.count;
            self.count = 0;
            self.buffer = 0;

            const total_bytes = total_bits / 8;
            try self.child.discardAll(total_bytes);
            total_bits -= (total_bytes * 8);
            // Increment the byte counter
            self.byte_count += total_bytes;
            // Leftover bits
            if (total_bits > 0) {
                _ = try self.takeBits(u8, total_bits);
            }
        }
    };
}

test "BitReader.takeBits (big endian)" {
    const bits = [_]u8{ 0b11001101, 0b00001011 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(.big, false){
        .child = &fixed_reader,
    };

    try expectEqual(1, try bit_reader.takeBits(u2, 1));
    try expectEqual(2, try bit_reader.takeBits(u5, 2));
    try expectEqual(3, try bit_reader.takeBits(u128, 3));
    try expectEqual(4, try bit_reader.takeBits(u8, 4));
    try expectEqual(5, try bit_reader.takeBits(u9, 5));
    try expectEqual(1, try bit_reader.takeBits(u1, 1));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    try expectEqual(0b110011010000101, try bit_reader.takeBits(u15, 15));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    try expectEqual(0b1100110100001011, try bit_reader.takeBits(u16, 16));

    _ = try bit_reader.takeBits(u0, 0);
    try expectError(error.EndOfStream, bit_reader.takeBits(u1, 1));
}

test "BitReader.takeBits (little endian)" {
    const bits = [_]u8{ 0b00011101, 0b10010101 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(.little, false){
        .child = &fixed_reader,
    };

    try expectEqual(1, try bit_reader.takeBits(u2, 1));
    try expectEqual(2, try bit_reader.takeBits(u5, 2));
    try expectEqual(3, try bit_reader.takeBits(u128, 3));
    try expectEqual(4, try bit_reader.takeBits(u8, 4));
    try expectEqual(5, try bit_reader.takeBits(u9, 5));
    try expectEqual(1, try bit_reader.takeBits(u1, 1));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    try expectEqual(0b001010100011101, try bit_reader.takeBits(u15, 15));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    try expectEqual(0b1001010100011101, try bit_reader.takeBits(u16, 16));

    _ = try bit_reader.takeBits(u0, 0);
    try expectError(error.EndOfStream, bit_reader.takeBits(u1, 1));
}

test "BitReader.takeUnary" {
    const bits = [_]u8{ 0b00011101, 0b10010101 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(.big, false){
        .child = &fixed_reader,
    };

    try expectEqual(3, bit_reader.takeUnary(u8, 1));
    try expectEqual(2, bit_reader.takeUnary(u8, 0));
    try expectEqual(2, bit_reader.takeUnary(u8, 0));
    try bit_reader.discardBits(5);
    try expectEqual(0, bit_reader.takeUnary(u8, 1));
    try expectError(error.EndOfStream, bit_reader.takeUnary(u8, 0));
}
