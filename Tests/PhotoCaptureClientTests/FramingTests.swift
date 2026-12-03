#if os(iOS)
    import CoreGraphics
    import Foundation
    import ImageIO
    import PhotoCaptureClient
    import Testing
    import UniformTypeIdentifiers

    @testable import PhotoCaptureClientLive

    @Suite("Photo shape and preview framing")
    struct FramingTests {
        /// An iPhone screen in points, held upright.
        private static let screen = CGSize(width: 393, height: 852)
        /// A 4:3 camera frame as the preview texture receives it, already turned upright.
        private static let uprightTexture = CGSize(width: 1080, height: 1440)
        private static let sensor = CGSize(width: 4032, height: 3024)
        private static let tolerance: Float = 0.001

        @Test("Each shape is the largest centred crop of the 4:3 sensor")
        func centredCropsOfTheSensor() {
            let crops = [PhotoCaptureClient.AspectRatio.standard, .square, .widescreen].map {
                Self.sensor.centredRect(widthToHeight: Self.sensor.widthToHeight(holding: $0.longToShort))
            }
            #expect(
                crops == [
                    CGRect(x: 0, y: 0, width: 4032, height: 3024),
                    CGRect(x: 504, y: 0, width: 3024, height: 3024),
                    CGRect(x: 0, y: 378, width: 4032, height: 2268),
                ]
            )
        }

        @Test("A shape is held the way its container is")
        func shapeFollowsContainerOrientation() {
            #expect(Self.screen.widthToHeight(holding: 4.0 / 3) == 0.75)
            #expect(Self.sensor.widthToHeight(holding: 4.0 / 3) == 4.0 / 3)
            // A square container counts as lying down, so a shape in it comes out wide.
            #expect(CGSize(width: 100, height: 100).widthToHeight(holding: 4.0 / 3) == 4.0 / 3)
        }

        @Test("A 4:3 photo frame shows the whole texture across the screen's width, centred")
        func standardFrameShowsWholeTexture() {
            let framing = PreviewFraming(view: Self.screen, texture: Self.uprightTexture, frameWidthToHeight: 0.75)
            let frameHeight = Float(524.0 / 852)
            expectClose(framing.frameSize, SIMD2(1, frameHeight))
            expectClose(framing.uvScale, SIMD2(1, 1 / frameHeight))
            expectClose(framing.uvOffset, (SIMD2<Float>.one - framing.uvScale) / 2)
        }

        @Test("A 16:9 photo frame crops the texture's sides and never stretches it")
        func widescreenFrameKeepsSquarePixels() {
            let framing = PreviewFraming(view: Self.screen, texture: Self.uprightTexture, frameWidthToHeight: 9.0 / 16)
            expectSquarePixels(framing)
            expectClose(framing.frameSize, SIMD2(1, Float(393.0 * 16 / 9 / 852)))
        }

        @Test("Full covers the screen with the frame's middle, without stretching, and nothing shown is dimmed")
        func fillingCoversTheScreen() {
            let fitted = PreviewFraming(view: Self.screen, texture: Self.uprightTexture, frameWidthToHeight: 0.75)
            let filled = fitted.filling(view: Self.screen, texture: Self.uprightTexture)
            expectSquarePixels(filled)
            #expect(abs(filled.uvScale.y - 1) < Self.tolerance)
            #expect(filled.frameSize.x > 1 && abs(filled.frameSize.y - 1) < Self.tolerance)
        }

        @Test("Halfway between Fit and Full the framing sits halfway")
        func blendingIsLinear() {
            let fitted = PreviewFraming(view: Self.screen, texture: Self.uprightTexture, frameWidthToHeight: 0.75)
            let filled = fitted.filling(view: Self.screen, texture: Self.uprightTexture)
            let halfway = fitted.blended(toward: filled, by: 0.5)
            expectClose(halfway.uvScale, (fitted.uvScale + filled.uvScale) / 2)
            expectClose(fitted.blended(toward: filled, by: 1).frameSize, filled.frameSize)
        }

        @Test("The frame shape eases from the old shape to the new one and then settles")
        func frameShapeEasesThenSettles() {
            var transition = EasedValue(4.0 / 3)
            #expect(!transition.isEasing(at: 0))
            transition.retarget(to: 1, at: 10)
            let midway = transition.value(at: 10.15)
            #expect(midway < 4.0 / 3 && midway > 1)
            #expect(transition.isEasing(at: 10.15))
            #expect(abs(transition.value(at: 10.3) - 1) < Double(Self.tolerance))
            #expect(!transition.isEasing(at: 10.3))
        }

        @Test("A square photo is cut from the middle of the shot: pixels, dimensions and EXIF size alike")
        func squarePhotoIsCropped() throws {
            let photo = try Self.jpegPhoto(width: 400, height: 300)
            let finished = PhotoFinisher(lookRenderer: nil).finishing(photo, look: nil, shape: .square)
            #expect(finished.photoDimensions == CGSize(width: 300, height: 300))
            #expect(try Self.pixelSize(of: finished) == CGSize(width: 300, height: 300))
            #expect(try Self.exifPixelSize(of: finished) == CGSize(width: 300, height: 300))
        }

        @Test("A 4:3 photo with no look, and a RAW photo, come back untouched")
        func untouchedPhotos() throws {
            let photo = try Self.jpegPhoto(width: 400, height: 300)
            let finisher = PhotoFinisher(lookRenderer: nil)
            #expect(finisher.finishing(photo, look: nil, shape: .standard) == photo)
            let raw = PhotoCaptureClient.Photo(
                fileDataRepresentation: photo.fileDataRepresentation,
                photoDimensions: photo.photoDimensions,
                timestamp: photo.timestamp,
                isRawPhoto: true
            )
            #expect(finisher.finishing(raw, look: nil, shape: .square) == raw)
        }

        /// The texture shows as many texels per point across as down: the picture is not stretched.
        private func expectSquarePixels(_ framing: PreviewFraming) {
            let texture = SIMD2(Float(Self.uprightTexture.width), Float(Self.uprightTexture.height))
            let screen = SIMD2(Float(Self.screen.width), Float(Self.screen.height))
            let texelsPerPoint = framing.uvScale * texture / screen
            #expect(abs(texelsPerPoint.x - texelsPerPoint.y) < Self.tolerance)
        }

        private func expectClose(
            _ actual: SIMD2<Float>,
            _ expected: SIMD2<Float>
        ) {
            #expect(abs(actual.x - expected.x) < Self.tolerance)
            #expect(abs(actual.y - expected.y) < Self.tolerance)
        }

        private static func jpegPhoto(
            width: Int,
            height: Int
        ) throws -> PhotoCaptureClient.Photo {
            let context = try #require(
                CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                )
            )
            let image = try #require(context.makeImage())
            let photoData = NSMutableData()
            let destination = try #require(
                CGImageDestinationCreateWithData(photoData, UTType.jpeg.identifier as CFString, 1, nil)
            )
            let exif: [CFString: Any] = [
                kCGImagePropertyExifPixelXDimension: width,
                kCGImagePropertyExifPixelYDimension: height,
            ]
            let properties: [CFString: Any] = [kCGImagePropertyExifDictionary: exif]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            #expect(CGImageDestinationFinalize(destination))
            return PhotoCaptureClient.Photo(
                fileDataRepresentation: photoData as Data,
                photoDimensions: CGSize(width: width, height: height)
            )
        }

        private static func imageSource(of photo: PhotoCaptureClient.Photo) throws -> CGImageSource {
            let fileData = try #require(photo.fileDataRepresentation)
            return try #require(CGImageSourceCreateWithData(fileData as CFData, nil))
        }

        private static func exifPixelSize(of photo: PhotoCaptureClient.Photo) throws -> CGSize {
            let source = try imageSource(of: photo)
            let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            let exif = try #require(properties[kCGImagePropertyExifDictionary] as? [CFString: Any])
            let width = try #require(exif[kCGImagePropertyExifPixelXDimension] as? Int)
            let height = try #require(exif[kCGImagePropertyExifPixelYDimension] as? Int)
            return CGSize(width: width, height: height)
        }

        private static func pixelSize(of photo: PhotoCaptureClient.Photo) throws -> CGSize {
            let source = try imageSource(of: photo)
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            return CGSize(width: image.width, height: image.height)
        }
    }
#endif
