@preconcurrency import AVFoundation
import Foundation
import PhotoCaptureClient

// MARK: - Video Mode

extension PhotoCaptureDelegate {
    /// Switch to video: the `.high` (16:9) preset, the movie output and the microphone. Depth goes, since
    /// no format carries it beside a movie recording.
    func enterVideoMode() throws {
        isVideoMode = true
        guard let session = captureSession else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        try configureMovieCapture(on: session)
    }

    /// Switch back to photos: the movie output and microphone come off; the `.photo` preset and depth
    /// come back.
    func leaveVideoMode() {
        isVideoMode = false
        guard let session = captureSession, let device = currentDevice else { return }
        session.beginConfiguration()
        detachMovieOutputs(from: session)
        session.sessionPreset = .photo
        configureDepth(session: session, device: device)
        session.commitConfiguration()
    }

    /// Set `session` up for movies inside its open configuration: depth off, the `.high` preset, the movie
    /// output and the microphone on.
    func configureMovieCapture(on session: AVCaptureSession) throws {
        guard movieOutput == nil else { return }
        detachDepthOutput(from: session)
        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        let output = AVCaptureMovieFileOutput()
        guard session.canAddOutput(output) else {
            throw PhotoCaptureClient.Error.cannotAddOutput
        }
        session.addOutput(output)
        movieOutput = output
        attachMicrophone(to: session)
    }

    /// Add the microphone so movies have sound; without one, or without access to it, they record silent.
    private func attachMicrophone(to session: AVCaptureSession) {
        guard let microphone = AVCaptureDevice.default(for: .audio) else {
            onLog?("No microphone; movies record without sound")
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: microphone)
            guard session.canAddInput(input) else {
                onLog?("The session refused the microphone; movies record without sound")
                return
            }
            session.addInput(input)
            audioInput = input
        } catch {
            onLog?("Microphone unavailable (\(error.localizedDescription)); movies record without sound")
        }
    }

    private func detachMovieOutputs(from session: AVCaptureSession) {
        if let movieOutput {
            session.removeOutput(movieOutput)
        }
        if let audioInput {
            session.removeInput(audioInput)
        }
        movieOutput = nil
        audioInput = nil
    }
}

// MARK: - Recording

extension PhotoCaptureDelegate {
    /// Record a movie to `url` until `stopRecording`, then return `url`.
    func recordMovie(
        to url: URL,
        rotationAngle: CGFloat
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            movieContinuation = continuation
            do {
                try startRecording(to: url, rotationAngle: rotationAngle)
            } catch {
                movieContinuation = nil
                continuation.resume(throwing: error)
            }
        }
    }

    /// Start writing a movie to `url`, turned by `rotationAngle` and mirrored on the front camera like the
    /// preview. The file arrives through `movieContinuation`.
    private func startRecording(
        to url: URL,
        rotationAngle: CGFloat
    ) throws {
        guard let movieOutput else {
            throw PhotoCaptureClient.Error.captureFailed("Video mode is off.")
        }
        if let connection = movieOutput.connection(with: .video) {
            let isFrontCamera = currentDevice?.position == .front
            orient(connection, rotationAngle: rotationAngle, mirrored: isFrontCamera)
        }
        movieOutput.startRecording(to: url, recordingDelegate: self)
    }

    func stopRecording() {
        movieOutput?.stopRecording()
    }
}

extension PhotoCaptureDelegate: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: (any Swift.Error)?
    ) {
        let continuation = movieContinuation
        movieContinuation = nil
        if let error, !Self.keptRecording(despite: error) {
            continuation?.resume(throwing: PhotoCaptureClient.Error.captureFailed(error.localizedDescription))
        } else {
            continuation?.resume(returning: outputFileURL)
        }
    }

    /// Whether a recording that ended with `error` (a full disk, an interruption) still left a playable
    /// movie behind, which AVFoundation reports in the error itself.
    private static func keptRecording(despite error: any Swift.Error) -> Bool {
        (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
    }
}
