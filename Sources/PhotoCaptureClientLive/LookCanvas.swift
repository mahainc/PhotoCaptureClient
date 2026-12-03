#if os(iOS)
    import Metal
    import QuartzCore

    /// Where the look kernel draws a frame: one texture, made again only when the frames it is drawn from
    /// change size. The preview and recorded movies each keep their own. Used from one thread at a time.
    final class LookCanvas {
        private let pipeline: MTLComputePipelineState
        private let pixelFormat: MTLPixelFormat
        private var texture: MTLTexture?

        /// A canvas for the look `pipeline` runs, holding pixels in `pixelFormat`.
        init(
            pipeline: MTLComputePipelineState,
            pixelFormat: MTLPixelFormat
        ) {
            self.pipeline = pipeline
            self.pixelFormat = pixelFormat
        }

        /// `source` drawn through `look` on `commandBuffer`, into this canvas; `nil` when the look is neutral or
        /// cannot be encoded, so the caller uses `source` as it is.
        func draw(
            _ source: MTLTexture,
            look: PreviewFilter,
            in commandBuffer: MTLCommandBuffer
        ) -> MTLTexture? {
            guard look.isActive,
                let destination = texture(matching: source),
                let encoder = commandBuffer.makeComputeCommandEncoder()
            else {
                return nil
            }
            encoder.setComputePipelineState(pipeline)
            encoder.encodePreviewFilter(look.uniforms(grainSeedAt: CACurrentMediaTime()), from: source, to: destination)
            encoder.endEncoding()
            return destination
        }

        /// The canvas texture, made again when `source` has a different size.
        private func texture(matching source: MTLTexture) -> MTLTexture? {
            if let texture, texture.width == source.width, texture.height == source.height {
                return texture
            }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: pixelFormat,
                width: source.width,
                height: source.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            texture = pipeline.device.makeTexture(descriptor: descriptor)
            return texture
        }
    }
#endif
