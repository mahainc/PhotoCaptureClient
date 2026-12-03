#if os(iOS)
    import CoreGraphics
    import Foundation
    import ImageIO
    import PhotoCaptureClient

    /// Gives a taken photo its final pixels — the preview's look baked in, then a centred crop to the photo
    /// shape — and re-encodes it once, in its own format with its metadata. RAW photos are left as recorded.
    struct PhotoFinisher: Sendable {
        /// `nil` without Metal; photos are then cropped but keep their look.
        let lookRenderer: PhotoLookRenderer?

        /// `photo` with `look` applied and cropped to `shape`, or `photo` itself when neither changes a
        /// pixel, it is RAW, or it cannot be decoded or encoded again.
        func finishing(
            _ photo: PhotoCaptureClient.Photo,
            look: PreviewFilter?,
            shape: PhotoCaptureClient.AspectRatio
        ) -> PhotoCaptureClient.Photo {
            guard !photo.isRawPhoto,
                let photoData = photo.fileDataRepresentation,
                let source = CGImageSourceCreateWithData(photoData as CFData, nil),
                let type = CGImageSourceGetType(source),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else {
                return photo
            }
            let activeLook = look.flatMap { $0.isActive ? $0 : nil }
            let crop = Self.crop(of: CGSize(width: image.width, height: image.height), to: shape)
            let cropsPixels = crop.size != CGSize(width: image.width, height: image.height)
            let changesPixels = activeLook != nil || cropsPixels
            guard changesPixels,
                let finished = finishedImage(image, look: activeLook, crop: crop),
                let encoded = Self.encode(
                    finished,
                    as: type,
                    properties: CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                )
            else {
                return photo
            }
            return PhotoCaptureClient.Photo(
                fileDataRepresentation: encoded,
                photoDimensions: Self.crop(of: photo.photoDimensions, to: shape).size,
                timestamp: photo.timestamp,
                isRawPhoto: false
            )
        }

        /// `image` through `look` when one is given and it renders, then cut to `crop`.
        private func finishedImage(
            _ image: CGImage,
            look: PreviewFilter?,
            crop: CGRect
        ) -> CGImage? {
            let looked = look.flatMap { lookRenderer?.filtered(image, through: $0) } ?? image
            return looked.cropping(to: crop)
        }

        /// The largest centred region of `shape` in a frame of `size`, held the way the frame is.
        private static func crop(
            of size: CGSize,
            to shape: PhotoCaptureClient.AspectRatio
        ) -> CGRect {
            size.centredRect(widthToHeight: size.widthToHeight(holding: shape.longToShort))
        }

        /// `image` encoded as `type` (HEIC, JPEG…) carrying `properties`, the original's metadata, with the
        /// EXIF pixel size set to the image's own.
        private static func encode(
            _ image: CGImage,
            as type: CFString,
            properties: CFDictionary?
        ) -> Data? {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, Self.properties(properties, sizedTo: image))
            return CGImageDestinationFinalize(destination) ? output as Data : nil
        }

        /// `properties` with the EXIF pixel dimensions of `image`, which a crop changes.
        private static func properties(
            _ properties: CFDictionary?,
            sizedTo image: CGImage
        ) -> CFDictionary? {
            guard var metadata = properties as? [CFString: Any],
                var exif = metadata[kCGImagePropertyExifDictionary] as? [CFString: Any]
            else {
                return properties
            }
            exif[kCGImagePropertyExifPixelXDimension] = image.width
            exif[kCGImagePropertyExifPixelYDimension] = image.height
            metadata[kCGImagePropertyExifDictionary] = exif
            return metadata as CFDictionary
        }
    }
#endif
