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

        // MARK: - Private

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
