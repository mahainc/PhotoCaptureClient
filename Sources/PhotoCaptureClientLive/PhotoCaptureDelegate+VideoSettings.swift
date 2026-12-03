@preconcurrency import AVFoundation
import Foundation
import PhotoCaptureClient

// MARK: - Applying video settings

extension PhotoCaptureDelegate {
    /// Keep `settings` for video mode, and apply them now when video mode is on.
    func setVideoSettings(_ settings: PhotoCaptureClient.VideoSettings) {
        videoSettings = settings
        guard isVideoMode, let session = captureSession else { return }
        session.beginConfiguration()
        applyVideoSettings(on: session)
        session.commitConfiguration()
    }

    /// Apply `videoSettings` inside `session`'s open configuration: the format, the microphone, then the
    /// stabilization. The codec and the frame shape are taken when a recording starts.
    func applyVideoSettings(on session: AVCaptureSession) {
        applyVideoFormat()
        syncMicrophone(on: session)
        applyFrameStabilization()
    }

    /// Put the current device on the format nearest `videoSettings` and `requestedFrameRate`, with HDR when
    /// asked and offered, running at the requested rate when the format reaches it.
    private func applyVideoFormat() {
        guard let device = currentDevice,
            let format = Self.videoFormat(for: videoSettings, frameRate: requestedFrameRate, among: device.formats),
            (try? device.lockForConfiguration()) != nil
        else { return }
        device.activeFormat = format
        // Turning HDR on or off on a format without it raises an exception.
        if format.isVideoHDRSupported {
            device.automaticallyAdjustsVideoHDREnabled = false
            device.isVideoHDREnabled = videoSettings.isHDREnabled
        }
        if let requestedFrameRate, Self.format(format, runsAt: requestedFrameRate) {
            Self.run(device, at: requestedFrameRate)
        }
        device.unlockForConfiguration()
        let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        onLog?("Video format \(dimensions.width)x\(dimensions.height), HDR \(device.isVideoHDREnabled)")
    }

    /// Add the microphone when movies record sound, and remove it when they do not.
    private func syncMicrophone(on session: AVCaptureSession) {
        guard videoSettings.recordsAudio else {
            detachMicrophone(from: session)
            return
        }
        guard audioInput == nil else { return }
        attachMicrophone(to: session)
    }

    /// Add the microphone so movies have sound; without one, or without access to it, they record silent.
    private func attachMicrophone(to session: AVCaptureSession) {
        guard let microphone = AVCaptureDevice.default(for: .audio) else {
            onLog?("No microphone; movies record without sound")
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: microphone)
            guard session.canAddInput(input) else {
                onLog?("The session refused the microphone; movies record without sound")
                return
            }
            session.addInput(input)
            audioInput = input
            attachAudioDataOutput(to: session)
        } catch {
            onLog?("Microphone unavailable (\(error.localizedDescription)); movies record without sound")
        }
    }

    /// Deliver the microphone's sound to this delegate, which hands it to the movie being written.
    private func attachAudioDataOutput(to session: AVCaptureSession) {
        let output = AVCaptureAudioDataOutput()
        guard session.canAddOutput(output) else {
            onLog?("The session refused the sound output; movies record without sound")
            return
        }
        output.setSampleBufferDelegate(self, queue: audioDataQueue)
        session.addOutput(output)
        audioDataOutput = output
    }

    func detachMicrophone(from session: AVCaptureSession) {
        if let audioDataOutput {
            session.removeOutput(audioDataOutput)
        }
        audioDataOutput = nil
        if let audioInput {
            session.removeInput(audioInput)
        }
        audioInput = nil
    }

    /// Steady the camera frames — the preview and the movie alike — as `videoSettings` asks, to the nearest
    /// the format offers.
    private func applyFrameStabilization() {
        guard let connection = videoDataOutput?.connection(with: .video), let format = currentDevice?.activeFormat
        else {
            return
        }
        connection.preferredVideoStabilizationMode = Self.stabilizationMode(
            nearest: videoSettings.stabilization,
            on: format
        )
    }

    /// The codec movies are written with: the one `videoSettings` asks for when the writer offers it, the
    /// writer's first otherwise; `nil` without a video output.
    var movieCodec: AVVideoCodecType? {
        guard let videoDataOutput else { return nil }
        let available = videoDataOutput.availableVideoCodecTypesForAssetWriter(writingTo: .mov)
        let asked = videoSettings.codec.avCodecType
        return available.contains(asked) ? asked : available.first
    }
}

// MARK: - Choosing a format

extension PhotoCaptureDelegate {
    /// The lowest frame rate a movie format must reach.
    private static let minimumVideoFrameRate: Double = 30

    /// The device format nearest `settings`: the right shape, as tall as asked or the tallest below it,
    /// then reaching `frameRate` when one is asked, then HDR-capable when asked, then unbinned. `nil` when
    /// no format has the shape.
    static func videoFormat(
        for settings: PhotoCaptureClient.VideoSettings,
        frameRate: Int?,
        among formats: [AVCaptureDevice.Format]
    ) -> AVCaptureDevice.Format? {
        let candidates = formats.filter { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let reachesFrameRate = format.videoSupportedFrameRateRanges.contains {
                $0.maxFrameRate >= minimumVideoFrameRate
            }
            let fitsHeight = Int(dimensions.height) <= settings.targetHeight
            let hasShape = settings.sourceAspectRatio.matches(
                width: Int(dimensions.width),
                height: Int(dimensions.height)
            )
            return hasShape && fitsHeight && reachesFrameRate
        }
        return candidates.max {
            rank(of: $0, for: settings, frameRate: frameRate) < rank(of: $1, for: settings, frameRate: frameRate)
        }
    }

    /// How well `format` serves `settings` and `frameRate` among formats of the right shape and size; higher
    /// is better.
    private static func rank(
        of format: AVCaptureDevice.Format,
        for settings: PhotoCaptureClient.VideoSettings,
        frameRate: Int?
    ) -> (height: Int32, frameRate: Int, hdr: Int, unbinned: Int) {
        let height = CMVideoFormatDescriptionGetDimensions(format.formatDescription).height
        let reachesFrameRate = frameRate.map { Self.format(format, runsAt: $0) } ?? true
        let servesHDR = settings.isHDREnabled && format.isVideoHDRSupported
        return (height, reachesFrameRate ? 1 : 0, servesHDR ? 1 : 0, format.isVideoBinned ? 0 : 1)
    }

    /// The strongest stabilization at or below `requested` that `format` offers.
    static func stabilizationMode(
        nearest requested: PhotoCaptureClient.VideoStabilization,
        on format: AVCaptureDevice.Format
    ) -> AVCaptureVideoStabilizationMode {
        requested.avStabilizationModesByPreference.first { format.isVideoStabilizationModeSupported($0) } ?? .off
    }
}

// MARK: - Reporting

extension PhotoCaptureDelegate {
    /// What the current camera runs now; `nil` before a session has a device.
    func activeCapture() -> PhotoCaptureClient.ActiveCapture? {
        guard let device = currentDevice else { return nil }
        let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let frameConnection = isVideoMode ? videoDataOutput?.connection(with: .video) : nil
        return PhotoCaptureClient.ActiveCapture(
            width: Int(dimensions.width),
            height: Int(dimensions.height),
            framesPerSecond: Self.framesPerSecond(of: device),
            isHDREnabled: device.isVideoHDREnabled,
            isVideoMode: isVideoMode,
            stabilization: frameConnection.map {
                PhotoCaptureClient.VideoStabilization(avMode: $0.preferredVideoStabilizationMode)
            },
            codec: isVideoMode ? movieCodec.flatMap(PhotoCaptureClient.VideoCodec.init(avCodecType:)) : nil,
            recordsAudio: audioDataOutput != nil
        )
    }

    /// The rate `device` is pinned to, from its shortest frame duration; 0 before it has one.
    private static func framesPerSecond(of device: AVCaptureDevice) -> Int {
        let frameSeconds = device.activeVideoMinFrameDuration.seconds
        guard frameSeconds > 0 else { return 0 }
        return Int((1 / frameSeconds).rounded())
    }
}
