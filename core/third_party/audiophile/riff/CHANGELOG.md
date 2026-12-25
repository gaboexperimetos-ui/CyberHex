# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-06-25

### Added
- **RIFF Demuxer**: Initial full implementation of the demuxer

## 2.0.0 - 2026-07-03

This is a fundamental structure change in how the library works.

In practice, a `Chunk` being passed around by pointer and carrying around its own `std.Io.Reader.Limited` creates lifetime problems. It likewise makes seeking overly complicated and impossible to do so directly, as the "parent" readers need to be reconstructed as well. For example, when parsing a WAVE/AIFF file, the metadata often follows the sample data in the file, so it is not uncommon to skip the sample data, read the metadata, and then return to that position, but this is impossible to with the rigid structure in v1.0. While it makes handling positioning within the iterator much simpler, the pointer is not stable and is a footgun waiting to happen, as well as introduces additional layers of buffering for each sub-reader.

This version makes chunks "dumb" and only contain POD types describing their absolute/relative offsets and size. The top-level reader passed by the user is always the source used for read operations, and the responsibility of ensuring each chunk is fully consumed is now that of the user. The use of `std.Io.Reader.Limited` make this trivial, and provides the safety against over-reads that the original version offered, it is just not rigidly being decided for you.

### Added
- Fields added to `Chunk` describing its absolute position and payload position in stream
- `FourCC.toLower` to create lowercase variant of ASCII FourCC value
- `FourCC.toUpper` to create uppercase variant of ASCII FourCC value
- `ChunkHeader.empty` as a singleton `ChunkHeader` instance
- `Chunk.empty` as a singleton `Chunk` instance

### Removed
- `Limited` reader from chunks
- `Chunk.init` 
- `List` type
- `ChunkIterator` type

### Changed
- `Chunk.payload` is now a function that returns a `std.Io.Reader.Limited`, not as field containing an unstable reference
- `Demuxer.InitError` is now public type
