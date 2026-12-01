import Foundation
import Testing
@testable import IPadModeSystem
import IPadModeCore

/// Read-only checks of the SidecarCore shim on this Mac: nothing is connected or disconnected. They need the GUI
/// session (the Sidecar agent is a per-user agent), so they run only with IPADMODE_HW_TESTS=1.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["IPADMODE_HW_TESTS"] == "1"))
struct SidecarCoreControllerTests {
    @Test func sidecarCoreResolves() {
        #expect(SidecarCoreController().isAvailable)
        #expect(PrivateAPI.sidecarAvailable)
    }

    /// With the iPad awake and near, it is offered with its pairing UUID; a session, if any, names the same iPad.
    @Test func devicesAndSessionAreRead() {
        let controller = SidecarCoreController()
        let devices = controller.displayDevices()
        for device in devices {
            #expect(UUID(uuidString: device.id) != nil)
            #expect(!device.model.isEmpty)
        }
        if let session = controller.session() {
            #expect(UUID(uuidString: session.device.id) != nil)
        }
        print("sidecar devices: \(devices.map(\.model)), session: \(String(describing: controller.session())), usb: \(controller.iPadOnUSB())")
    }
}
