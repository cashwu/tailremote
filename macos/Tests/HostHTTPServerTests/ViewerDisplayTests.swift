import XCTest

@testable import TailRemote

/// Answers with fixed content and records what the connecting Mac asked for.
private actor StubHost {
    struct Reply {
        var status = 200
        var body: [String: Any] = [:]
        var delay = Duration.zero
    }
    private let replies: [String: Reply]
    private(set) var requests: [String] = []
    private(set) var created: [String: Any]?

    init(_ replies: [String: Reply]) { self.replies = replies }

    func handle(_ request: HostRequest) async -> HostResponse {
        let key = "\(request.method) \(request.path)"
        requests.append(key)
        if request.method == "POST" { created = try? JSONObject.decode(request.body) }
        let reply = replies[key] ?? Reply(status: 404)
        try? await Task.sleep(for: reply.delay)
        let data = (try? JSONSerialization.data(withJSONObject: reply.body)) ?? Data()
        return HostResponse(status: reply.status, type: "application/json", body: data)
    }
}

/// Serves a handler on a random loopback port, through the server that the app uses.
private final class LoopbackServer {
    let url: URL
    private let server: HostHTTPServer
    private let task: Task<Void, Error>

    init(_ handler: @escaping HostHTTPServer.Handler) async throws {
        let server = HostHTTPServer(
            webRoot: FileManager.default.temporaryDirectory, port: 0, handler: handler,
            createUpload: { _, _, _, _, _, _ in throw PlatformError("Unexpected upload") },
            downloadLookup: { _ in nil })
        self.server = server
        task = Task { try await server.run() }
        try await server.waitUntilListening()
        let port = await server.listeningPort
        url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(try XCTUnwrap(port))"))
    }

    func stop() async {
        await server.stop()
        task.cancel()
        _ = await task.result
    }
}

@MainActor
final class ViewerDisplayTests: XCTestCase {
    private static let size = VirtualSpec(width: 1728, height: 1117, hiDPI: true)

    private func serve(_ handler: @escaping HostHTTPServer.Handler) async throws -> LoopbackServer {
        let server = try await LoopbackServer(handler)
        addTeardownBlock { await server.stop() }
        return server
    }

    private func row(
        _ id: String, primary: Bool = false, virtual: Bool = false, placeholder: Bool = false
    ) -> [String: Any] {
        var row: [String: Any] = ["id": id, "primary": primary, "isVirtual": virtual]
        if placeholder { row["isPlaceholder"] = true }
        return row
    }

    private func status(_ displays: [[String: Any]], supported: Bool = true) -> StubHost.Reply {
        var body: [String: Any] = ["displays": displays]
        if supported { body["temporaryVirtualDisplays"] = true }
        return StubHost.Reply(body: body)
    }

    private func prepare(
        _ choice: ViewerDisplay, _ replies: [String: StubHost.Reply]
    ) async throws -> (result: Result<ViewerDisplayTarget, Error>, host: StubHost) {
        let host = StubHost(replies)
        let server = try await serve { await host.handle($0) }
        do {
            let target = try await PeerDiscovery.prepareDisplay(choice, at: server.url, size: Self.size)
            return (.success(target), host)
        } catch { return (.failure(error), host) }
    }

    // MARK: C1, C3

    func testOriginalPrefersPrimaryPhysicalDisplay() async throws {
        let cases: [([[String: Any]], String)] = [
            ([row("side"), row("main", primary: true), row("virtual", virtual: true)], "main"),
            ([row("virtual", primary: true, virtual: true), row("first"), row("second")], "first"),
            ([row("none", primary: true, placeholder: true), row("first")], "first"),
        ]
        for (displays, expected) in cases {
            let (result, host) = try await prepare(.original, ["GET /api/status": status(displays)])
            XCTAssertEqual(try result.get(), ViewerDisplayTarget(id: expected, isNew: false))
            let requests = await host.requests
            XCTAssertEqual(requests, ["GET /api/status"])
        }
    }

    func testOriginalFailsWithoutPhysicalDisplay() async throws {
        for displays in [
            [], [row("virtual", primary: true, virtual: true)], [row("none", primary: true, placeholder: true)],
        ] {
            let (result, _) = try await prepare(.original, ["GET /api/status": status(displays)])
            XCTAssertThrowsError(try result.get()) {
                XCTAssertEqual($0 as? ViewerDisplayError, .noPhysicalDisplay)
            }
        }
    }

    // MARK: C2, C4

    func testVirtualIsAlwaysRequestedFromSupportingHost() async throws {
        for (existing, isNew) in [([], true), ([row("virtual", virtual: true)], false)] {
            let (result, host) = try await prepare(
                .virtual,
                [
                    "GET /api/status": status([row("main", primary: true)] + existing),
                    "POST /api/displays": StubHost.Reply(body: row("virtual", virtual: true)),
                ])
            XCTAssertEqual(try result.get(), ViewerDisplayTarget(id: "virtual", isNew: isNew))
            let body = await host.created as NSDictionary?
            XCTAssertEqual(body, ["width": 1728, "height": 1117, "hiDPI": true, "temporary": true])
        }
    }

    func testOlderHostIsNeverAskedToCreate() async throws {
        let (missing, host) = try await prepare(
            .virtual, ["GET /api/status": status([row("main", primary: true)], supported: false)])
        XCTAssertThrowsError(try missing.get()) { XCTAssertEqual($0 as? ViewerDisplayError, .needsUpdate) }
        let requests = await host.requests
        XCTAssertEqual(requests, ["GET /api/status"])

        let (existing, other) = try await prepare(
            .virtual, ["GET /api/status": status([row("old", virtual: true)], supported: false)])
        XCTAssertEqual(try existing.get(), ViewerDisplayTarget(id: "old", isNew: false))
        let otherRequests = await other.requests
        XCTAssertEqual(otherRequests, ["GET /api/status"])
    }

    // MARK: C7

    func testHostErrorsAreReported() async throws {
        let ready = status([row("main", primary: true)])
        let failures: [[String: StubHost.Reply]] = [
            ["GET /api/status": StubHost.Reply(status: 500, body: ready.body)],
            ["GET /api/status": StubHost.Reply(body: ["displays": "none"])],
            ["GET /api/status": ready, "POST /api/displays": StubHost.Reply(status: 409, body: ["error": "busy"])],
            [
                "GET /api/status": ready,
                "POST /api/displays": StubHost.Reply(status: 500, body: row("virtual", virtual: true)),
            ],
            ["GET /api/status": ready, "POST /api/displays": StubHost.Reply(body: ["id": 7])],
        ]
        for (index, replies) in failures.enumerated() {
            let (result, _) = try await prepare(.virtual, replies)
            XCTAssertThrowsError(try result.get(), "\(index)") {
                XCTAssertNil($0 as? ViewerDisplayError, "\(index)")
                if index == 2 {
                    XCTAssertEqual(($0 as? PlatformError)?.status, 409)
                    XCTAssertTrue($0.localizedDescription.contains("busy"))
                }
            }
        }
    }

    func testStatusTimesOut() async throws {
        var slow = status([row("main", primary: true)])
        slow.delay = .seconds(6)
        let start = ContinuousClock.now
        let (result, _) = try await prepare(.original, ["GET /api/status": slow])
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual(($0 as? URLError)?.code, .timedOut) }
        XCTAssertLessThan(start.duration(to: .now), .seconds(5))
    }

    /// Creating a display can take longer than reading the status, because macOS publishes modes late.
    func testCreationMayTakeLongerThanStatus() async throws {
        let (result, _) = try await prepare(
            .virtual,
            [
                "GET /api/status": status([row("main", primary: true)]),
                "POST /api/displays": StubHost.Reply(body: row("virtual", virtual: true), delay: .seconds(4)),
            ])
        XCTAssertEqual(try result.get().id, "virtual")
    }

    // MARK: Real host

    private func makeHost() async throws -> (HostController, FakeDisplaySystem, ManualClock, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ViewerDisplay-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let system = FakeDisplaySystem()
        let clock = ManualClock()
        let host = HostController(
            displays: PlatformDisplays(
                settingsURL: directory.appendingPathComponent("settings.json"), system: system, clock: clock),
            clock: clock)
        let server = try await serve { await host.handle($0) }
        return (host, system, clock, server.url)
    }

    func testRealHostCreatesTemporaryDisplay() async throws {
        let (host, system, clock, url) = try await makeHost()
        let physical = "display-\(FakeDisplaySystem.physicalID)"

        let original = try await PeerDiscovery.prepareDisplay(.original, at: url, size: Self.size)
        XCTAssertEqual(original, ViewerDisplayTarget(id: physical, isNew: false))
        XCTAssertEqual(system.created, 0)

        for isNew in [true, false] {
            let target = try await PeerDiscovery.prepareDisplay(.virtual, at: url, size: Self.size)
            XCTAssertEqual(target, ViewerDisplayTarget(id: "virtual", isNew: isNew))
            XCTAssertEqual(system.created, 1)
        }
        XCTAssertEqual(host.displays.virtualSize?.width, 1728)

        // Only a temporary display is removed after 30 idle seconds.
        await clock.advance(seconds: 40)
        XCTAssertNil(host.displays.resolve("virtual"))
    }

    func testRealHostRejectsForeignOrigin() async throws {
        let (host, system, _, url) = try await makeHost()
        for origin in [nil, "http://example.com"] {
            var request = URLRequest(url: url.appendingPathComponent("api/displays"))
            request.httpMethod = "POST"
            request.httpBody = Data(#"{"width":1728,"height":1117,"hiDPI":true,"temporary":true}"#.utf8)
            request.setValue(origin, forHTTPHeaderField: "Origin")
            let (_, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 403)
        }
        XCTAssertEqual(system.created, 0)
        XCTAssertNil(host.displays.resolve("virtual"))
    }

    // MARK: Addresses, peers and the hub

    func testDisplayAddressRoundTrip() throws {
        let node = try XCTUnwrap(
            TSAccess.Node(dictionary: ["ID": "a", "OS": "macOS", "DNSName": "mac.tail.example.", "Online": true]))
        let source = try XCTUnwrap(ViewerSource(node))
        for id in ["virtual", "37D8832A-2D66-02CA-B9F7-8F30A301B230", "a b", "%2F", "x?y#z", "a;b=c&d+e", "螢幕"] {
            let url = try XCTUnwrap(source.url(display: id), id)
            XCTAssertEqual(source.display(url), id)
            XCTAssertTrue(source.page(url), id)
        }
        XCTAssertEqual(source.url(display: "a b")?.absoluteString, "https://mac.tail.example:7443/display/a%20b")
        for id in ["", " ", ".", "..", "a/b", "../api/files", "a\\b", "a\nb", "//other.example/x"] {
            XCTAssertNil(source.url(display: id), id)
        }
    }

    func testOnlyOnlineMacsOfferChoice() {
        for (os, available, expected) in [
            ("macOS", true, true), ("macOS", false, false), ("windows", true, false), ("linux", true, false),
        ] {
            let peer = DesktopPeer(id: "a", name: "A", os: os, available: available)
            XCTAssertEqual(peer.offersDisplayChoice, expected, os)
        }
    }

    func testFinalDiscoveryKeepsOperatingSystem() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        let node = try XCTUnwrap(
            TSAccess.Node(dictionary: [
                "ID": "a", "OS": "macOS", "DNSName": "a.example", "Online": true, "CurAddr": "192.0.2.1:1",
            ]))
        let probed = DesktopPeer(
            id: "a", name: "A", os: "macOS", available: true, latencyMs: 7, networkPath: "relay:tok", viewing: true,
            deviceType: "laptop", url: node.url)
        let final = PeerDiscovery.finalizeDiscoveredPeers(probed: [probed], latestNodes: [node], wolCacheURL: cache)
        var expected = probed
        expected.networkPath = "direct"
        XCTAssertEqual(final, [expected])
    }

    func testHubPassesChoiceAndIgnoresBusyPeer() async throws {
        let (host, _, _, _) = try await makeHost()
        var opened: [ViewerDisplay?] = []
        let model = HubViewModel(
            host: host, onSyncTailnet: {}, onOpenPeer: { _, display in opened.append(display) },
            onPeersUpdated: { _ in }, readRecent: { [:] })
        let peer = DesktopPeer(id: "a", name: "A", os: "macOS", available: true)
        for display in [nil, .original, .virtual] as [ViewerDisplay?] {
            model.connect(to: peer, display: display)
            for _ in 0..<20 { await Task.yield() }
        }
        XCTAssertEqual(opened, [nil, .original, .virtual])
        model.connectingPeerIDs = ["a"]
        model.connect(to: peer, display: .virtual)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(opened.count, 3)
    }

    func testChoiceTranslations() {
        for (language, table) in AppLanguage.strings {
            for key in [
                "devices.connectOptions", "devices.connectOriginal", "devices.connectVirtual",
                "alert.noPhysicalDisplay", "alert.noPhysicalDisplayHelp", "alert.needsUpdate", "alert.needsUpdateHelp",
            ] {
                XCTAssertFalse(table[key, default: ""].isEmpty, language + key)
            }
        }
        // Values follow the keys by position, so a misplaced line shifts everything after it.
        XCTAssertEqual(AppLanguage.strings["zh-Hant"]?["devices.connectVirtual"], "用虛擬螢幕連線")
        XCTAssertEqual(AppLanguage.strings["zh-Hant"]?["time.justNow"], "剛剛")
        XCTAssertEqual(AppLanguage.strings["en"]?["time.justNow"], "just now")
    }
}
