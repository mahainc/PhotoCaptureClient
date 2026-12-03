#if os(iOS)
    @preconcurrency import AVFoundation
    import CoreMedia
    import CoreVideo
    import Foundation
    import MultiCamClient
    import os

    /// Manages AVAssetWriter instances for multi-camera video recording.
    /// Append methods are synchronous (called from AVCapture delegate queues).
    /// Stop is async (needs to await finishWriting).
    final class RecordingPipeline: @unchecked Sendable {

        // MARK: - Types

        private static let log = Logger(subsystem: "MultiCamClient", category: "RecordingPipeline")

        /// How often a writer closes a movie fragment, so a crash loses at most this much.
        private static let movieFragmentInterval = CMTime(value: 1, timescale: 1)

        private struct Writer {
            let name: String
            let assetWriter: AVAssetWriter
            let videoInput: AVAssetWriterInput
            let pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor
            let audioInput: AVAssetWriterInput?
            var started = false
            var lastVideoTime = CMTime.invalid

            /// Starts the session on the first frame, then appends `pixelBuffer` when its time
            /// moves the track forward (a writer fails on a repeated or earlier timestamp).
            mutating func appendVideo(
                _ pixelBuffer: CVPixelBuffer,
                at time: CMTime
            ) {
                guard advances(to: time), startIfNeeded(at: time),
                    assetWriter.status == .writing,
                    videoInput.isReadyForMoreMediaData
                else { return }
                guard pixelBufferAdaptor.append(pixelBuffer, withPresentationTime: time) else {
                    logFailure("append failed")
                    return
                }
                lastVideoTime = time
            }

            func appendAudio(_ sampleBuffer: CMSampleBuffer) {
                guard started,
                    assetWriter.status == .writing,
                    let audioInput,
                    audioInput.isReadyForMoreMediaData
                else { return }
                audioInput.append(sampleBuffer)
            }

            /// Ends the session one frame after the last video frame and returns the movie,
            /// or nil when the writer never wrote or failed.
            func finish() async -> URL? {
                if assetWriter.status == .writing {
                    videoInput.markAsFinished()
                    audioInput?.markAsFinished()
                    if lastVideoTime.isValid {
                        assetWriter.endSession(atSourceTime: lastVideoTime + RecordingTimeline.frameStep)
                    }
                    await assetWriter.finishWriting()
                }
                guard assetWriter.status == .completed else {
                    logFailure("finished without a movie")
                    return nil
                }
                return assetWriter.outputURL
            }

            private func advances(to time: CMTime) -> Bool {
                !lastVideoTime.isValid || time > lastVideoTime
            }

            private mutating func startIfNeeded(at time: CMTime) -> Bool {
                guard !started else { return true }
                guard assetWriter.status == .unknown, assetWriter.startWriting() else {
                    logFailure("could not start")
                    return false
                }
                assetWriter.startSession(atSourceTime: time)
                started = true
                return true
            }

            private func logFailure(_ event: String) {
                let status = assetWriter.status.rawValue
                let cause = assetWriter.error?.localizedDescription ?? "nil"
                RecordingPipeline.log.error("\(name) \(event): status=\(status), error=\(cause)")
            }
        }

        // MARK: - Thread-safe state

        private struct State: @unchecked Sendable {
            var cameraWriters: [MultiCamClient.CameraID: Writer] = [:]
            var combinedWriter: Writer?
            var isRecording: Bool = false
            var timeline = RecordingTimeline()
            var recordingStartDate: Date?
            var pausedDuration: TimeInterval = 0
            var pauseStartDate: Date?
        }

        private let state = OSAllocatedUnfairLock(initialState: State())

        var isRecording: Bool {
            state.withLock { $0.isRecording }
        }

        var isPaused: Bool {
            state.withLock { $0.timeline.isPaused }
        }

        func pause() {
            state.withLock { state in
                guard state.isRecording, !state.timeline.isPaused else { return }
                state.timeline.pause()
                state.pauseStartDate = Date()
            }
        }

        func resume() {
            state.withLock { state in
                guard state.isRecording, state.timeline.isPaused else { return }
                if let pauseStart = state.pauseStartDate {
                    state.pausedDuration += Date().timeIntervalSince(pauseStart)
                }
                state.timeline.resume()
                state.pauseStartDate = nil
            }
        }

        // MARK: - Start Recording

        func startRecording(
            config: MultiCamClient.RecordingConfiguration,
            cameras: [MultiCamClient.CameraID],
            cameraSize: CGSize,
            compositeSize: CGSize
        ) throws {
            try state.withLockUnchecked { state in
                guard !state.isRecording else {
                    throw MultiCamClient.Error.recordingAlreadyInProgress
                }

                let tempDir = FileManager.default.temporaryDirectory
                let timestamp = Int(Date().timeIntervalSince1970)

                // Per-camera writers use standard camera resolution (matches pixel buffer dimensions)
                for camera in cameras {
                    let url = tempDir.appendingPathComponent("multicam-\(camera.rawValue)-\(timestamp).mov")
                    state.cameraWriters[camera] = try createVideoWriter(
                        name: camera.rawValue,
                        url: url,
                        size: cameraSize,
                        config: config
                    )
                }

                // Combined writer uses compositor output size (matches Metal render target)
                let combinedURL = tempDir.appendingPathComponent("multicam-combined-\(timestamp).mov")
                state.combinedWriter = try createVideoWriter(
                    name: "combined",
                    url: combinedURL,
                    size: compositeSize,
                    config: config
                )

                state.isRecording = true
                state.recordingStartDate = Date()
            }
        }

        // MARK: - Append Composed Frame (from Metal compositor)

        /// Appends a composed frame at the time of the newest camera frame it shows, so the
        /// combined movie shares the capture clock with the audio.
        func appendComposedFrame(_ pixelBuffer: CVPixelBuffer) {
            state.withLockUnchecked { state in
                guard state.isRecording, let time = state.timeline.composedFrameTime else { return }
                state.combinedWriter?.appendVideo(pixelBuffer, at: time)
            }
        }

        // MARK: - Append Samples (synchronous — called from delegate queue)

        func appendVideoSample(
            _ sampleBuffer: CMSampleBuffer,
            for camera: MultiCamClient.CameraID
        ) {
            state.withLockUnchecked { state in
                guard state.isRecording,
                    state.cameraWriters[camera] != nil,
                    let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                    let time = state.timeline.recordVideoFrame(
                        capturedAt: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    )
                else { return }
                state.cameraWriters[camera]?.appendVideo(pixelBuffer, at: time)
            }
        }

        func appendAudioSample(_ sampleBuffer: CMSampleBuffer) {
            state.withLockUnchecked { state in
                guard state.isRecording,
                    let shift = state.timeline.audioShift(
                        capturedAt: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    ),
                    let shifted = Self.shifted(sampleBuffer, back: shift)
                else { return }
                for writer in state.cameraWriters.values {
                    writer.appendAudio(shifted)
                }
                state.combinedWriter?.appendAudio(shifted)
            }
        }

        /// A copy of `sampleBuffer` with every timestamp moved back by `shift`, or nil (logged)
        /// when Core Media cannot retime it.
        private static func shifted(
            _ sampleBuffer: CMSampleBuffer,
            back shift: CMTime
        ) -> CMSampleBuffer? {
            guard shift != .zero else { return sampleBuffer }
            do {
                let timings = try sampleBuffer.sampleTimingInfos().map { timing in
                    var moved = timing
                    moved.presentationTimeStamp = timing.presentationTimeStamp - shift
                    if timing.decodeTimeStamp.isValid {
                        moved.decodeTimeStamp = timing.decodeTimeStamp - shift
                    }
                    return moved
                }
                return try CMSampleBuffer(copying: sampleBuffer, withNewTiming: timings)
            } catch {
                log.error("audio sample dropped, retiming failed: \(error.localizedDescription)")
                return nil
            }
        }

        // MARK: - Stop Recording

        func stopRecording() async throws -> MultiCamClient.RecordingResult {
            let (writers, combined, duration) = endRecording()
            guard !writers.isEmpty else {
                throw MultiCamClient.Error.recordingNotInProgress
            }

            // Finish all writers asynchronously (no lock held)
            var individualURLs: [MultiCamClient.CameraID: URL] = [:]
            for (camera, writer) in writers {
                individualURLs[camera] = await writer.finish()
            }
            let combinedURL = await combined?.finish()

            let wroteAnyMovie = combinedURL != nil || !individualURLs.isEmpty
            guard wroteAnyMovie else {
                let cause = (combined?.assetWriter.error ?? writers.values.first?.assetWriter.error)
                throw MultiCamClient.Error.recordingFailed(cause?.localizedDescription ?? "no frames were written")
            }

            return MultiCamClient.RecordingResult(
                combinedURL: combinedURL,
                individualURLs: individualURLs,
                duration: duration,
                timestamp: .now
            )
        }

        /// Clears the recording state and hands back its writers and the unpaused duration.
        private func endRecording() -> ([MultiCamClient.CameraID: Writer], Writer?, TimeInterval) {
            state.withLockUnchecked { state in
                guard state.isRecording else { return ([:], nil, 0) }
                var totalPaused = state.pausedDuration
                if let pauseStart = state.pauseStartDate {
                    totalPaused += Date().timeIntervalSince(pauseStart)
                }
                let elapsed = -(state.recordingStartDate?.timeIntervalSinceNow ?? 0) - totalPaused
                let snapshot = (state.cameraWriters, state.combinedWriter, max(0, elapsed))
                state = State()
                return snapshot
            }
        }

        // MARK: - Helpers

        private func createVideoWriter(
            name: String,
            url: URL,
            size: CGSize,
            config: MultiCamClient.RecordingConfiguration
        ) throws -> Writer {
            try? FileManager.default.removeItem(at: url)

            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            writer.movieFragmentInterval = Self.movieFragmentInterval
            let avCodec: AVVideoCodecType = config.videoCodec == .hevc ? .hevc : .h264

            // H.264/HEVC require even dimensions — enforce at writer level as a safety net
            let width = Int(size.width) + (Int(size.width) % 2)
            let height = Int(size.height) + (Int(size.height) % 2)

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: avCodec,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: config.videoBitRate,
                    AVVideoExpectedSourceFrameRateKey: 30,
                ],
            ]

            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.expectsMediaDataInRealTime = true

            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoInput,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height,
                ]
            )

            writer.add(videoInput)

            var audioInput: AVAssetWriterInput?
            if config.includeAudio {
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44100,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 128_000,
                ]
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                aInput.expectsMediaDataInRealTime = true
                writer.add(aInput)
                audioInput = aInput
            }

            return Writer(
                name: name,
                assetWriter: writer,
                videoInput: videoInput,
                pixelBufferAdaptor: adaptor,
                audioInput: audioInput
            )
        }
    }
#endif
