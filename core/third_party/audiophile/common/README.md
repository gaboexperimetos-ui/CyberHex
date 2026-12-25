# common

Provides basic types and functionality that is shared across the `audiophile` ecosystem.
This repository exists for the sole purpose of eliminating code duplication.

## Types

- `SeekImpl` - Optional type for users to provide in order to enable support for seeking.
- `ChannelLayout` - Enumeration describing the common 1-8 channel layouts and how they map to physical speakers.
- `BitReader` - Provides a wrapper over `std.Io.Reader` for reading at the bit granularity.

## Namespaces

- `pcm` - Provides a collection of tooling for reading, writing, and transforming raw PCM samples, which can be chained together in linear pipeline of buffers without allocation, and leveraging SIMD wherever it is prudent to do so.

  * endian-aware reading of generic raw samples from a `std.Io.Reader` 
  * endian-aware writing of generic raw samples to a `std.Io.Writer` 
  * interleave/deinterleave
  * sample conversion (i.e. signed 16-bit to 32-bit float, etc)
  * channel mixing (upscale/downscale to more/less channels)

  ## Utility Functions

- `frameToDuration` - Convert a frame offset to a `std.Io.Duration`.
- `durationToFrame` - Convert a `std.Io.Duration` to a frame offset.

