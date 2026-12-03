import Foundation

extension PhotoCaptureClient {
    /// How video mode records. Every setting is best effort: the camera takes the nearest its hardware
    /// offers (a lower resolution, standard stabilization, no HDR) rather than failing.
    public struct VideoSettings: Sendable, Equatable {
        public var resolution: VideoResolution
        public var aspectRatio: VideoAspectRatio
        public var codec: VideoCodec
        public var stabilization: VideoStabilization
        public var isHDREnabled: Bool
        public var recordsAudio: Bool

        public init(
            resolution: VideoResolution = .fullHD,
            aspectRatio: VideoAspectRatio = .widescreen,
            codec: VideoCodec = .hevc,
            stabilization: VideoStabilization = .standard,
            isHDREnabled: Bool = false,
            recordsAudio: Bool = true
        ) {
            self.resolution = resolution
            self.aspectRatio = aspectRatio
            self.codec = codec
            self.stabilization = stabilization
            self.isHDREnabled = isHDREnabled
            self.recordsAudio = recordsAudio
        }
    }

    /// The frame height a movie aims for. Closed on purpose: each case is a format the search targets.
    public enum VideoResolution: Sendable, Equatable {
        case hd
        case fullHD
        case ultraHD
    }

    /// The frame's shape. Closed on purpose: each case is a family of camera formats.
    public enum VideoAspectRatio: Sendable, Equatable {
        /// 16:9.
        case widescreen
        /// 4:3, the sensor's own shape.
        case standard
    }

    /// The compression a movie is written with.
    public enum VideoCodec: Sendable, Equatable {
        /// Smaller files; plays on Apple devices from 2017 on.
        case hevc
        /// Larger files; plays nearly everywhere.
        case h264
    }

    /// How strongly the camera steadies a movie; stronger crops more.
    public enum VideoStabilization: Sendable, Equatable {
        case off
        case standard
        case cinematic
    }
}
