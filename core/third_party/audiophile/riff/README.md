# riff

A zero-allocation, stream-oriented parser for structural multimedia containers. It provides a generic, un-opinionated engine to safely traverse and isolate chunk layouts across the **RIFF/IFF** file ecosystem without loading entire payloads into memory.

## Features

* **Zero Allocation:** Operates entirely on stream cursors and user-provided stack/heap buffers.
* **Format Agnostic:** Treats layout symmetrically across Big-Endian and Little-Endian boundaries.
* **Clean Domain Separation:** Focuses exclusively on file structure layout; interpreting data schemas (like audio decoding or text metadata parsing) is completely deferred to your application logic.

## Supported Container Formats

The library handles all structural variations of the classic Interchange File Format (IFF) architecture:

| Format / Profile | Endianness | Common Target Extensions |
| :--- | :--- | :--- |
| **RIFF** | Little-Endian | `.wav`, `.avi`, `.webp` |
| **RIFX** | Big-Endian | `.wav` (Big-Endian variant) |
| **RF64** | Little-Endian | `.wav` (EBU standard for files > 4GB) |
| **FORM** | Big-Endian | `.aif`, `.aiff`, `.iff` |
| **WAVE64** | Little-Endian | `.w64` (Sony standard for files > 4GB) |

## Installation

Add `riff` to your `build.zig.zon` dependencies:

```zig
.dependencies = .{
    .riff = .{
        .url = "https://codeberg.org/audiophile/riff/archive/v2.0.0.tar.gz",
        // .hash = "...",
    },
},
```

Expose the module in your `build.zig`:

```zig
const riff = b.dependency("riff", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("riff", riff.module("riff"));
```

## Quick Start

The core workflow involves initializing a `Demuxer` on an active stream, iterating through top-level chunks, and cleanly spawning a sub-isolated `List` type when a nested collection container is encountered.

```zig
const std = @import("std");
const riff = @import("riff");

pub fn main(init: std.process.Init) !void {
    // Boilerplate to open a file and initialize/cleanup its reader
    const io = init.io;
    const cwd = std.Io.Dir.cwd();
    const file = try cwd.openFile(io, "filename.wav", .{});
    defer file.close(io);
    var file_buffer: [4096]u8 = undefined;
    var reader = file.reader(io, &file_buffer);

    // Initialize the demuxer to read the chunks of the container
    var buffer: [4096]u8 = undefined;
    var demuxer = try riff.Demuxer.init(&reader.interface, &buffer);

    // Iterate the chunks of the container
    while (try demuxer.next()) |chunk| {
        // Print child chunk
        std.debug.print("{f}\n", .{chunk.id});

        // Process chunk
        var limited: Reader.Limited = chunk.payload(reader, &.{});
        
        // TODO: Process chunk payload

        // Ensure chunk is fully consumed, leaving reader aligned to next chunk
        _ = try limited.interface.discardRemaining();
        try reader.discardAll(chunk.padding);
    }
}
```

## API Reference

### `Demuxer`
The top-level stream coordinator. It reads the file header to establish the byte-ordering flavor and acts as a layout engine over the root chunks.

* `pub fn init(reader: *std.Io.Reader, buffer: []u8) !Demuxer`  
  Initializes the parser from any active `std.Io.Reader` interface. Parses the root magic header (`RIFF`, `FORM`, etc.) to self-configure.
* `pub fn next(self: *Demuxer) !?Chunk`  
  Advances the stream cursor to the next valid chunk header. Returns `null` when the stream is exhausted.

## License

This project is licensed under the [MIT License](LICENSE).
