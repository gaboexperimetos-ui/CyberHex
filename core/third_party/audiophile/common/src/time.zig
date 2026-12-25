const std = @import("std");
const assert = std.debug.assert;
const Duration = std.Io.Duration;
const ns_per_s = std.time.ns_per_s;

/// Computes the duration of the given number of frames and sample rate.
///
/// * `frame`: The frame index/number of frames.
/// * `sample_rate`: The playback frequency in frames per second (Hz).
///
/// Returns the Duration representation of the frames.
pub fn frameToDuration(frame: u64, sample_rate: u32) Duration {
    // Early-out for a zero input.
    if (frame == 0 or sample_rate == 0) return .zero;

    // Just in case we are playing one of our favorite +500 year long songs.
    const total_ns = std.math.mul(u64, frame, ns_per_s) catch {
        // Fallback if integer math overflows
        const float_frames: f64 = @floatFromInt(frame);
        const float_rate: f64 = @floatFromInt(sample_rate);
        const ns_val = (float_frames / float_rate) * @as(f64, @floatFromInt(ns_per_s));
        return .fromNanoseconds(@intFromFloat(ns_val));
    };

    return .fromNanoseconds(total_ns / sample_rate);
}

/// Computes the number of frames for a duration.
///
/// * `duration`: The amount of time.
/// * `sample_rate`: The playback frequency in frames per second (Hz).
///
/// Returns the frame index/number of whole frames.
pub fn durationToFrame(duration: Duration, sample_rate: u32) u64 {
    if (duration.nanoseconds == 0 or sample_rate == 0) return 0;

    const intermediate = std.math.mul(i96, duration.nanoseconds, sample_rate) catch {
        @branchHint(.unlikely);
        // Fallback if integer math overflows
        const float_ns = @as(f64, @floatFromInt(duration.nanoseconds));
        const float_rate = @as(f64, @floatFromInt(sample_rate));
        const float_ns_per_s = @as(f64, @floatFromInt(ns_per_s));
        return @intFromFloat((float_ns * float_rate) / float_ns_per_s);
    };

    assert(intermediate >= 0);
    return std.math.divCeil(u64, @intCast(intermediate), ns_per_s) catch unreachable;
}
