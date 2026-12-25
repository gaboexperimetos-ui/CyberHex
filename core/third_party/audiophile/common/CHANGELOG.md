# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [v1.0.0](https://codeberg.org/audiophile/common/src/tag/v1.0.0) - 2026-06-28

Initial release with a few basic shared types and helpers for manipulating raw PCM samples.

### Added

- `SeekImpl` type
- `Channellayout` type
- `BitReader` type
- `pcm` namespace with the following stages:
  * `Source` (reader)
  * `Sink` (writer)
  * `Convert` (sample conversion)
  * `Interleave` (planar and separate)
  * `Deinterleave` (planar and separate)
  * `StereoToMono` (specialized with SIMD)
  * `ChannelMix` (arbitrary layout-to-layout mixing)

## master - TBA

### Added
- `frameToDuration` function
- `durationToFrame` function
- `BitReader.takeBool` function
- `BitReader.peekBits` function
- `VorbisComment` type

### Modified
- `BitReader.child` renamed to `BitReader.source`
