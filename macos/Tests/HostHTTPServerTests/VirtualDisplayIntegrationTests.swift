import AppKit
import XCTest

@testable import TailRemote

/// Creates real virtual displays through the loopback HTTP server. Only the clock and the settings file
/// are replaced. See docs/tdd.md before running, because the desktop layout changes for a few seconds.
@MainActor
final class VirtualDisplayIntegrationTests: XCTestCase {
    private var clock: ManualClock!
    private var directory: URL!
    private var host: HostController!
    private var server: HostHTTPServer!
    private var serverTask: Task<Void, Error>!
    private var eventLoop: Task<Void, Never>!
    private var port: UInt16 = 0

    private var savedDisplay: [String: Any]? {
        SettingsStore.readDictionary(from: directory.appendingPathComponent("settings.json"))["virtualDisplay"]
            as? [String: Any]
    }

    override func setUp() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["TEST_VIRTUAL_DISPLAY"] == "1",
            "Set TEST_VIRTUAL_DISPLAY=1 to create real virtual displays.")
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("VirtualDisplay-\(UUID())")
        clock = ManualClock()
        let displays = PlatformDisplays(
            settingsURL: directory.appendingPathComponent("settings.json"), clock: clock)
        try XCTSkipUnless(displays.hasPhysicalDisplay, "Connect a physical display first.")
        eventLoop = Self.runEventLoop()
        let host = HostController(displays: displays, clock: clock)
        self.host = host
        let server = HostHTTPServer(
            webRoot: directory, port: 0, handler: { await host.handle($0) },
            createUpload: { _, _, _, _, _, _ in throw PlatformError("Unexpected upload") },
            downloadLookup: { _ in nil })
        self.server = server
        serverTask = Task { try await server.run() }
        try await server.waitUntilListening()
        let listeningPort = await server.listeningPort
        port = try XCTUnwrap(listeningPort)
    }

    override func tearDown() async throws {
        // Releasing the host also removes a display that a failed test left behind.
        try? host?.displays.removeVirtual()
        await server?.stop()
        serverTask?.cancel()
        _ = await serverTask?.result
        eventLoop?.cancel()
        host = nil
        server = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    /// XCTest does not run the app's event loop. Without it this process never sees a display disappear, and
    /// macOS publishes no modes for the next one.
    private static func runEventLoop() -> Task<Void, Never> {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        return Task {
            while !Task.isCancelled {
                while let event = app.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private func request(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> WireResponse {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        let port = port
        // The handler needs the main actor, so the blocking client runs elsewhere.
        return try await Task.detached {
            let client = try TCPClient(port: port)
            let origin = "127.0.0.1:\(port)"
            try client.write(
                "\(method) \(path) HTTP/1.1\r\nHost: \(origin)\r\nOrigin: http://\(origin)\r\n"
                    + "Content-Type: application/json\r\nContent-Length: \(data.count)\r\n\r\n")
            try client.write(data)
            return try client.response()
        }.value
    }

    private func virtualRow() async throws -> [String: Any]? {
        let status = try await request("GET", "/api/status")
        XCTAssertEqual(status.json["temporaryVirtualDisplays"] as? Bool, true)
        return (status.json["displays"] as? [[String: Any]])?.first { $0["isVirtual"] as? Bool == true }
    }

    private func isOnline(_ id: CGDirectDisplayID) -> Bool {
        MacDisplaySystem().onlineDisplays()?.contains(id) == true
    }

    /// macOS may take a moment to take a released display offline.
    private func waitUntilOffline(_ id: CGDirectDisplayID) async throws {
        for _ in 0..<50 where isOnline(id) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(isOnline(id))
    }

    // A3
    func testResizedTemporaryDisplayIsNotSavedAndExpires() async throws {
        let created = try await request(
            "POST", "/api/displays", ["width": 1280, "height": 720, "hiDPI": false, "temporary": true])
        XCTAssertEqual(created.status, 200, String(decoding: created.body, as: UTF8.self))
        let id = try XCTUnwrap(host.displays.resolve("virtual"))
        XCTAssertTrue(isOnline(id))

        let resized = try await request(
            "POST", "/api/displays/virtual/mode", ["width": 1440, "height": 900, "hiDPI": false])
        XCTAssertEqual(resized.status, 200, String(decoding: resized.body, as: UTF8.self))
        let row = try await virtualRow()
        XCTAssertEqual(row?["width"] as? Int, 1440)
        XCTAssertEqual(host.displays.virtualSize?.height, 900)
        XCTAssertNil(savedDisplay)

        await clock.advance(seconds: 29)
        XCTAssertEqual(host.displays.resolve("virtual"), id)
        await clock.advance(seconds: 6)
        try await waitUntilOffline(id)
        let remaining = try await virtualRow()
        XCTAssertNil(remaining)
        XCTAssertNil(savedDisplay)
    }

    // A6
    func testPermanentDisplayIsReusedAndKept() async throws {
        let created = try await request("POST", "/api/displays", ["width": 1280, "height": 720, "hiDPI": false])
        XCTAssertEqual(created.status, 200, String(decoding: created.body, as: UTF8.self))
        let id = try XCTUnwrap(host.displays.resolve("virtual"))
        let reused = try await request(
            "POST", "/api/displays", ["width": 1440, "height": 900, "hiDPI": false, "temporary": true])
        XCTAssertEqual(reused.status, 200)
        XCTAssertEqual(reused.json["width"] as? Int, 1280)
        XCTAssertEqual(host.displays.resolve("virtual"), id)

        await clock.advance(seconds: 120)
        // A released display stays in the system list for a moment, so ask its owner first.
        XCTAssertEqual(host.displays.resolve("virtual"), id)
        XCTAssertTrue(isOnline(id))
        XCTAssertEqual(savedDisplay?["width"] as? Int, 1280)

        let removed = try await request("DELETE", "/api/displays/virtual")
        XCTAssertEqual(removed.status, 200)
        try await waitUntilOffline(id)
        XCTAssertNil(savedDisplay)
    }

    // A6
    func testTemporaryDisplayBecomesPermanent() async throws {
        let created = try await request(
            "POST", "/api/displays", ["width": 1280, "height": 720, "hiDPI": false, "temporary": true])
        XCTAssertEqual(created.status, 200, String(decoding: created.body, as: UTF8.self))
        let id = try XCTUnwrap(host.displays.resolve("virtual"))
        let kept = try await request("POST", "/api/displays", ["width": 1440, "height": 900, "hiDPI": false])
        XCTAssertEqual(kept.status, 200, String(decoding: kept.body, as: UTF8.self))
        XCTAssertEqual(host.displays.resolve("virtual"), id)
        await clock.advance(seconds: 120)
        // A released display stays in the system list for a moment, so ask its owner first.
        XCTAssertEqual(host.displays.resolve("virtual"), id)
        XCTAssertTrue(isOnline(id))
        XCTAssertEqual(savedDisplay?["width"] as? Int, 1440)
    }
}
