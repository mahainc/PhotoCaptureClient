import Foundation

extension PhotoCaptureClient {
    /// The shape photos and movies are cut to, as long side to short side, whichever way the phone is held.
    /// Open: a shape a platform asks for is one more `static let`, since every shape is a centred crop of
    /// what the camera delivers.
    public struct AspectRatio: Sendable, Hashable {
        public let long: Int
        public let short: Int

        /// The shape `long` by `short`; the two are swapped when given the other way round.
        public init(
            long: Int,
            short: Int
        ) {
            self.long = max(long, short)
            self.short = min(long, short)
        }

        /// The long side over the short side.
        public var longToShort: Double {
            Double(long) / Double(short)
        }

        /// Whether a frame `width` × `height` has exactly this shape, held either way.
        public func matches(
            width: Int,
            height: Int
        ) -> Bool {
            max(width, height) * short == min(width, height) * long
        }
    }
}

extension PhotoCaptureClient.AspectRatio {
    /// 4:3, the sensor's own shape.
    public static let standard = Self(long: 4, short: 3)
    /// 1:1.
    public static let square = Self(long: 1, short: 1)
    /// 5:4, which held upright is the 4:5 portrait Instagram's feed shows tallest.
    public static let fiveByFour = Self(long: 5, short: 4)
    /// 16:9, which held upright is the 9:16 of TikTok, Reels and Shorts.
    public static let widescreen = Self(long: 16, short: 9)
}
