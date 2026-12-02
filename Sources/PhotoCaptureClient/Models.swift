import CasePaths
import CoreGraphics
import CoreVideo
import Foundation
import QuartzCore
import simd

#if os(iOS)
    import UIKit
#endif

// MARK: - Photo

extension PhotoCaptureClient {
    /// A photo shown in place of the camera, text overlays drawn over it.
    public struct Still: Sendable, Equatable {
        public enum Framing: Sendable, Equatable {
            /// Cropped to fill the screen like the preview, for a photo framed through it.
            case fill
            /// The whole photo, letterboxed, for one framed elsewhere (a library photo).
            case fit
        }

        public let photoData: Data
        public let framing: Framing

        public init(
            photoData: Data,
            framing: Framing
        ) {
            self.photoData = photoData
            self.framing = framing
        }
    }

    /// Captured photo data extracted from AVCapturePhoto at the delegate boundary.
    /// AVCapturePhoto has no public initializer, so this wrapper enables mock construction.
    public struct Photo: Sendable, Equatable {
        public let fileDataRepresentation: Data?
        public let photoDimensions: CGSize
        public let timestamp: Date
        public let isRawPhoto: Bool

        public init(
            fileDataRepresentation: Data? = nil,
            photoDimensions: CGSize = .zero,
            timestamp: Date = .now,
            isRawPhoto: Bool = false
        ) {
            self.fileDataRepresentation = fileDataRepresentation
            self.photoDimensions = photoDimensions
            self.timestamp = timestamp
            self.isRawPhoto = isRawPhoto
        }
    }
}

// MARK: - PhotoSettings

extension PhotoCaptureClient {
    /// Configuration for a photo capture request.
    /// Wraps AVCapturePhotoSettings properties across the concurrency boundary.
    public struct PhotoSettings: Sendable, Equatable {
        public var flashMode: FlashMode
        public var qualityPrioritization: QualityPrioritization
        /// The file type the photo is delivered in; one the camera cannot produce falls back to its default.
        public var format: PhotoFormat
        /// How far the photo is turned clockwise, in degrees, so it comes out upright for how the phone
        /// was held: `90` held upright, `0` or `180` held sideways, `270` upside down.
        public var rotationAngle: CGFloat
        /// Whether the preview's current look (`setPreviewAdjustment`, `setPreviewChannelGains`) is baked
        /// into the photo. RAW photos are always kept as the sensor recorded them.
        public var appliesPreviewLook: Bool

        public init(
            flashMode: FlashMode = .auto,
            qualityPrioritization: QualityPrioritization = .balanced,
            format: PhotoFormat = .heif,
            rotationAngle: CGFloat = 90,
            appliesPreviewLook: Bool = false
        ) {
            self.flashMode = flashMode
            self.qualityPrioritization = qualityPrioritization
            self.format = format
            self.rotationAngle = rotationAngle
            self.appliesPreviewLook = appliesPreviewLook
        }
    }
}

// MARK: - PhotoFormat

extension PhotoCaptureClient {
    /// The file type a photo is delivered in. Closed on purpose: each case is a capture pipeline.
    public enum PhotoFormat: Sendable, Equatable {
        /// HEIF (HEVC): small files, full quality.
        case heif
        /// JPEG: larger, opens everywhere.
        case jpeg
        /// The sensor's raw data as DNG: largest, the most room to edit.
        case raw
    }
}

// MARK: - FlashMode

extension PhotoCaptureClient {
    public enum FlashMode: Sendable, Equatable {
        case off
        case on
        case auto
    }
}

// MARK: - CameraPosition

extension PhotoCaptureClient {
    public enum CameraPosition: Sendable, Equatable {
        case front
        case back
    }
}

// MARK: - QualityPrioritization

extension PhotoCaptureClient {
    public enum QualityPrioritization: Sendable, Equatable {
        case speed
        case balanced
        case quality
    }
}

// MARK: - AuthorizationStatus

extension PhotoCaptureClient {
    public enum AuthorizationStatus: Sendable, Equatable {
        case notDetermined
        case restricted
        case denied
        case authorized
    }
}

// MARK: - Event

extension PhotoCaptureClient {
    /// Events emitted by the photo capture session.
    @CasePathable
    public enum Event: Sendable, Equatable {
        // Session lifecycle
        case sessionStarted
        case sessionStopped
        case sessionInterrupted(InterruptionReason)
        case sessionInterruptionEnded
        case sessionRuntimeError(String)

        // Capture progress
        case willBeginCapture
        case willCapturePhoto
        case didCapturePhoto
        case captureCompleted

        // Zoom
        case zoomChanged(CGFloat)

        /// A tap landed on the text overlay with this id instead of focusing the camera.
        case textOverlayTapped(UUID)
    }
}

// MARK: - InterruptionReason

extension PhotoCaptureClient {
    public enum InterruptionReason: Sendable, Equatable {
        case videoDeviceNotAvailableInBackground
        case audioDeviceInUseByAnotherClient
        case videoDeviceInUseByAnotherClient
        case videoDeviceNotAvailableWithMultipleForegroundApps
        case videoDeviceNotAvailableDueToSystemPressure
        case unknown
    }
}

// MARK: - PreviewView

extension PhotoCaptureClient {
    /// A Sendable wrapper around a UIView (Metal-backed camera preview).
    /// UIView is not Sendable, so this wrapper enables crossing isolation boundaries.
    public final class PreviewView: @unchecked Sendable, Equatable {
        #if os(iOS)
            public let view: UIView
        #endif

        /// Aspect-fill UV scale — how much of the texture is visible (1.0 = full, <1.0 = cropped).
        /// Updated by the renderer whenever drawable or texture size changes. Read on main thread.
        public var uvScale: SIMD2<Float> = SIMD2<Float>(1, 1)

        /// Aspect-fill UV offset — the origin offset of the visible texture region.
        /// Updated by the renderer whenever drawable or texture size changes. Read on main thread.
        public var uvOffset: SIMD2<Float> = SIMD2<Float>(0, 0)

        /// Visual zoom factor — updated by the renderer. 1.0 = no zoom.
        public var visualZoomFactor: Float = 1.0
        /// Visual zoom anchor X in screen UV space (0-1).
        public var visualZoomAnchorX: Float = 0.5
        /// Visual zoom anchor Y in screen UV space (0-1).
        public var visualZoomAnchorY: Float = 0.5

        #if os(iOS)
            public init(view: UIView) {
                self.view = view
            }
        #endif

        /// Convert a normalized texture coordinate (0-1) to a view-relative coordinate (0-1),
        /// accounting for aspect-fill cropping and visual zoom.
        public func textureToView(
            x: Float,
            y: Float
        ) -> (x: Float, y: Float) {
            // First: aspect-fill mapping (texture UV → screen UV without zoom)
            let screenX = (x - uvOffset.x) / uvScale.x
            let screenY = (y - uvOffset.y) / uvScale.y
            // Then: apply zoom transform (inverse of shader division → multiply)
            let zoomedX = (screenX - visualZoomAnchorX) * visualZoomFactor + visualZoomAnchorX
            let zoomedY = (screenY - visualZoomAnchorY) * visualZoomFactor + visualZoomAnchorY
            return (x: zoomedX, y: zoomedY)
        }

        /// Convert a normalized texture size to a view-relative size, accounting for aspect-fill and zoom.
        public func textureToViewSize(
            w: Float,
            h: Float
        ) -> (w: Float, h: Float) {
            return (w / uvScale.x * visualZoomFactor, h / uvScale.y * visualZoomFactor)
        }

        public static func == (
            lhs: PreviewView,
            rhs: PreviewView
        ) -> Bool {
            lhs.view === rhs.view
        }
    }
}

// MARK: - PixelBufferWrapper

extension PhotoCaptureClient {
    /// A Sendable wrapper around CVPixelBuffer for crossing isolation boundaries.
    /// CVPixelBuffer is not Sendable, so this wrapper retains it and exposes metadata.
    /// Follows the same pattern as `PreviewView`.
    public final class PixelBufferWrapper: @unchecked Sendable {
        /// The underlying pixel buffer. Retained for the lifetime of this wrapper.
        public let pixelBuffer: CVPixelBuffer
        public let width: Int
        public let height: Int
        public let bytesPerRow: Int
        /// Latest depth map (`kCVPixelFormatType_DepthFloat32`, metric metres, smaller = nearer),
        /// oriented to match `pixelBuffer`. `nil` on devices/sessions without depth. Retained so the
        /// consumer can sample per-object depth on its own queue.
        public let depthBuffer: CVPixelBuffer?
        public let timestamp: Date

        public init(
            pixelBuffer: CVPixelBuffer,
            width: Int,
            height: Int,
            bytesPerRow: Int,
            depthBuffer: CVPixelBuffer? = nil,
            timestamp: Date = .now
        ) {
            self.pixelBuffer = pixelBuffer
            self.width = width
            self.height = height
            self.bytesPerRow = bytesPerRow
            self.depthBuffer = depthBuffer
            self.timestamp = timestamp
        }
    }
}

// MARK: - OverlayRect

extension PhotoCaptureClient {
    /// A normalized overlay rectangle for drawing on the Metal preview.
    /// Coordinates are in 0.0-1.0 space (top-left origin).
    /// Color is RGBA with values in range [0.0, 1.0].
    public struct OverlayRect: Sendable, Equatable {
        public let x: Float
        public let y: Float
        public let width: Float
        public let height: Float
        public let label: String?
        public let confidence: Float?
        public let color: SIMD4<Float>
        /// Metric depth in metres to the object centre (smaller = nearer). `nil` when depth is
        /// unavailable — the centre-dot overlay then falls back to centre-proximity ranking.
        public let depth: Float?
        /// Stable per-object tracking ID. The centre-dot overlay ID-locks onto this so it follows
        /// the same object across frames instead of "nearest box this frame". `nil` when untracked.
        public let trackID: UUID?
        /// How long this object has been tracked, in seconds. The centre dot refuses to be taken
        /// from its current target by anything younger than `Tuning.minimumAgeToSteal`, which is
        /// what stops a two-frame false positive from yanking the dot away and back.
        public let trackedSeconds: TimeInterval

        public init(
            x: Float,
            y: Float,
            width: Float,
            height: Float,
            label: String? = nil,
            confidence: Float? = nil,
            color: SIMD4<Float> = SIMD4<Float>(0, 1, 0, 1),
            depth: Float? = nil,
            trackID: UUID? = nil,
            trackedSeconds: TimeInterval = 0
        ) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.label = label
            self.confidence = confidence
            self.color = color
            self.depth = depth
            self.trackID = trackID
            self.trackedSeconds = trackedSeconds
        }
    }
}

// MARK: - TextOverlay

extension PhotoCaptureClient {
    /// Text drawn on the preview in camera-texture space, so it moves with the frame it covers.
    /// Geometry is normalized to the texture (0-1, top-left origin).
    public struct TextOverlay: Sendable, Equatable, Identifiable {
        public let id: UUID
        public let text: String
        /// The source box: text wraps to its width and starts at its top-left, unless that would
        /// overlap other text, which pushes the cover down.
        public let frame: CGRect
        /// Radians, clockwise on screen, about the frame's top-left corner.
        public let angle: Double
        /// One printed line's height; the font is sized from it.
        public let lineHeight: CGFloat
        public let textColor: SIMD4<Float>
        /// Tinted over the blurred camera behind the cover; alpha is the tint's strength.
        public let backgroundColor: SIMD4<Float>

        public init(
            id: UUID,
            text: String,
            frame: CGRect,
            angle: Double,
            lineHeight: CGFloat,
            textColor: SIMD4<Float>,
            backgroundColor: SIMD4<Float>
        ) {
            self.id = id
            self.text = text
            self.frame = frame
            self.angle = angle
            self.lineHeight = lineHeight
            self.textColor = textColor
            self.backgroundColor = backgroundColor
        }
    }
}

// MARK: - OverlayStyle

extension PhotoCaptureClient {
    /// How detection overlays are drawn on the live preview.
    public enum OverlayStyle: Sendable, Equatable {
        /// Rounded bounding boxes, one per fully-visible object (default).
        case boxes
        /// A single animated dot at the center of the object nearest the screen center.
        case centerDot
    }
}

// MARK: - PreviewPerformanceMode

extension PhotoCaptureClient {
    /// How much the live preview pipeline is allowed to cost. `reduced` trades fidelity for a
    /// thermal floor while the feed is backgrounded behind other content (depth off, low frame
    /// rate, smaller texture); `full` is the normal viewfinder configuration.
    public enum PreviewPerformanceMode: Sendable, Equatable {
        case full
        case reduced
        /// Reading text: depth off and the sharpest non-binned 16:9 format up to 1920 wide, at 30 fps.
        case text
    }
}

// MARK: - Error

extension PhotoCaptureClient {
    public enum Error: Swift.Error, Sendable, LocalizedError {
        case cameraUnavailable
        case captureSessionAlreadyRunning
        case captureSessionNotRunning
        case captureDeviceNotFound(CameraPosition)
        case cannotAddInput
        case cannotAddOutput
        case captureFailed(String)
        case notAuthorized
        case focusModeNotSupported
        case zoomFactorOutOfRange(min: CGFloat, max: CGFloat)

        public var errorDescription: String? {
            switch self {
                case .cameraUnavailable:
                    return "Camera is unavailable on this device"
                case .captureSessionAlreadyRunning:
                    return "Capture session is already running"
                case .captureSessionNotRunning:
                    return "Capture session is not running"
                case .captureDeviceNotFound(let position):
                    return "No \(position) camera found"
                case .cannotAddInput:
                    return "Cannot add camera input to capture session"
                case .cannotAddOutput:
                    return "Cannot add photo output to capture session"
                case .captureFailed(let reason):
                    return "Photo capture failed: \(reason)"
                case .notAuthorized:
                    return "Camera access is not authorized"
                case .focusModeNotSupported:
                    return "Auto focus is not supported on this device"
                case .zoomFactorOutOfRange(let min, let max):
                    return "Zoom factor must be between \(min) and \(max)"
            }
        }

        public var recoverySuggestion: String? {
            switch self {
                case .cameraUnavailable:
                    return "This device does not have a camera."
                case .notAuthorized:
                    return "Go to Settings > Privacy > Camera to grant access."
                case .captureDeviceNotFound:
                    return "Try using a different camera position."
                default:
                    return nil
            }
        }
    }
}
