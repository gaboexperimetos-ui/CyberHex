const std = @import("std");
const assert = std.debug.assert;
const Reader = std.Io.Reader;
const Endian = std.builtin.Endian;

/// Error set used when decoding unary encoded integers.
pub const ReadUnaryError = error{
    Overflow,
} || Reader.Error;

/// A wrapper for a `std.Io.Reader` that can read at the bit granularity.
///
/// * `Buffer` - The integer type to use for a buffer.
/// * `endian` - The endianness of the source data.a
///
/// It is recommended that `Buffer` is greater or equal to the maximum number of bits you
/// will be reading at any given time. `u64` is a good general size for most use-cases.
pub fn BitReader(comptime Buffer: type, comptime endian: Endian) type {
    // Ensure buffer is valid integer type.
    comptime switch (@typeInfo(Buffer)) {
        .int => |int| {
            if (int.bits < 8) @compileError("Buffer must be 8-bits or more");
            if (int.signedness != .unsigned) @compileError("Buffer must be unsigned");
        },
        else => @compileError("Expected integer type, found " ++ @typeName(Buffer)),
    };

    return struct {
        const Self = @This();
        /// The integer type for the maximum bits that can be read at a time.
        const Shift = std.math.Log2Int(Buffer);

        /// The underlying reader providing the data source.
        source: *Reader,
        /// A buffer containing unconsumed bits.
        buffer: Buffer = 0,
        /// The number of valid bits in the buffer.
        count: u16 = 0,

        /// Discards bits until the reader is aligned on a byte.
        /// Does nothing if already aligned.
        ///
        /// This *MUST* be called after reading directly from the underlying reader.
        pub inline fn alignToByte(self: *Self) void {
            self.buffer = 0;
            self.count = 0;
        }

        // Helper to return the result value back in the compatible type.
        //
        // * `T` - The type specified by the user.
        // * `Unsigned` - The internal unsigned type used for operations
        // * `result` - The read value in its internal type.
        inline fn bitResult(comptime T: type, comptime Unsigned: type, result: Unsigned) T {
            if (comptime @typeInfo(T).int.signedness == .signed) {
                if (comptime @bitSizeOf(T) < 8) {
                    return @bitCast(@as(@Int(.unsigned, @bitSizeOf(T)), @truncate(result)));
                } else {
                    return @bitCast(result);
                }
            } else {
                return if (comptime @bitSizeOf(T) < 8) @truncate(result) else result;
            }
        }

        /// Refills the buffer with new bits.
        fn refill(self: *Self, comptime peek: bool) Reader.Error!void {
            var bytes: []u8 = &.{};
            var max = (@bitSizeOf(Buffer) - self.count) / 8;

            // Try to read maximum bytes that can be read, decrementing each time EOF is reached.
            while (max > 0) : (max -= 1) {
                bytes = self.source.peek(max) catch |err| switch (err) {
                    error.EndOfStream => continue,
                    // Gracefully catch EOF at stream tail
                    else => return err,
                };
                break;
            } else return error.EndOfStream;

            for (bytes) |b| {
                switch (comptime endian) {
                    .big => self.buffer = (self.buffer << 8) | b,
                    .little => self.buffer |= @as(Buffer, b) << @intCast(self.count),
                }
                self.count += 8;
            }

            if (!peek) self.source.toss(bytes.len);
        }

        /// Reads the specified number of bits from the stream, and returns it as an integer of type `T`.
        ///
        /// * `T` - The integer type to return.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `@bitSizeOf(T) >= n`.
        ///
        /// See also:
        ///     * [takeBitsSignExtended]
        pub fn takeBits(self: *Self, comptime T: type, n: u16) Reader.Error!T {
            return self.takeBitsInternal(T, n, false);
        }

        /// Peeks the specified number of bits from the stream, and returns it as an integer of type `T`.
        /// Does not advance the stream position or consume the bits.
        ///
        /// * `T` - The integer type to return.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `@bitSizeOf(T) >= n`.
        /// Asserts that `n <= @bitSizeOf(Buffer)`.
        ///
        /// See also:
        ///     * [takeBitsSignExtended]
        pub fn peekBits(self: *Self, comptime T: type, n: u16) Reader.Error!T {
            const buffer = self.buffer;
            const count = self.count;
            defer {
                self.buffer = buffer;
                self.count = count;
            }
            return self.takeBitsInternal(T, n, true);
        }

        /// Reads the specified number of bits from the stream, and returns it as an integer of type `T`.
        ///
        /// * `T` - The integer type to return.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `@bitSizeOf(T) >= n`.
        ///
        /// See also:
        ///     * [takeBitsSignExtended]
        fn takeBitsInternal(self: *Self, comptime T: type, n: u16, comptime peek: bool) Reader.Error!T {
            if (n == 0) return 0;
            assert(n <= @bitSizeOf(T));
            if (comptime peek) {
                // Cannot peek more than the buffer size.
                assert(n <= @bitSizeOf(Buffer));
            }

            const Unsigned = @Int(.unsigned, @max(8, @bitSizeOf(T)));
            var result: Unsigned = 0;

            // The buffer is large enough to contain the entire value.
            if (n <= @bitSizeOf(Buffer)) {
                @branchHint(.likely);

                if (self.count < n) {
                    try self.refill(peek);
                    if (self.count < n) return error.EndOfStream;
                }

                const mask: Buffer = if (n == @bitSizeOf(Buffer))
                    std.math.maxInt(Buffer)
                else
                    (@as(Buffer, 1) << @intCast(n)) - 1;

                switch (comptime endian) {
                    .big => {
                        const shift: Shift = @intCast(self.count - n);
                        result = @intCast((self.buffer >> shift) & mask);
                    },
                    .little => {
                        result = @intCast(self.buffer & mask);
                        self.buffer >>= @intCast(n);
                    },
                }

                self.count -= n;
            } else {
                // Looping path to read until result integer is filled.
                var bits_read: u16 = 0;

                while (bits_read < n) {
                    if (self.count == 0) {
                        try self.refill(peek);
                        if (self.count == 0) return error.EndOfStream;
                    }

                    const bits_needed = n - bits_read;
                    const chunk_bits = @min(bits_needed, self.count);

                    // Chunk comes back typed as `Buffer`
                    const chunk = try self.takeBits(
                        Buffer,
                        chunk_bits,
                    );

                    switch (comptime endian) {
                        .big => {
                            result <<= @intCast(chunk_bits);
                            result |= @intCast(chunk);
                        },
                        .little => {
                            result |= @as(Unsigned, @intCast(chunk)) << @intCast(bits_read);
                        },
                    }
                    bits_read += chunk_bits;
                }
            }

            return bitResult(T, Unsigned, result);
        }

        /// Reads a single byte unaligned from the current bit position.
        pub fn takeByte(self: *Self) Reader.Error!u8 {
            return self.takeBits(u8, 8);
        }

        /// Reads an integer unaligned from the current bit position.
        ///
        /// * `T` - The integer type to read.
        pub fn takeInt(self: *Self, comptime T: type) Reader.Error!T {
            return self.takeBits(T, @bitSizeOf(T));
        }

        /// Reads a boolean (1-bit) from the current bit position.
        pub inline fn takeBool(self: *Self) Reader.Error!bool {
            return try self.takeBits(u8, 1) != 0;
        }

        /// Reads the specified number of bits from the stream, and returns it as a signed integer of type `T`,
        /// performing sign extension on it.
        ///
        /// * `T` - The integer type to return.
        /// * `n` - The number of bits to read.
        ///
        /// Asserts that `@bitSizeOf(T) >= n`.
        /// Asserts that `T` is a signed integer type.
        ///
        /// See also:
        ///     * [takeBitsSignExtended]
        pub fn takeBitsSignExtended(self: *Self, comptime T: type, n: u16) Reader.Error!T {
            assert(n > 0);
            assert(n <= @bitSizeOf(T));

            comptime {
                assert(@typeInfo(T) == .int);
                assert(@typeInfo(T).int.signedness == .signed);
            }

            const Unsigned = @Int(.unsigned, @bitSizeOf(T));

            const value = try self.takeBits(Unsigned, n);
            // Shift the value to the very top of the boundary,
            // then arithmetically right shift it back down to sign-extend.
            const shift_amt: Shift = @intCast(@bitSizeOf(T) - n);
            return @as(T, @bitCast(value << shift_amt)) >> shift_amt;
        }

        /// Reads an unary-encoded integer from the stream.
        ///
        /// * `T` - The integer type to return the value as.
        /// * `sentinel` - The terminating value.
        pub fn takeUnary(self: *Self, comptime T: type, sentinel: u1) ReadUnaryError!T {
            var count: T = 0;

            while (try self.takeBits(u1, 1) != sentinel) : (count += 1) {
                if (count == std.math.maxInt(T)) {
                    return error.UnaryOverflow;
                }
            }
            return count;
        }

        /// Discards the given number of bits.
        ///
        /// * `n` - The number of bits to discard.
        pub fn discardBits(self: *Self, n: u16) Reader.Error!void {
            var remaining = n;

            // Discard out of the current local buffer cache first
            if (remaining <= self.count) {
                _ = try self.takeBits(u64, @intCast(remaining));
                return;
            }

            remaining -= self.count;
            self.alignToByte();

            // Skip wholesale byte blocks cleanly via the underlying stream pointer
            const whole_bytes = remaining / 8;
            if (whole_bytes > 0) {
                try self.source.discardAll(whole_bytes);
                remaining -= whole_bytes * 8;
            }

            // Mop up remaining unaligned bits
            if (remaining > 0) {
                _ = try self.takeBits(u8, @intCast(remaining));
            }
        }
    };
}

test "BitReader (big endian)" {
    const bits = [_]u8{ 0b11001101, 0b00001011 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(u64, .big){ .source = &fixed_reader };

    const expectEqual = std.testing.expectEqual;
    const expectError = std.testing.expectError;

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

test "BitReader (little endian)" {
    const bits = [_]u8{ 0b00011101, 0b10010101 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(u64, .little){ .source = &fixed_reader };

    const expectEqual = std.testing.expectEqual;
    const expectError = std.testing.expectError;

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

test "BitReader peeking (big endian)" {
    const bits = [_]u8{ 0b11001101, 0b00001011 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(u64, .big){ .source = &fixed_reader };

    const expectEqual = std.testing.expectEqual;
    const expectError = std.testing.expectError;

    try expectEqual(1, try bit_reader.peekBits(u2, 1));
    try expectEqual(1, try bit_reader.peekBits(u2, 1));

    try expectEqual(1, try bit_reader.takeBits(u2, 1)); // takes 0b1

    try expectEqual(2, try bit_reader.peekBits(u5, 2));
    try expectEqual(2, try bit_reader.takeBits(u5, 2));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    bit_reader.buffer = 0;

    try expectEqual(0b110011010000101, try bit_reader.peekBits(u15, 15));
    try expectEqual(0b110011010000101, try bit_reader.takeBits(u15, 15));

    _ = try bit_reader.peekBits(u0, 0);
    try expectError(error.EndOfStream, bit_reader.peekBits(u2, 2));
}

test "BitReader peeking (little endian)" {
    const bits = [_]u8{ 0b00011101, 0b10010101 };
    var fixed_reader: Reader = .fixed(&bits);
    var bit_reader = BitReader(u64, .little){ .source = &fixed_reader };

    const expectEqual = std.testing.expectEqual;
    const expectError = std.testing.expectError;

    try expectEqual(1, try bit_reader.peekBits(u2, 1));
    try expectEqual(1, try bit_reader.peekBits(u2, 1));

    try expectEqual(1, try bit_reader.takeBits(u2, 1)); // takes bottom bit 0b1

    try expectEqual(2, try bit_reader.peekBits(u5, 2));
    try expectEqual(2, try bit_reader.takeBits(u5, 2));

    fixed_reader.seek = 0;
    bit_reader.count = 0;
    bit_reader.buffer = 0;

    try expectEqual(0b001010100011101, try bit_reader.peekBits(u15, 15));
    try expectEqual(0b001010100011101, try bit_reader.takeBits(u15, 15));

    _ = try bit_reader.peekBits(u0, 0);
    try expectError(error.EndOfStream, bit_reader.peekBits(u2, 2));
}
