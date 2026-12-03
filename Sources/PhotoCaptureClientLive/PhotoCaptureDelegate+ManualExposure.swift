#if os(iOS)
    @preconcurrency import AVFoundation
    import Foundation
    import PhotoCaptureClient

    extension PhotoCaptureDelegate {
        /// The CMTime timescale manual exposure durations are expressed in (a nanosecond).
        private static let durationTimescale: CMTimeScale = 1_000_000_000

        /// Set ISO by hand, clamped to the active format; keeps the current exposure duration.
        func setISO(_ iso: Float) throws {
            let device = try activeDevice()
            let format = device.activeFormat
            try setCustomExposure(
                on: device,
                duration: device.exposureDuration,
                iso: min(max(iso, format.minISO), format.maxISO)
            )
        }

        /// Set the exposure duration in seconds by hand, clamped to the active format; keeps the current ISO.
        func setShutterDuration(_ seconds: Double) throws {
            let device = try activeDevice()
            let format = device.activeFormat
            let limits = format.minExposureDuration.seconds...format.maxExposureDuration.seconds
            let clamped = min(max(seconds, limits.lowerBound), limits.upperBound)
            try setCustomExposure(
                on: device,
                duration: CMTime(seconds: clamped, preferredTimescale: Self.durationTimescale),
                iso: device.iso
            )
        }

        /// The active format's manual-exposure limits, or the fallback before any device is active.
        func exposureLimits() -> PhotoCaptureClient.ExposureLimits {
            guard let format = currentDevice?.activeFormat else { return .fallback }
            return PhotoCaptureClient.ExposureLimits(
                iso: format.minISO...format.maxISO,
                duration: format.minExposureDuration.seconds...format.maxExposureDuration.seconds
            )
        }

        /// Return exposure to continuous auto. A no-op on a device that does not support it.
        func setAutoExposure() throws {
            let device = try activeDevice()
            guard device.isExposureModeSupported(.continuousAutoExposure) else { return }
            try device.lockForConfiguration()
            device.exposureMode = .continuousAutoExposure
            device.unlockForConfiguration()
        }

        /// Return white balance to continuous auto. A no-op on a device that does not support it.
        func setAutoWhiteBalance() throws {
            let device = try activeDevice()
            guard device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) else { return }
            try device.lockForConfiguration()
            device.whiteBalanceMode = .continuousAutoWhiteBalance
            device.unlockForConfiguration()
        }

        // MARK: - Focus, Locks and Frame Rate

        /// Hold the lens at `position` in `0...1` (`0` closest, `1` farthest), turning autofocus off until
        /// `setAutoFocus` is called. A no-op on a device without manual focus.
        func setLensPosition(_ position: Float) throws {
            let device = try activeDevice()
            guard device.isLockingFocusWithCustomLensPositionSupported else { return }
            try device.lockForConfiguration()
            device.setFocusModeLocked(lensPosition: min(max(position, 0), 1))
            device.unlockForConfiguration()
        }

        /// Return focus to continuous autofocus. A no-op on a device that does not support it.
        func setAutoFocus() throws {
            try setFocusMode(.continuousAutoFocus)
        }

        /// Hold focus where it is now, or return it to continuous autofocus.
        func setFocusLocked(_ isLocked: Bool) throws {
            try setFocusMode(isLocked ? .locked : .continuousAutoFocus)
        }

        /// Hold the automatic exposure where it is now, or let it run again. Exposure set by hand (custom
        /// ISO or shutter) is left as it is either way.
        func setExposureLocked(_ isLocked: Bool) throws {
            let device = try activeDevice()
            guard device.exposureMode != .custom else { return }
            let mode: AVCaptureDevice.ExposureMode = isLocked ? .locked : .continuousAutoExposure
            guard device.isExposureModeSupported(mode) else { return }
            try device.lockForConfiguration()
            device.exposureMode = mode
            device.unlockForConfiguration()
        }

        /// Run the camera at `framesPerSecond`, remembered for later formats. In video mode a format that
        /// cannot reach it is swapped for the nearest one that can; otherwise the rate stays as it was
        /// (`activeCapture` reports what runs).
        func setFrameRate(_ framesPerSecond: Int) throws {
            requestedFrameRate = framesPerSecond
            let device = try activeDevice()
            if isVideoMode, !Self.format(device.activeFormat, runsAt: framesPerSecond) {
                setVideoSettings(videoSettings)
            }
            guard Self.format(device.activeFormat, runsAt: framesPerSecond) else { return }
            try device.lockForConfiguration()
            Self.run(device, at: framesPerSecond)
            device.unlockForConfiguration()
        }

        /// Whether `format` can run at `framesPerSecond`.
        static func format(
            _ format: AVCaptureDevice.Format,
            runsAt framesPerSecond: Int
        ) -> Bool {
            let rate = Double(framesPerSecond)
            return format.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= rate && rate <= $0.maxFrameRate }
        }

        /// Pin `device` to `framesPerSecond`. Caller holds `lockForConfiguration` and has checked the format.
        static func run(
            _ device: AVCaptureDevice,
            at framesPerSecond: Int
        ) {
            let frameDuration = CMTime(value: 1, timescale: CMTimeScale(framesPerSecond))
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
        }

        // MARK: - Private

        /// Switch the focus mode; a no-op on a device that does not support `mode`.
        private func setFocusMode(_ mode: AVCaptureDevice.FocusMode) throws {
            let device = try activeDevice()
            guard device.isFocusModeSupported(mode) else { return }
            try device.lockForConfiguration()
            device.focusMode = mode
            device.unlockForConfiguration()
        }

        private func activeDevice() throws -> AVCaptureDevice {
            guard let currentDevice else { throw PhotoCaptureClient.Error.captureSessionNotRunning }
            return currentDevice
        }

        /// Apply a custom duration + ISO; a no-op on a device without custom exposure.
        private func setCustomExposure(
            on device: AVCaptureDevice,
            duration: CMTime,
            iso: Float
        ) throws {
            guard device.isExposureModeSupported(.custom) else { return }
            try device.lockForConfiguration()
            device.setExposureModeCustom(duration: duration, iso: iso)
            device.unlockForConfiguration()
        }
    }
#endif
