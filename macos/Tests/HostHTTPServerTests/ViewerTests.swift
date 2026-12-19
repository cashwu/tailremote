import AppKit
import WebKit
import XCTest

@testable import TailRemote

final class ViewerTests: XCTestCase {
    @MainActor
    func testViewerTranslations() {
        XCTAssertEqual(AppLanguage.strings.count, 2)
        for (language, table) in AppLanguage.strings {
            for key in [
                "connecting", "retry", "openBrowser", "loadFailed", "sourceChanged", "downloadFailed", "fileExists",
            ] {
                XCTAssertFalse(table["viewer." + key, default: ""].isEmpty, language + key)
            }
            XCTAssertTrue(table["menu.local", default: ""].hasPrefix("TailRemote"))
        }
    }

    @MainActor
    func testPasteFollowsWebKeyDown() throws {
        final class Receiver: WKWebView {
            var events: [String] = []
            var handled = false
            override func performKeyEquivalent(with event: NSEvent) -> Bool {
                events.append("keydown")
                return handled
            }
            @objc func paste(_ sender: Any?) { events.append("paste") }
        }
        let window = ViewerWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: .titled, backing: .buffered, defer: false)
        let web = Receiver(frame: .zero, configuration: WKWebViewConfiguration())
        window.contentView = web
        XCTAssertTrue(window.makeFirstResponder(web))
        let event = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "v",
                charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9))
        XCTAssertTrue(window.performKeyEquivalent(with: event))
        XCTAssertEqual(web.events, ["keydown", "paste"])
        web.handled = true
        web.events.removeAll()
        XCTAssertTrue(window.performKeyEquivalent(with: event))
        XCTAssertEqual(web.events, ["keydown"])
    }

    func testLocalShortcuts() {
        XCTAssertEqual(ViewerShortcut("W", [.command, .capsLock]), .close)
        XCTAssertEqual(ViewerShortcut("m", .command), .minimize)
        XCTAssertEqual(ViewerShortcut("q", .command), .quit)
        XCTAssertNil(ViewerShortcut("ц", .command))
        XCTAssertNil(ViewerShortcut(",", .command))
        XCTAssertNil(ViewerShortcut("z", .command))
        XCTAssertNil(ViewerShortcut("a", .command))
        XCTAssertNil(ViewerShortcut("v", .command))
        XCTAssertNil(ViewerShortcut("W", [.command, .shift]))
        XCTAssertNil(ViewerShortcut("q", .control))
    }

    @MainActor
    func testCapsLockUsesCommandLayout() throws {
        // Model Russian–PC without changing the current input source.
        var observed = Set<ViewerShortcut>()
        for code in UInt16(0)...UInt16(127) {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero,
                    modifierFlags: [.command, .capsLock], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "Ц", charactersIgnoringModifiers: "ц", isARepeat: false, keyCode: code))
            if let shortcut = ViewerShortcut(event) { observed.insert(shortcut) }
        }
        XCTAssertEqual(observed, [.close, .minimize, .quit])
    }

    func testNodeSource() throws {
        for dns in ["127.0.0.1", "a@b.example", "a.example/path", "a.example:80", "a.example?query"] {
            let node = try XCTUnwrap(
                TSAccess.Node(dictionary: ["ID": "a", "OS": "macOS", "DNSName": dns, "Online": true]))
            XCTAssertNil(ViewerSource(node), dns)
        }
    }

    func testRoutes() throws {
        let node = try XCTUnwrap(
            TSAccess.Node(dictionary: ["ID": "a", "OS": "macOS", "DNSName": "mac.tail.example.", "Online": true]))
        let source = try XCTUnwrap(ViewerSource(node))
        let base = source.root.absoluteString
        XCTAssertTrue(source.page(source.root))
        XCTAssertEqual(source.display(try XCTUnwrap(URL(string: base + "/display/a%20b"))), "a b")
        XCTAssertEqual(source.display(try XCTUnwrap(URL(string: base + "/display/%252F"))), "%2F")
        XCTAssertNil(source.display(try XCTUnwrap(URL(string: base + "/display/x?unexpected"))))
        for query in ["token=a&token=b", "token=a&extra=b", "token=", "other=a"] {
            XCTAssertFalse(source.download(try XCTUnwrap(URL(string: base + "/api/files/download?" + query))))
        }
        for path in [
            "/display/%FF",
            "/display/", "/display/%20", "/display/%2E%2E", "/display/a%2Fb", "/display/a%5Cb", "/display/a/b",
            "/display/a#x", "/?q", "/api/files/download?token=x",
        ] {
            XCTAssertFalse(source.page(try XCTUnwrap(URL(string: base + path))), path)
        }
        for url in [
            "http://127.0.0.1:7443", "https://other.example:7443", "file:///tmp/a", "https://mac.tail.example:8443",
            "https://a@mac.tail.example:7443",
        ] {
            XCTAssertFalse(source.page(try XCTUnwrap(URL(string: url))))
        }
        XCTAssertTrue(source.download(try XCTUnwrap(URL(string: base + "/api/files/download?token=a"))))
        XCTAssertFalse(source.download(try XCTUnwrap(URL(string: base + "/api/files/download?token="))))
    }

    func testLocationAndHandoff() throws {
        func source(_ name: String) throws -> ViewerSource {
            let node = try XCTUnwrap(
                TSAccess.Node(dictionary: ["ID": "A", "DNSName": name, "Online": true, "OS": "macOS"]))
            return try XCTUnwrap(ViewerSource(node))
        }
        let original = try source("a.example")
        let changed = try source("b.example")
        let url = original.root.appendingPathComponent("display/two")
        let old = ViewerLocation(id: "A", source: original, target: url, sequence: 1)
        var new = old
        new.sequence = 2
        XCTAssertNotEqual(old, new)
        XCTAssertEqual(ViewerLocation.index(in: [old, new], peer: "A"), 0)
        XCTAssertNil(ViewerLocation.index(in: [old, new], peer: "B"))
        XCTAssertEqual(ViewerLocation.index(in: [old, new], peer: "A", display: "two", source: original), 1)
        XCTAssertNil(ViewerLocation.index(in: [old, new], peer: "A", display: "two", source: changed))
        new.target = original.root
        XCTAssertEqual(ViewerLocation.index(in: [old, new], peer: "A", display: "two", source: original), 0)
        XCTAssertFalse(
            old.openBrowser {
                XCTAssertEqual($0, url); return false
            })
        XCTAssertTrue(new.openBrowser { $0 == original.root })
        new.target = changed.root
        XCTAssertFalse(
            new.openBrowser { _ in
                XCTFail("foreign handoff"); return true
            })
        let request = try XCTUnwrap(URL(string: original.root.absoluteString + "/api/files/download?token=a"))
        for status in [200, 302, 403] {
            let response = try XCTUnwrap(
                HTTPURLResponse(url: request, statusCode: status, httpVersion: nil, headerFields: nil))
            XCTAssertEqual(original.acceptsDownload(response, requested: request), status == 200)
            XCTAssertFalse(original.acceptsDownload(response, requested: url))
            XCTAssertFalse(changed.acceptsDownload(response, requested: request))
        }
        for attachment in [true, false] {
            let response = try XCTUnwrap(
                HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: nil,
                    headerFields: attachment ? ["Content-Disposition": "attachment"] : [:]))
            XCTAssertEqual(original.acceptsPage(response), !attachment)
            XCTAssertFalse(changed.acceptsPage(response))
        }
    }

    func testExclusiveDownload() throws {
        for name in ["", ".", "..", "../file", "..\\file", "/file", "dir/../file"] {
            XCTAssertNil(ViewerFile.suggestion(name))
        }
        XCTAssertEqual(ViewerFile.suggestion("a\\b.txt"), "a_b.txt")
        XCTAssertEqual(ViewerFile.suggestion("dir/file.txt"), "dir_file.txt")
        XCTAssertEqual(ViewerFile.suggestion("report 10:30.txt"), "report 10_30.txt")
        XCTAssertEqual(ViewerFile.message(for: URLError(.networkConnectionLost)), "viewer.downloadFailed")
        XCTAssertEqual(ViewerFile.message(for: CocoaError(.fileWriteFileExists)), "viewer.fileExists")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let target = dir.appendingPathComponent("result")
        let first = try ViewerFile(target)
        try Data([1]).write(to: first.staging)
        var other: ViewerFile? = try ViewerFile(target)
        let partial = try XCTUnwrap(other?.staging)
        try Data([2]).write(to: partial)
        try first.finish()
        XCTAssertThrowsError(try other?.finish())
        other = nil
        XCTAssertFalse(fm.fileExists(atPath: partial.path))
        XCTAssertThrowsError(try ViewerFile(target))
        XCTAssertEqual(try Data(contentsOf: target), Data([1]))
    }

    func testViewingOrderAndSource() throws {
        var results = ViewingResults()
        let url = try XCTUnwrap(URL(string: "https://a.example:7443"))
        var peer = DesktopPeer(id: "one", name: "Mac", os: "macOS", available: true, viewing: true, url: url)
        XCTAssertTrue(results.merge(peer, epoch: 2).viewing)
        peer.reportedViewing = false
        XCTAssertTrue(results.merge(peer, epoch: 1).viewing)
        peer.reportedViewing = nil
        XCTAssertTrue(results.merge(peer, epoch: 3).viewing)
        peer.reportedViewing = false
        XCTAssertFalse(results.merge(peer, epoch: 4).viewing)
        peer.reportedViewing = true
        XCTAssertFalse(results.merge(peer, epoch: 3).viewing)
        let changed = DesktopPeer(
            id: "one", name: "Mac", os: "macOS", available: true, viewing: true,
            url: URL(string: "https://b.example:7443"))
        XCTAssertTrue(results.merge(changed, epoch: 5).viewing)
    }
}
