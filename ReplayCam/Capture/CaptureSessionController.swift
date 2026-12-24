import AVFoundation
import os
import UIKit

/// Why the camera could not be started.
nonisolated enum CaptureStartProblem: Error, Equatable {
    case noCamera
    case noVideoOutput

    var message: String {
        switch self {
        case .noCamera:      return CaptureMessages.noCamera
        case .noVideoOutput: return CaptureMessages.noVideoOutput
        }
    }
}

/// Owns the camera session: builds it, feeds its frames to a `FrameProcessor`, and
/// takes it down again. Everything that touches the session runs on one private
/// queue, so calls may come from any thread and take effect in order.
nonisolated final class CaptureSessionController: NSObject, @unchecked Sendable {
    private static let log = Logger(subsystem: "com.tiss.ReplayCam", category: "camera")

    private let frames: FrameProcessor
    private let queue = DispatchQueue(label: "com.replaycam.session", qos: .userInitiated)

    // ── Touched only on `queue` ─────────────────────────────────────────────
    private var session: AVCaptureSession?
    private var connection: AVCaptureConnection?

    init(frames: FrameProcessor) {
        self.frames = frames
    }

    /// Starts the camera at `position`, replacing the one that was running.
    /// `completion` is called on the main thread with the frame rate actually in use
    /// (may be lower than the one asked for), or why the camera could not be started.
    ///
    /// `session` is a new, empty one. The caller makes it, to listen to it before it runs:
    /// if another app has the camera, iOS says so while the session is being started and
    /// never again.
    func start(
        _ session: AVCaptureSession = AVCaptureSession(),
        position: AVCaptureDevice.Position,
        requestedFPS: Int,
        orientation: AVCaptureVideoOrientation,
        completion: @escaping @MainActor (Result<Int, CaptureStartProblem>) -> Void
    ) {
        nonisolated(unsafe) let session = session   // from here on only touched on `queue`
        queue.async { [weak self] in
            guard let self else { return }
            self.teardown()   // no-op the first time; stops the old camera when switching

            session.beginConfiguration()
            session.sessionPreset = .high

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                let input  = try? AVCaptureDeviceInput(device: device),
                session.canAddInput(input)
            else {
                Task { @MainActor in completion(.failure(.noCamera)) }
                return
            }
            session.addInput(input)

            // Pick a format that really supports the requested frame rate at ≤1080p.
            // Asking a format for a rate it cannot do raises an exception (crash),
            // so fall back to a lower rate instead and tell the user.
            let choice = CaptureFormatPicker.resolve(
                requestedFPS: requestedFPS,
                formats: device.formats.map(CaptureFormatCandidate.init(format:))
            )
            var chosenFPS = 30
            do {
                try device.lockForConfiguration()
                if let index = choice.index {
                    device.activeFormat = device.formats[index]
                    chosenFPS = choice.fps
                }
                if CaptureFormatCandidate(format: device.activeFormat).supports(fps: chosenFPS) {
                    let frameDuration = CMTime(value: 1, timescale: CMTimeScale(chosenFPS))
                    device.activeVideoMinFrameDuration = frameDuration
                    device.activeVideoMaxFrameDuration = frameDuration
                }
                device.unlockForConfiguration()
            } catch {
                Self.log.error("lockForConfiguration failed: \(error.localizedDescription)")
            }
            let fps = chosenFPS
            self.frames.configure(fps: fps)

            let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            Self.log.info("camera format \(dims.width)x\(dims.height) @ \(fps)fps (requested \(requestedFPS))")

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.frames.queue)

            guard session.canAddOutput(output) else {
                Task { @MainActor in completion(.failure(.noVideoOutput)) }
                return
            }
            session.addOutput(output)

            if let conn = output.connection(with: .video) {
                self.connection = conn
                // Enable intrinsics delivery on the connection (for 3D pose accuracy)
                if conn.isCameraIntrinsicMatrixDeliverySupported {
                    conn.isCameraIntrinsicMatrixDeliveryEnabled = true
                }
                if conn.isVideoOrientationSupported {
                    conn.videoOrientation = orientation
                }
            }

            session.commitConfiguration()
            self.session = session
            session.startRunning()

            Task { @MainActor in completion(.success(fps)) }
        }
    }

    /// Stops the camera and forgets every buffered frame. The controller stays
    /// alive until the camera has really stopped.
    func stop() {
        queue.async { self.teardown() }
    }

    /// Turns the picture to match the way the device is held.
    func setOrientation(_ orientation: AVCaptureVideoOrientation) {
        queue.async { self.connection?.videoOrientation = orientation }
    }

    /// Starts the session again if it has stopped by itself (after a runtime error).
    func restartIfStopped() {
        queue.async {
            if let session = self.session, !session.isRunning { session.startRunning() }
        }
    }

    /// The picture orientation for the way the device is held. A device lying flat
    /// or in an unknown position counts as portrait.
    static func videoOrientation(for device: UIDeviceOrientation) -> AVCaptureVideoOrientation {
        switch device {
        case .landscapeLeft:      return .landscapeRight
        case .landscapeRight:     return .landscapeLeft
        case .portraitUpsideDown: return .portraitUpsideDown
        default:                  return .portrait
        }
    }

    /// Stops the current session (if any) and resets the frame processor.
    /// Runs on `queue`.
    private func teardown() {
        session?.stopRunning()
        session = nil
        connection = nil
        // Waits for any frame still being processed.
        frames.reset()
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

nonisolated extension CaptureSessionController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        frames.process(sampleBuffer)
    }

    /// The system discarded a frame before we saw it — usually because the previous
    /// one was still being processed (phone too hot or too busy).
    func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let reason = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_DroppedFrameReason,
            attachmentModeOut: nil
        ) as? String
        frames.noteDroppedFrame(reason: reason)
    }
}
