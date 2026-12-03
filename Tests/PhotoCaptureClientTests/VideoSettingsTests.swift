#if os(iOS)
    import AVFoundation
    import PhotoCaptureClient
    import Testing

    @testable import PhotoCaptureClientLive

    @Suite("Video settings")
    struct VideoSettingsTests {
        @Test("Each resolution aims at its frame height; 4:3 ultra HD is the sensor's full height")
        func targetHeights() {
            let heights = [
                PhotoCaptureClient.VideoSettings(resolution: .hd).targetHeight,
                PhotoCaptureClient.VideoSettings(resolution: .fullHD).targetHeight,
                PhotoCaptureClient.VideoSettings(resolution: .ultraHD).targetHeight,
                PhotoCaptureClient.VideoSettings(resolution: .ultraHD, aspectRatio: .standard).targetHeight,
            ]
            #expect(heights == [720, 1080, 2160, 3024])
        }

        @Test("A shape matches only frames of exactly that ratio")
        func aspectRatioMatchesExactShapes() {
            #expect(
                PhotoCaptureClient.VideoAspectRatio.widescreen.matches(CMVideoDimensions(width: 1920, height: 1080))
            )
            #expect(
                !PhotoCaptureClient.VideoAspectRatio.widescreen.matches(CMVideoDimensions(width: 1440, height: 1080))
            )
            #expect(PhotoCaptureClient.VideoAspectRatio.standard.matches(CMVideoDimensions(width: 4032, height: 3024)))
            #expect(!PhotoCaptureClient.VideoAspectRatio.standard.matches(CMVideoDimensions(width: 3840, height: 2160)))
        }

        @Test("Stabilization falls back to the next weaker mode, ending at Off")
        func stabilizationFallsBackWeaker() {
            #expect(
                PhotoCaptureClient.VideoStabilization.cinematic.avStabilizationModesByPreference == [
                    .cinematic, .standard, .off,
                ]
            )
            #expect(
                PhotoCaptureClient.VideoStabilization.standard.avStabilizationModesByPreference == [.standard, .off]
            )
            #expect(PhotoCaptureClient.VideoStabilization.off.avStabilizationModesByPreference == [.off])
        }

        @Test("Each codec maps onto its AVFoundation type")
        func codecsMapOntoAVFoundation() {
            #expect(PhotoCaptureClient.VideoCodec.hevc.avCodecType == .hevc)
            #expect(PhotoCaptureClient.VideoCodec.h264.avCodecType == .h264)
        }
    }
#endif
