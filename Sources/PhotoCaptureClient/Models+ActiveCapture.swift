import Foundation

extension PhotoCaptureClient {
    /// What the camera actually runs now, after every best-effort fallback — to compare with what was asked.
    public struct ActiveCapture: Sendable, Equatable {
        /// The active format's frame, in the sensor's landscape orientation.
        public var width: Int
        public var height: Int
        public var framesPerSecond: Int
        public var isHDREnabled: Bool
        public var isVideoMode: Bool
        /// The movie connection's stabilization; `nil` outside video mode.
        public var stabilization: VideoStabilization?
        /// The codec movies are written with; `nil` outside video mode.
        public var codec: VideoCodec?
        /// Whether a microphone is attached, so movies have sound.
        public var recordsAudio: Bool

        public init(
            width: Int,
            height: Int,
            framesPerSecond: Int,
            isHDREnabled: Bool = false,
            isVideoMode: Bool = false,
            stabilization: VideoStabilization? = nil,
            codec: VideoCodec? = nil,
            recordsAudio: Bool = false
        ) {
            self.width = width
            self.height = height
            self.framesPerSecond = framesPerSecond
            self.isHDREnabled = isHDREnabled
            self.isVideoMode = isVideoMode
            self.stabilization = stabilization
            self.codec = codec
            self.recordsAudio = recordsAudio
        }
    }
}
