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

    /// Put the current device on the format nearest `videoSettings`, with HDR when asked and offered.
    private func applyVideoFormat() {
        guard let device = currentDevice,
            let format = Self.videoFormat(for: videoSettings, among: device.formats),
            (try? device.lockForConfiguration()) != nil
        else { return }
        device.activeFormat = format
        // Turning HDR on or off on a format without it raises an exception.
        if format.isVideoHDRSupported {
            device.automaticallyAdjustsVideoHDREnabled = false
            device.isVideoHDREnabled = videoSettings.isHDREnabled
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
    /// then HDR-capable when asked, then unbinned. `nil` when no format has the shape.
    static func videoFormat(
        for settings: PhotoCaptureClient.VideoSettings,
        among formats: [AVCaptureDevice.Format]
    ) -> AVCaptureDevice.Format? {
        let candidates = formats.filter { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let reachesFrameRate = format.videoSupportedFrameRateRanges.contains {
                $0.maxFrameRate >= minimumVideoFrameRate
            }
            let fitsHeight = dimensions.height <= settings.targetHeight
            return settings.aspectRatio.matches(dimensions) && fitsHeight && reachesFrameRate
        }
        return candidates.max { rank(of: $0, for: settings) < rank(of: $1, for: settings) }
    }

    /// How well `format` serves `settings` among formats of the right shape and size; higher is better.
    private static func rank(
        of format: AVCaptureDevice.Format,
        for settings: PhotoCaptureClient.VideoSettings
    ) -> (height: Int32, hdr: Int, unbinned: Int) {
        let height = CMVideoFormatDescriptionGetDimensions(format.formatDescription).height
        let servesHDR = settings.isHDREnabled && format.isVideoHDRSupported
        return (height, servesHDR ? 1 : 0, format.isVideoBinned ? 0 : 1)
    }

    /// The strongest stabilization at or below `requested` that `format` offers.
    static func stabilizationMode(
        nearest requested: PhotoCaptureClient.VideoStabilization,
        on format: AVCaptureDevice.Format
    ) -> AVCaptureVideoStabilizationMode {
        requested.avStabilizationModesByPreference.first { format.isVideoStabilizationModeSupported($0) } ?? .off
    }
}

extension PhotoCaptureClient.VideoSettings {
    /// The frame height the format search aims for.
    var targetHeight: Int32 {
        switch resolution {
            case .hd: 720
            case .fullHD: 1080
            case .ultraHD: aspectRatio == .widescreen ? Self.ultraHDWidescreenHeight : Self.fullSensorHeight
        }
    }

    /// The rows of a 3840 × 2160 frame.
    private static let ultraHDWidescreenHeight: Int32 = 2160
    /// The rows of the sensor's full 4032 × 3024 frame, the tallest 4:3 movie format.
    private static let fullSensorHeight: Int32 = 3024
}

extension PhotoCaptureClient.VideoAspectRatio {
    /// Whether a frame of `dimensions` has this shape.
    func matches(_ dimensions: CMVideoDimensions) -> Bool {
        Int(dimensions.width) * proportion.height == Int(dimensions.height) * proportion.width
    }

    /// The frame's width to height in lowest terms.
    private var proportion: (width: Int, height: Int) {
        switch self {
            case .widescreen: Self.widescreenProportion
            case .standard: Self.standardProportion
        }
    }

    private static let widescreenProportion = (width: 16, height: 9)
    private static let standardProportion = (width: 4, height: 3)
}
