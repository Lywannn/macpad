import Foundation
import Testing
@testable import IPadModeCore

private let legionID = Fixtures.legion.id
private let p24ID = Fixtures.p24.id
private let hiDPI = DisplayMode(widthPoints: 1373, heightPoints: 954, widthPixels: 2746, heightPixels: 1908, refreshHz: 60)
private let notThere = SidecarFailure(code: -101, detail: "The device was disconnected.")

/// Sidecar mode (§7.5) as Gate S chose it: an exclusive Sidecar session, whose agent turns the monitors off and back on.
@MainActor
struct CoordinatorSidecarTests {
    // MARK: The way in

    @Test func enterSidecarHappyPath() async throws {
        let rig = CoordinatorRig()
        let result = await rig.coordinator.enterSidecar()
        await rig.coordinator.pendingConfirmation?.value
        #expect(result == .ok(Messages.sidecarEntered(seconds: 20)))
        #expect(rig.confirmer.requests == [20])
        #expect(rig.coordinator.state.phase == .active(.sidecar))
        let id = try #require(rig.sidecar.displayID)
        #expect(rig.coordinator.state.target == id)
        #expect(rig.coordinator.state.baseline?.displays.map(\.id) == [legionID, p24ID])
        // The agent turns the monitors off: the Coordinator never does, and only makes the iPad sharp.
        #expect(rig.backend.calls == ["sidecar.connect(exclusive)", "setMode(\(id.raw))"])
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [id])
        #expect(rig.backend.displays.first { $0.id == id }?.mode == hiDPI)
        #expect(rig.sidecar.session()?.exclusive == true)
    }

    @Test func confirmSecondsOverridesTheConfig() async {
        let rig = CoordinatorRig()
        #expect(await rig.coordinator.enterSidecar(confirmSeconds: 0) == .ok(Messages.sidecarEntered(seconds: 0)))
        #expect(rig.confirmer.requests.isEmpty)
        #expect(rig.coordinator.state.phase == .active(.sidecar))
    }

    @Test func refusedWithNothingChanged() async {
        let noIPad = CoordinatorRig()
        noIPad.sidecar.devices = []
        #expect(await noIPad.coordinator.enterSidecar() == .refused(.noIPad, Messages.iPadNotVisible))

        var config = Config.default
        config.sidecar.deviceId = "11111111-2222-3333-4444-555555555555"   // another iPad than the one offered
        let otherIPad = CoordinatorRig(config: config)
        #expect(await otherIPad.coordinator.enterSidecar() == .refused(.noIPad, Messages.iPadNotVisible))

        let locked = CoordinatorRig()
        locked.lock.isLocked = true
        #expect(await locked.coordinator.enterSidecar() == .refused(.locked, Messages.locked))

        let missing = CoordinatorRig()
        missing.sidecar.isAvailable = false
        #expect(await missing.coordinator.enterSidecar() == .refused(.unavailable, Messages.sidecarUnavailable))

        for rig in [noIPad, otherIPad, locked, missing] {
            #expect(rig.backend.calls.isEmpty)
            #expect(rig.coordinator.state.phase == .normal)
        }

        let inRemote = await CoordinatorRig.inRemote()
        let calls = inRemote.backend.calls
        #expect(await inRemote.coordinator.enterSidecar() == .refused(.busy, Messages.busy))
        #expect(inRemote.backend.calls == calls)
    }

    @Test func theConfiguredIPadIsPicked() async {
        let other = SidecarDevice(id: "11111111-2222-3333-4444-555555555555", name: "Other", model: "iPad14,1")
        var config = Config.default
        config.sidecar.deviceId = Fixtures.iPad.id.lowercased()
        let rig = CoordinatorRig(config: config)
        rig.sidecar.devices = [other, Fixtures.iPad]
        _ = await rig.coordinator.enterSidecar()
        #expect(rig.sidecar.session()?.device == Fixtures.iPad)
    }

    @Test func aSessionThatIsUpEndsFirst() async {
        let rig = CoordinatorRig()
        rig.sidecar.start(exclusive: false)   // the iPad is an extra display, as on most days
        #expect(await rig.coordinator.enterSidecar() == .ok(Messages.sidecarEntered(seconds: 20)))
        #expect(rig.backend.calls.prefix(2) == ["sidecar.disconnect", "sidecar.connect(exclusive)"])
        // The baseline remembers the extra display, for the way back after a failure.
        #expect(rig.coordinator.state.baseline?.displays.contains { $0.kind == .sidecar } == true)
    }

    @Test func connectIsTriedThreeTimes() async {
        let rig = CoordinatorRig()
        rig.sidecar.connectFailures = [notThere, notThere]
        #expect(await rig.coordinator.enterSidecar() == .ok(Messages.sidecarEntered(seconds: 20)))
        #expect(rig.backend.calls.filter { $0.hasPrefix("sidecar.connect") }.count == 3)
        #expect(rig.clock.elapsed >= .seconds(9))   // 3 s, then 6 s between the tries
        #expect(rig.events.names.filter { $0 == "sidecar.connect.failed" }.count == 2)
        #expect(rig.sidecar.timeouts == Array(repeating: Coordinator.sidecarConnectTimeout, count: 3))
    }

    @Test func autoTransportTriesTheCableFirst() async {
        let rig = CoordinatorRig()
        rig.sidecar.onUSB = true
        rig.sidecar.connectFailures = [notThere]
        _ = await rig.coordinator.enterSidecar()
        #expect(rig.backend.calls.prefix(2) == ["sidecar.connect(exclusive,wired)", "sidecar.connect(exclusive)"])

        var config = Config.default
        config.sidecar.transport = "wired"
        let wired = CoordinatorRig(config: config)
        wired.sidecar.connectFailures = [notThere]
        _ = await wired.coordinator.enterSidecar()
        #expect(wired.backend.calls.prefix(2) == ["sidecar.connect(exclusive,wired)", "sidecar.connect(exclusive,wired)"])
    }

    @Test func connectFailingThreeTimesRollsBack() async {
        let rig = CoordinatorRig()
        rig.sidecar.connectFailures = [notThere, notThere, notThere]
        #expect(await rig.coordinator.enterSidecar() == .failed(Messages.sidecarEnterFailed))
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.sidecar.session() == nil)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [legionID, p24ID])
        #expect(rig.notifier.notices == [Messages.sidecarEnterFailed])
        #expect(rig.events.names.contains("enter.sidecar.failed"))
    }

    @Test func aLockedIPadIsNotTriedAgain() async {
        let rig = CoordinatorRig()
        rig.sidecar.connectFailures = [SidecarFailure(code: SidecarFailure.iPadLocked, detail: "locked")]
        #expect(await rig.coordinator.enterSidecar() == .failed(Messages.iPadLocked))
        #expect(rig.backend.calls.filter { $0.hasPrefix("sidecar.connect") }.count == 1)
        #expect(rig.coordinator.state.phase == .normal)
    }

    @Test func aFailedEnterBringsBackTheExtraDisplayItTookAway() async {
        let rig = CoordinatorRig()
        rig.sidecar.start(exclusive: false)
        rig.sidecar.connectFailures = [notThere, notThere, notThere]
        #expect(await rig.coordinator.enterSidecar() == .failed(Messages.sidecarEnterFailed))
        #expect(rig.backend.calls.last == "sidecar.connect(plain)")
        #expect(rig.sidecar.session()?.exclusive == false)
    }

    @Test func aSessionThatComesUpAfterANormalIsEnded() async {
        let rig = CoordinatorRig()
        rig.sidecar.connectGate.close()
        let enter = Task { await rig.coordinator.enterSidecar() }
        await rig.sidecar.connectGate.untilHolding()
        #expect(await rig.coordinator.exitToNormal(.user) == .ok(Messages.backToNormal))
        rig.sidecar.connectGate.open()   // SidecarCore answers late: the session is up, the monitors are held off
        #expect(await enter.value == .failed(Messages.sidecarEnterFailed))
        #expect(rig.events.names.contains("sidecar.leftover"))
        #expect(rig.sidecar.session() == nil)
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [legionID, p24ID])
    }

    @Test func aLockWhileConnectingEndsTheEnter() async {
        let rig = CoordinatorRig()
        rig.sidecar.connectGate.close()
        let enter = Task { await rig.coordinator.enterSidecar() }
        await rig.sidecar.connectGate.untilHolding()
        rig.lock.isLocked = true
        rig.sidecar.connectGate.open()
        #expect(await enter.value == .refused(.locked, Messages.locked))
        #expect(rig.sidecar.session() == nil)
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [legionID, p24ID])
    }

    // MARK: The way back

    @Test func normalEndsTheSessionAndBringsTheIPadBackAsAnExtraDisplay() async {
        let rig = await CoordinatorRig.inSidecar()
        let before = rig.backend.calls.count
        #expect(await rig.coordinator.exitToNormal(.user) == .ok(Messages.backToNormal))
        let after = Array(rig.backend.calls.dropFirst(before))
        #expect(after.first == "sidecar.disconnect")
        #expect(after.last == "sidecar.connect(plain)")
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.coordinator.state.baseline == nil && rig.coordinator.state.target == nil)
        let monitors = rig.backend.displays.filter { $0.kind == .physical }
        #expect(monitors.allSatisfy { $0.isOnline && $0.isActive })
        #expect(rig.backend.displays.first { $0.id == legionID }?.isMain == true)
        #expect(rig.backend.displays.first { $0.id == p24ID }?.origin == Fixtures.p24.origin)
        #expect(rig.sidecar.session()?.exclusive == false)
        #expect(rig.notifier.notices.last == Messages.backToNormal)
    }

    /// Acceptance 2026-12-01: the iPad came back while the P24 was still waking, the agent found its display the last
    /// online one and ended it. It now comes back only once every monitor has been lit for 2 s in a row.
    @Test func theIPadComesBackOnlyOnceTheMonitorsAreSteady() async {
        let rig = await CoordinatorRig.inSidecar()
        rig.backend.wakeSteps = [p24ID: [.onlineDark, .missing, .offline, .onlineDark]]
        let start = rig.clock.elapsed
        #expect(await rig.coordinator.exitToNormal(.user) == .ok(Messages.backToNormal))
        #expect(rig.sidecar.session()?.exclusive == false)
        let connect = rig.backend.calls.lastIndex(of: "sidecar.connect(plain)")
        #expect(connect != nil)
        if let connect {
            let monitors = rig.backend.history[connect].filter { $0.kind == .physical }
            #expect(monitors.count == 2 && monitors.allSatisfy { $0.isOnline && $0.isActive })
        }
        #expect(rig.clock.elapsed - start >= Coordinator.monitorsSteadyFor)
        // The user is told before the iPad comes back.
        #expect(rig.notifier.notices.last == Messages.backToNormal)
    }

    @Test func anIPadSessionTheAgentEndsAtOnceIsTriedOnceMore() async {
        let rig = await CoordinatorRig.inSidecar()
        rig.sidecar.dropNextPlain = 1
        _ = await rig.coordinator.exitToNormal(.user)
        #expect(rig.backend.calls.filter { $0 == "sidecar.connect(plain)" }.count == 2)
        #expect(rig.events.names.contains("sidecar.reconnect.dropped"))
        #expect(rig.sidecar.session()?.exclusive == false)

        let twice = await CoordinatorRig.inSidecar()
        twice.sidecar.dropNextPlain = 2
        #expect(await twice.coordinator.exitToNormal(.user) == .ok(Messages.backToNormal))
        #expect(twice.backend.calls.filter { $0 == "sidecar.connect(plain)" }.count == 2)   // no third try
        #expect(twice.sidecar.session() == nil)
        #expect(twice.coordinator.state.phase == .normal)
    }

    @Test func noSteadyMonitorMeansNoIPadBack() async {
        let rig = await CoordinatorRig.inSidecar()
        // The P24 keeps blinking out for longer than the steady wait.
        rig.backend.wakeSteps = [p24ID: Array(repeating: .missing, count: 400)]
        #expect(await rig.coordinator.exitToNormal(.user) == .ok(Messages.backToNormal))
        #expect(!rig.backend.calls.contains("sidecar.connect(plain)"))
        #expect(rig.events.names.contains("sidecar.reconnect.skipped"))
    }

    @Test func disconnectOnNormalLeavesTheIPadOff() async {
        var config = Config.default
        config.sidecar.disconnectOnNormal = true
        let rig = await CoordinatorRig.inSidecar(config: config)
        _ = await rig.coordinator.exitToNormal(.hotkey)
        #expect(!rig.backend.calls.contains("sidecar.connect(plain)"))
        #expect(rig.sidecar.session() == nil)
    }

    @Test func aLockEndsTheModeWithoutTheExtraDisplay() async {
        let rig = await CoordinatorRig.inSidecar()
        rig.lock.isLocked = true
        await rig.coordinator.handle(.screenLocked)
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.backend.calls.last != "sidecar.connect(plain)")
        #expect(rig.backend.calls.contains("sidecar.disconnect"))
        #expect(rig.sidecar.session() == nil)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [legionID, p24ID])
        #expect(rig.notifier.notices.last == Messages.revertedLocked)
    }

    @Test func noAnswerToTheConfirmationGoesBack() async {
        let rig = CoordinatorRig(confirm: .timedOut)
        _ = await rig.coordinator.enterSidecar()
        await rig.coordinator.pendingConfirmation?.value
        #expect(rig.coordinator.state.phase == .normal)
        #expect(!rig.backend.calls.contains("sidecar.connect(plain)"))
        #expect(rig.backend.displays.filter(\.isActive).map(\.id) == [legionID, p24ID])
        #expect(rig.notifier.notices.last == Messages.revertedTimeout)
    }

    @Test func aLostIPadReturnsToNormal() async {
        let rig = await CoordinatorRig.inSidecar()
        let before = rig.backend.calls.count
        rig.sidecar.end()   // the link drops; the agent turns the monitors back on (SP6)
        await rig.coordinator.handle(.displaysChanged)
        #expect(rig.coordinator.state.phase == .normal)
        #expect(!rig.backend.calls.dropFirst(before).contains { $0.hasPrefix("sidecar.") })
        #expect(rig.backend.displays.filter(\.isActive).map(\.id).sorted { $0.raw < $1.raw } == [legionID, p24ID])
        #expect(rig.notifier.notices.last == Messages.targetLost)
    }

    @Test func displaySleepKeepsTheMode() async throws {
        let rig = await CoordinatorRig.inSidecar()
        let id = try #require(rig.sidecar.displayID)
        for i in rig.backend.displays.indices where rig.backend.displays[i].id == id {
            rig.backend.displays[i].isActive = false   // SP6: the Sidecar display reads inactive while asleep
        }
        await rig.coordinator.handle(.displaysChanged)
        await rig.coordinator.handle(.tick)
        #expect(rig.coordinator.state.phase == .active(.sidecar))
        #expect(rig.sidecar.session()?.exclusive == true)
    }

    @Test func monitorsThatStayHeldKeepTheModeAndOweTheWayBack() async {
        let rig = await CoordinatorRig.inSidecar()
        rig.sidecar.disconnectError = SidecarFailure(code: SidecarFailure.timedOut, detail: "no answer")
        #expect(await rig.coordinator.exitToNormal(.user) == .failed(Messages.exitFailed))
        #expect(rig.coordinator.state.phase == .active(.sidecar))   // the iPad is still the display (I1)
        // The session ends later after all: the next check finds the lit monitors and finishes the way back.
        rig.sidecar.disconnectError = nil
        rig.sidecar.end()
        await rig.coordinator.handle(.displaysChanged)
        #expect(rig.coordinator.state.phase == .normal)
        let monitors = rig.backend.displays.filter { $0.kind == .physical }
        #expect(monitors.allSatisfy { $0.isActive })
    }

    @Test func withoutAMonitorTheSessionStays() async {
        let rig = await CoordinatorRig.inSidecar(displays: [])
        #expect(rig.coordinator.state.phase == .active(.sidecar))
        #expect(await rig.coordinator.exitToNormal(.user) == .refused(.noPhysicalMonitor, Messages.noPhysicalMonitor))
        #expect(rig.coordinator.state.phase == .active(.sidecar))
        #expect(!rig.backend.calls.contains("sidecar.disconnect"))
        #expect(rig.sidecar.session()?.exclusive == true)
    }

    @Test func aRestartEndsTheSessionItFinds() async {
        let persisted = PersistedState(
            phase: .active(.sidecar), baseline: Fixtures.snapshot([Fixtures.legion, Fixtures.p24]),
            target: DisplayID(raw: 77), virtualPID: nil, cleanShutdown: false, uncleanStarts: [], lastError: nil,
            updatedAt: Date())
        let rig = CoordinatorRig(persisted: persisted)
        rig.sidecar.start(exclusive: true)
        await rig.coordinator.reconcileAtStartup()
        #expect(rig.coordinator.state.phase == .normal)
        #expect(rig.backend.calls.first == "sidecar.disconnect")
        #expect(!rig.backend.calls.contains("sidecar.connect(plain)"))   // no mode is resumed after a restart (I5)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id).sorted { $0.raw < $1.raw } == [legionID, p24ID])
    }

    @Test func anExplicitNormalEndsAnExclusiveSessionItDidNotStart() async {
        let rig = CoordinatorRig()
        rig.sidecar.start(exclusive: true)   // another tool, or a spike, holds the monitors off
        #expect(await rig.coordinator.exitToNormal(.hotkey) == .ok(Messages.backToNormal))
        #expect(rig.backend.calls.first == "sidecar.disconnect")
        #expect(rig.sidecar.session() == nil)
        #expect(rig.backend.displays.filter(\.isActive).map(\.id).sorted { $0.raw < $1.raw } == [legionID, p24ID])
        #expect(rig.coordinator.state.phase == .normal)
    }

    @Test func remoteModeNeverTouchesAnExtraSidecarDisplay() async {
        let rig = await CoordinatorRig.inRemote()
        rig.sidecar.start(exclusive: false)   // the user connects the iPad from Control Center meanwhile
        _ = await rig.coordinator.exitToNormal(.user)
        #expect(!rig.backend.calls.contains("sidecar.disconnect"))
        #expect(rig.sidecar.session()?.exclusive == false)
    }
}
