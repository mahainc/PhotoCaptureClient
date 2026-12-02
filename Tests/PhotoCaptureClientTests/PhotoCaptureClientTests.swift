import Dependencies
@testable import PhotoCaptureClient
import XCTest

final class PhotoCaptureClientTests: XCTestCase {
    func testHappyPath() async throws {
        try await withDependencies {
            $0.photoCapture = .happy
        } operation: {
            @Dependency(\.photoCapture) var client

            let status = await client.requestAuthorization()
            XCTAssertEqual(status, .authorized)

            try await client.startSession()

            let photo = try await client.capturePhoto(.default)
            XCTAssertTrue(photo.hasData)
            XCTAssertEqual(photo.photoDimensions, CGSize(width: 4032, height: 3024))
            XCTAssertFalse(photo.isRawPhoto)

            await client.stopSession()
        }
    }

    func testNoopPath() async throws {
        try await withDependencies {
            $0.photoCapture = .noop
        } operation: {
            @Dependency(\.photoCapture) var client

            let status = client.authorizationStatus()
            XCTAssertEqual(status, .authorized)

            try await client.startSession()
            let photo = try await client.capturePhoto(.default)
            XCTAssertFalse(photo.hasData)
            await client.stopSession()
        }
    }

    func testFailingPath() async {
        await withDependencies {
            $0.photoCapture = .failing
        } operation: {
            @Dependency(\.photoCapture) var client

            let status = client.authorizationStatus()
            XCTAssertEqual(status, .denied)

            do {
                try await client.startSession()
                XCTFail("Expected error")
            } catch {
                XCTAssertTrue(error is PhotoCaptureClient.Error)
            }

            do {
                _ = try await client.capturePhoto(.default)
                XCTFail("Expected error")
            } catch {
                XCTAssertTrue(error is PhotoCaptureClient.Error)
            }
        }
    }

    func testPreviewPerformanceModeIsCallable() async {
        await withDependencies {
            $0.photoCapture = .happy
        } operation: {
            @Dependency(\.photoCapture) var client
            await client.setPreviewPerformanceMode(.reduced)
            await client.setPreviewPerformanceMode(.full)
        }
    }

    func testExposureAndZoomRangesAreValid() async {
        await withDependencies {
            $0.photoCapture = .happy
        } operation: {
            @Dependency(\.photoCapture) var client

            let exposureRange = await client.exposureBiasRange()
            XCTAssertEqual(exposureRange, (-2.0)...(2.0))
            XCTAssertLessThan(exposureRange.lowerBound, exposureRange.upperBound)

            let zoomRange = await client.zoomFactorRange()
            XCTAssertEqual(zoomRange, 1.0...5.0)
            XCTAssertGreaterThanOrEqual(zoomRange.lowerBound, 1.0)
            XCTAssertLessThanOrEqual(zoomRange.upperBound, 10.0)
        }
    }

    func testHardwareControlSettersAreCallable() async throws {
        try await withDependencies {
            $0.photoCapture = .happy
        } operation: {
            @Dependency(\.photoCapture) var client

            try await client.setExposureBias(0.5)
            try await client.setWhiteBalanceKelvin(5500)
            try await client.setTorchLevel(0.0)
            try await client.setTorchLevel(0.7)
        }
    }

    func testHardwareControlSettersThrowOnFailingClient() async {
        await withDependencies {
            $0.photoCapture = .failing
        } operation: {
            @Dependency(\.photoCapture) var client

            let setters: [@Sendable () async throws -> Void] = [
                { try await client.setExposureBias(1.0) },
                { try await client.setWhiteBalanceKelvin(6500) },
                { try await client.setTorchLevel(1.0) },
            ]
            await Self.assertEachThrows(setters)

            // Range queries never throw, even on the failing client.
            let exposureRange = await client.exposureBiasRange()
            XCTAssertLessThan(exposureRange.lowerBound, exposureRange.upperBound)
            let zoomRange = await client.zoomFactorRange()
            XCTAssertLessThanOrEqual(zoomRange.upperBound, 10.0)
        }
    }

    func testHappyReadingsStartWithTheCurrentValues() async {
        await withDependencies {
            $0.photoCapture = .happy
        } operation: {
            @Dependency(\.photoCapture) var client

            var iterator = await client.readings().makeAsyncIterator()
            let first = await iterator.next()

            XCTAssertEqual(first, .sample)
        }
    }

    func testFailingManualExposureThrowsAndLimitsStillAnswer() async {
        await withDependencies {
            $0.photoCapture = .failing
        } operation: {
            @Dependency(\.photoCapture) var client

            let setters: [@Sendable () async throws -> Void] = [
                { try await client.setISO(400) },
                { try await client.setShutterDuration(1.0 / 60) },
                { try await client.setAutoExposure() },
                { try await client.setAutoWhiteBalance() },
                { try await client.setLens(.wide) },
            ]
            await Self.assertEachThrows(setters)

            let limits = await client.exposureLimits()
            XCTAssertEqual(limits, .fallback)
        }
    }

    func testFailingFocusTintLocksAndFrameRateThrow() async {
        await withDependencies {
            $0.photoCapture = .failing
        } operation: {
            @Dependency(\.photoCapture) var client

            let setters: [@Sendable () async throws -> Void] = [
                { try await client.setWhiteBalanceTint(10) },
                { try await client.setLensPosition(0.5) },
                { try await client.setAutoFocus() },
                { try await client.setFocusLocked(true) },
                { try await client.setExposureLocked(true) },
                { try await client.setFrameRate(60) },
            ]
            await Self.assertEachThrows(setters)
        }
    }

    /// Fails unless every setter throws a `PhotoCaptureClient.Error`.
    private static func assertEachThrows(_ setters: [@Sendable () async throws -> Void]) async {
        for setter in setters {
            do {
                try await setter()
                XCTFail("Expected error")
            } catch {
                XCTAssertTrue(error is PhotoCaptureClient.Error)
            }
        }
    }

    func testPreviewAdjustmentsCoverTheToneAndLookControls() {
        XCTAssertEqual(
            Set(PhotoCaptureClient.PreviewAdjustment.allCases),
            [.brightness, .contrast, .saturation, .highlights, .shadows, .warmth, .vignette, .sharpness, .grain]
        )
    }

    func testPhotoSettingsDefaultToAnUprightUnfilteredHEIF() {
        let settings = PhotoCaptureClient.PhotoSettings()
        XCTAssertEqual(settings.format, .heif)
        XCTAssertEqual(settings.rotationAngle, 90)
        XCTAssertFalse(settings.appliesPreviewLook)
    }

    func testFallbackExposureLimitsAreOrdered() {
        let limits = PhotoCaptureClient.ExposureLimits.fallback
        XCTAssertLessThan(limits.iso.lowerBound, limits.iso.upperBound)
        XCTAssertLessThan(limits.duration.lowerBound, limits.duration.upperBound)
        XCTAssertGreaterThan(limits.duration.lowerBound, 0)
    }

    func testPhotoSettingsConvenience() {
        let defaultSettings = PhotoCaptureClient.PhotoSettings.default
        XCTAssertEqual(defaultSettings.flashMode, .auto)
        XCTAssertEqual(defaultSettings.qualityPrioritization, .balanced)

        let highQuality = PhotoCaptureClient.PhotoSettings.highQuality
        XCTAssertEqual(highQuality.qualityPrioritization, .quality)

        let fast = PhotoCaptureClient.PhotoSettings.fast
        XCTAssertEqual(fast.flashMode, .off)
        XCTAssertEqual(fast.qualityPrioritization, .speed)
    }
}
