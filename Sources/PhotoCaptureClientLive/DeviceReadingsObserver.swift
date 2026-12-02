#if os(iOS)
    @preconcurrency import AVFoundation
    import Foundation
    import PhotoCaptureClient

    /// Watches the active capture device with KVO and streams its `DeviceReadings` to any number of
    /// subscribers. Changes are coalesced to one emission per `interval`, since ISO and exposure duration
    /// move almost every frame under automatic exposure.
    actor DeviceReadingsObserver {
        typealias Continuation = AsyncStream<PhotoCaptureClient.DeviceReadings>.Continuation

        /// The shortest gap between two emissions.
        private static let interval: Duration = .milliseconds(100)

        private var device: AVCaptureDevice?
        private var observations: [NSKeyValueObservation] = []
        private var subscribers: [UUID: Continuation] = [:]
        private var isEmissionScheduled = false

        /// Follow the device with `deviceID` from now on, or stop observing when it is `nil`. Takes the id,
        /// not the device, because `AVCaptureDevice` cannot be sent across isolation domains.
        func attach(toDeviceWithID deviceID: String?) {
            let device = deviceID.flatMap(AVCaptureDevice.init(uniqueID:))
            observations = device.map(observe) ?? []
            self.device = device
            scheduleEmission()
        }

        /// A stream of readings that starts with the current values.
        nonisolated func stream() -> AsyncStream<PhotoCaptureClient.DeviceReadings> {
            let id = UUID()
            return AsyncStream { continuation in
                Task { await self.subscribe(id, continuation) }
                continuation.onTermination = { _ in
                    Task { await self.unsubscribe(id) }
                }
            }
        }

        // MARK: - Private

        private func subscribe(
            _ id: UUID,
            _ continuation: Continuation
        ) {
            subscribers[id] = continuation
            if let device {
                continuation.yield(Self.readings(of: device))
            }
        }

        private func unsubscribe(_ id: UUID) {
            subscribers[id] = nil
        }

        private func observe(_ device: AVCaptureDevice) -> [NSKeyValueObservation] {
            [
                watch(device, \.iso),
                watch(device, \.exposureDuration),
                watch(device, \.exposureTargetBias),
                watch(device, \.exposureMode),
                watch(device, \.deviceWhiteBalanceGains),
                watch(device, \.whiteBalanceMode),
                watch(device, \.lensAperture),
                watch(device, \.videoZoomFactor),
                watch(device, \.torchLevel),
            ]
        }

        /// One KVO observation that schedules an emission whenever `keyPath` changes.
        private nonisolated func watch<Value>(
            _ device: AVCaptureDevice,
            _ keyPath: KeyPath<AVCaptureDevice, Value>
        ) -> NSKeyValueObservation {
            device.observe(keyPath) { [weak self] _, _ in
                Task { await self?.scheduleEmission() }
            }
        }

        /// Emit once after `interval`, however many changes arrive meanwhile.
        private func scheduleEmission() {
            guard isIdle else { return }
            isEmissionScheduled = true
            Task {
                try await Task.sleep(for: Self.interval)
                emit()
            }
        }

        /// Whether no emission is already pending.
        private var isIdle: Bool { !isEmissionScheduled }

        private func emit() {
            isEmissionScheduled = false
            guard let device else { return }
            let readings = Self.readings(of: device)
            for continuation in subscribers.values {
                continuation.yield(readings)
            }
        }

        /// The device's current white-balance gains held inside `1...maxWhiteBalanceGain`. A device that is
        /// still starting up can report gains outside it, and `temperatureAndTintValues(for:)` raises an
        /// exception rather than an error for those.
        private static func validGains(of device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
            let gains = device.deviceWhiteBalanceGains
            let valid = 1...max(device.maxWhiteBalanceGain, 1)
            return AVCaptureDevice.WhiteBalanceGains(
                redGain: gains.redGain.clamped(to: valid),
                greenGain: gains.greenGain.clamped(to: valid),
                blueGain: gains.blueGain.clamped(to: valid)
            )
        }

        private static func readings(of device: AVCaptureDevice) -> PhotoCaptureClient.DeviceReadings {
            PhotoCaptureClient.DeviceReadings(
                exposure: .init(
                    iso: device.iso,
                    duration: device.exposureDuration.seconds,
                    bias: device.exposureTargetBias,
                    isManual: device.exposureMode == .custom
                ),
                whiteBalance: .init(
                    kelvin: device.temperatureAndTintValues(for: Self.validGains(of: device)).temperature,
                    isManual: device.whiteBalanceMode == .locked
                ),
                optics: .init(
                    aperture: device.lensAperture,
                    zoomFactor: Double(device.videoZoomFactor),
                    torchLevel: device.hasTorch ? device.torchLevel : 0
                )
            )
        }
    }

    extension Float {
        /// The value held inside `range`.
        fileprivate func clamped(to range: ClosedRange<Float>) -> Float {
            min(max(self, range.lowerBound), range.upperBound)
        }
    }
#endif
