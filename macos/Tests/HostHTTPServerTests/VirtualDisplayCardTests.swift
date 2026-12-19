import XCTest

@testable import TailRemote

/// Drives the model behind the main window's virtual display card on replaceable displays.
@MainActor
final class VirtualDisplayCardTests: XCTestCase {
    private typealias Warning = HubViewModel.VirtualRemovalWarning

    private let system = FakeDisplaySystem()
    private var directory: URL!
    private var settingsURL: URL!
    private var displays: PlatformDisplays!
    private var model: HubViewModel!
    private var sessions = 0
    private var asked: [Warning] = []
    private var confirm: (() -> Void)?
    private var errors: [String] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("VirtualDisplayCard-\(UUID())")
        settingsURL = directory.appendingPathComponent("settings.json")
        displays = PlatformDisplays(settingsURL: settingsURL, system: system, clock: ManualClock())
        model = HubViewModel(
            host: HostController(displays: displays),
            onSyncTailnet: {},
            onOpenPeer: { _, _ in },
            onPeersUpdated: { _ in },
            readRecent: { [:] }
        )
        model.sessionCount = { [unowned self] in sessions }
        model.confirmVirtualRemoval = { [unowned self] warning, remove in
            asked.append(warning)
            confirm = remove
        }
        model.showVirtualRemovalError = { [unowned self] in errors.append($0.localizedDescription) }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func addVirtual(temporary: Bool = false) async throws {
        try await displays.setVirtual(width: 1728, height: 1117, hiDPI: true, temporary: temporary)
        model.refreshLocal()
        XCTAssertNotNil(model.makeState().virtualDisplay)
    }

    private var hasVirtual: Bool { (system.onlineDisplays() ?? []).contains { $0 >= 100 } }
    private var isSaved: Bool { SettingsStore.readDictionary(from: settingsURL)["virtualDisplay"] != nil }

    private func assertRemoved(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(hasVirtual, file: file, line: line)
        XCTAssertNil(model.makeState().virtualDisplay, "The card must not wait for the poll", file: file, line: line)
        XCTAssertEqual(errors, [], file: file, line: line)
    }

    private func assertKept(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(hasVirtual, file: file, line: line)
        model.refreshLocal()
        XCTAssertNotNil(model.makeState().virtualDisplay, file: file, line: line)
    }

    // Changes made by a viewer or the CLI reach the card through the window's regular poll.
    func testRefreshFollowsTheDisplay() async throws {
        XCTAssertNil(model.makeState().virtualDisplay)
        for temporary in [true, false] {
            try await displays.setVirtual(width: 1728, height: 1117, hiDPI: true, temporary: temporary)
            model.refreshLocal()
            let card = try XCTUnwrap(model.makeState().virtualDisplay)
            XCTAssertTrue(card.name.hasPrefix("Display 10"), "The name macOS shows: \(card.name)")
            XCTAssertEqual([card.width, card.height], [1728, 1117])

            var changes = 0
            model.onChange = { _ in changes += 1 }
            let id = try XCTUnwrap(displays.resolve("virtual"))
            try await displays.match(id, width: 1280, height: 800, hiDPI: false)
            model.refreshLocal()
            XCTAssertEqual(model.makeState().virtualDisplay?.width, 1280)
            XCTAssertEqual(changes, 1)

            try displays.removeVirtual()
            model.refreshLocal()
            XCTAssertNil(model.makeState().virtualDisplay)
            XCTAssertEqual(changes, 2)
            model.onChange = nil
        }
    }

    func testRemovesAtOnceWhenNobodyIsAffected() async throws {
        try await addVirtual()
        XCTAssertTrue(isSaved)
        model.removeVirtualDisplay()
        XCTAssertEqual(asked, [])
        assertRemoved()
        XCTAssertFalse(isSaved, "It must not return at the next launch")
    }

    func testAsksOnceBeforeAffectingViewers() async throws {
        let cases: [(sessions: Int, hasPhysical: Bool, warning: Warning)] = [
            (1, true, .disconnectsViewers), (0, false, .leavesNoDisplay), (2, false, .leavesNoDisplay),
        ]
        for (count, hasPhysical, warning) in cases {
            sessions = count
            system.hasPhysical = hasPhysical
            asked = []
            try await addVirtual()
            model.removeVirtualDisplay()
            XCTAssertEqual(asked, [warning])
            assertKept()
            confirm?()
            XCTAssertEqual(asked, [warning])
            assertRemoved()
        }
    }

    // Without a readable list, "no physical display" is the safe assumption.
    func testUnreadableDisplayListAsksFirst() async throws {
        try await addVirtual()
        system.isReadable = false
        model.removeVirtualDisplay()
        XCTAssertEqual(asked, [.leavesNoDisplay])
        XCTAssertNotNil(displays.resolve("virtual"))
    }

    func testDisplayRemovedRemotelyWhileAsking() async throws {
        sessions = 1
        try await addVirtual()
        model.removeVirtualDisplay()
        try displays.removeVirtual()
        // A removal now would fail on the unwritable file instead of doing nothing.
        try blockSettings()
        confirm?()
        assertRemoved()
        XCTAssertEqual(asked, [.disconnectsViewers])
    }

    func testDisplayRecreatedWhileAskingIsTheOneRemoved() async throws {
        sessions = 1
        try await addVirtual()
        model.removeVirtualDisplay()
        try displays.removeVirtual()
        try await addVirtual(temporary: true)
        confirm?()
        XCTAssertEqual(system.created, 2)
        assertRemoved()
    }

    func testLastPhysicalDisplayUnpluggedWhileAskingAsksAgain() async throws {
        sessions = 1
        try await addVirtual()
        model.removeVirtualDisplay()
        system.hasPhysical = false
        confirm?()
        XCTAssertEqual(asked, [.disconnectsViewers, .leavesNoDisplay])
        assertKept()
        confirm?()
        XCTAssertEqual(asked.count, 2)
        assertRemoved()
    }

    // The stronger warning already told the user that viewers lose the picture.
    func testViewerThatJoinsWhileAskingNeedsNoSecondQuestion() async throws {
        system.hasPhysical = false
        try await addVirtual()
        model.removeVirtualDisplay()
        sessions = 1
        system.hasPhysical = true
        confirm?()
        XCTAssertEqual(asked, [.leavesNoDisplay])
        assertRemoved()
    }

    func testFailureKeepsTheCardAndShowsTheReason() async throws {
        try await addVirtual()
        try blockSettings()
        model.removeVirtualDisplay()
        XCTAssertEqual(errors.count, 1)
        XCTAssertFalse(try XCTUnwrap(errors.first).isEmpty)
        assertKept()
    }

    /// Puts a folder where the settings file belongs, so every write fails.
    private func blockSettings() throws {
        try FileManager.default.removeItem(at: settingsURL)
        try FileManager.default.createDirectory(
            at: settingsURL.appendingPathComponent("occupied"), withIntermediateDirectories: true)
    }

    func testStringsExistInEveryLanguage() {
        let keys = ["size", "remove", "removeTitle", "removeDisconnects", "removeNoDisplay", "removeFailed"]
        for (code, table) in AppLanguage.strings {
            for key in keys {
                XCTAssertFalse((table["virtual.\(key)"] ?? "").isEmpty, "\(code) \(key)")
            }
            XCTAssertTrue(table["virtual.size"]?.contains("{width} × {height}") == true, code)
        }
        XCTAssertEqual(AppLanguage.strings["en"]?["direct.title"], "Direct Network")
        XCTAssertEqual(AppLanguage.strings["zh-Hant"]?["direct.title"], "直連網路")
    }
}
