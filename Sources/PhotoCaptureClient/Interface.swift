import DependenciesMacros
import Foundation
import HistogramKit

#if os(iOS)
    import UIKit
#endif

/// A dependency client wrapping AVFoundation's photo capture APIs for use with TCA.
///
/// `PhotoCaptureClient` provides a testable, injectable interface for camera session
/// management, photo capture, and device control.
///
/// ## Usage
///
/// ```swift
/// @Dependency(\.photoCapture) var photoCapture
///
/// let photo = try await photoCapture.capturePhoto(.init(flashMode: .auto))
/// ```
@DependencyClient
public struct PhotoCaptureClient: Sendable {

    // MARK: - Session Lifecycle

    public var startSession: @Sendable () async throws -> Void

    public var stopSession: @Sendable () async -> Void = {}

    // MARK: - Photo Capture

    public var capturePhoto: @Sendable (_ settings: PhotoSettings) async throws -> Photo

    /// The shape photos come out in, kept until changed. Every photo but RAW is cropped to it, and in photo
    /// mode the preview shows that frame; in video mode it shows `VideoSettings.aspectRatio` instead.
    public var setPhotoAspectRatio: @Sendable (_ ratio: AspectRatio) async -> Void = { _ in }

    // MARK: - Movie Recording

    /// Ready the session to record movies (`true`: the video settings' format, microphone, no depth) or to
    /// take full-size photos (`false`, the default). Kept across camera switches and session restarts.
    public var setVideoMode: @Sendable (_ isOn: Bool) async throws -> Void

    /// Record a movie turned by `rotationAngle` until `stopRecording`, then return its file, which the
    /// caller now owns. Every frame carries the preview's look and is cut to `VideoSettings.aspectRatio`, as
    /// the preview shows it. Throws when video mode is off or the recording fails.
    public var recordMovie: @Sendable (_ rotationAngle: CGFloat) async throws -> URL

    /// End the movie `recordMovie` is recording; no-op when none is.
    public var stopRecording: @Sendable () async -> Void = {}

    /// Hold the movie `recordMovie` is recording; the span until `resumeRecording` is left out of it,
    /// sound included. No-op when none is recording.
    public var pauseRecording: @Sendable () async -> Void = {}

    /// Carry on a movie `pauseRecording` held, straight after its last frame. No-op when none is recording.
    public var resumeRecording: @Sendable () async -> Void = {}

    /// How video mode records: resolution, aspect ratio, codec, stabilization, HDR and sound, each the
    /// nearest the hardware offers. Kept until changed, and applied straight away while in video mode,
    /// which resets the frame rate to the new format's default.
    public var setVideoSettings: @Sendable (_ settings: VideoSettings) async -> Void = { _ in }

    /// What the camera runs now — format size, frame rate, HDR, and in video mode stabilization, codec and
    /// sound — so a caller can tell a request the hardware could not meet. `nil` before a session has a device.
    public var activeCapture: @Sendable () async -> ActiveCapture? = { nil }

    // MARK: - Camera Control

    public var switchCamera: @Sendable (_ position: CameraPosition) async throws -> Void

    /// Run the back camera on `lens` from now on. Applied at the next `startSession`, or straight away
    /// when the session is running. The default is `.automatic`.
    public var setLens: @Sendable (_ lens: Lens) async throws -> Void

    public var setFlashMode: @Sendable (_ mode: FlashMode) async -> Void = { _ in }

    public var focus: @Sendable (_ point: CGPoint) async throws -> Void

    public var setZoomFactor: @Sendable (_ factor: CGFloat) async throws -> Void

    /// Set visual zoom in the Metal shader (not AVFoundation).
    /// - Parameters:
    ///   - factor: Zoom level (1.0 = no zoom, max ~5.0)
    ///   - anchorX: Normalized screen X coordinate of the zoom center (0-1)
    ///   - anchorY: Normalized screen Y coordinate of the zoom center (0-1)
    public var setVisualZoom: @Sendable (_ factor: CGFloat, _ anchorX: CGFloat, _ anchorY: CGFloat) async -> Void = {
        _,
        _,
        _ in
    }

    // MARK: - Hardware Exposure / White Balance / Torch

    /// Set the exposure target bias (EV) on the active device via `setExposureTargetBias(_:)`,
    /// clamped to the device's `[minExposureTargetBias, maxExposureTargetBias]` range.
    public var setExposureBias: @Sendable (_ bias: Float) async throws -> Void

    /// The active device's supported exposure-bias range in EV; `defaultExposureBiasRange`
    /// when no device is active yet.
    public var exposureBiasRange: @Sendable () async -> ClosedRange<Float> = {
        PhotoCaptureClient.defaultExposureBiasRange
    }

    /// Lock white balance to a colour temperature in kelvin, keeping the current tint, converting it to
    /// device gains and clamping them to `maxWhiteBalanceGain`. No-op when the device does not
    /// support a locked white-balance mode.
    public var setWhiteBalanceKelvin: @Sendable (_ kelvin: Float) async throws -> Void

    /// Lock white balance to a green–magenta tint (about `-150...150`; negative is greener), keeping the
    /// current temperature. No-op when the device does not support a locked white-balance mode.
    public var setWhiteBalanceTint: @Sendable (_ tint: Float) async throws -> Void

    /// The active device's usable zoom range (`minAvailableVideoZoomFactor ... maxAvailableVideoZoomFactor`),
    /// capped at `10.0`. Falls back to `1.0...5.0` when no device is active yet.
    public var zoomFactorRange: @Sendable () async -> ClosedRange<CGFloat> = { 1.0...5.0 }

    /// Set the torch (video light) level in `0...1`. `<= 0` turns the torch off; otherwise the torch
    /// is switched on at `max(level, 0.01)`. No-op on devices without a torch (e.g. the front camera).
    public var setTorchLevel: @Sendable (_ level: Float) async throws -> Void

    // MARK: - Live Readings / Manual Exposure

    /// The active camera's live readings: emits the current values on subscribe, then on every change
    /// (coalesced to about ten a second), following the device across camera switches. Ends when the
    /// subscriber cancels.
    public var readings: @Sendable () async -> AsyncStream<DeviceReadings> = { AsyncStream { _ in } }

    /// Set ISO by hand, clamped to the active format's range; the exposure duration is kept. Switches
    /// exposure to manual until `setAutoExposure` is called.
    public var setISO: @Sendable (_ iso: Float) async throws -> Void

    /// Set the exposure duration in seconds by hand, clamped to the active format's range; ISO is kept.
    /// Switches exposure to manual until `setAutoExposure` is called.
    public var setShutterDuration: @Sendable (_ seconds: Double) async throws -> Void

    /// The active format's manual-exposure limits; `ExposureLimits.fallback` when no device is active.
    public var exposureLimits: @Sendable () async -> ExposureLimits = { .fallback }

    /// Return exposure to continuous automatic exposure, undoing `setISO` / `setShutterDuration`.
    public var setAutoExposure: @Sendable () async throws -> Void

    /// Return white balance to continuous automatic, undoing `setWhiteBalanceKelvin` / `setWhiteBalanceTint`.
    public var setAutoWhiteBalance: @Sendable () async throws -> Void

    /// Hold the automatic exposure where it is (`true`) or let it run again (`false`). Exposure set by
    /// hand with `setISO` / `setShutterDuration` is left as it is.
    public var setExposureLocked: @Sendable (_ isLocked: Bool) async throws -> Void

    // MARK: - Manual Focus / Frame Rate

    /// Hold the lens at a position in `0...1` (`0` closest, `1` farthest). Turns autofocus off until
    /// `setAutoFocus` is called. No-op on a device without manual focus.
    public var setLensPosition: @Sendable (_ position: Float) async throws -> Void

    /// Return focus to continuous autofocus, undoing `setLensPosition` / `setFocusLocked`.
    public var setAutoFocus: @Sendable () async throws -> Void

    /// Hold focus where it is (`true`) or return it to continuous autofocus (`false`).
    public var setFocusLocked: @Sendable (_ isLocked: Bool) async throws -> Void

    /// Run the camera at a frame rate (24, 30, 60…). No-op when the active format cannot run at it.
    public var setFrameRate: @Sendable (_ framesPerSecond: Int) async throws -> Void

    // MARK: - Authorization

    public var requestAuthorization: @Sendable () async -> AuthorizationStatus = { .notDetermined }

    public var authorizationStatus: @Sendable () -> AuthorizationStatus = { .notDetermined }

    // MARK: - Observation

    public var events: @Sendable () async -> AsyncStream<Event> = { AsyncStream { _ in } }

    // MARK: - Frame Delivery

    /// Stream of pixel buffers from the camera. Used by ObjectDetectionClientLive for inference.
    public var pixelBufferStream: @Sendable () async -> AsyncStream<PixelBufferWrapper> = { AsyncStream { _ in } }

    // MARK: - Preview

    public var previewView: @Sendable () async -> PreviewView = {
        await MainActor.run {
            #if os(iOS)
                PreviewView(view: UIView())
            #endif
        }
    }

    // MARK: - Overlay

    /// Update bounding box overlays on the Metal preview. Pass empty array to clear.
    /// Note: Updates are best-effort ordered (acceptable since each call fully replaces all overlays).
    public var updateOverlays: @Sendable (_ overlays: [OverlayRect]) -> Void = { _ in }

    /// Replace the text drawn on the Metal preview; it follows the camera frame and eases between
    /// updates. Pass an empty array to clear.
    public var updateTextOverlays: @Sendable (_ overlays: [TextOverlay]) -> Void = { _ in }

    /// Show a photo in place of the camera, text overlays drawn over it; `nil` returns to the camera.
    public var showStill: @Sendable (_ still: Still?) -> Void = { _ in }

    /// Fit the frame photos and movies are cut to inside the preview, or let it cover the preview; the change
    /// eases in. Kept until changed; the default is `.fit`.
    public var setPreviewScaling: @Sendable (_ scaling: PreviewScaling) -> Void = { _ in }

    /// Show or hide detection labels (class name + confidence) drawn on the preview.
    /// Labels are derived from each `OverlayRect`'s `label` / `confidence`; boxes are unaffected.
    public var setLabelsVisible: @Sendable (_ visible: Bool) -> Void = { _ in }

    /// Choose how detection overlays are drawn on the live preview (boxes vs. a single
    /// animated center dot). Overlay data is still supplied via `updateOverlays`.
    public var setOverlayStyle: @Sendable (_ style: OverlayStyle) -> Void = { _ in }

    /// Show or hide the live RGB + luminance histogram drawn over the preview. It reflects
    /// the viewfinder in real time as an exposure aid; it does not alter the captured image.
    public var setHistogramVisible: @Sendable (_ visible: Bool) -> Void = { _ in }

    /// Adjust the live histogram's channels, on-screen frame, and opacity. Takes effect on the
    /// next drawn frame; independent of `setHistogramVisible`.
    public var setHistogramConfig: @Sendable (_ config: Histogram.Config) -> Void = { _ in }

    /// Per-channel RGBA gain on the live preview and the histogram reading it, not the captured photo;
    /// `(1,1,1,1)` leaves the feed untouched.
    public var setPreviewChannelGains: @Sendable (_ gains: SIMD4<Float>) -> Void = { _ in }

    /// Set one tonal adjustment on the live preview and the histogram reading it, not the captured
    /// photo; `value` is clamped to `-1...1`, and all-zero leaves the feed untouched.
    public var setPreviewAdjustment: @Sendable (_ adjustment: PreviewAdjustment, _ value: Float) -> Void = { _, _ in }

    /// Minimum gap between frames delivered on `pixelBufferStream` (default 0.333 s, ~3 fps).
    /// Lower it while a consumer needs more frames, e.g. live OCR; the preview is unaffected.
    public var setFrameDeliveryInterval: @Sendable (_ seconds: TimeInterval) async -> Void = { _ in }

    // MARK: - Preview Performance

    /// Lower (or restore) the live preview's running cost without tearing the session down —
    /// used when a result floats over the feed and the full viewfinder is not worth its heat.
    public var setPreviewPerformanceMode: @Sendable (_ mode: PreviewPerformanceMode) async -> Void = { _ in }
}

extension PhotoCaptureClient {
    /// The exposure-bias range in EV reported before any device is active.
    public static let defaultExposureBiasRange: ClosedRange<Float> = -2...2
}
