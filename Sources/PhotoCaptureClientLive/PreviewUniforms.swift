#if os(iOS)
    import Foundation
    import PhotoCaptureClient
    import simd

    // MARK: - Framing Uniforms (matches Metal struct layout)

    /// Must match `FramingUniforms` in Shaders.metal exactly.
    struct FramingUniforms {
        var uvScale: SIMD2<Float>
        var uvOffset: SIMD2<Float>
        var zoomFactor: Float
        var _pad: Float
        var zoomAnchor: SIMD2<Float>
        /// The frame's width and height as fractions of the view's; the picture outside it is dimmed.
        var frameSize: SIMD2<Float>
    }

    // MARK: - Box Vertex (matches Metal struct layout)

    /// Must match `BoxVertex` in Shaders.metal exactly.
    /// `color` (SIMD4, 16-byte aligned) is first so there is no padding between fields.
    struct BoxVertex {
        var color: SIMD4<Float>
        var position: SIMD2<Float>
        /// Position within the box in pixels, relative to its center (for the SDF border).
        var localPos: SIMD2<Float>
        /// Box half-extent in pixels.
        var halfSize: SIMD2<Float>
        /// x = corner radius (px), y = border width (px).
        var params: SIMD2<Float>
    }

    // MARK: - Text Vertex (matches Metal struct layout)

    /// Must match `TextVertex` in Shaders.metal exactly.
    struct TextVertex {
        var background: SIMD4<Float>
        /// Normalized camera-texture coordinates, top-left origin.
        var position: SIMD2<Float>
        /// Pixels from the cover's center (for the SDF corners).
        var localPos: SIMD2<Float>
        var halfSize: SIMD2<Float>
        var spriteUV: SIMD2<Float>
        /// x = corner radius (px), y = opacity.
        var params: SIMD2<Float>
    }

    // MARK: - Preview Filter (matches Metal struct layout)

    /// Must match `PreviewFilterUniforms` in Shaders.metal exactly: a `float4` then twelve `float`s.
    struct PreviewFilterUniforms {
        var gain: SIMD4<Float>
        var brightness: Float
        var contrast: Float
        var saturation: Float
        var highlights: Float
        var shadows: Float
        var warmth: Float
        var vignette: Float
        var sharpness: Float
        var grain: Float
        /// Changes every frame so the grain moves like film rather than sitting on the picture.
        var grainSeed: Float = 0
        var _pad0: Float = 0
        var _pad1: Float = 0
    }

    /// The adjustments the preview filter applies, each in `-1...1` with `0` neutral.
    struct PreviewAdjustments: Equatable {
        var brightness: Float = 0
        var contrast: Float = 0
        var saturation: Float = 0
        var highlights: Float = 0
        var shadows: Float = 0
        var warmth: Float = 0
        var vignette: Float = 0
        var sharpness: Float = 0
        var grain: Float = 0

        static let neutral = PreviewAdjustments()

        /// The same adjustments with `adjustment` set to `value`, clamped to `-1...1`.
        func setting(
            _ adjustment: PhotoCaptureClient.PreviewAdjustment,
            to value: Float
        ) -> PreviewAdjustments {
            var copy = self
            let clamped = min(max(value, -1), 1)
            switch adjustment {
                case .brightness: copy.brightness = clamped
                case .contrast: copy.contrast = clamped
                case .saturation: copy.saturation = clamped
                case .highlights: copy.highlights = clamped
                case .shadows: copy.shadows = clamped
                case .warmth: copy.warmth = clamped
                case .vignette: copy.vignette = clamped
                case .sharpness: copy.sharpness = clamped
                case .grain: copy.grain = clamped
            }
            return copy
        }

    }

    /// Everything the preview filter applies: the per-channel gain and the adjustments.
    struct PreviewFilter: Equatable {
        var gains: SIMD4<Float>
        var adjustments: PreviewAdjustments

        /// Leaves every pixel as it is.
        static let neutral = PreviewFilter(gains: .one, adjustments: .neutral)

        /// Whether the filter changes any pixel; a neutral filter is skipped entirely.
        var isActive: Bool {
            gains != .one || adjustments != .neutral
        }

        /// How often the grain seed repeats, in seconds — long enough that no repeat is visible, short
        /// enough that the seed keeps full `Float` precision.
        private static let grainSeedPeriod = 1000.0

        /// The shader uniforms with a grain seed taken from `time`, so the grain moves frame to frame like film.
        func uniforms(grainSeedAt time: CFTimeInterval) -> PreviewFilterUniforms {
            var uniforms = self.uniforms
            uniforms.grainSeed = Float(time.truncatingRemainder(dividingBy: Self.grainSeedPeriod))
            return uniforms
        }

        /// The shader uniforms for this filter.
        var uniforms: PreviewFilterUniforms {
            PreviewFilterUniforms(
                gain: gains,
                brightness: adjustments.brightness,
                contrast: adjustments.contrast,
                saturation: adjustments.saturation,
                highlights: adjustments.highlights,
                shadows: adjustments.shadows,
                warmth: adjustments.warmth,
                vignette: adjustments.vignette,
                sharpness: adjustments.sharpness,
                grain: adjustments.grain
            )
        }
    }
#endif
