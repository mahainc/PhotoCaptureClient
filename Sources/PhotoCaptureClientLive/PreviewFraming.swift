import CoreGraphics
import QuartzCore
import simd

/// How the preview shows a frame of one shape: which part of the texture fills the view, and where the
/// frame lands on screen so the picture outside it can be dimmed.
struct PreviewFraming: Equatable {
    /// Texture UV per screen UV, and where screen UV 0 lands in the texture.
    let uvScale: SIMD2<Float>
    let uvOffset: SIMD2<Float>
    /// The frame's width and height as fractions of the view's; past 1 the frame runs off the screen.
    let frameSize: SIMD2<Float>

    /// The largest centred region of the frame's shape in the texture, fitted whole into the view and centred.
    /// `view` and `texture` must have area; the renderer checks before it frames.
    init(
        view: CGSize,
        texture: CGSize,
        frameWidthToHeight: Double
    ) {
        let regionInTexture = Self.fraction(texture.centredRect(widthToHeight: frameWidthToHeight).size, of: texture)
        let frameOnScreen = Self.fraction(view.centredRect(widthToHeight: frameWidthToHeight).size, of: view)
        self.init(uvScale: regionInTexture / frameOnScreen, frameSize: frameOnScreen)
    }

    private init(
        uvScale: SIMD2<Float>,
        frameSize: SIMD2<Float>
    ) {
        self.uvScale = uvScale
        self.uvOffset = (SIMD2<Float>.one - uvScale) / 2
        self.frameSize = frameSize
    }

    /// The same frame scaled up, without stretching, until it covers `view`: its centred part of the view's
    /// shape fills the screen and the rest runs past the edges.
    func filling(
        view: CGSize,
        texture: CGSize
    ) -> PreviewFraming {
        let regionInTexture = uvScale * frameSize
        let regionInTexels = CGSize(
            width: CGFloat(regionInTexture.x) * texture.width,
            height: CGFloat(regionInTexture.y) * texture.height
        )
        let shown = Self.fraction(regionInTexels.centredRect(widthToHeight: view.width / view.height).size, of: texture)
        return PreviewFraming(uvScale: shown, frameSize: regionInTexture / shown)
    }

    /// The framing `progress` of the way from this one to `other`: `0` is this one, `1` is `other`.
    func blended(
        toward other: PreviewFraming,
        by progress: Float
    ) -> PreviewFraming {
        PreviewFraming(
            uvScale: simd_mix(uvScale, other.uvScale, SIMD2(repeating: progress)),
            frameSize: simd_mix(frameSize, other.frameSize, SIMD2(repeating: progress))
        )
    }

    private static func fraction(
        _ part: CGSize,
        of whole: CGSize
    ) -> SIMD2<Float> {
        SIMD2(Float(part.width / whole.width), Float(part.height / whole.height))
    }
}

/// A number easing out from where it was to the value last asked for, over 0.3 s on a cubic ease-out —
/// the preview frame's shape, or how far it fills the view.
struct EasedValue {
    private var origin: Double
    private var target: Double
    private var startedAt: CFTimeInterval = 0

    private static let duration: CFTimeInterval = 0.3

    /// Settled on `value`.
    init(_ value: Double) {
        origin = value
        target = value
    }

    /// Start easing from wherever the value is at `now` towards `newTarget`.
    mutating func retarget(
        to newTarget: Double,
        at now: CFTimeInterval
    ) {
        origin = value(at: now)
        target = newTarget
        startedAt = now
    }

    func value(at now: CFTimeInterval) -> Double {
        let remaining = 1 - progress(at: now)
        let eased = 1 - remaining * remaining * remaining
        return origin + (target - origin) * eased
    }

    /// Whether the value is still on its way to the target at `now`.
    func isEasing(at now: CFTimeInterval) -> Bool {
        origin != target && progress(at: now) < 1
    }

    private func progress(at now: CFTimeInterval) -> Double {
        min(max((now - startedAt) / Self.duration, 0), 1)
    }
}
