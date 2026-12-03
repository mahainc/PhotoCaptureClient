#if os(iOS)
    import CoreGraphics
    import Metal
    import PhotoCaptureClient
    import Testing

    @testable import PhotoCaptureClientLive

    @Suite("Movie shapes")
    struct MovieFramingTests {
        /// A 1080p camera frame as the video output delivers it, already turned upright.
        private static let uprightWidescreenWidth = 1080
        private static let uprightWidescreenHeight = 1920
        private static let instagramPortrait = PhotoCaptureClient.AspectRatio.fiveByFour

        @Test("A shape keeps long and short sides whichever way round it is given, and matches frames held either way")
        func shapeIsOrientationFree() {
            #expect(PhotoCaptureClient.AspectRatio(long: 9, short: 16) == .widescreen)
            #expect(PhotoCaptureClient.AspectRatio.widescreen.matches(width: 1080, height: 1920))
            #expect(!PhotoCaptureClient.AspectRatio.square.matches(width: 1080, height: 1920))
        }

        @Test("Shapes up to 4:3 are cut from the sensor's 4:3 formats, wider ones from 16:9 formats")
        func sourceFormatFollowsTheShape() {
            let shapes = [.square, Self.instagramPortrait, .standard, .widescreen, .init(long: 2, short: 1)]
            let sources = shapes.map { PhotoCaptureClient.VideoSettings(aspectRatio: $0).sourceAspectRatio }
            #expect(sources == [.standard, .standard, .standard, .widescreen, .widescreen])
            #expect(PhotoCaptureClient.VideoSettings(resolution: .ultraHD, aspectRatio: .square).targetHeight == 3024)
        }

        @Test("A movie keeps the largest centred part of the frame with its shape, held upright")
        func movieRegionIsCentred() {
            let square = Self.region(.square)
            let portrait = Self.region(Self.instagramPortrait)
            let whole = Self.region(.widescreen)
            #expect(Self.originAndSize(of: square) == [0, 420, 1080, 1080])
            #expect(Self.originAndSize(of: portrait) == [0, 285, 1080, 1350])
            #expect(Self.originAndSize(of: whole) == [0, 0, 1080, 1920])
        }

        @Test("A movie region always has even sides")
        func movieRegionHasEvenSides() {
            let region = MovieWriter.region(keeping: .widescreen, in: MTLSize(width: 1001, height: 1001, depth: 1))
            #expect(region.size.width % 2 == 0)
            #expect(region.size.height % 2 == 0)
        }

        @Test("Held upright the movie plays as recorded; held sideways it turns a quarter back")
        func movieTurnsForHowThePhoneIsHeld() {
            #expect(PhotoCaptureDelegate.movieTransform(rotationAngle: 90) == .identity)
            let sideways = PhotoCaptureDelegate.movieTransform(rotationAngle: 0)
            #expect(abs(atan2(sideways.b, sideways.a) + .pi / 2) < 0.0001)
        }

        private static func originAndSize(of region: MTLRegion) -> [Int] {
            [region.origin.x, region.origin.y, region.size.width, region.size.height]
        }

        private static func region(_ shape: PhotoCaptureClient.AspectRatio) -> MTLRegion {
            MovieWriter.region(
                keeping: shape,
                in: MTLSize(width: uprightWidescreenWidth, height: uprightWidescreenHeight, depth: 1)
            )
        }
    }
#endif
