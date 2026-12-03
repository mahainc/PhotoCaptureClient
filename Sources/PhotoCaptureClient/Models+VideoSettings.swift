import Foundation

extension PhotoCaptureClient {
    /// How video mode records. Every setting is best effort: the camera takes the nearest its hardware
    /// offers (a lower resolution, standard stabilization, no HDR) rather than failing.
    public struct VideoSettings: Sendable, Equatable {
        public var resolution: VideoResolution
        /// The shape movies are cut to; any shape works, cut from the camera format nearest it.
        public var aspectRatio: AspectRatio
        public var codec: VideoCodec
        public var stabilization: VideoStabilization
        public var isHDREnabled: Bool
        public var recordsAudio: Bool

        public init(
            resolution: VideoResolution = .fullHD,
            aspectRatio: AspectRatio = .widescreen,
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

extension PhotoCaptureClient.VideoSettings {
    /// The camera format shape movies of `aspectRatio` are cut from: 16:9 for any shape wider than 4:3,
    /// the sensor's own 4:3 otherwise, so the cut throws away as little as it can.
    public var sourceAspectRatio: PhotoCaptureClient.AspectRatio {
        let isWiderThanSensor = aspectRatio.longToShort > PhotoCaptureClient.AspectRatio.standard.longToShort
        return isWiderThanSensor ? .widescreen : .standard
    }

    /// The format height, in rows, the camera looks for: the tallest format of `sourceAspectRatio` at or below
    /// it is taken.
    public var targetHeight: Int {
        switch resolution {
            case .hd: 720
            case .fullHD: 1080
            case .ultraHD: sourceAspectRatio == .widescreen ? Self.ultraHDWidescreenHeight : Self.fullSensorHeight
        }
    }

    /// The rows of a 3840 × 2160 frame.
    private static let ultraHDWidescreenHeight = 2160
    /// The rows of the sensor's full 4032 × 3024 frame, the tallest 4:3 movie format.
    private static let fullSensorHeight = 3024
}
