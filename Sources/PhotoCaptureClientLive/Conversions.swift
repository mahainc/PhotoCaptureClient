@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import HistogramKit
import ImageIO
import PhotoCaptureClient
import os

#if os(iOS)
    import UIKit
    import MetalKit
#endif

// MARK: - AVFoundation → Domain Conversions

extension PhotoCaptureClient.FlashMode {
    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
            case .off: .off
            case .on: .on
            case .auto: .auto
        }
    }
}

extension PhotoCaptureClient.QualityPrioritization {
    var avQualityPrioritization: AVCapturePhotoOutput.QualityPrioritization {
        switch self {
            case .speed: .speed
            case .balanced: .balanced
            case .quality: .quality
        }
    }
}

extension PhotoCaptureClient.VideoCodec {
    var avCodecType: AVVideoCodecType {
        switch self {
            case .hevc: .hevc
            case .h264: .h264
        }
    }
}

extension PhotoCaptureClient.VideoCodec {
    /// The codec `avCodecType` stands for; `nil` for one this client does not name (ProRes, JPEG).
    init?(avCodecType: AVVideoCodecType) {
        switch avCodecType {
            case .hevc: self = .hevc
            case .h264: self = .h264
            default: return nil
        }
    }
}

extension PhotoCaptureClient.VideoStabilization {
    /// The choice `avMode` serves; every cinematic flavour reads as Cinematic, anything unnamed as Off.
    init(avMode: AVCaptureVideoStabilizationMode) {
        switch avMode {
            case .standard: self = .standard
            case .cinematic, .cinematicExtended, .cinematicExtendedEnhanced: self = .cinematic
            default: self = .off
        }
    }

    /// The modes that serve this choice, strongest first, ending at Off, which every format offers.
    var avStabilizationModesByPreference: [AVCaptureVideoStabilizationMode] {
        switch self {
            case .off: [.off]
            case .standard: [.standard, .off]
            case .cinematic: [.cinematic, .standard, .off]
        }
    }
}

extension AVAuthorizationStatus {
    static func from(_ status: AVAuthorizationStatus) -> PhotoCaptureClient.AuthorizationStatus {
        switch status {
            case .notDetermined: .notDetermined
            case .restricted: .restricted
            case .denied: .denied
            case .authorized: .authorized
            @unknown default: .notDetermined
        }
    }
}

#if os(iOS)
    extension AVCaptureSession.InterruptionReason {
        var domainReason: PhotoCaptureClient.InterruptionReason {
            switch self {
                case .videoDeviceNotAvailableInBackground:
                    .videoDeviceNotAvailableInBackground
                case .audioDeviceInUseByAnotherClient:
                    .audioDeviceInUseByAnotherClient
                case .videoDeviceInUseByAnotherClient:
                    .videoDeviceInUseByAnotherClient
                case .videoDeviceNotAvailableWithMultipleForegroundApps:
                    .videoDeviceNotAvailableWithMultipleForegroundApps
                case .videoDeviceNotAvailableDueToSystemPressure:
                    .videoDeviceNotAvailableDueToSystemPressure
                case .sensitiveContentMitigationActivated:
                    .unknown
                @unknown default:
                    .unknown
            }
        }
    }
#endif
