#if os(iOS)
    import CoreMedia
    import Testing

    @testable import MultiCamClientLive

    @Suite("RecordingTimeline")
    struct RecordingTimelineTests {
        private func seconds(_ value: Double) -> CMTime {
            CMTime(seconds: value, preferredTimescale: 600)
        }

        /// A timeline that has already recorded one video frame, captured at `capture` seconds.
        private func timelineWithFrame(at capture: Double) -> RecordingTimeline {
            var timeline = RecordingTimeline()
            _ = timeline.recordVideoFrame(capturedAt: seconds(capture))
            return timeline
        }

        @Test("Before any pause, recording time is capture time")
        func unpausedTimeIsCaptureTime() {
            var timeline = RecordingTimeline()
            #expect(timeline.recordVideoFrame(capturedAt: seconds(10)) == seconds(10))
            #expect(timeline.audioShift(capturedAt: seconds(10)) == .zero)
            #expect(timeline.composedFrameTime == seconds(10))
        }

        @Test("While paused, nothing is recorded")
        func pausedDropsEverything() {
            var timeline = timelineWithFrame(at: 10)
            timeline.pause()
            #expect(timeline.recordVideoFrame(capturedAt: seconds(11)) == nil)
            #expect(timeline.audioShift(capturedAt: seconds(11)) == nil)
            #expect(timeline.composedFrameTime == nil)
        }

        @Test("The first frame after a resume lands one frame after the last, not on it")
        func resumeLeavesNoDuplicateTimestamp() {
            var timeline = timelineWithFrame(at: 10)
            timeline.pause()
            timeline.resume()
            let resumed = timeline.recordVideoFrame(capturedAt: seconds(15))
            #expect(resumed == seconds(10) + RecordingTimeline.frameStep)
        }

        @Test("Audio moves back by the same paused time as video")
        func audioSharesTheVideoOffset() {
            var timeline = timelineWithFrame(at: 10)
            timeline.pause()
            timeline.resume()
            let video = timeline.recordVideoFrame(capturedAt: seconds(15))
            let shift = timeline.audioShift(capturedAt: seconds(15.5))
            #expect(shift.map { seconds(15) - $0 } == video)
        }

        @Test("Audio waits for the first video frame after a resume and drops earlier samples")
        func audioWaitsForResumedVideo() {
            var timeline = timelineWithFrame(at: 10)
            timeline.pause()
            timeline.resume()
            #expect(timeline.audioShift(capturedAt: seconds(14)) == nil)
            _ = timeline.recordVideoFrame(capturedAt: seconds(15))
            #expect(timeline.audioShift(capturedAt: seconds(14.9)) == nil)
            #expect(timeline.audioShift(capturedAt: seconds(15)) != nil)
        }

        @Test("A pause before the first frame cuts nothing: the first frame keeps its capture time")
        func pauseBeforeAnyFrameLeavesNoOffset() {
            var timeline = RecordingTimeline()
            timeline.pause()
            timeline.resume()
            #expect(timeline.recordVideoFrame(capturedAt: seconds(10)) == seconds(10))
            #expect(timeline.audioShift(capturedAt: seconds(10)) == .zero)
        }

        @Test("Resuming without a pause changes nothing")
        func resumeWithoutPauseIsIgnored() {
            var timeline = timelineWithFrame(at: 10)
            timeline.resume()
            #expect(timeline.audioShift(capturedAt: seconds(10.5)) == .zero)
            #expect(timeline.recordVideoFrame(capturedAt: seconds(11)) == seconds(11))
        }

        @Test("Before the first camera frame there is no composed frame time")
        func noComposedFrameBeforeAnyCameraFrame() {
            let timeline = RecordingTimeline()
            #expect(timeline.composedFrameTime == nil)
        }

        @Test("A composed frame takes the time of the newest camera frame")
        func composedFrameFollowsNewestCamera() {
            var timeline = timelineWithFrame(at: 10.1)
            _ = timeline.recordVideoFrame(capturedAt: seconds(10))
            #expect(timeline.composedFrameTime == seconds(10.1))
        }
    }
#endif
