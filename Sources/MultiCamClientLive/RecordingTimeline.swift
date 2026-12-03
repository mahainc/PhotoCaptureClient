#if os(iOS)
    import CoreMedia

    /// Maps capture-clock timestamps onto a recording's own timeline, with every paused span
    /// cut out, so video, audio and composed frames stay in sync across pause and resume.
    struct RecordingTimeline: Sendable, Equatable {
        /// One frame at the default rate: the gap a resume leaves and the last frame's length.
        static let frameStep = CMTime(value: 1, timescale: 30)

        private(set) var isPaused = false
        /// The total paused time, subtracted from every capture timestamp.
        private var offset = CMTime.zero
        private var latestVideoCapture = CMTime.invalid
        /// Capture time of the first video frame after the last resume; earlier audio is dropped.
        private var segmentStart = CMTime.zero
        private var isAwaitingResumedVideo = false

        mutating func pause() {
            isPaused = true
        }

        mutating func resume() {
            guard isPaused else { return }
            isPaused = false
            isAwaitingResumedVideo = true
        }

        /// Records a video frame and returns its recording time, or nil while paused. The first
        /// frame after a resume lands one `frameStep` after the last frame before the pause.
        mutating func recordVideoFrame(capturedAt captureTime: CMTime) -> CMTime? {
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
        func audioShift(capturedAt captureTime: CMTime) -> CMTime? {
            guard isTakingSamples, captureTime >= segmentStart else { return nil }
            return offset
        }

        /// The recording time of the newest video frame, which a composed frame shows.
        var composedFrameTime: CMTime? {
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
#endif
