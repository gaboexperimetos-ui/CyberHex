/// Audio sample encoding used by WAVE, AIFF, and AIFF-C files.
///
/// This describes how individual audio samples are represented within the
/// container. It is independent of the sample bit depth, channel count,
/// sample rate, or endianness.
///
/// Supported encodings include uncompressed linear PCM, IEEE floating-point,
/// G.711 logarithmic PCM (A-law and μ-law), and common ADPCM variants used by
/// WAVE and AIFF-C. :contentReference[oaicite:0]{index=0}
pub const Encoding = enum {
    /// The encoding is unknown or unsupported.
    unknown,
    /// Linear pulse-code modulation (integer PCM).
    pcm_linear,
    /// IEEE 32- or 64-bit floating-point PCM.
    pcm_float,
    /// ITU-T G.711 A-law logarithmic PCM.
    alaw,
    /// ITU-T G.711 μ-law logarithmic PCM.
    mulaw,
    /// Microsoft Adaptive Differential PCM.
    ms_adpcm,
    /// IMA/DVI Adaptive Differential PCM.
    ima_adpcm,
};
