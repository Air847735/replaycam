import AVFoundation
import UIKit

/// Something the system did that the camera has to react to.
nonisolated enum CaptureEvent: Equatable {
    /// The device was turned; carries its new orientation.
    case orientationChanged(UIDeviceOrientation)
    case memoryWarning
    /// iOS paused the camera. `reasonCode` is the raw
    /// `AVCaptureSession.InterruptionReason`, nil when iOS did not give one.
    case interrupted(reasonCode: Int?)
    case interruptionEnded
    case thermalStateChanged(ProcessInfo.ThermalState)
    /// The capture pipeline failed (for example media services were reset).
    case runtimeError(description: String)
}

/// Listens for the system notifications that matter while the camera is on and
/// reports them as `CaptureEvent`s on the main thread. It decides nothing itself.
@MainActor
final class CaptureEventMonitor {
    private var observers: [NSObjectProtocol] = []

    /// Starts reporting events; those about a capture session are limited to
    /// `session`. Replaces whatever was being watched before.
    func start(for session: AVCaptureSession, handler: @escaping @MainActor (CaptureEvent) -> Void) {
        stop()
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler(.orientationChanged(UIDevice.current.orientation)) }
        })

        observers.append(center.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler(.memoryWarning) }
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main
        ) { note in
            let code = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            MainActor.assumeIsolated { handler(.interrupted(reasonCode: code)) }
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler(.interruptionEnded) }
        })

        observers.append(center.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { _ in
            let state = ProcessInfo.processInfo.thermalState
            MainActor.assumeIsolated { handler(.thermalStateChanged(state)) }
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main
        ) { note in
            let description = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "unknown"
            MainActor.assumeIsolated { handler(.runtimeError(description: description)) }
        })
    }

    /// Stops reporting.
    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }
}
