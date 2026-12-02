import Foundation

// MARK: - Lens

extension PhotoCaptureClient {
    /// Which back camera the session runs on. Closed on purpose: each case is a hardware camera type.
    public enum Lens: Sendable, Equatable {
        /// The depth-capable virtual camera (LiDAR / dual / dual-wide) when the device has one — it gives
        /// depth and seamless lens switching, but cannot take manual white balance.
        case automatic
        /// The main wide-angle camera on its own: no depth, but every manual control (ISO, shutter,
        /// white balance) works.
        case wide
        /// The ultra-wide camera, about 0.5x; the main camera stands in on a device without one.
        case ultraWide
        /// The telephoto camera, 2x or more; the main camera stands in on a device without one.
        case telephoto
    }
}
