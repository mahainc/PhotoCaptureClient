@preconcurrency import AVFoundation
import Foundation
import PhotoCaptureClient

// MARK: - Video Mode

extension PhotoCaptureDelegate {
    /// Switch to video: movies are cut from the format `videoSettings` asks for, with sound. Depth goes, since
    /// no format carries it beside a movie recording.
    func enterVideoMode() {
        isVideoMode = true
        guard let session = captureSession else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        configureMovieCapture(on: session)
    }

    /// Switch back to photos: the microphone comes off, the frames are no longer steadied, and the `.photo`
    /// preset and depth come back.
    func leaveVideoMode() {
        isVideoMode = false
        guard let session = captureSession, let device = currentDevice else { return }
        session.beginConfiguration()
        detachMicrophone(from: session)
        session.sessionPreset = .photo
        configureDepth(session: session, device: device)
        session.commitConfiguration()
        videoDataOutput?.connection(with: .video)?.preferredVideoStabilizationMode = .off
    }

    /// Set `session` up for movies inside its open configuration: depth off, then `videoSettings` (format,
    /// microphone, stabilization). The `.high` preset stays when no format has the asked shape.
    func configureMovieCapture(on session: AVCaptureSession) {
        detachDepthOutput(from: session)
        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        applyVideoSettings(on: session)
    }
}

// MARK: - Recording

/// A movie being recorded: the writer the capture queues feed, and the caller waiting for its file.
struct MovieRecording: Sendable {
    let writer: MovieWriter
    let continuation: CheckedContinuation<URL, any Swift.Error>
}

extension PhotoCaptureDelegate {
    /// Record a movie to `url` until `stopRecording`, then return `url`. Each frame is drawn through `look`
    /// and cut to `videoSettings.aspectRatio`; the movie plays turned by `rotationAngle` from the sensor.
    func recordMovie(
        to url: URL,
        rotationAngle: CGFloat,
        look: @escaping @Sendable () -> PreviewFilter
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            do {
                let writer = try makeMovieWriter(to: url, rotationAngle: rotationAngle, look: look)
                try begin(MovieRecording(writer: writer, continuation: continuation))
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Stop taking frames; the movie arrives through `recordMovie` once its file is closed. No-op when
    /// nothing is recording.
    func stopRecording() {
        let recording = movieRecording.withLock { current in
            defer { current = nil }
            return current
        }
        guard let recording else { return }
        recording.writer.finish { result in recording.continuation.resume(with: result) }
    }

    /// Hold the movie being recorded, leaving the paused span out of it; no-op when nothing is recording.
    func pauseRecording() {
        movieRecording.withLock { $0?.writer }?.pause()
    }

    /// Carry on recording a movie `pauseRecording` held; no-op when nothing is recording.
    func resumeRecording() {
        movieRecording.withLock { $0?.writer }?.resume()
    }

    /// Make `recording` the one the capture queues feed; throws when another is already recording.
    private func begin(_ recording: MovieRecording) throws {
        let isFirst = movieRecording.withLock { current in
            guard current == nil else { return false }
            current = recording
            return true
        }
        guard isFirst else {
            throw PhotoCaptureClient.Error.captureFailed("A movie is already recording.")
        }
    }

    private func makeMovieWriter(
        to url: URL,
        rotationAngle: CGFloat,
        look: @escaping @Sendable () -> PreviewFilter
    ) throws -> MovieWriter {
        guard isVideoMode else {
            throw PhotoCaptureClient.Error.captureFailed("Video mode is off.")
        }
        guard let videoDataOutput else {
            throw PhotoCaptureClient.Error.captureFailed("The camera is not delivering frames.")
        }
        guard let codec = movieCodec else {
            throw PhotoCaptureClient.Error.captureFailed("No video codec can write this movie.")
        }
        // Each recording draws on its own renderer: a stopped one may still be drawing its last queued frames.
        guard let frameRenderer = movieLookKernel.flatMap(MovieFrameRenderer.init(kernel:)) else {
            throw PhotoCaptureClient.Error.captureFailed("This device cannot draw movie frames.")
        }
        let recipe = MovieWriter.Recipe(
            url: url,
            aspectRatio: videoSettings.aspectRatio,
            videoSettings: videoDataOutput.recommendedVideoSettings(
                forVideoCodecType: codec,
                assetWriterOutputFileType: .mov
            )
                ?? [AVVideoCodecKey: codec],
            audioSettings: audioDataOutput?.recommendedAudioSettingsForAssetWriter(writingTo: .mov) as? [String: Any],
            transform: Self.movieTransform(rotationAngle: rotationAngle),
            look: look
        )
        return try MovieWriter(recipe: recipe, frameRenderer: frameRenderer)
    }

    /// The turn that makes a movie play `rotationAngle` degrees clockwise from the sensor, given that its
    /// frames already carry the portrait quarter turn.
    static func movieTransform(rotationAngle: CGFloat) -> CGAffineTransform {
        let turn = Measurement(value: Double(rotationAngle - portraitRotationAngle), unit: UnitAngle.degrees)
        return CGAffineTransform(rotationAngle: turn.converted(to: .radians).value)
    }
}
