import ComposableArchitecture
import PhotoCaptureClient

extension PhotoCaptureClient: DependencyKey {
    public static let liveValue: PhotoCaptureClient = {
        let actor = PhotoCaptureClientActor()

        return PhotoCaptureClient(
            startSession: {
                try await actor.startSession()
            },
            stopSession: {
                await actor.stopSession()
            },
            capturePhoto: { settings in
                try await actor.capturePhoto(settings: settings)
            },
            setPhotoAspectRatio: { ratio in
                await actor.setPhotoAspectRatio(ratio)
            },
            setVideoMode: { isOn in
                await actor.setVideoMode(isOn)
            },
            recordMovie: { rotationAngle in
                try await actor.recordMovie(rotationAngle: rotationAngle)
            },
            stopRecording: {
                await actor.stopRecording()
            },
            pauseRecording: {
                await actor.pauseRecording()
            },
            resumeRecording: {
                await actor.resumeRecording()
            },
            setVideoSettings: { settings in
                await actor.setVideoSettings(settings)
            },
            activeCapture: {
                await actor.activeCapture()
            },
            switchCamera: { position in
                try await actor.switchCamera(to: position)
            },
            setLens: { lens in
                try await actor.setLens(lens)
            },
            setFlashMode: { mode in
                await actor.setFlashMode(mode)
            },
            focus: { point in
                try await actor.focus(at: point)
            },
            setZoomFactor: { factor in
                try await actor.setZoomFactor(factor)
            },
            setVisualZoom: { factor, anchorX, anchorY in
                await actor.setVisualZoom(factor: factor, anchorX: anchorX, anchorY: anchorY)
            },
            setExposureBias: { bias in
                try await actor.setExposureBias(bias)
            },
            exposureBiasRange: {
                await actor.exposureBiasRange()
            },
            setWhiteBalanceKelvin: { kelvin in
                try await actor.setWhiteBalanceKelvin(kelvin)
            },
            setWhiteBalanceTint: { tint in
                try await actor.setWhiteBalanceTint(tint)
            },
            zoomFactorRange: {
                await actor.zoomFactorRange()
            },
            setTorchLevel: { level in
                try await actor.setTorchLevel(level)
            },
            readings: {
                await actor.readings()
            },
            setISO: { iso in
                try await actor.setISO(iso)
            },
            setShutterDuration: { seconds in
                try await actor.setShutterDuration(seconds)
            },
            exposureLimits: {
                await actor.exposureLimits()
            },
            setAutoExposure: {
                try await actor.setAutoExposure()
            },
            setAutoWhiteBalance: {
                try await actor.setAutoWhiteBalance()
            },
            setExposureLocked: { isLocked in
                try await actor.setExposureLocked(isLocked)
            },
            setLensPosition: { position in
                try await actor.setLensPosition(position)
            },
            setAutoFocus: {
                try await actor.setAutoFocus()
            },
            setFocusLocked: { isLocked in
                try await actor.setFocusLocked(isLocked)
            },
            setFrameRate: { framesPerSecond in
                try await actor.setFrameRate(framesPerSecond)
            },
            requestAuthorization: {
                await actor.requestAuthorization()
            },
            authorizationStatus: {
                actor.authorizationStatus()
            },
            events: {
                await actor.observeEvents()
            },
            pixelBufferStream: {
                await actor.observePixelBuffers()
            },
            previewView: {
                await actor.getPreviewView()
            },
            updateOverlays: { overlays in
                Task { await actor.updateOverlays(overlays) }
            },
            updateTextOverlays: { overlays in
                Task { await actor.updateTextOverlays(overlays) }
            },
            showStill: { still in
                Task { await actor.showStill(still) }
            },
            setPreviewScaling: { scaling in
                Task { await actor.setPreviewScaling(scaling) }
            },
            setLabelsVisible: { visible in
                Task { await actor.setLabelsVisible(visible) }
            },
            setOverlayStyle: { style in
                Task { await actor.setOverlayStyle(style) }
            },
            setHistogramVisible: { visible in
                Task { await actor.setHistogramVisible(visible) }
            },
            setHistogramConfig: { config in
                Task { await actor.setHistogramConfig(config) }
            },
            setPreviewChannelGains: { gains in
                Task { await actor.setChannelGains(gains) }
            },
            setPreviewAdjustment: { adjustment, value in
                Task { await actor.setPreviewAdjustment(adjustment, to: value) }
            },
            setFrameDeliveryInterval: { seconds in
                await actor.setFrameDeliveryInterval(seconds)
            },
            setPreviewPerformanceMode: { mode in
                await actor.setPreviewPerformanceMode(mode)
            }
        )
    }()
}
