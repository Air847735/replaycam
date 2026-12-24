import Foundation
import ObjectiveC

// MediaPipe (the pose model's library) is built by Google with usage reporting
// switched on: every time a model has been used (when it is let go of, and once a
// minute while it stays in use) it posts the app's id and version, the iOS version
// and usage counters to https://play.googleapis.com/log. Its public API has no
// switch for this — only a build of MediaPipe from source leaves it out — and the
// app itself has no business on the network at all.

/// Stops that report inside the app: a request to one of the hosts in
/// `refuses(host:)` fails at once, the way it would on a phone with no connection,
/// before any name is looked up or any connection is opened. Requests to other
/// hosts are left alone.
///
/// MediaPipe sends its report through a URL session it creates for itself, and a
/// session only consults the `URLProtocol` classes listed in its own configuration.
/// So `install()` wraps the two system methods that hand out configurations
/// (default and ephemeral) and puts `RefusedRequest` first in each one's list.
///
/// A second, independent block is in Info.plist (`NSPinnedDomains`): if a request
/// ever got past this one, the system would still drop the connection before any
/// data is sent.
nonisolated enum OfflineGuard {

    /// Puts the guard in place. Called when the app starts, and again by
    /// `PoseDetector` before it loads MediaPipe; calling again does nothing.
    static func install() { _ = installed }

    /// False if the system methods could not be wrapped (then only the Info.plist
    /// block is protecting the app).
    static var isInstalled: Bool { installed }

    /// Whether the app refuses to talk to `host`: googleapis.com and everything
    /// under it. The app uses no Google service, so nothing legitimate goes there.
    static func refuses(host: String?) -> Bool {
        guard var host = host?.lowercased(), !host.isEmpty else { return false }
        if host.hasSuffix(".") { host.removeLast() }        // "play.googleapis.com." is the same host
        return host == refusedDomain || host.hasSuffix("." + refusedDomain)
    }

    static let refusedDomain = "googleapis.com"

    /// How many requests have been stopped so far, by host (for the tests).
    static var stoppedRequests: [String: Int] { tally.counts }

    fileprivate static func noteStopped(host: String?) { tally.add(host?.lowercased() ?? "") }

    // MARK: Installing

    private static let tally = Tally()

    private static let installed: Bool = {
        // URLSession.shared (and the old NSURLConnection) use this global list…
        URLProtocol.registerClass(RefusedRequest.self)
        // …every other session uses the list in its own configuration.
        let wrappedDefault = addGuard(toConfigurationsFrom: NSSelectorFromString("defaultSessionConfiguration"))
        let wrappedEphemeral = addGuard(toConfigurationsFrom: NSSelectorFromString("ephemeralSessionConfiguration"))
        if !(wrappedDefault && wrappedEphemeral) {
            print("⚠️ 不連網：無法攔下 App 內的網路請求，只剩 Info.plist 的那一道在擋")
        }
        return wrappedDefault && wrappedEphemeral
    }()

    /// Replaces one of `URLSessionConfiguration`'s class methods with a version that
    /// calls the original and then puts `RefusedRequest` first in the new
    /// configuration's protocol list.
    private static func addGuard(toConfigurationsFrom selector: Selector) -> Bool {
        guard let method = class_getClassMethod(URLSessionConfiguration.self, selector) else { return false }
        typealias Factory = @convention(c) (AnyClass, Selector) -> URLSessionConfiguration
        let original = unsafeBitCast(method_getImplementation(method), to: Factory.self)
        let guarded: @convention(block) (AnyClass) -> URLSessionConfiguration = { receiver in
            let configuration = original(receiver, selector)
            configuration.protocolClasses = [RefusedRequest.self] + (configuration.protocolClasses ?? [])
            return configuration
        }
        method_setImplementation(method, imp_implementationWithBlock(guarded))
        return true
    }

    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped: [String: Int] = [:]

        var counts: [String: Int] { lock.withLock { stopped } }
        func add(_ host: String) { lock.withLock { stopped[host, default: 0] += 1 } }
    }
}

/// A request the app refuses to send. It ends the way a request ends on a phone
/// with no connection — a failure every caller already has to cope with.
nonisolated final class RefusedRequest: URLProtocol {

    override class func canInit(with request: URLRequest) -> Bool {
        OfflineGuard.refuses(host: request.url?.host)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        OfflineGuard.noteStopped(host: request.url?.host)
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}
