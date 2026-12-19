#if TAILREMOTE_UI_TEST
    import AppKit
    import WebKit

    enum ViewerHarness {
        static let enabled = CommandLine.arguments.contains("--ui-viewer")
        static let node = TSAccess.Node(dictionary: [
            "ID": "wv-test-device-loopback", "DNSName": "test.invalid", "Online": true, "OS": "macOS",
        ])!
        static let other = TSAccess.Node(dictionary: [
            "ID": "wv-test-device-second", "DNSName": "test.invalid", "Online": true, "OS": "macOS",
        ])!
        @MainActor static var nodes = [node, other]
        @MainActor static var browserRequests: [URL] = []
        @MainActor static var acceptBrowser = false
        static func matches(_ candidate: TSAccess.Node) -> Bool {
            enabled && [node.ID, other.ID].contains(candidate.ID) && candidate.DNSName == node.DNSName
        }
        static let origin: URL = {
            let args = CommandLine.arguments
            guard args.count == (choosesDisplay ? 4 : 3), args[1] == "--ui-viewer", let port = UInt16(args[2]),
                port > 1024
            else { exit(2) }
            return URL(string: "http://127.0.0.1:\(port)")!
        }()
        @MainActor static var destination: URL?
        @MainActor static func isolateClipboard(_ config: WKWebViewConfiguration) {
            let script = "Object.defineProperty(navigator, 'clipboard', {value:undefined});"
            config.userContentController.addUserScript(
                WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        // Only a native paste request may deliver the fixture. A keydown alone must not pass.
        final class TestWebView: WKWebView {
            @objc func paste(_ sender: Any?) {
                evaluateJavaScript(
                    """
                    (() => {
                      const data = new DataTransfer();
                      data.setData('text/plain','viewer-test');
                      const event = new Event('paste',{bubbles:true,cancelable:true});
                      Object.defineProperty(event,'clipboardData',{value:data});
                      document.activeElement.dispatchEvent(event);
                    })()
                    """, completionHandler: nil)
            }
        }

        struct Failure: Error, CustomStringConvertible { let stage: String; var description: String { stage } }

        @MainActor static func until(
            _ stage: @autoclosure () -> String, _ check: () async throws -> Bool
        ) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while try await !check() {
                guard ContinuousClock.now < deadline else {
                    print(
                        "active", NSApp.isActive, "key", NSApp.keyWindow != nil,
                        "sheet", NSApp.keyWindow?.isSheet == true)
                    fflush(stdout)
                    throw Failure(stage: stage())
                }
                try await Task.sleep(for: .milliseconds(30))
            }
            print("viewer", stage())
            fflush(stdout)
        }

        static func signal(_ path: String) async throws {
            var request = URLRequest(url: origin.appendingPathComponent(path))
            request.httpMethod = "POST"
            _ = try await URLSession.shared.data(for: request)
        }

        static func state(_ key: String) async throws -> Int {
            let (data, _) = try await URLSession.shared.data(from: origin.appendingPathComponent("state"))
            return (try JSONObject.decode(data)[key] as? NSNumber)?.intValue ?? -1
        }

        @MainActor static func key(_ window: NSWindow, _ character: String) throws {
            // Use the active layout for Command shortcuts without switching the user's input source.
            let code: UInt16
            if character == "v" {
                code = 9  // The web paste handler uses physical KeyV.
            } else {
                guard
                    let mapped = (UInt16(0)...UInt16(127)).first(where: { candidate in
                        let probe = NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: .command,
                            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                            charactersIgnoringModifiers: "", isARepeat: false, keyCode: candidate)
                        return probe?.characters(byApplyingModifiers: .command)?.lowercased() == character
                    })
                else { throw Failure(stage: "Command layout for " + character) }
                code = mapped
            }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let receiver = type == .keyUp ? NSApp.keyWindow ?? window : window
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: type == .keyDown ? [.command, .capsLock] : [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: receiver.windowNumber, context: nil,
                    // Russian–PC with Caps Lock can produce Ц even though Command alone maps to W.
                    characters: character == "w" ? "Ц" : character,
                    charactersIgnoringModifiers: character == "w" ? "ц" : character,
                    isARepeat: false, keyCode: code)!
                NSApp.sendEvent(event)
            }
        }

        // Bringing a window forward alone cannot make it key while the app is inactive.
        @MainActor static func focus(_ window: NSWindow) {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }

        @MainActor static func run(_ app: AppDelegate) async throws {
            print("--ui-viewer isolated loopback", node.ID)
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let sender = WKWebView(frame: .zero, configuration: config)
            let helper = NSWindow(
                contentRect: NSRect(x: 10, y: 10, width: 300, height: 180), styleMask: .titled, backing: .buffered,
                defer: false)
            helper.isReleasedWhenClosed = false
            helper.contentView = sender
            helper.orderFront(nil)
            defer { helper.close() }
            sender.load(URLRequest(url: origin.appendingPathComponent("sender")))
            app.testMenuConnect()
            app.showMainWindow(refreshPeers: false)
            guard let model = app.mainWindow?.model else { throw Failure(stage: "hub") }
            await model.refreshPeers()
            guard let peer = model.peers.first, !peer.viewing else { throw Failure(stage: "initial viewing") }
            model.connect(to: peer)
            try await until("single focused window") { app.testViewers.count == 1 && app.testViewers[0].isKeyWindow }
            let first = app.testViewers[0]
            guard let one = first.contentView as? WKWebView else { throw Failure(stage: "web view") }
            // A fast 503 can make the sheet key before we observe the parent window.
            try await signal("focused")
            try await until("load failure") { first.attachedSheet?.isKeyWindow == true }
            guard let progress = one.subviews.first(where: { $0.identifier?.rawValue == "viewer.connecting" })
            else { throw Failure(stage: "missing connection progress") }
            try await until("progress stopped after failure") { progress.isHidden }
            if let sheet = first.attachedSheet { first.endSheet(sheet) }
            // Programmatic dismissal lacks the foreground activation of a user click.
            // Leave key-window selection to AppKit and keep the original deadline.
            var activated = false
            try await until("failure dismissed") {
                guard first.attachedSheet == nil else { return false }
                if !activated {
                    activated = true
                    NSApp.activate(ignoringOtherApps: true)
                }
                return first.isKeyWindow
            }
            guard let button = first.titlebarAccessoryViewControllers.first?.view as? NSPopUpButton,
                let menu = button.menu
            else { throw Failure(stage: "retry menu") }
            menu.performActionForItem(at: 1)
            guard !progress.isHidden else { throw Failure(stage: "missing retry progress") }
            try await until("page loaded") { progress.isHidden }
            try await until("one offer") { try await state("offers") == 1 }
            _ = try await one.evaluateJavaScript("document.querySelector('#displayButton').click()")
            let link = "document.querySelector('a[href=\"/display/two\"]')"
            try await until("display link") { try await one.evaluateJavaScript("!!" + link) as? Bool == true }
            _ = try await one.evaluateJavaScript(link + ".click()")
            try await until("second window") { app.testViewers.count == 2 }
            let second = app.testViewers[0]
            guard let two = second.contentView as? WKWebView else { throw Failure(stage: "second web view") }
            let video = "document.querySelector('video')"
            for (view, width) in [(one, 320), (two, 300)] {
                try await until("first frame \(width)") {
                    try await view.evaluateJavaScript(video + "?.videoWidth ?? 0") as? Int == width
                }
            }
            guard model.peers.first?.viewing == false else { throw Failure(stage: "optimistic viewing") }
            focus(first)
            try await until("display source focused") { first.isKeyWindow && app.testViewers.first === first }
            _ = try await one.evaluateJavaScript(link + ".click()")
            try await until("display reuse") { second.isKeyWindow && app.testViewers.count == 2 }
            _ = try await two.evaluateJavaScript("window.open('/display/blocked'); void 0")
            for route in [
                "http://127.0.0.1:65534/display/other", "file:///invalid", "/display/a%2Fb", "/display/x?bad",
            ] {
                _ = try await two.evaluateJavaScript("location.assign('\(route)')")
            }
            try await signal("watch")
            await model.refreshPeers()
            guard model.peers.first?.viewing == true else { throw Failure(stage: "watching") }
            try await signal("delay")
            model.refreshViewingPeers()
            try await until("old probe pending") { try await state("blocked") == 1 }
            try await signal("stop")
            await model.refreshPeers()
            try await signal("resume")
            guard two.url?.path == "/display/two", second.attachedSheet == nil, app.testViewers.count == 2 else {
                throw Failure(stage: "foreign navigation")
            }
            try key(second, "m")
            try await until("minimized") { second.isMiniaturized }
            // Activate for the synthetic menu action. The product must restore and select the viewer.
            NSApp.activate(ignoringOtherApps: true)
            app.testMenuConnect()
            try await until("refocused") { second.isKeyWindow && !second.isMiniaturized }
            _ = try await two.evaluateJavaScript("document.querySelector('#stage').focus()")
            try key(second, "q")
            try key(second, "v")
            try await until("paste synchronized") { try await state("pasted") == 1 }
            guard let settings = ProcessInfo.processInfo.environment["TAILREMOTE_SETTINGS_PATH"] else {
                throw Failure(stage: "isolated home")
            }
            let file = URL(fileURLWithPath: settings).deletingLastPathComponent().appendingPathComponent("viewer.txt")
            func download(_ token: String, to target: URL?) async throws {
                destination = target
                _ = try await sender.evaluateJavaScript(
                    "peers.two.input.send(JSON.stringify({type:'clipboard-file',token:'\(token)',name:'viewer.txt',size:9}))"
                )
                let action = "document.querySelector('#transferToastAction')"
                try await until("download action") {
                    try await two.evaluateJavaScript(
                        "!!document.querySelector('#transferToast.visible #transferToastAction:not([hidden])')")
                        as? Bool == true
                }
                _ = try await two.evaluateJavaScript(action + ".click()")
            }
            try await download("redirect", to: file)
            try await until("redirect rejected") { rejectedRedirects == 1 }
            guard decisions == 0 else { throw Failure(stage: "redirect reached save panel") }
            try await download("synthetic", to: nil)
            try await until("download cancelled") { decisions == 1 }
            guard !FileManager.default.fileExists(atPath: file.path) else { throw Failure(stage: "cancelled file") }
            try await download("synthetic", to: file)
            try await until("file contents") { (try? Data(contentsOf: file)) == Data("test-data".utf8) }
            try await download("synthetic", to: file)
            try await until("name conflict") { decisions == 3 && second.attachedSheet != nil }
            if let sheet = second.attachedSheet { second.endSheet(sheet) }
            try await until("conflict dismissed") { second.attachedSheet == nil }
            guard try Data(contentsOf: file) == Data("test-data".utf8) else { throw Failure(stage: "overwritten") }
            focus(first)
            first.makeFirstResponder(one)
            print(
                "focus check", NSApp.isActive, first.isKeyWindow, first.isMiniaturized, first.attachedSheet != nil,
                app.testViewers.first === first)
            fflush(stdout)
            try await until("close target focused") { first.isKeyWindow && app.testViewers.first === first }
            let frames = video + ".getVideoPlaybackQuality().totalVideoFrames"
            // Queue an action, then close before the asynchronous source check can complete.
            menu.performActionForItem(at: 1)
            try key(first, "w")
            try await until("first window closed") { app.testViewers == [second] }
            try await until("one retired") { try await state("retired") == 1 }
            // Playback counters can stall when WebKit is occluded. Sample only after
            // bringing the surviving viewer forward, without reloading its session.
            focus(second)
            var before: Int?
            var visible = false
            try await until(visible ? "two still streaming" : "surviving viewer visible") {
                visible = second.isKeyWindow && second.occlusionState.contains(.visible)
                guard visible, let count = try await two.evaluateJavaScript(frames) as? Int else { return false }
                if let before { return count > before }
                before = count
                return false
            }
            guard let before, before > 0, app.testViewers == [second], model.peers.first?.viewing == false else {
                throw Failure(stage: "retirement or stale viewing")
            }
            print("viewer focus", second.title, "frames", before, "file", file.lastPathComponent)
            try await signal("checkpoint")
            try await signal("watch")
            await model.refreshPeers()
            guard let watching = model.peers.first, watching.viewing,
                let button = second.titlebarAccessoryViewControllers.first?.view as? NSPopUpButton,
                let actions = button.menu
            else { throw Failure(stage: "watching and menu") }
            nodes = [
                TSAccess.Node(dictionary: [
                    "ID": node.ID, "DNSName": "changed.invalid", "OS": "macOS", "Online": true,
                ])!
            ]
            actions.performActionForItem(at: 2)
            try await until("changed source refused") { second.attachedSheet != nil && browserRequests.isEmpty }
            if let sheet = second.attachedSheet { second.endSheet(sheet) }
            try await until("source alert dismissed") { second.attachedSheet == nil }
            nodes = [node, other]
            actions.performActionForItem(at: 2)
            try await until("browser declined") { second.attachedSheet != nil && app.testViewers == [second] }
            if let sheet = second.attachedSheet { second.endSheet(sheet) }
            try await until("browser alert dismissed") { second.attachedSheet == nil }
            let verified = origin.appendingPathComponent("display/two")
            guard browserRequests == [verified] else { throw Failure(stage: "browser URL") }
            let partial = file.deletingLastPathComponent().appendingPathComponent("partial")
            try await download("slow", to: partial)
            let folder = file.deletingLastPathComponent()
            func staging() throws -> [String] {
                try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".tailremote-") }
            }
            try await until("transfer started") { try !staging().isEmpty }
            acceptBrowser = true
            actions.performActionForItem(at: 2)
            try await until("browser accepted") { app.testViewers.isEmpty && browserRequests == [verified, verified] }
            try await signal("finish")
            try await until("cancelled transfer cleaned") { try staging().isEmpty }
            guard !FileManager.default.fileExists(atPath: partial.path), model.peers.first?.viewing == true else {
                throw Failure(stage: "closure changed viewing or left partial file")
            }
            nodes = []
            do {
                try await app.testManager.open(peerID: node.ID, fallbackTitle: "Viewer")
                throw Failure(stage: "offline window")
            } catch is CocoaError {}
            nodes = [node, other]
            model.connect(to: watching)
            try await until("external viewer reopened") { app.testViewers.count == 1 }
            let reopened = app.testViewers[0]
            guard let page = reopened.contentView as? WKWebView else { throw Failure(stage: "reopen") }
            try await until("restored preference") { page.url?.path == "/display/two" }
            try await until("reopened video") {
                try await page.evaluateJavaScript(video + "?.videoWidth ?? 0") as? Int == 300
            }
            let panel = "document.querySelector('#displayButton').click()"
            _ = try await page.evaluateJavaScript(panel)
            let openOne = "document.querySelector('a[href=\"/display/one\"]')"
            try await until("one link") { try await page.evaluateJavaScript("!!" + openOne) as? Bool == true }
            _ = try await page.evaluateJavaScript(openOne + ".click()")
            try await until("another display") { app.testViewers.count == 2 }
            let takingOver = app.testViewers[0]
            guard let switching = takingOver.contentView as? WKWebView else { throw Failure(stage: "switch") }
            try await until("switch source") {
                try await switching.evaluateJavaScript(video + "?.videoWidth ?? 0") as? Int == 320
            }
            _ = try await switching.evaluateJavaScript(panel)
            try await until("switch link") { try await switching.evaluateJavaScript("!!" + link) as? Bool == true }
            _ = try await switching.evaluateJavaScript(
                link + ".closest('.displayRow').querySelector('.displayRowMain').click()")
            try await until("direct switch") { switching.url?.path == "/display/two" }
            try await until("old display yielded") { try await state("yielded") == 1 }
            focus(reopened)
            try await until("old display focused") { reopened.isKeyWindow }
            _ = try await page.evaluateJavaScript(link + ".click()")
            try await until("latest route wins") { takingOver.isKeyWindow && app.testViewers.count == 2 }
            takingOver.close()
            try await app.testManager.open(peerID: other.ID, fallbackTitle: "Viewer")
            guard app.testViewers.count == 2, app.testViewers.first !== reopened else {
                throw Failure(stage: "same name")
            }
            app.testViewers.first?.close()
            app.mainWindow?.window?.performClose(nil)
            let statusMenu = NSMenu()
            app.menuNeedsUpdate(statusMenu)
            app.menuWillOpen(statusMenu)
            try await until("hidden hub menu discovery") { statusMenu.items.contains { $0.title == "Menu refreshed" } }
            app.menuDidClose(statusMenu)
            guard model.peers.first?.name == watching.name else { throw Failure(stage: "menu wrote to hub") }
        }
        @MainActor static var rejectedRedirects = 0
        @MainActor static var decisions = 0
    }
#endif
