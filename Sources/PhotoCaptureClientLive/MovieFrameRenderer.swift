#if os(iOS)
    import CoreVideo
    import Metal

    /// Draws one movie frame on the GPU: the camera frame through the preview's look, then the region the
    /// frame shape keeps copied into a buffer the movie writer owns. Used from one queue at a time.
    final class MovieFrameRenderer {
        private let kernel: LookKernel
        private let textureCache: CVMetalTextureCache
        /// The look's output, in the camera's own BGRA so the region can be copied out of it as is.
        private let lookCanvas: LookCanvas

        /// `nil` when Core Video cannot make a texture cache for the kernel's device.
        init?(kernel: LookKernel) {
            var cache: CVMetalTextureCache?
            guard CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, kernel.device, nil, &cache) == kCVReturnSuccess,
                let cache
            else {
                return nil
            }
            self.kernel = kernel
            self.textureCache = cache
            self.lookCanvas = LookCanvas(pipeline: kernel.pipeline, pixelFormat: .bgra8Unorm)
        }

        /// The part of a camera frame a movie keeps, and the BGRA buffer of that part's size it is copied into.
        struct Cut {
            let region: MTLRegion
            let destination: CVPixelBuffer
        }

        /// Draws `frame` through `look` and copies `cut.region` of it into `cut.destination`, waiting until the
        /// GPU is done. `false` when a texture or command buffer cannot be made or the GPU fails.
        func draw(
            _ frame: CVPixelBuffer,
            look: PreviewFilter,
            into cut: Cut
        ) -> Bool {
            let region = cut.region
            guard let source = PixelBufferTexture(frame, cache: textureCache),
                let target = PixelBufferTexture(cut.destination, cache: textureCache),
                let commandBuffer = kernel.commandQueue.makeCommandBuffer()
            else {
                return false
            }
            let looked = lookCanvas.draw(source.texture, look: look, in: commandBuffer) ?? source.texture
            guard let blit = commandBuffer.makeBlitCommandEncoder() else { return false }
            blit.copy(
                from: looked,
                sourceSlice: 0,
                sourceLevel: 0,
                sourceOrigin: region.origin,
                sourceSize: region.size,
                to: target.texture,
                destinationSlice: 0,
                destinationLevel: 0,
                destinationOrigin: MTLOrigin()
            )
            blit.endEncoding()
            return withExtendedLifetime((source, target)) {
                commandBuffer.commit()
                commandBuffer.waitUntilCompleted()
                return commandBuffer.status == .completed
            }
        }
    }
#endif
