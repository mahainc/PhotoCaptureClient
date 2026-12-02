import Foundation

// MARK: - DeviceReadings

extension PhotoCaptureClient {
    /// What the active camera is doing right now — the values its automatic modes chose, or the ones a
    /// consumer set by hand. Streamed by `readings()` whenever any of them changes.
    public struct DeviceReadings: Sendable, Equatable {
        /// How the sensor is being exposed.
        public struct Exposure: Sendable, Equatable {
            public var iso: Float
            /// How long each frame is exposed, in seconds.
            public var duration: Double
            /// The exposure target bias, in EV.
            public var bias: Float
            /// Whether ISO and duration were set by hand rather than chosen automatically.
            public var isManual: Bool

            public init(
                iso: Float,
                duration: Double,
                bias: Float,
                isManual: Bool
            ) {
                self.iso = iso
                self.duration = duration
                self.bias = bias
                self.isManual = isManual
            }
        }

        /// The colour the camera treats as neutral.
        public struct WhiteBalance: Sendable, Equatable {
            public var kelvin: Float
            /// The green–magenta shift on top of the temperature: negative is greener, positive more magenta.
            public var tint: Float
            /// Whether the white balance was locked by hand rather than tracked automatically.
            public var isManual: Bool

            public init(
                kelvin: Float,
                tint: Float,
                isManual: Bool
            ) {
                self.kelvin = kelvin
                self.tint = tint
                self.isManual = isManual
            }
        }

        /// Where the lens is focused.
        public struct Focus: Sendable, Equatable {
            /// The lens position in `0...1`: `0` is the closest focus, `1` the farthest.
            public var lensPosition: Float
            /// Whether the lens is held where it was put rather than focusing automatically.
            public var isManual: Bool

            public init(
                lensPosition: Float,
                isManual: Bool
            ) {
                self.lensPosition = lensPosition
                self.isManual = isManual
            }
        }

        /// The lens in use and the light beside it.
        public struct Optics: Sendable, Equatable {
            /// The lens's ƒ-number. Fixed per lens on iPhone; it changes when the device switches lens.
            public var aperture: Float
            public var zoomFactor: Double
            /// The rear LED's level in `0...1`; `0` when it is off or absent.
            public var torchLevel: Float
            /// The active format's horizontal field of view at 1x zoom, in degrees.
            public var fieldOfView: Float

            public init(
                aperture: Float,
                zoomFactor: Double,
                torchLevel: Float,
                fieldOfView: Float
            ) {
                self.aperture = aperture
                self.zoomFactor = zoomFactor
                self.torchLevel = torchLevel
                self.fieldOfView = fieldOfView
            }
        }

        public var exposure: Exposure
        public var whiteBalance: WhiteBalance
        public var focus: Focus
        public var optics: Optics

        public init(
            exposure: Exposure,
            whiteBalance: WhiteBalance,
            focus: Focus,
            optics: Optics
        ) {
            self.exposure = exposure
            self.whiteBalance = whiteBalance
            self.focus = focus
            self.optics = optics
        }
    }
}

// MARK: - ExposureLimits

extension PhotoCaptureClient {
    /// The ISO and exposure-duration range the active camera format supports for manual exposure.
    public struct ExposureLimits: Sendable, Equatable {
        public var iso: ClosedRange<Float>
        /// In seconds.
        public var duration: ClosedRange<Double>

        public init(
            iso: ClosedRange<Float>,
            duration: ClosedRange<Double>
        ) {
            self.iso = iso
            self.duration = duration
        }

        /// A typical iPhone wide camera's limits, reported before any device is active.
        public static let fallback = ExposureLimits(iso: 32...3072, duration: (1.0 / 8000)...(1.0 / 3))
    }
}
