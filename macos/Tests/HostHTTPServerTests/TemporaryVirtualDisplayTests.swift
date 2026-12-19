import CoreGraphics
import XCTest

@testable import TailRemote

/// Stands still until a test advances it, then wakes every sleeper in deadline order.
@MainActor
final class ManualClock: DisplayClock {
    private(set) var now = ContinuousClock.Instant.now
    private var sleepers: [UUID: (deadline: ContinuousClock.Instant, wake: CheckedContinuation<Void, Error>)] = [:]

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        let deadline = now.advanced(by: duration)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    wake.resume(throwing: CancellationError())
                } else {
                    sleepers[id] = (deadline, wake)
                }
            }
        } onCancel: {
            Task { @MainActor in
                _ = self.sleepers.removeValue(forKey: id)?.wake.resume(throwing: CancellationError())
            }
        }
    }

    func advance(seconds: Int) async {
        await settle()
        let target = now.advanced(by: .seconds(seconds))
        while let next = sleepers.min(by: { $0.value.deadline < $1.value.deadline }), next.value.deadline <= target {
            now = next.value.deadline
            sleepers.removeValue(forKey: next.key)
            next.value.wake.resume()
            await settle()
        }
        now = target
    }

    /// Lets main-actor tasks run until they sleep again.
    func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }
}

@MainActor
final class FakeDisplaySystem: DisplaySystem {
    final class Monitor: VirtualMonitor {
        let displayID: CGDirectDisplayID
        init(_ id: CGDirectDisplayID) { displayID = id }
    }

    static let physicalID: CGDirectDisplayID = 10
    private static let placeholderID: CGDirectDisplayID = 20
    private static let modes = [
        PlatformDisplayMode(id: 1, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 60),
        PlatformDisplayMode(id: 2, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 60),
    ]

    var hasPhysical = true
    var hasPlaceholder = false
    var isReadable = true
    var applyError: Error?
    private(set) var created = 0
    private(set) var physicalMode = modes[0]
    private var virtualMode = modes[0]
    // Weak, so a display counts as removed only once nobody keeps it alive.
    private weak var monitor: Monitor?
    private var nextID: CGDirectDisplayID = 100
    private var isHolding = false
    private var held: [CheckedContinuation<Void, Never>] = []

    /// Makes the following `applyVirtual` calls wait, like a slow WindowServer.
    func holdApply() { isHolding = true }
    func releaseApply() {
        isHolding = false
        held.forEach { $0.resume() }
        held = []
    }

    func onlineDisplays() -> [CGDirectDisplayID]? {
        guard isReadable else { return nil }
        return (hasPhysical ? [Self.physicalID] : []) + (hasPlaceholder ? [Self.placeholderID] : [])
            + (monitor.map { [$0.displayID] } ?? [])
    }
    func isPlaceholder(_ id: CGDirectDisplayID) -> Bool { id == Self.placeholderID }
    func screens() -> [(id: CGDirectDisplayID, name: String)] { (onlineDisplays() ?? []).map { ($0, "Display \($0)") } }
    func mainDisplay() -> CGDirectDisplayID { onlineDisplays()?.first ?? 0 }
    func uuid(of id: CGDirectDisplayID) -> String? { "display-\(id)" }

    func currentMode(of id: CGDirectDisplayID) -> PlatformDisplayMode? {
        if id == monitor?.displayID { return virtualMode }
        return id == Self.physicalID && hasPhysical ? physicalMode : nil
    }
    func availableModes(on id: CGDirectDisplayID) -> [PlatformDisplayMode] { Self.modes }
    func mode(on id: CGDirectDisplayID, width: Int, height: Int, hiDPI: Bool) -> PlatformDisplayMode? {
        Self.modes.first { $0.width == width && $0.height == height }
    }
    func compatibleModes(on id: CGDirectDisplayID) -> [[Int]] { Self.modes.map { [$0.width, $0.height, 1] } }
    func swapsAxes(_ id: CGDirectDisplayID) -> Bool { false }
    func setMode(_ mode: PlatformDisplayMode, on id: CGDirectDisplayID) throws { physicalMode = mode }

    func applyVirtual(_ spec: VirtualSpec, to monitor: (any VirtualMonitor)?) async throws -> any VirtualMonitor {
        if isHolding { await withCheckedContinuation { held.append($0) } }
        if let applyError { throw applyError }
        let scale = spec.hiDPI ? 2 : 1
        virtualMode = PlatformDisplayMode(
            width: spec.width, height: spec.height, pixelWidth: spec.width * scale, pixelHeight: spec.height * scale,
            refreshRate: 120)
        if let monitor { return monitor }
        let new = Monitor(nextID)
        nextID += 1
        created += 1
        self.monitor = new
        return new
    }
}

/// One host on replaceable displays, driven through the same HTTP handler and callbacks as the app.
@MainActor
private final class DisplayHost {
    let clock = ManualClock()
    let system = FakeDisplaySystem()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("VirtualDisplay-\(UUID())")
    let settingsURL: URL
    private(set) var host: HostController
    var displays: PlatformDisplays { host.displays }

    init(settings: [String: Any]? = nil) throws {
        settingsURL = directory.appendingPathComponent("settings.json")
        if let settings { try SettingsStore.writeDictionary(settings, to: settingsURL) }
        host = Self.makeHost(settingsURL, system, clock)
    }

    private static func makeHost(_ url: URL, _ system: FakeDisplaySystem, _ clock: ManualClock) -> HostController {
        HostController(displays: PlatformDisplays(settingsURL: url, system: system, clock: clock), clock: clock)
    }

    func restart() async throws {
        host = Self.makeHost(settingsURL, system, clock)
        await clock.settle()
        XCTAssertFalse(hasVirtual, "The display must disappear with the process that created it")
        try await displays.restoreVirtual()
    }

    func cleanUp() { try? FileManager.default.removeItem(at: directory) }

    @discardableResult
    func request(_ method: String, _ path: String, _ body: [String: Any] = [:]) async throws -> WireResponse {
        let response = await host.handle(
            HostRequest(
                method: method, path: path, body: try JSONSerialization.data(withJSONObject: body), local: true,
                direct: false, directToken: nil, clientIP: nil, hostHeader: nil))
        return WireResponse(status: response.status, headers: response.headers, body: response.body)
    }

    @discardableResult
    func add(temporary: Any? = nil, width: Int = 1728, height: Int = 1117) async throws -> WireResponse {
        var body: [String: Any] = ["width": width, "height": height, "hiDPI": true]
        body["temporary"] = temporary
        return try await request("POST", "/api/displays", body)
    }

    @discardableResult
    func resize(_ id: String = "virtual", width: Int, height: Int) async throws -> WireResponse {
        try await request("POST", "/api/displays/\(id)/mode", ["width": width, "height": height, "hiDPI": false])
    }

    func sessions(_ count: Int) { host.media.onSessionCountChanged?(count) }

    var hasVirtual: Bool {
        displays.resolve("virtual") != nil || (system.onlineDisplays() ?? []).contains { $0 >= 100 }
    }
    var size: [Int]? { displays.virtualSize.map { [$0.width, $0.height] } }
    var saved: [String: Any] { SettingsStore.readDictionary(from: settingsURL) }
    var savedSize: [Int]? {
        (saved["virtualDisplay"] as? [String: Any]).map { [$0["width"] as? Int ?? 0, $0["height"] as? Int ?? 0] }
    }
    var savedVirtualModes: [String] {
        ["originalModes", "appliedModes"].filter { (saved[$0] as? [String: Any])?["virtual"] != nil }
    }
}

@MainActor
final class TemporaryVirtualDisplayTests: XCTestCase {
    private func makeHost(settings: [String: Any]? = nil) throws -> DisplayHost {
        let host = try DisplayHost(settings: settings)
        addTeardownBlock { @MainActor in host.cleanUp() }
        return host
    }

    private let savedDisplay: [String: Any] = ["virtualDisplay": ["width": 1600, "height": 1000, "hiDPI": false]]

    // MARK: A1, A5

    func testHeadlessDisplayIsTemporaryAndCanReturn() async throws {
        let host = try makeHost()
        host.system.hasPhysical = false
        host.system.hasPlaceholder = true
        try await host.displays.restoreVirtual()
        XCTAssertEqual(host.size, [1920, 1080])
        XCTAssertFalse(host.displays.hasPhysicalDisplay)
        XCTAssertNil(host.savedSize)
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual, "Nothing else shows the desktop")

        host.system.hasPhysical = true
        host.system.hasPlaceholder = false
        try await host.displays.ensureHeadlessDisplay()
        XCTAssertTrue(host.displays.hasPhysicalDisplay)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 5)
        XCTAssertFalse(host.hasVirtual, "Idle time before the monitor returned counts")
        XCTAssertNil(host.size)

        host.system.hasPhysical = false
        try await host.displays.ensureHeadlessDisplay()
        XCTAssertTrue(host.hasVirtual)
        XCTAssertEqual(host.system.created, 2)

        host.system.hasPhysical = true
        try await host.restart()
        XCTAssertFalse(host.hasVirtual)
    }

    func testIdleTimeOfAutomaticDisplayStartsWhenCreated() async throws {
        let host = try makeHost()
        await host.clock.advance(seconds: 100)
        host.system.hasPhysical = false
        try await host.displays.ensureHeadlessDisplay()
        host.system.hasPhysical = true
        await host.clock.advance(seconds: 29)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 6)
        XCTAssertFalse(host.hasVirtual)
    }

    func testManualRemovalStillPreventsAutomaticReturn() async throws {
        let host = try makeHost()
        host.system.hasPhysical = false
        try await host.displays.ensureHeadlessDisplay()
        let response = try await host.request("DELETE", "/api/displays/virtual")
        XCTAssertEqual(response.status, 200)
        try await host.displays.ensureHeadlessDisplay()
        XCTAssertFalse(host.hasVirtual)
        host.system.hasPhysical = true
        try await host.displays.ensureHeadlessDisplay()
        host.system.hasPhysical = false
        try await host.displays.ensureHeadlessDisplay()
        XCTAssertTrue(host.hasVirtual)
    }

    func testRequestedTemporaryDisplayExpiresWithoutViewers() async throws {
        let host = try makeHost()
        let response = try await host.add(temporary: true)
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.json["id"] as? String, "virtual")
        XCTAssertEqual(host.size, [1728, 1117])
        await host.clock.advance(seconds: 29)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 6)
        XCTAssertFalse(host.hasVirtual)
        XCTAssertNil(host.savedSize)
    }

    func testRequestedTemporaryDisplayStaysWithoutPhysicalDisplay() async throws {
        let host = try makeHost()
        host.system.hasPhysical = false
        try await host.add(temporary: true)
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual)
    }

    // MARK: A2

    func testViewersKeepTemporaryDisplay() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        host.sessions(1)
        await host.clock.advance(seconds: 100)
        XCTAssertTrue(host.hasVirtual)
        host.sessions(0)
        await host.clock.advance(seconds: 20)
        host.sessions(1)
        await host.clock.advance(seconds: 60)
        XCTAssertTrue(host.hasVirtual)
        host.sessions(2)
        host.sessions(1)
        await host.clock.advance(seconds: 60)
        XCTAssertTrue(host.hasVirtual, "One viewer remains")
        host.sessions(0)
        await host.clock.advance(seconds: 29)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 6)
        XCTAssertFalse(host.hasVirtual)
    }

    func testAutomaticDisplayStaysForViewerAfterMonitorReturns() async throws {
        let host = try makeHost()
        host.system.hasPhysical = false
        try await host.displays.restoreVirtual()
        host.sessions(1)
        await host.clock.advance(seconds: 60)
        host.system.hasPhysical = true
        try await host.displays.ensureHeadlessDisplay()
        await host.clock.advance(seconds: 60)
        XCTAssertTrue(host.hasVirtual)
        host.sessions(0)
        await host.clock.advance(seconds: 20)
        host.sessions(1)
        await host.clock.advance(seconds: 60)
        XCTAssertTrue(host.hasVirtual)
        host.sessions(0)
        await host.clock.advance(seconds: 29)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 6)
        XCTAssertFalse(host.hasVirtual)
    }

    func testIdleTimeStartsWhenLastViewerLeaves() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        await host.clock.advance(seconds: 5)
        host.sessions(1)
        await host.clock.advance(seconds: 15)
        host.sessions(0)
        await host.clock.advance(seconds: 29)
        XCTAssertTrue(host.hasVirtual)
        await host.clock.advance(seconds: 6)
        XCTAssertFalse(host.hasVirtual)
    }

    // Closing an unknown session reports zero viewers again, although none left.
    func testClosingUnknownSessionDoesNotExtendTemporaryDisplay() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        await host.clock.advance(seconds: 28)
        try await host.request("DELETE", "/api/sessions/unknown")
        await host.clock.advance(seconds: 7)
        XCTAssertFalse(host.hasVirtual)
    }

    // MARK: A3, A4

    func testResizingTemporaryDisplayDoesNotSaveIt() async throws {
        for restores in [false, true] {
            let host = try makeHost()
            try await host.add(temporary: true)
            try await host.resize(width: 1440, height: 900)
            XCTAssertEqual(host.size, [1440, 900])
            XCTAssertNil(host.savedSize)
            XCTAssertEqual(host.savedVirtualModes, [])
            if restores {
                try await host.request("POST", "/api/displays/virtual/mode", ["restore": true])
                XCTAssertEqual(host.size, [1728, 1117])
                XCTAssertNil(host.savedSize)
            }
            await host.clock.advance(seconds: 35)
            XCTAssertFalse(host.hasVirtual)
            XCTAssertEqual(host.savedVirtualModes, [])
            try await host.restart()
            XCTAssertFalse(host.hasVirtual)
        }
    }

    func testPermanentDisplaySurvivesIdleTimeAndRestart() async throws {
        let host = try makeHost()
        try await host.add()
        XCTAssertEqual(host.savedSize, [1728, 1117])
        try await host.resize(width: 1440, height: 900)
        XCTAssertEqual(host.savedSize, [1440, 900])
        host.sessions(1)
        host.sessions(0)
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual)
        try await host.restart()
        XCTAssertEqual(host.size, [1440, 900])
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual)
        try await host.resize(width: 1600, height: 1000)
        try await host.request("POST", "/api/displays/virtual/mode", ["restore": true])
        XCTAssertEqual(host.savedSize, host.size)
    }

    // MARK: A6, A7

    func testTemporaryRequestReusesPermanentDisplay() async throws {
        let host = try makeHost()
        try await host.add()
        let response = try await host.add(temporary: true, width: 1280, height: 720)
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.json["width"] as? Int, 1728)
        XCTAssertEqual(host.savedSize, [1728, 1117])
        XCTAssertEqual(host.system.created, 1)
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual)
    }

    func testPermanentRequestKeepsTemporaryDisplay() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        try await host.add(width: 1280, height: 720)
        XCTAssertEqual(host.savedSize, [1280, 720])
        XCTAssertEqual(host.system.created, 1)
        await host.clock.advance(seconds: 120)
        XCTAssertTrue(host.hasVirtual)
    }

    func testTemporaryFieldIsValidated() async throws {
        let host = try makeHost()
        for value in ["true", 1, [true]] as [Any] {
            let response = try await host.add(temporary: value)
            XCTAssertEqual(response.status, 400)
        }
        XCTAssertFalse(host.hasVirtual)
        XCTAssertFalse(FileManager.default.fileExists(atPath: host.settingsURL.path))

        try await host.add(temporary: NSNull())
        XCTAssertEqual(host.savedSize, [1728, 1117])
        let incomplete = try await host.request("POST", "/api/displays", ["width": "1", "temporary": true])
        XCTAssertEqual(incomplete.status, 400, "Reusing a display still checks the required fields")
    }

    func testStatusAdvertisesTemporaryDisplays() async throws {
        let response = try await makeHost().request("GET", "/api/status")
        XCTAssertEqual(response.json["temporaryVirtualDisplays"] as? Bool, true)
    }

    // MARK: A8

    func testRequestsForTemporaryDisplayRestartIdleTime() async throws {
        let offer: [String: Any] = ["sdp": "v=0", "displayID": "virtual", "fps": 60, "audio": false]
        let requests: [(String, [String: Any])] = [
            ("/api/displays", ["width": 1280, "height": 720, "hiDPI": false, "temporary": true]),
            ("/api/displays/virtual/mode", ["width": 1440, "height": 900, "hiDPI": false]),
            ("/api/displays/virtual/mode", ["width": 1728, "height": 1117, "hiDPI": true]),
            ("/api/displays/virtual/mode", ["restore": true]),
            ("/api/offer", offer),
        ]
        for (path, body) in requests {
            let host = try makeHost()
            // The address lookup then rejects the offer without asking the Tailscale CLI.
            host.host.access = TSAccess(
                url: URL(string: "https://host.example")!, addresses: ["100.64.0.1"], peers: [])
            try await host.add(temporary: true)
            await host.clock.advance(seconds: 28)
            try await host.request("POST", path, body)
            await host.clock.advance(seconds: 29)
            XCTAssertTrue(host.hasVirtual, "\(path) \(body)")
            await host.clock.advance(seconds: 6)
            XCTAssertFalse(host.hasVirtual, "\(path) \(body)")
        }
    }

    func testOfferForOtherDisplayDoesNotRestartIdleTime() async throws {
        let host = try makeHost()
        host.host.access = TSAccess(url: URL(string: "https://host.example")!, addresses: ["100.64.0.1"], peers: [])
        try await host.add(temporary: true)
        await host.clock.advance(seconds: 28)
        try await host.request("POST", "/api/offer", ["sdp": "v=0", "displayID": "main", "fps": 60, "audio": false])
        await host.clock.advance(seconds: 7)
        XCTAssertFalse(host.hasVirtual)
    }

    // MARK: A9

    func testUnreadableDisplayListDelaysRemoval() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        host.system.isReadable = false
        XCTAssertFalse(host.displays.hasPhysicalDisplay)
        await host.clock.advance(seconds: 60)
        XCTAssertNotNil(host.displays.resolve("virtual"))
        host.system.isReadable = true
        await host.clock.advance(seconds: 5)
        XCTAssertFalse(host.hasVirtual)
    }

    func testResizeInProgressDelaysRemoval() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        host.system.holdApply()
        let resize = Task { try await host.resize(width: 1440, height: 900) }
        await host.clock.advance(seconds: 60)
        // The change in progress also keeps the display alive, so ask its owner.
        XCTAssertNotNil(host.displays.resolve("virtual"))
        host.system.releaseApply()
        let resized = try await resize.value
        XCTAssertEqual(resized.status, 200)
        XCTAssertEqual(host.size, [1440, 900])
        await host.clock.advance(seconds: 5)
        XCTAssertFalse(host.hasVirtual, "The finished resize must not start another 30 seconds")
    }

    func testTemporaryRequestDuringResizeIsRejected() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        host.system.holdApply()
        let resize = Task { try await host.resize(width: 1440, height: 900) }
        await host.clock.settle()
        let busy = try await host.add(temporary: true)
        XCTAssertEqual(busy.status, 409)
        host.system.releaseApply()
        _ = try await resize.value
    }

    func testFailedSettingsWriteDelaysRemoval() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        try await host.resize(width: 1440, height: 900)
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: host.directory.path)
        await host.clock.advance(seconds: 60)
        XCTAssertTrue(host.hasVirtual)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: host.directory.path)
        await host.clock.advance(seconds: 5)
        XCTAssertFalse(host.hasVirtual)
        XCTAssertEqual(host.savedVirtualModes, [])
    }

    // MARK: A10

    func testTemporaryDisplayLeavesUnrestoredSettingAlone() async throws {
        let host = try makeHost(settings: savedDisplay)
        host.system.applyError = PlatformError("unavailable")
        do {
            try await host.displays.restoreVirtual()
            XCTFail("The saved display must fail to return")
        } catch {}
        host.system.applyError = nil
        try await host.add(temporary: true)
        try await host.resize(width: 1440, height: 900)
        XCTAssertEqual(host.savedSize, [1600, 1000])
        await host.clock.advance(seconds: 35)
        XCTAssertFalse(host.hasVirtual)
        XCTAssertEqual(host.savedSize, [1600, 1000])

        try await host.add(temporary: true)
        try await host.request("DELETE", "/api/displays/virtual")
        XCTAssertNil(host.savedSize, "Manual removal also forgets the saved display")
    }

    // The next launch must not offer the temporary display's size as the original of the saved one.
    func testQuittingWithTemporaryDisplayLeavesSavedDisplayAlone() async throws {
        let host = try makeHost(settings: savedDisplay)
        host.system.applyError = PlatformError("unavailable")
        try? await host.displays.restoreVirtual()
        host.system.applyError = nil
        try await host.add(temporary: true)
        let resized = try await host.resize(width: 1440, height: 900)
        XCTAssertEqual(resized.json["canRestore"] as? Bool, true)

        try await host.restart()
        XCTAssertEqual(host.size, [1600, 1000])
        try await host.request("POST", "/api/displays/virtual/mode", ["restore": true])
        XCTAssertEqual(host.size, [1600, 1000])
        XCTAssertEqual(host.savedSize, [1600, 1000])
    }

    func testTemporaryDisplayDropsStaleModes() async throws {
        let mode = PlatformDisplayMode(width: 800, height: 600, pixelWidth: 800, pixelHeight: 600, refreshRate: 60)
        let modes = ["virtual": mode.dictionary, "display-10": mode.dictionary]
        let host = try makeHost(settings: ["originalModes": modes])
        try await host.displays.restoreVirtual()
        let response = try await host.add(temporary: true)
        XCTAssertEqual(response.json["canRestore"] as? Bool, false)
        XCTAssertEqual(host.savedVirtualModes, [])
        XCTAssertNotNil((host.saved["originalModes"] as? [String: Any])?["display-10"])
    }

    func testUnsavedPermanentDisplayIsCleanedUp() async throws {
        let host = try makeHost()
        // A file where the settings directory belongs makes every write fail.
        try Data().write(to: host.directory)
        let response = try await host.add()
        XCTAssertEqual(response.status, 500)
        await host.clock.advance(seconds: 35)
        XCTAssertFalse(host.hasVirtual)
    }

    // MARK: Existing session handling

    func testLastViewerStillResetsClipboardAndRestoresPhysicalMode() async throws {
        let host = try makeHost()
        try await host.add(temporary: true)
        host.sessions(1)
        try await host.resize("display-10", width: 1920, height: 1080)
        XCTAssertEqual(host.system.physicalMode.width, 1920)
        host.host.transfer.setWatching(true)
        host.sessions(0)
        host.host.media.onAllSessionsClosed?()
        XCTAssertFalse(host.host.transfer.isWatchingClipboard)
        await host.clock.advance(seconds: 2)
        XCTAssertEqual(host.system.physicalMode.width, 1920)
        await host.clock.advance(seconds: 1)
        XCTAssertEqual(host.system.physicalMode.width, 2560)
        XCTAssertTrue(host.hasVirtual)
    }
}
