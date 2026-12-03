#if os(iOS)
    import CoreMedia

    /// Maps capture-clock timestamps onto a recording's own timeline, with every paused span
    /// cut out, so video, audio and composed frames stay in sync across pause and resume.
    public struct RecordingTimeline: Sendable, Equatable {
        /// One frame at the default rate: the gap a resume leaves and the last frame's length.
        public static let frameStep = CMTime(value: 1, timescale: 30)

        public private(set) var isPaused = false
        /// The total paused time, subtracted from every capture timestamp.
        private var offset = CMTime.zero
        private var latestVideoCapture = CMTime.invalid
        /// Capture time of the first video frame after the last resume; earlier audio is dropped.
        private var segmentStart = CMTime.zero
        private var isAwaitingResumedVideo = false

        public init() {}

        public mutating func pause() {
            isPaused = true
        }

        public mutating func resume() {
            guard isPaused else { return }
            isPaused = false
            isAwaitingResumedVideo = true
        }

        /// Records a video frame and returns its recording time, or nil while paused. The first
        /// frame after a resume lands one `frameStep` after the last frame before the pause.
        public mutating func recordVideoFrame(capturedAt captureTime: CMTime) -> CMTime? {
            guard !isPaused else { return nil }
            if isAwaitingResumedVideo {
                closePausedGap(resumingAt: captureTime)
            }
            if isNewest(captureTime) {
                latestVideoCapture = captureTime
            }
            return captureTime - offset
        }

        /// How far back an audio sample's timestamps move onto the recording's timeline; nil
        /// (drop it) while paused or before the first video frame of the current segment.
        public func audioShift(capturedAt captureTime: CMTime) -> CMTime? {
            guard isTakingSamples, captureTime >= segmentStart else { return nil }
            return offset
        }

        /// The recording time of the newest video frame, which a composed frame shows.
        public var composedFrameTime: CMTime? {
            guard isTakingSamples, latestVideoCapture.isValid else { return nil }
            return latestVideoCapture - offset
        }

        /// Running, and the current segment's first video frame has arrived.
        private var isTakingSamples: Bool {
            !(isPaused || isAwaitingResumedVideo)
        }

        private func isNewest(_ captureTime: CMTime) -> Bool {
            guard latestVideoCapture.isValid else { return true }
            return captureTime > latestVideoCapture
        }

        private mutating func closePausedGap(resumingAt captureTime: CMTime) {
            isAwaitingResumedVideo = false
            segmentStart = captureTime
            guard latestVideoCapture.isValid else { return }
            offset = offset + (captureTime - latestVideoCapture - Self.frameStep)
        }
    }

    extension CMSampleBuffer {
        /// A copy with every timestamp moved back by `shift`, onto a recording's timeline; `self` when
        /// `shift` is zero. Throws when Core Media cannot retime it.
        public func shiftedBack(by shift: CMTime) throws -> CMSampleBuffer {
            guard shift != .zero else { return self }
            let timings = try sampleTimingInfos().map { timing in
                var moved = timing
                moved.presentationTimeStamp = timing.presentationTimeStamp - shift
                if timing.decodeTimeStamp.isValid {
                    moved.decodeTimeStamp = timing.decodeTimeStamp - shift
                }
                return moved
            }
            return try CMSampleBuffer(copying: self, withNewTiming: timings)
        }
    }
#endif
