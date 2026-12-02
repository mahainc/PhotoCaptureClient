#if os(iOS)
    import Metal
    import CoreGraphics
    import Foundation
    import ImageIO
    import MetalKit
    import PhotoCaptureClient

    /// Bakes the preview's look — the same `applyPreviewFilter` kernel the viewfinder runs — into a taken
    /// photo, off the main thread, and re-encodes it in its own format with its metadata.
    final class PhotoLookRenderer: Sendable {
        private let device: MTLDevice
        private let commandQueue: MTLCommandQueue
        private let pipeline: MTLComputePipelineState

        /// The filtered photo's pixel layout: 8-bit RGBA, which `image(from:colorSpace:)` reads back as is.
        private enum Pixel {
            static let format: MTLPixelFormat = .rgba8Unorm
            static let bytes = 4
            static let bitsPerComponent = 8
        }

        /// `nil` when the device has no Metal or the filter kernel cannot be built.
        init?() {
            guard let device = MTLCreateSystemDefaultDevice(),
                let commandQueue = device.makeCommandQueue(),
                let library = try? device.makeDefaultLibrary(bundle: Bundle.module),
                let function = library.makeFunction(name: "applyPreviewFilter"),
                let pipeline = try? device.makeComputePipelineState(function: function)
            else {
                return nil
            }
            self.device = device
            self.commandQueue = commandQueue
            self.pipeline = pipeline
        }

        /// `photo` with `filter` applied, or `photo` itself when the filter is neutral, the photo is RAW,
        /// or it cannot be decoded, filtered or encoded again.
        func applying(
            _ filter: PreviewFilter,
            to photo: PhotoCaptureClient.Photo
        ) -> PhotoCaptureClient.Photo {
            guard filter.isActive, !photo.isRawPhoto,
                let photoData = photo.fileDataRepresentation,
                let source = CGImageSourceCreateWithData(photoData as CFData, nil),
                let type = CGImageSourceGetType(source),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                let filteredImage = filtered(image, through: filter),
                let encoded = Self.encode(
                    filteredImage,
                    as: type,
                    properties: CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                )
            else {
                return photo
            }
            return PhotoCaptureClient.Photo(
                fileDataRepresentation: encoded,
                photoDimensions: photo.photoDimensions,
                timestamp: photo.timestamp,
                isRawPhoto: false
            )
        }

        /// `image` run through `filter` on the GPU.
        private func filtered(
            _ image: CGImage,
            through filter: PreviewFilter
        ) -> CGImage? {
            let loader = MTKTextureLoader(device: device)
            let options: [MTKTextureLoader.Option: Any] = [
                // Keep the encoded values as they are, exactly as the viewfinder's camera texture does.
                .SRGB: false,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            ]
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Pixel.format,
                width: image.width,
                height: image.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderWrite]
            descriptor.storageMode = .shared
            guard let source = try? loader.newTexture(cgImage: image, options: options),
                let destination = device.makeTexture(descriptor: descriptor),
                let commandBuffer = commandQueue.makeCommandBuffer(),
                let encoder = commandBuffer.makeComputeCommandEncoder()
            else {
                return nil
            }
            encoder.setComputePipelineState(pipeline)
            encoder.encodePreviewFilter(filter.uniforms, from: source, to: destination)
            encoder.endEncoding()
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()
            let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            return Self.image(from: destination, colorSpace: colorSpace)
        }

        /// The texture's pixels as an image in `colorSpace`.
        private static func image(
            from texture: MTLTexture,
            colorSpace: CGColorSpace
        ) -> CGImage? {
            let bytesPerRow = texture.width * Pixel.bytes
            var pixels = Data(count: bytesPerRow * texture.height)
            pixels.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { return }
                texture.getBytes(
                    base,
                    bytesPerRow: bytesPerRow,
                    from: MTLRegionMake2D(0, 0, texture.width, texture.height),
                    mipmapLevel: 0
                )
            }
            guard let provider = CGDataProvider(data: pixels as CFData) else { return nil }
            return CGImage(
                width: texture.width,
                height: texture.height,
                bitsPerComponent: Pixel.bitsPerComponent,
                bitsPerPixel: Pixel.bytes * Pixel.bitsPerComponent,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }

        /// `image` encoded as `type` (HEIC, JPEG…) carrying `properties`, the original's metadata.
        private static func encode(
            _ image: CGImage,
            as type: CFString,
            properties: CFDictionary?
        ) -> Data? {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, properties)
            return CGImageDestinationFinalize(destination) ? output as Data : nil
        }
    }

    extension MTLComputeCommandEncoder {
        /// The side of the square threadgroup the preview filter runs in: 16 × 16 = 256 threads, within
        /// every iOS GPU's threadgroup limit, for the viewfinder and a taken photo alike.
        static var previewFilterTile: Int { 16 }

        /// Encodes the preview filter — its pipeline already set on this encoder — reading `source` and
        /// writing `destination`, one thread per pixel.
        func encodePreviewFilter(
            _ uniforms: PreviewFilterUniforms,
            from source: MTLTexture,
            to destination: MTLTexture
        ) {
            var uniforms = uniforms
            setTexture(source, index: 0)
            setTexture(destination, index: 1)
            setBytes(&uniforms, length: MemoryLayout<PreviewFilterUniforms>.stride, index: 0)
            let tile = Self.previewFilterTile
            dispatchThreadgroups(
                MTLSize(
                    width: Self.tiles(tile, covering: source.width),
                    height: Self.tiles(tile, covering: source.height),
                    depth: 1
                ),
                threadsPerThreadgroup: MTLSize(width: tile, height: tile, depth: 1)
            )
        }

        /// How many tiles of `tile` pixels it takes to cover `length` pixels, the last one partly filled.
        private static func tiles(
            _ tile: Int,
            covering length: Int
        ) -> Int {
            (length + tile - 1) / tile
        }
    }
#endif
