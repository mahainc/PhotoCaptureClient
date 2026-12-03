#if os(iOS)
    import AVFoundation
    import Metal
    import PhotoCaptureClient
    import os

    /// Writes one movie with `AVAssetWriter` from camera sample buffers: each video frame gets the preview's
    /// look and is cut to the frame shape on the GPU, and the sound goes in beside it. Buffers arrive on the
    /// capture queues; every write happens in order on the writer's own queue, which owns all mutable state.
    final class MovieWriter: @unchecked Sendable {
        /// What the movie is made of, fixed when recording starts.
        struct Recipe {
            let url: URL
            let aspectRatio: PhotoCaptureClient.AspectRatio
            /// Compressed-video settings for a whole camera frame; the width and height become the cut's.
            let videoSettings: [String: Any]
            /// `nil` records no sound.
            let audioSettings: [String: Any]?
            /// Turns the upright camera frames for how the phone was held.
            let transform: CGAffineTransform
            /// The look each frame is drawn through, read as the frame is drawn.
            let look: @Sendable () -> PreviewFilter
        }

        /// The video input once the first frame has sized it.
        private struct VideoTrack {
            let input: AVAssetWriterInput
            let adaptor: AVAssetWriterInputPixelBufferAdaptor
            /// The camera frame size the track was set up for, and the part of it the movie keeps.
            let frameSize: MTLSize
            let region: MTLRegion

            func takes(_ frame: CVPixelBuffer) -> Bool {
                let size = MovieWriter.size(of: frame)
                return size.width == frameSize.width && size.height == frameSize.height
            }

            /// An empty buffer of the cut's size from the writer's pool; `nil` before writing starts.
            func makeOutputBuffer() -> CVPixelBuffer? {
                guard let pool = adaptor.pixelBufferPool else { return nil }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
                return buffer
            }
        }

        /// A sample buffer carried onto the writer's queue.
        private struct Sample: @unchecked Sendable {
            let buffer: CMSampleBuffer
        }

        private let recipe: Recipe
        private let writer: AVAssetWriter
        private let frameRenderer: MovieFrameRenderer
        private let queue = DispatchQueue(label: "MovieWriter.queue")
        /// Video frames handed to the queue and not yet written. Past `maximumQueuedFrames` new ones are
        /// dropped, so held camera buffers never starve the preview.
        private let queuedFrames = OSAllocatedUnfairLock(initialState: 0)
        private static let maximumQueuedFrames = 3
        private static let log = Logger(subsystem: "PhotoCaptureClient", category: "MovieWriter")

        // Owned by `queue`.
        private var videoTrack: VideoTrack?
        private var audioInput: AVAssetWriterInput?
        private var isFinishing = false
        /// Cuts paused spans out of the movie, so it plays on without a gap where recording paused.
        private var timeline = RecordingTimeline()

        init(
            recipe: Recipe,
            frameRenderer: MovieFrameRenderer
        ) throws {
            self.recipe = recipe
            self.writer = try AVAssetWriter(outputURL: recipe.url, fileType: .mov)
            self.frameRenderer = frameRenderer
        }

        /// Queue a camera frame; dropped when too many are already waiting.
        func append(video sampleBuffer: CMSampleBuffer) {
            let isAdmitted = queuedFrames.withLock { count in
                guard count < Self.maximumQueuedFrames else { return false }
                count += 1
                return true
            }
            guard isAdmitted else { return }
            let sample = Sample(buffer: sampleBuffer)
            queue.async { [self] in
                write(video: sample.buffer)
                queuedFrames.withLock { $0 -= 1 }
            }
        }

        /// Queue a buffer of sound.
        func append(audio sampleBuffer: CMSampleBuffer) {
            let sample = Sample(buffer: sampleBuffer)
            queue.async { [self] in write(audio: sample.buffer) }
        }

        /// Drop every buffer from now until `resume`; the movie skips the paused span.
        func pause() {
            queue.async { [self] in timeline.pause() }
        }

        /// Take buffers again after `pause`, carrying on from the last frame written.
        func resume() {
            queue.async { [self] in timeline.resume() }
        }

        /// Stop taking buffers and close the file after the ones already queued; `completion` gets the movie,
        /// or why there is none.
        func finish(_ completion: @escaping @Sendable (Result<URL, any Error>) -> Void) {
            queue.async { [self] in
                isFinishing = true
                guard writer.status == .writing else {
                    // A writer that refused to start says why; one that never saw a frame has nothing to say.
                    let reason = writer.error?.localizedDescription ?? "No frames were recorded."
                    writer.cancelWriting()
                    completion(.failure(PhotoCaptureClient.Error.captureFailed(reason)))
                    return
                }
                videoTrack?.input.markAsFinished()
                audioInput?.markAsFinished()
                writer.finishWriting { [self] in completion(finishedMovie()) }
            }
        }

        // MARK: - Writing (on `queue`)

        private func write(video sampleBuffer: CMSampleBuffer) {
            let captureTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            guard !isFinishing,
                let frame = CMSampleBufferGetImageBuffer(sampleBuffer),
                let time = timeline.recordVideoFrame(capturedAt: captureTime),
                let track = videoTrack ?? startWriting(sizedFor: frame, at: time),
                track.takes(frame),
                track.input.isReadyForMoreMediaData,
                let output = track.makeOutputBuffer(),
                frameRenderer.draw(
                    frame,
                    look: recipe.look(),
                    into: MovieFrameRenderer.Cut(region: track.region, destination: output)
                )
            else {
                return
            }
            track.adaptor.append(output, withPresentationTime: time)
        }

        private func write(audio sampleBuffer: CMSampleBuffer) {
            let captureTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            guard !isFinishing,
                videoTrack != nil,
                let audioInput,
                audioInput.isReadyForMoreMediaData,
                let shift = timeline.audioShift(capturedAt: captureTime)
            else {
                return
            }
            do {
                audioInput.append(try sampleBuffer.shiftedBack(by: shift))
            } catch {
                Self.log.error("Sound dropped, retiming failed: \(error.localizedDescription)")
            }
        }

        /// Add the inputs sized for the first camera frame and start the file at `time`; `nil` when the
        /// writer has already started, or refuses the input or the start.
        private func startWriting(
            sizedFor frame: CVPixelBuffer,
            at time: CMTime
        ) -> VideoTrack? {
            guard writer.status == .unknown else { return nil }
            let frameSize = Self.size(of: frame)
            let region = Self.region(keeping: recipe.aspectRatio, in: frameSize)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings(sizedTo: region.size))
            input.expectsMediaDataInRealTime = true
            input.transform = recipe.transform
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: Self.outputBufferAttributes(sizedTo: region.size)
            )
            guard add(input) else { return nil }
            audioInput = addedAudioInput()
            guard writer.startWriting() else { return nil }
            writer.startSession(atSourceTime: time)
            let track = VideoTrack(input: input, adaptor: adaptor, frameSize: frameSize, region: region)
            videoTrack = track
            return track
        }

        /// The sound input, added to the writer; `nil` when the recipe has no sound or the writer refuses it.
        private func addedAudioInput() -> AVAssetWriterInput? {
            guard let audioSettings = recipe.audioSettings else { return nil }
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = true
            return add(input) ? input : nil
        }

        /// Add `input` to the writer; `false` when the writer refuses it.
        private func add(_ input: AVAssetWriterInput) -> Bool {
            guard writer.canAdd(input) else { return false }
            writer.add(input)
            return true
        }

        private func videoSettings(sizedTo size: MTLSize) -> [String: Any] {
            var settings = recipe.videoSettings
            settings[AVVideoWidthKey] = size.width
            settings[AVVideoHeightKey] = size.height
            return settings
        }

        private func finishedMovie() -> Result<URL, any Error> {
            guard writer.status == .completed else {
                let reason = writer.error?.localizedDescription ?? "The movie could not be written."
                return .failure(PhotoCaptureClient.Error.captureFailed(reason))
            }
            return .success(recipe.url)
        }

        // MARK: - Geometry

        /// The largest centred part of a frame of `frameSize` with `aspectRatio`'s shape, held the way the
        /// frame is, with even sides as video codecs require.
        static func region(
            keeping aspectRatio: PhotoCaptureClient.AspectRatio,
            in frameSize: MTLSize
        ) -> MTLRegion {
            let frame = CGSize(width: frameSize.width, height: frameSize.height)
            let kept = frame.centredRect(widthToHeight: frame.widthToHeight(holding: aspectRatio.longToShort))
            let keptWidth = evenFloor(kept.width)
            let keptHeight = evenFloor(kept.height)
            let originX = (frameSize.width - keptWidth) / 2
            let originY = (frameSize.height - keptHeight) / 2
            return MTLRegionMake2D(originX, originY, keptWidth, keptHeight)
        }

        /// `frame`'s width and height in pixels.
        private static func size(of frame: CVPixelBuffer) -> MTLSize {
            MTLSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame), depth: 1)
        }

        /// `length` rounded down to an even whole number.
        private static func evenFloor(_ length: CGFloat) -> Int {
            Int(length) / 2 * 2
        }

        private static func outputBufferAttributes(sizedTo size: MTLSize) -> [String: Any] {
            [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: size.width,
                kCVPixelBufferHeightKey as String: size.height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ]
        }
    }
#endif
