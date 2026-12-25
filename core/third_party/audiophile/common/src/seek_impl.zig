const std = @import("std");
const Reader = std.Io.Reader;
const FileReader = std.Io.File.Reader;

/// Implements seek/tell operations for a generic `std.Io.Reader` by
/// either indicating its underlying source or providing an implementation.
pub const SeekImpl = union(enum) {
    /// Error set used for seek operations.
    pub const Error = error{
        /// A supported seek operation failed.
        /// This is a generic catch-all error when other errors do not apply.
        SeekFailed,
        /// The specified seek offset would result in a position outside the bounds of the stream.
        OutOfBounds,
        /// The stream does not support seek operations.
        Unsupported,
    };
    /// Indicates that the provided `std.Io.Reader` is a pointer to a
    /// reader created with `std.Io.Reader.fixed`.
    fixed,
    /// Indicates that the provided `std.Io.Reader` is a pointer to
    /// the `interface` field of a `std.Io.File.Reader`;
    file,
    /// A set of callbacks that will be invoked with a context to provide
    /// the necessary logic to seek the underlying stream.
    ///
    /// Any field set to `null` indicates that functionality is unsupported.
    virtual: struct {
        /// The context pointer that will be passed to functions.
        context: ?*anyopaque,
        /// Function that implements byte seeking capabilities for the stream.
        ///
        /// * `context` - The provided context pointer.
        /// * `reader` - A pointer to the generic `std.Io.Reader` to seek.
        /// * `offset` - The absolute offset the reader should seek to.
        seekTo: ?*const fn (context: ?*anyopaque, reader: *Reader, offset: u64) error{ SeekFailed, OutOfBounds }!void,
        /// Function that implements getting the current byte position in the stream.
        ///
        /// * `context` - The provided context pointer.
        /// * `reader` - A pointer to the generic `std.Io.Reader` to query.
        getPos: ?*const fn (context: ?*anyopaque, reader: *Reader) error{SeekFailed}!u64 = null,
        /// Function that implements getting the end byte length of the stream.
        ///
        /// * `context` - The provided context pointer.
        /// * `reader` - A pointer to the generic `std.Io.Reader` to query.
        getEndPos: ?*const fn (context: ?*anyopaque, reader: *Reader) error{SeekFailed}!u64 = null,
    },

    /// Seeks the position of the given `reader` to the absolute byte `offset`.
    ///
    /// * `reader` - A pointer to the generic `std.Io.Reader` to seek.
    /// * `offset` - The absolute byte offset to seek to.
    pub fn seekTo(self: SeekImpl, reader: *Reader, offset: u64) Error!void {
        return switch (self) {
            .fixed => {
                if (offset > reader.buffer.len) return error.OutOfBounds;
                reader.seek = @intCast(offset);
            },
            .file => blk: {
                const fr: *FileReader = @fieldParentPtr("interface", reader);
                break :blk fr.seekTo(offset) catch |err| switch (err) {
                    error.EndOfStream => error.OutOfBounds,
                    else => error.SeekFailed,
                };
            },
            .virtual => |vio| if (vio.seekTo) |func| {
                try func(vio.context, reader, offset);
            } else error.Unsupported,
        };
    }

    /// Seeks the position of the given `reader` to an `offset` relative to its current position.
    ///
    /// * `reader` - A pointer to the generic `std.Io.Reader` to seek.
    /// * `offset` - The relative byte offset to seek to.
    pub fn seekBy(self: SeekImpl, reader: *Reader, offset: i64) Error!void {
        // No-op if stream position isn't moved
        if (offset == 0) return;

        // Compute the absolute position
        var pos = try self.getPos(reader);
        if (offset > 0) {
            pos += @intCast(offset);
        } else if (offset > 0) {
            const abs: u64 = @intCast(@abs(offset));
            if (abs > pos) return error.OutOfBounds;
            pos -= abs;
        }

        // Seek using absolute position
        try self.seekTo(reader, pos);
    }

    /// Seeks the position of the given `reader` to an `offset` relative to its end position.
    ///
    /// * `reader` - A pointer to the generic `std.Io.Reader` to seek.
    /// * `offset` - The relative byte offset to seek to.
    pub fn seekFromEnd(self: SeekImpl, reader: *Reader, offset: i64) Error!void {
        if (offset > 0) return error.SeekFailed;

        const end = try self.getEndPos(reader);
        const abs: u64 = @intCast(@abs(offset));
        if (abs > end) return error.OutOfBounds;
        try self.seekTo(reader, end - abs);
    }

    /// Returns the logical read position of the given `reader`.
    ///
    /// * `reader` - A pointer to the generic `std.Io.Reader` to query.
    pub fn getPos(self: SeekImpl, reader: *Reader) Error!u64 {
        return switch (self) {
            .fixed => reader.seek,
            .file => blk: {
                const fr: *FileReader = @fieldParentPtr("interface", reader);
                break :blk fr.logicalPos();
            },
            .virtual => |custom| if (custom.getPos) |func| blk: {
                break :blk func(custom.context, reader);
            },
        };
    }

    /// Returns the logical end position (length) of the given `reader`.
    ///
    /// * `reader` - A pointer to the generic `std.Io.Reader` to query.
    pub fn getEndPos(self: SeekImpl, reader: *Reader) Error!u64 {
        return switch (self) {
            .fixed => reader.buffer.len,
            .file => blk: {
                const fr: *FileReader = @fieldParentPtr("interface", reader);
                break :blk fr.getSize() catch return error.SeekFailed;
            },
            .virtual => |vio| if (vio.getEndPos) |func| blk: {
                break :blk func(vio.context, reader);
            } else error.Unsupported,
        };
    }
};
