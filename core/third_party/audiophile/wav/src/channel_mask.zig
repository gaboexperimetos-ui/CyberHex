/// Speaker channel assignment for multichannel audio streams.
///
/// Each field corresponds to a single speaker position defined by the
/// `dwChannelMask` member of `WAVEFORMATEXTENSIBLE`. A set bit indicates that
/// the corresponding channel is present in the stream.
///
/// The mask describes the intended speaker layout independently of the order
/// in which samples are stored. Formats that support channel masks should map
/// their channel data to these speaker positions.
///
/// Reserved bits must remain zero.
pub const ChannelMask = packed struct(u32) {
    /// Front left speaker.
    front_left: bool = false,
    /// Front right speaker.
    front_right: bool = false,
    /// Front center speaker.
    front_center: bool = false,
    /// Low-frequency effects (LFE) channel.
    low_frequency: bool = false,
    /// Back left (rear left) speaker.
    back_left: bool = false,
    /// Back right (rear right) speaker.
    back_right: bool = false,
    /// Front left-of-center speaker.
    front_left_of_center: bool = false,
    /// Front right-of-center speaker.
    front_right_of_center: bool = false,
    /// Back center (rear center) speaker.
    back_center: bool = false,
    /// Side left speaker.
    side_left: bool = false,
    /// Side right speaker.
    side_right: bool = false,
    /// Top center speaker.
    top_center: bool = false,
    /// Top front left speaker.
    top_front_left: bool = false,
    /// Top front center speaker.
    top_front_center: bool = false,
    /// Top front right speaker.
    top_front_right: bool = false,
    /// Top back left speaker.
    top_back_left: bool = false,
    /// Top back center speaker.
    top_back_center: bool = false,
    /// Top back right speaker.
    top_back_right: bool = false,
    /// Reserved. Must be zero.
    _: u14 = 0,
};
