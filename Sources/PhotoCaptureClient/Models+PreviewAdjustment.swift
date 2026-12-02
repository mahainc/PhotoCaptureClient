import Foundation

// MARK: - PreviewAdjustment

extension PhotoCaptureClient {
    /// A tonal adjustment the live preview (and the histogram reading it) can apply, each set in
    /// `-1...1` with `0` neutral. Closed on purpose: every case is a term of the preview filter shader,
    /// so a new one needs shader work, not just a new value.
    public enum PreviewAdjustment: Sendable, Hashable, CaseIterable {
        /// Lifts or lowers every tone evenly.
        case brightness
        /// Spreads tones away from (or pulls them toward) mid-grey.
        case contrast
        /// Pushes colours more vivid, or toward grey.
        case saturation
        /// Brightens or darkens only the light tones.
        case highlights
        /// Brightens or darkens only the dark tones.
        case shadows
    }
}
