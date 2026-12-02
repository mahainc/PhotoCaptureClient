#if os(iOS)
    @preconcurrency import MetalKit
    import simd

    extension MetalPreviewRenderer {

        // MARK: - Preview Filter

        /// How often the grain seed repeats, in seconds — long enough that no repeat is visible, short
        /// enough that the seed keeps full `Float` precision.
        private static let grainSeedPeriod = 1000.0

        /// Returns the texture the preview and histogram should read: the camera texture passed
        /// through the preview filter (channel gain + adjustments). Neutral settings (or a missing
        /// pipeline) return the camera texture unchanged, so the filter costs nothing when it is off.
        func filteredTexture(
            from camera: MTLTexture,
            through filter: PreviewFilter,
            in commandBuffer: MTLCommandBuffer
        ) -> MTLTexture {
            guard filter.isActive, let previewFilterPipeline,
                let destination = gainDestination(matching: camera),
                let encoder = commandBuffer.makeComputeCommandEncoder()
            else {
                return camera
            }
            var uniforms = filter.uniforms
            uniforms.grainSeed = Float(CACurrentMediaTime().truncatingRemainder(dividingBy: Self.grainSeedPeriod))
            encoder.setComputePipelineState(previewFilterPipeline)
            encoder.setTexture(camera, index: 0)
            encoder.setTexture(destination, index: 1)
            encoder.setBytes(&uniforms, length: MemoryLayout<PreviewFilterUniforms>.stride, index: 0)
            let tile = 16
            encoder.dispatchThreadgroups(
                MTLSize(
                    width: (camera.width + tile - 1) / tile,
                    height: (camera.height + tile - 1) / tile,
                    depth: 1
                ),
                threadsPerThreadgroup: MTLSize(width: tile, height: tile, depth: 1)
            )
            encoder.endEncoding()
            return destination
        }

        /// The filter's destination texture, (re)allocated to match the camera texture's size.
        private func gainDestination(matching camera: MTLTexture) -> MTLTexture? {
            if let existing = gainTexture, existing.width == camera.width, existing.height == camera.height {
                return existing
            }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: camera.width,
                height: camera.height,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            gainTexture = device.makeTexture(descriptor: descriptor)
            return gainTexture
        }
    }
#endif
