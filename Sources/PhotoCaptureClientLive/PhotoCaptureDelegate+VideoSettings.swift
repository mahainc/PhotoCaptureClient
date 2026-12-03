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
    /// movie connection's codec and stabilization.
    func applyVideoSettings(on session: AVCaptureSession) {
        applyVideoFormat()
        syncMicrophone(on: session)
        applyMovieConnectionSettings()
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
        } catch {
            onLog?("Microphone unavailable (\(error.localizedDescription)); movies record without sound")
        }
    }

    func detachMicrophone(from session: AVCaptureSession) {
        if let audioInput {
            session.removeInput(audioInput)
        }
        audioInput = nil
    }

    /// Set the movie connection's codec and stabilization to the nearest the hardware offers.
    private func applyMovieConnectionSettings() {
        guard let movieOutput, let connection = movieOutput.connection(with: .video) else { return }
        let codec = videoSettings.codec.avCodecType
        if movieOutput.availableVideoCodecTypes.contains(codec) {
            movieOutput.setOutputSettings([AVVideoCodecKey: codec], for: connection)
        }
        if let format = currentDevice?.activeFormat {
            connection.preferredVideoStabilizationMode = Self.stabilizationMode(
                nearest: videoSettings.stabilization,
                on: format
            )
        }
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
            let hasShape = settings.aspectRatio.matches(width: Int(dimensions.width), height: Int(dimensions.height))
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
        let movieConnection = movieOutput?.connection(with: .video)
        return PhotoCaptureClient.ActiveCapture(
            width: Int(dimensions.width),
            height: Int(dimensions.height),
            framesPerSecond: Self.framesPerSecond(of: device),
            isHDREnabled: device.isVideoHDREnabled,
            isVideoMode: isVideoMode,
            stabilization: movieConnection.map {
                PhotoCaptureClient.VideoStabilization(avMode: $0.preferredVideoStabilizationMode)
            },
            codec: movieConnection.flatMap(movieCodec(on:)),
            recordsAudio: audioInput != nil
        )
    }

    /// The rate `device` is pinned to, from its shortest frame duration; 0 before it has one.
    private static func framesPerSecond(of device: AVCaptureDevice) -> Int {
        let frameSeconds = device.activeVideoMinFrameDuration.seconds
        guard frameSeconds > 0 else { return 0 }
        return Int((1 / frameSeconds).rounded())
    }

    /// The codec the movie output writes through `connection`; `nil` for one this client does not name.
    private func movieCodec(on connection: AVCaptureConnection) -> PhotoCaptureClient.VideoCodec? {
        let codecName = movieOutput?.outputSettings(for: connection)[AVVideoCodecKey] as? String
        return codecName.flatMap { PhotoCaptureClient.VideoCodec(avCodecType: AVVideoCodecType(rawValue: $0)) }
    }
}
