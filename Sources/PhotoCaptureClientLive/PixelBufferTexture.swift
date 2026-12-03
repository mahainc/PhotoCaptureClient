#if os(iOS)
    import CoreVideo
    import Metal

    /// A pixel buffer's pixels as a BGRA texture, made without a copy, with the Core Video texture that keeps
    /// the buffer's memory alive while the GPU reads it. `@unchecked Sendable` so a frame can sit in a lock
    /// between the capture queue and the draw; neither part is mutated after it is made.
    struct PixelBufferTexture: @unchecked Sendable {
        private let backing: CVMetalTexture
        let texture: MTLTexture

        /// `nil` when `cache` cannot wrap `buffer`, which must be BGRA.
        init?(
            _ buffer: CVPixelBuffer,
            cache: CVMetalTextureCache
        ) {
            var backing: CVMetalTexture?
            let status = CVMetalTextureCacheCreateTextureFromImage(
                kCFAllocatorDefault,
                cache,
                buffer,
                nil,
                .bgra8Unorm,
                CVPixelBufferGetWidth(buffer),
                CVPixelBufferGetHeight(buffer),
                0,
                &backing
            )
            guard status == kCVReturnSuccess, let backing, let texture = CVMetalTextureGetTexture(backing) else {
                return nil
            }
            self.backing = backing
            self.texture = texture
        }
    }
#endif
