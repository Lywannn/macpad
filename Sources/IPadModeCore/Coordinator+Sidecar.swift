import Foundation

// MARK: Sidecar mode (§7.5, Gate S)

/// The way into Sidecar mode, and the Sidecar steps of the way back. Gate S (SP6) chose an exclusive Sidecar session
/// over an anchor display: SidecarCore then turns every other display off itself, keeps them off while the session
/// lasts (enabling one does nothing meanwhile), and turns them back on whenever the session ends, whether it is ended
/// on purpose, by a dropped link or by a crash of its agent. So the Coordinator never disables a monitor in this mode;
/// it asks for the session, checks that the Sidecar display is the only one left, and on the way back ends the session
/// before it watches the monitors come back.
extension Coordinator {
    /// How long SidecarCore may take to answer a connect; it took 1.2–1.6 s on this Mac (SP5).
    static let sidecarConnectTimeout: Duration = .seconds(10)
    /// The pauses before each try to connect: three tries, the later ones after 3 and 6 s (§7.5 step 2).
    static let sidecarConnectPauses: [Duration] = [.zero, .seconds(3), .seconds(6)]
    /// How long SidecarCore may take to answer a disconnect; it took 0.01–0.03 s (SP5).
    static let sidecarDisconnectTimeout: Duration = .seconds(5)
    /// How long the Sidecar display may take to be listed online and active once connected (§7.5 step 3).
    static let sidecarOnlineTimeout: Duration = .seconds(10)
    /// How long an ended session's display may stay listed, and how long the agent may take to turn every other
    /// display off once the exclusive session is up.
    static let sidecarSettleTimeout: Duration = .seconds(5)
    /// How long the way back waits for the iPad to come back as an extra display (§7.6 step 5).
    static let sidecarReconnectTimeout: Duration = .seconds(8)
    /// Acceptance (2026-12-01): the agent ends a session whose display is the last online display, and monitors coming
    /// out of an exclusive session blink offline or out of the listing for 2–4 s (R25). So the iPad comes back only once
    /// every monitor has been listed lit for this long in a row...
    static let monitorsSteadyFor: Duration = .seconds(2)
    /// ...waited for at most this long...
    static let monitorsSteadyTimeout: Duration = .seconds(6)
    /// ...and its session is checked this long after it is up, and tried once more if the agent has ended it.
    static let reconnectCheckDelay: Duration = .seconds(2)

    /// Makes the iPad's Sidecar display the only display, through an exclusive Sidecar session. Returns once the
    /// confirmation is showing; `pendingConfirmation` applies its outcome. `confirmSeconds` overrides the config; 0
    /// skips the confirmation. Refused, with nothing changed, in safe mode, while the Mac is locked, when SidecarCore
    /// or the display APIs are missing, while a transition runs, and when no iPad can be a display. A failure rolls
    /// back to Normal; a return to Normal or a lock that comes meanwhile ends it.
    public func enterSidecar(confirmSeconds: Int? = nil) async -> CommandResult {
        if let refusal = refusalToEnter(.sidecar) {
            events.record("enter.sidecar.refused", ["reason": refusal.reason.rawValue])
            return .refused(refusal.reason, refusal.text)
        }
        guard let device = sidecarDevice() else {
            events.record("enter.sidecar.refused", ["reason": RefusalReason.noIPad.rawValue])
            return .refused(.noIPad, Messages.iPadNotVisible)
        }
        enterInFlight = true
        defer { enterInFlight = false }
        beginEnter()
        let seconds = confirmSeconds ?? config.sidecar.confirmSeconds
        events.record("enter.sidecar.begin", ["model": device.model])
        do {
            let target = try await startSidecar(device)
            try await waitUntilAlone(target)
            try await sharpenSidecar(target)
            try await startConfirmation(seconds: seconds, mode: .sidecar)
            return .ok(Messages.sidecarEntered(seconds: seconds))
        } catch {
            return await abandonEnter(error, mode: .sidecar)
        }
    }

    /// The configured iPad (`sidecar.deviceId`), or else the first one SidecarCore offers; nil when none is there.
    /// A configured iPad that is not there is not swapped for another one.
    func sidecarDevice() -> SidecarDevice? {
        let devices = sidecar.displayDevices()
        guard let wanted = config.sidecar.deviceId, !wanted.isEmpty else { return devices.first }
        return devices.first { $0.id.caseInsensitiveCompare(wanted) == .orderedSame }
    }

    /// Over the cable: always for `transport: "wired"`; for `"auto"`, on the first try when an iPad is on USB.
    private func wantsWired(attempt: Int) -> Bool {
        switch config.sidecar.transport {
        case "wired": true
        case "wireless": false
        default: attempt == 0 && sidecar.iPadOnUSB()
        }
    }

    /// Steps 1–3: baseline saved, a session that is up ended (exclusive cannot be asked for on top of it, SP5:
    /// -100), the exclusive session up, and its display online and active. The baseline names the Sidecar display
    /// of a session that was up, so the way back knows to bring the iPad back as an extra display.
    private func startSidecar(_ device: SidecarDevice) async throws -> DisplayID {
        let baseline = Snapshot(displays: try backend.listDisplays(), takenAt: Date())
        try commit { $0.phase = .entering(.sidecar); $0.baseline = baseline; $0.target = nil; $0.virtualPID = nil }
        if let session = sidecar.session() {
            events.record("sidecar.disconnect", ["why": "enter", "exclusive": "\(session.exclusive)"])
            do { try await sidecar.disconnect(session.device, timeout: Self.sidecarDisconnectTimeout) } catch {
                events.record("sidecar.disconnect.failed", ["error": "\(error)"])
            }
            let gone = try await waitWhileEntering(Self.sidecarSettleTimeout) { list in
                !list.contains { $0.kind == .sidecar && $0.isOnline }
            }
            if !gone { events.record("sidecar.still.listed", [:]) }   // the connect tells whether it matters
        }
        try await connectExclusive(device)
        var found: DisplayID?
        let up = try await waitWhileEntering(Self.sidecarOnlineTimeout) { list in
            found = list.first { $0.kind == .sidecar && $0.isOnline && $0.isActive }?.id
            return found != nil
        }
        guard up, let id = found else { throw TransitionFailure.sidecarFailed }
        try commit { $0.target = id }
        events.record("sidecar.ready", ["id": "\(id.raw)"])
        return id
    }

    /// Step 2: up to three tries. A locked iPad is not tried again. A lock or a return to Normal stops the tries.
    private func connectExclusive(_ device: SidecarDevice) async throws {
        var last: SidecarFailure?
        for (attempt, pause) in Self.sidecarConnectPauses.enumerated() {
            if pause > .zero { try await clock.sleep(for: pause) }
            try ensureStillEntering()
            let wired = wantsWired(attempt: attempt)
            do {
                try await sidecar.connect(device, exclusive: true, wired: wired, timeout: Self.sidecarConnectTimeout)
                events.record("sidecar.connected", ["attempt": "\(attempt + 1)", "wired": "\(wired)"])
                try ensureStillEntering()
                return
            } catch let failure as SidecarFailure {
                last = failure
                events.record("sidecar.connect.failed", ["attempt": "\(attempt + 1)", "wired": "\(wired)",
                                                         "code": "\(failure.code)", "detail": failure.detail])
                if failure.code == SidecarFailure.iPadLocked { break }
            }
        }
        throw last?.code == SidecarFailure.iPadLocked ? TransitionFailure.iPadLocked : TransitionFailure.sidecarFailed
    }

    /// Step 4 (SP6): SidecarCore turns every other display off itself. Waits until the Sidecar display is the only
    /// active one and main. A target that is gone or offline meanwhile ends the wait at once, as in `disableMonitors`.
    private func waitUntilAlone(_ target: DisplayID) async throws {
        var lost = false
        let alone = try await waitWhileEntering(Self.sidecarSettleTimeout) { list in
            if !list.contains(where: { $0.id == target && $0.isOnline }) { lost = true }
            return lost || (list.filter(\.isActive).map(\.id) == [target] && list.contains { $0.id == target && $0.isMain })
        }
        if lost { throw TransitionFailure.targetLost }
        guard alone else { throw TransitionFailure.physicalStillActive }
        events.record("sidecar.alone", ["id": "\(target.raw)"])
    }

    /// SP6: the exclusive session starts at 1x (2746x1908 pt = px), far too small to read on the iPad. Its HiDPI twin
    /// (1373x954 pt at the same pixels) is set, and waited for up to 2 s. Not fatal: a failure is logged and the
    /// enter goes on.
    private func sharpenSidecar(_ target: DisplayID) async throws {
        try ensureStillEntering()
        guard let listed = (try? backend.listDisplays())?.first(where: { $0.id == target }), let mode = listed.mode,
              mode.widthPoints == mode.widthPixels, mode.widthPixels % 2 == 0, mode.heightPixels % 2 == 0 else { return }
        let wanted = DisplayMode(widthPoints: mode.widthPixels / 2, heightPoints: mode.heightPixels / 2,
                                 widthPixels: mode.widthPixels, heightPixels: mode.heightPixels, refreshHz: mode.refreshHz)
        events.record("sidecar.hidpi", ["id": "\(target.raw)", "listed": Self.text(mode), "wanted": Self.text(wanted)])
        do { try backend.setMode(target, wanted, scope: scope) } catch {
            events.record("sidecar.hidpi.failed", ["error": "\(error)"])
            return
        }
        let applied = try await waitWhileEntering(Self.mainTimeout) { list in
            list.first { $0.id == target }?.mode.map { $0.isSameMode(as: wanted) } ?? false
        }
        if !applied { events.record("sidecar.hidpi.failed", ["error": "notApplied"]) }
    }

    // MARK: The way back (§7.6)

    /// Step 2a (SP6): an exclusive session keeps every other display off, so it ends before the monitors are asked to
    /// come back; macOS then turns them on itself (≤1 s, ≤5 s from standby), with a moment without any real display
    /// that cannot be avoided. Not when no physical monitor is attached: the Sidecar display is the only display there
    /// is, so the session stays and so does the mode (`.kept`). A session that does not end leaves the monitors off:
    /// step 2 then times out with none lit, and the way back stays owed.
    enum SidecarEnd {
        case none
        case ended(SidecarDevice)
        case kept
    }

    func endExclusiveSidecar(reason: ExitReason, displays: [DisplayInfo]) async -> SidecarEnd {
        guard let session = sidecar.session(), session.exclusive else { return .none }
        guard displays.contains(where: { $0.kind == .physical }) else { return .kept }
        events.record("sidecar.disconnect", ["why": reason.rawValue])
        do { try await sidecar.disconnect(session.device, timeout: Self.sidecarDisconnectTimeout) } catch {
            events.record("sidecar.disconnect.failed", ["error": "\(error)"])
        }
        return .ended(session.device)
    }

    /// §7.6 step 5: once Normal is back, the iPad comes back as an extra display, as Sidecar is used most days, when the
    /// mode was ended on purpose and `sidecar.disconnectOnNormal` is off; after a failed enter, only when it was an
    /// extra display before. Never after a lock, a lost iPad, a confirmation nobody answered, or a restart. Only once
    /// the monitors are steady, and tried once more if the agent ends the new session at once. Best effort: a failure
    /// is only logged.
    func reconnectSidecarIfWanted(_ reason: ExitReason, mode: Mode?, ended: SidecarDevice?, baseline: Snapshot?) async {
        guard mode == .sidecar else { return }
        let wanted: SidecarDevice?
        switch reason {
        case .user, .hotkey, .confirmRevert: wanted = config.sidecar.disconnectOnNormal ? nil : ended
        case .failure:
            let hadIt = baseline?.displays.contains { $0.kind == .sidecar && $0.isOnline } == true
            wanted = hadIt ? (ended ?? sidecarDevice()) : nil
        case .confirmTimeout, .locked, .targetLost, .startup, .disable: wanted = nil
        }
        guard let device = wanted, sidecar.session() == nil else { return }
        let monitors = baseline?.displays.filter { $0.kind == .physical && $0.isOnline }.count ?? 0
        for attempt in 1...2 {
            guard await monitorsSteady(atLeast: max(monitors, 1)) else {
                events.record("sidecar.reconnect.skipped", ["why": "monitorsNotSteady", "attempt": "\(attempt)"])
                return
            }
            events.record("sidecar.reconnect", ["reason": reason.rawValue, "attempt": "\(attempt)"])
            do {
                try await sidecar.connect(device, exclusive: false, wired: wantsWired(attempt: 0),
                                          timeout: Self.sidecarReconnectTimeout)
            } catch {
                events.record("sidecar.reconnect.failed", ["error": "\(error)"])
                return
            }
            await wait(until: uptime() + Self.reconnectCheckDelay)
            if sidecar.session() != nil { return }
            events.record("sidecar.reconnect.dropped", ["attempt": "\(attempt)"])
        }
    }

    /// Whether at least `count` physical monitors, and every physical monitor listed, have been online and lit for
    /// `monitorsSteadyFor` in a row, within `monitorsSteadyTimeout`. The main thread stays free.
    private func monitorsSteady(atLeast count: Int) async -> Bool {
        let start = uptime()
        var since: Duration?
        while uptime() - start < Self.monitorsSteadyTimeout {
            let monitors = ((try? backend.listDisplays()) ?? []).filter { $0.kind == .physical }
            if monitors.count >= count, monitors.allSatisfy({ $0.isOnline && $0.isActive }) {
                let lit = since ?? uptime()
                since = lit
                if uptime() - lit >= Self.monitorsSteadyFor { return true }
            } else {
                since = nil
            }
            await wait(until: uptime() + Self.pollInterval)
        }
        return false
    }

    /// An exclusive session that came up after the return to Normal that cut into its enter had finished: that return
    /// found nothing to end, so the session would hold the monitors off in Normal. It ends the way any return ends
    /// one, as one more return that others join; the state says `.exiting` before it acts.
    func endLeftoverSidecar() async -> CommandResult? {
        while let exiting { _ = await exiting.value }
        guard state.phase == .normal, sidecar.session()?.exclusive == true else { return nil }
        events.record("sidecar.leftover", [:])
        commitBestEffort { $0.phase = .exiting }
        return await exitToNormal(.failure)
    }
}
