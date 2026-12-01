import Foundation
import CPrivateDisplay
import IPadModeCore

/// `SidecarController` over SidecarCore, through the `IPMSidecar` shim. Every answer comes on the main queue, and a
/// call that SidecarCore never answers ends with `SidecarFailure.timedOut`. With IPADMODE_SIMULATE_MISSING_API=1 it
/// reports SidecarCore missing, as `PrivateAPI` does for the display APIs.
@MainActor public final class SidecarCoreController: SidecarController {
    public init() {}

    public var isAvailable: Bool { PrivateAPI.sidecarAvailable }

    public func displayDevices() -> [SidecarDevice] {
        guard isAvailable, let list = IPMSidecarCopyDisplayDevices()?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        return list.compactMap(Self.device)
    }

    public func session() -> SidecarSession? {
        guard isAvailable, let entry = IPMSidecarCopySession()?.takeRetainedValue() as? [String: Any],
              let device = Self.device(entry) else { return nil }
        return SidecarSession(device: device, exclusive: (entry["exclusive"] as? Bool) ?? false)
    }

    public func iPadOnUSB() -> Bool { IPMUSBHasIPad() }

    public func connect(_ device: SidecarDevice, exclusive: Bool, wired: Bool, timeout: Duration) async throws {
        try await answer(within: timeout) { done in
            IPMSidecarConnect(device.id as CFString, exclusive, wired ? 2 : 0, done)
        }
    }

    public func disconnect(_ device: SidecarDevice, timeout: Duration) async throws {
        try await answer(within: timeout) { done in IPMSidecarDisconnect(device.id as CFString, done) }
    }

    /// Starts a call and waits for its one answer, or for `timeout`, whichever comes first; a late answer is dropped.
    private func answer(within timeout: Duration, _ start: (@escaping IPMSidecarCompletion) -> Void) async throws {
        try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Void, any Error>) in
            var answered = false
            func finish(_ result: Result<Void, any Error>) {
                guard !answered else { return }
                answered = true
                waiting.resume(with: result)
            }
            start { code, detail in
                MainActor.assumeIsolated {
                    finish(code == 0 ? .success(()) : .failure(SidecarFailure(code: code, detail: (detail as String?) ?? "")))
                }
            }
            let parts = timeout.components
            let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                MainActor.assumeIsolated {
                    finish(.failure(SidecarFailure(code: SidecarFailure.timedOut, detail: "no answer in \(timeout)")))
                }
            }
        }
    }

    private static func device(_ entry: [String: Any]) -> SidecarDevice? {
        guard let id = entry["id"] as? String else { return nil }
        return SidecarDevice(id: id, name: entry["name"] as? String ?? "iPad", model: entry["model"] as? String ?? "")
    }
}
