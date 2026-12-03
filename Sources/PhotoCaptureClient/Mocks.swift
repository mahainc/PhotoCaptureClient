import Dependencies
import Foundation

#if os(iOS)
    import UIKit
#endif

// MARK: - Dependency Registration

extension DependencyValues {
    public var photoCapture: PhotoCaptureClient {
        get { self[PhotoCaptureClient.self] }
        set { self[PhotoCaptureClient.self] = newValue }
    }
}

// MARK: - Test Dependency Key

extension PhotoCaptureClient: TestDependencyKey {
    public static let previewValue = Self.happy
    public static let testValue = Self()
}

// MARK: - Mock Constants

private enum MockConstants {
    static let shortDelayNanoseconds: UInt64 = 5_000_000  // 5ms
    static let mediumDelayNanoseconds: UInt64 = 100_000_000  // 100ms
    static let captureDelayNanoseconds: UInt64 = 300_000_000  // 300ms
    /// The file the mocks hand back as a recorded movie; nothing is written there.
    static let movieURL = FileManager.default.temporaryDirectory.appendingPathComponent("mock-movie.mov")
}

// MARK: - Mock Helpers

#if os(iOS)
    private func _mockPreviewView() async -> PhotoCaptureClient.PreviewView {
        await MainActor.run { PhotoCaptureClient.PreviewView(view: UIView()) }
    }
#endif

// MARK: - Mock Implementations

extension PhotoCaptureClient {
    /// All operations do nothing or return defaults. Event stream never emits.
    public static let noop = Self(
        startSession: {},
        stopSession: {},
        capturePhoto: { _ in Photo() },
        setPhotoAspectRatio: { _ in },
        setVideoMode: { _ in },
        recordMovie: { _ in MockConstants.movieURL },
        stopRecording: {},
        pauseRecording: {},
        resumeRecording: {},
        setVideoSettings: { _ in },
        activeCapture: { nil },
        switchCamera: { _ in },
        setLens: { _ in },
        setFlashMode: { _ in },
        focus: { _ in },
        setZoomFactor: { _ in },
        setVisualZoom: { _, _, _ in },
        setExposureBias: { _ in },
        exposureBiasRange: { PhotoCaptureClient.defaultExposureBiasRange },
        setWhiteBalanceKelvin: { _ in },
        setWhiteBalanceTint: { _ in },
        zoomFactorRange: { 1.0...5.0 },
        setTorchLevel: { _ in },
        readings: { AsyncStream { _ in } },
        setISO: { _ in },
        setShutterDuration: { _ in },
        exposureLimits: { .fallback },
        setAutoExposure: {},
        setAutoWhiteBalance: {},
        setExposureLocked: { _ in },
        setLensPosition: { _ in },
        setAutoFocus: {},
        setFocusLocked: { _ in },
        setFrameRate: { _ in },
        requestAuthorization: { .authorized },
        authorizationStatus: { .authorized },
        events: { AsyncStream { _ in } },
        pixelBufferStream: { AsyncStream { _ in } },
        previewView: { await _mockPreviewView() },
        updateOverlays: { _ in },
        updateTextOverlays: { _ in },
        showStill: { _ in },
        setPreviewScaling: { _ in },
        setLabelsVisible: { _ in },
        setOverlayStyle: { _ in },
        setHistogramVisible: { _ in },
        setHistogramConfig: { _ in },
        setPreviewChannelGains: { _ in },
        setPreviewAdjustment: { _, _ in },
        setFrameDeliveryInterval: { _ in },
        setPreviewPerformanceMode: { _ in }
    )

    /// Returns realistic mock data with small delays to simulate real behavior.
    public static let happy = Self(
        startSession: {
            try await Task.sleep(nanoseconds: MockConstants.mediumDelayNanoseconds)
        },
        stopSession: {},
        capturePhoto: { _ in
            try await Task.sleep(nanoseconds: MockConstants.captureDelayNanoseconds)
            return Photo(
                fileDataRepresentation: Data(repeating: 0xFF, count: 1024),
                photoDimensions: CGSize(width: 4032, height: 3024),
                timestamp: .now,
                isRawPhoto: false
            )
        },
        setPhotoAspectRatio: { _ in },
        setVideoMode: { _ in },
        recordMovie: { _ in
            try await Task.sleep(nanoseconds: MockConstants.captureDelayNanoseconds)
            return MockConstants.movieURL
        },
        stopRecording: {},
        pauseRecording: {},
        resumeRecording: {},
        setVideoSettings: { _ in },
        activeCapture: { nil },
        switchCamera: { _ in
            try await Task.sleep(nanoseconds: MockConstants.mediumDelayNanoseconds)
        },
        setLens: { _ in },
        setFlashMode: { _ in },
        focus: { _ in },
        setZoomFactor: { _ in },
        setVisualZoom: { _, _, _ in },
        setExposureBias: { _ in },
        exposureBiasRange: { PhotoCaptureClient.defaultExposureBiasRange },
        setWhiteBalanceKelvin: { _ in },
        setWhiteBalanceTint: { _ in },
        zoomFactorRange: { 1.0...5.0 },
        setTorchLevel: { _ in },
        readings: { AsyncStream { $0.yield(.sample) } },
        setISO: { _ in },
        setShutterDuration: { _ in },
        exposureLimits: { .fallback },
        setAutoExposure: {},
        setAutoWhiteBalance: {},
        setExposureLocked: { _ in },
        setLensPosition: { _ in },
        setAutoFocus: {},
        setFocusLocked: { _ in },
        setFrameRate: { _ in },
        requestAuthorization: { .authorized },
        authorizationStatus: { .authorized },
        events: {
            AsyncStream { continuation in
                Task {
                    try? await Task.sleep(nanoseconds: MockConstants.mediumDelayNanoseconds)
                    continuation.yield(.sessionStarted)
                }
            }
        },
        pixelBufferStream: { AsyncStream { _ in } },
        previewView: { await _mockPreviewView() },
        updateOverlays: { _ in },
        updateTextOverlays: { _ in },
        showStill: { _ in },
        setPreviewScaling: { _ in },
        setLabelsVisible: { _ in },
        setOverlayStyle: { _ in },
        setHistogramVisible: { _ in },
        setHistogramConfig: { _ in },
        setPreviewChannelGains: { _ in },
        setPreviewAdjustment: { _, _ in },
        setFrameDeliveryInterval: { _ in },
        setPreviewPerformanceMode: { _ in }
    )

    /// Throws errors for operations that can fail.
    public static let failing = Self(
        startSession: {
            throw PhotoCaptureClient.Error.notAuthorized
        },
        stopSession: {},
        capturePhoto: { _ in
            throw PhotoCaptureClient.Error.captureFailed("Mock capture failure")
        },
        setPhotoAspectRatio: { _ in },
        setVideoMode: { _ in throw PhotoCaptureClient.Error.cannotAddOutput },
        recordMovie: { _ in throw PhotoCaptureClient.Error.captureFailed("Mock recording failure") },
        stopRecording: {},
        pauseRecording: {},
        resumeRecording: {},
        setVideoSettings: { _ in },
        activeCapture: { nil },
        switchCamera: { position in
            throw PhotoCaptureClient.Error.captureDeviceNotFound(position)
        },
        setLens: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setFlashMode: { _ in },
        focus: { _ in
            throw PhotoCaptureClient.Error.focusModeNotSupported
        },
        setZoomFactor: { _ in
            throw PhotoCaptureClient.Error.zoomFactorOutOfRange(min: 1.0, max: 10.0)
        },
        setVisualZoom: { _, _, _ in },
        setExposureBias: { _ in
            throw PhotoCaptureClient.Error.captureSessionNotRunning
        },
        exposureBiasRange: { PhotoCaptureClient.defaultExposureBiasRange },
        setWhiteBalanceKelvin: { _ in
            throw PhotoCaptureClient.Error.captureSessionNotRunning
        },
        setWhiteBalanceTint: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        zoomFactorRange: { 1.0...5.0 },
        setTorchLevel: { _ in
            throw PhotoCaptureClient.Error.captureSessionNotRunning
        },
        readings: { AsyncStream { _ in } },
        setISO: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setShutterDuration: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        exposureLimits: { .fallback },
        setAutoExposure: { throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setAutoWhiteBalance: { throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setExposureLocked: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setLensPosition: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setAutoFocus: { throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setFocusLocked: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        setFrameRate: { _ in throw PhotoCaptureClient.Error.captureSessionNotRunning },
        requestAuthorization: { .denied },
        authorizationStatus: { .denied },
        events: {
            AsyncStream { continuation in
                Task {
                    try? await Task.sleep(nanoseconds: MockConstants.mediumDelayNanoseconds)
                    continuation.yield(.sessionRuntimeError("Mock runtime error"))
                    continuation.finish()
                }
            }
        },
        pixelBufferStream: { AsyncStream { _ in } },
        previewView: { await _mockPreviewView() },
        updateOverlays: { _ in },
        updateTextOverlays: { _ in },
        showStill: { _ in },
        setPreviewScaling: { _ in },
        setLabelsVisible: { _ in },
        setOverlayStyle: { _ in },
        setHistogramVisible: { _ in },
        setHistogramConfig: { _ in },
        setPreviewChannelGains: { _ in },
        setPreviewAdjustment: { _, _ in },
        setFrameDeliveryInterval: { _ in },
        setPreviewPerformanceMode: { _ in }
    )
}

// MARK: - Sample Readings

extension PhotoCaptureClient.DeviceReadings {
    /// A plausible daylight reading from a wide camera, for previews and the happy mock.
    public static let sample = Self(
        exposure: .init(iso: 100, duration: 1.0 / 120, bias: 0, isManual: false),
        whiteBalance: .init(kelvin: 5200, tint: 0, isManual: false),
        focus: .init(lensPosition: 0.5, isManual: false),
        optics: .init(aperture: 1.8, zoomFactor: 1, torchLevel: 0, fieldOfView: 69.4)
    )
}
