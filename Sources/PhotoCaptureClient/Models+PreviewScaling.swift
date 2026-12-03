import Foundation

extension PhotoCaptureClient {
    /// How the frame photos and movies are cut to sits in the preview. Closed on purpose: a frame either
    /// fits inside the view or covers it.
    public enum PreviewScaling: Sendable, Equatable {
        /// The whole frame shows, as wide as the view, and the picture around it is dimmed.
        case fit
        /// The frame is scaled up until it covers the view; its parts past the view's edges are not shown.
        case fill
    }
}
