const std = @import("std");

pub const DataLengthError = error{
    /// The length of a metadata block is not equal to its stated size.
    IncorrectDataLength,
};

pub fn validateAndAdd(current: *usize, amount: usize, maximum: usize) DataLengthError!void {
    current.* += amount;
    if (current.* > maximum) {
        // std.debug.print("IncorrectDataLength: actual={}, expected={}, diff={}\n", .{
        //     current.*,
        //     maximum,
        //     current.* - maximum,
        // });
        return error.IncorrectDataLength;
    }
}
