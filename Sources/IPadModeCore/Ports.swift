// Ports between the pure Coordinator and the system around it. The macOS adaptors live in
// IPadModeSystem; tests use fakes.

/// Reads and changes the display configuration. Each change is one transaction in the given scope.
@MainActor public protocol DisplayBackend: AnyObject {
    func listDisplays() throws -> [DisplayInfo]
    func setEnabled(_ ids: [DisplayID], enabled: Bool, scope: ConfigScope) throws
    func setOrigins(_ origins: [DisplayID: Point], scope: ConfigScope) throws
    func setMode(_ id: DisplayID, _ mode: DisplayMode, scope: ConfigScope) throws
}

public enum VirtualRole: String, Codable, Sendable { case remote, anchor, fallback }

public struct VirtualDisplayHandle: Codable, Equatable, Sendable {
    public var role: VirtualRole
    public var pid: Int32
    public var displayID: DisplayID

    public init(role: VirtualRole, pid: Int32, displayID: DisplayID) {
        self.role = role; self.pid = pid; self.displayID = displayID
    }
}

/// Owns the `vdisplay` child processes, one per virtual display.
@MainActor public protocol VirtualDisplayHost: AnyObject {
    /// Returns once the process reported READY and its display is active (≤5 s).
    func start(role: VirtualRole, resolution: Resolution) async throws -> VirtualDisplayHandle
    /// Returns once the process has ended and its display is gone.
    func stop(_ handle: VirtualDisplayHandle) async
}

@MainActor public protocol ScreenLockProvider: AnyObject {
    var isLocked: Bool { get }
}

public enum ConfirmOutcome: Equatable, Sendable { case keep, revert, timedOut, cancelled }

/// The "keep or revert" dialog shown on the new display.
@MainActor public protocol Confirmer: AnyObject {
    /// Waits for the answer; `.timedOut` after `seconds`.
    func confirm(seconds: Int) async -> ConfirmOutcome
    /// Closes the dialog; a waiting `confirm` returns `.cancelled`.
    func cancel()
}

/// Shows a short message to the user.
@MainActor public protocol Notifier: AnyObject {
    func notice(_ text: String)
}

/// An iPad that can be a Sidecar display. `id` is SidecarCore's identifier for it, a pairing UUID that stays the same
/// across sessions (SP5).
public struct SidecarDevice: Equatable, Sendable {
    public var id: String
    public var name: String
    public var model: String

    public init(id: String, name: String, model: String) { self.id = id; self.name = name; self.model = model }
}

/// The Sidecar session that is up. `exclusive`: it was started with `configureDisplayExclusiveMode`, so macOS keeps
/// every other display off while it lasts, and enabling one does nothing (SP6).
public struct SidecarSession: Equatable, Sendable {
    public var device: SidecarDevice
    public var exclusive: Bool

    public init(device: SidecarDevice, exclusive: Bool) { self.device = device; self.exclusive = exclusive }
}

/// Why SidecarCore did not do what it was asked. `code` is the SidecarErrorDomain code (SP5: -100 the iPad is in use,
/// -101 it was disconnected; -203 it is locked, reported by others), or `timedOut` when no answer came in time.
public struct SidecarFailure: Error, Equatable, Sendable {
    public var code: Int
    public var detail: String

    public static let timedOut = 1
    public static let iPadLocked = -203

    public init(code: Int, detail: String) { self.code = code; self.detail = detail }
}

/// Starts and ends Sidecar sessions through SidecarCore (spec §7.5). A session belongs to the Sidecar agent, not to
/// the caller: it outlives the process that started it (SP6).
@MainActor public protocol SidecarController: AnyObject {
    /// SidecarCore and every selector used were found.
    var isAvailable: Bool { get }
    /// The iPads that can be a display right now: awake, near (or cabled), signed in to the same account.
    func displayDevices() -> [SidecarDevice]
    /// The session that is up, or nil.
    func session() -> SidecarSession?
    /// Whether an iPad is attached over USB now.
    func iPadOnUSB() -> Bool
    /// Returns once SidecarCore reports the session up; throws `SidecarFailure`, `timedOut` after `timeout`.
    /// `wired`: over the cable (transport 2); otherwise SidecarCore picks.
    func connect(_ device: SidecarDevice, exclusive: Bool, wired: Bool, timeout: Duration) async throws
    /// Returns once SidecarCore reports the session ended; throws `SidecarFailure`.
    func disconnect(_ device: SidecarDevice, timeout: Duration) async throws
}

/// No SidecarCore: what a Coordinator without Sidecar has.
@MainActor public final class NoSidecar: SidecarController {
    public init() {}
    public var isAvailable: Bool { false }
    public func displayDevices() -> [SidecarDevice] { [] }
    public func session() -> SidecarSession? { nil }
    public func iPadOnUSB() -> Bool { false }
    public func connect(_ device: SidecarDevice, exclusive: Bool, wired: Bool, timeout: Duration) async throws {
        throw SidecarFailure(code: 0, detail: "unavailable")
    }
    public func disconnect(_ device: SidecarDevice, timeout: Duration) async throws {
        throw SidecarFailure(code: 0, detail: "unavailable")
    }
}

public struct Capabilities: Sendable {
    /// The private display APIs resolved at runtime.
    public var privateAPIs: Bool

    public init(privateAPIs: Bool) { self.privateAPIs = privateAPIs }
}

/// Why the Coordinator returns to Normal; the reason picks the notice.
public enum ExitReason: String, Codable, Sendable {
    case user, hotkey, confirmRevert, confirmTimeout, locked, targetLost, failure, startup, disable
}

public enum SystemEvent: Equatable, Sendable { case displaysChanged, screenLocked, screenUnlocked, tick }
