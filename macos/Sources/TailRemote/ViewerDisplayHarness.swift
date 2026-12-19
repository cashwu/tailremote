#if TAILREMOTE_UI_TEST
    import AppKit
    import WebKit

    /// Connects through the arrow menu while tests/macos/viewer_display_host.py changes the remote displays.
    extension ViewerHarness {
        static let choosesDisplay = CommandLine.arguments.last == "--displays"

        private static func configure(_ changes: [String: Bool]) async throws {
            var request = URLRequest(url: origin.appendingPathComponent("configure"))
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: changes)
            _ = try await URLSession.shared.data(for: request)
        }

        @MainActor private static func dialog(_ text: String) -> NSWindow? {
            func shows(_ view: NSView) -> Bool {
                (view as? NSTextField)?.stringValue == text || view.subviews.contains(where: shows)
            }
            return NSApp.windows.first { $0.isVisible && $0.level == .floating && $0.contentView.map(shows) == true }
        }

        @MainActor static func runDisplays(_ app: AppDelegate) async throws {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let sender = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 180), configuration: config)
            let helper = NSWindow(
                contentRect: NSRect(x: 10, y: 10, width: 300, height: 180), styleMask: .titled, backing: .buffered,
                defer: false)
            helper.isReleasedWhenClosed = false
            helper.contentView = sender
            helper.orderFront(nil)
            defer { helper.close() }
            sender.load(URLRequest(url: origin.appendingPathComponent("sender")))

            app.showMainWindow(refreshPeers: false)
            guard let model = app.mainWindow?.model,
                let hub = app.mainWindow?.window?.contentViewController as? HubViewController
            else { throw Failure(stage: "hub") }
            // The host answers slowly, so the second refresh also takes the path that measures a warm request.
            for pass in ["first", "warm"] {
                await model.refreshPeers()
                guard hub.peerRowsByID[node.ID]?.connectMenu.button.isHidden == false else {
                    throw Failure(stage: "arrow after \(pass) refresh")
                }
            }

            func choose(_ key: String) throws {
                guard let menu = hub.peerRowsByID[node.ID]?.connectMenu.menu else { throw Failure(stage: "row") }
                let index = menu.indexOfItem(withTitle: AppLanguage.t(key))
                guard index >= 0 else { throw Failure(stage: key) }
                menu.performActionForItem(at: index)
            }
            func refused(_ key: String, _ choice: String) async throws -> NSWindow {
                try choose(choice)
                let text = AppLanguage.t(key, ["name": "Viewer"])
                try await until(key) { dialog(text) != nil && model.connectingPeerIDs.isEmpty }
                guard app.testViewers.isEmpty, let window = dialog(text) else {
                    throw Failure(stage: "window after " + key)
                }
                return window
            }

            // C4 and C3. The first dialog stays open and must not hide the specific ones.
            nodes = []
            let failed = try await refused("alert.openFailed", "devices.connectVirtual")
            nodes = [node]
            try await configure(["supported": false])
            let outdated = try await refused("alert.needsUpdate", "devices.connectVirtual")
            try await configure(["physical": false])
            let missing = try await refused("alert.noPhysicalDisplay", "devices.connectOriginal")
            guard failed.isVisible, outdated.isVisible, missing.isVisible else { throw Failure(stage: "dialogs") }
            for window in [failed, outdated, missing] { window.close() }

            // C7
            try await configure(["supported": true, "physical": true, "invalid": true])
            try await refused("alert.openFailed", "devices.connectVirtual").close()
            try await configure(["invalid": false, "virtual": false])

            // C5
            func page(_ window: NSWindow) throws -> WKWebView {
                guard let page = window.contentView as? WKWebView else { throw Failure(stage: "web view") }
                return page
            }
            func streams(_ page: WKWebView, _ path: String, _ width: Int) async throws {
                try await until("\(path) streaming") {
                    let video = "document.querySelector('video')?.videoWidth ?? 0"
                    return try await page.evaluateJavaScript(video) as? Int == width && page.url?.path == path
                }
            }
            try choose("devices.connectOriginal")
            try await until("original window") { app.testViewers.count == 1 && app.testViewers[0].isKeyWindow }
            let original = app.testViewers[0]
            try await streams(page(original), "/display/one", 320)

            try choose("devices.connectVirtual")
            try await until("virtual window") { app.testViewers.count == 2 && app.testViewers[0].isKeyWindow }
            let virtual = app.testViewers[0]
            try await streams(page(virtual), "/display/virtual", 300)

            for (key, window) in [("devices.connectOriginal", original), ("devices.connectVirtual", virtual)] {
                let page = try page(window)
                _ = try await page.evaluateJavaScript("window.keptPage = true")
                try choose(key)
                try await until(key + " reused") { window.isKeyWindow && model.connectingPeerIDs.isEmpty }
                // A reload starts together with the focus, so it is either still loading or lost the mark.
                guard app.testViewers.count == 2, !page.isLoading,
                    try await page.evaluateJavaScript("window.keptPage === true") as? Bool == true
                else {
                    throw Failure(stage: "reloaded " + key)
                }
            }

            // The host removed its display, and the page gave up after the host refused to reconnect.
            try await configure(["virtual": false])
            _ = try await sender.evaluateJavaScript("peers.virtual.close()")
            try await until("virtual window lost") { try await state("refused") >= 1 }
            focus(original)
            try await until("original focused") { original.isKeyWindow }
            try choose("devices.connectVirtual")
            try await until("virtual window reloaded") {
                try await state("offers") == 3 && virtual.isKeyWindow && app.testViewers.count == 2
            }
            try await streams(page(virtual), "/display/virtual", 300)

            // C1. The virtual display was viewed last.
            func connect() throws {
                guard hub.peerRowsByID[node.ID]?.connectButton.accessibilityPerformPress() == true else {
                    throw Failure(stage: "connect button")
                }
            }
            for window in [original, virtual] { window.close() }
            try await until("viewers closed") { app.testViewers.isEmpty }
            try choose("devices.connectOriginal")
            try await until("original reopened") { app.testViewers.count == 1 && app.testViewers[0].isKeyWindow }
            let reopened = app.testViewers[0]
            try await streams(page(reopened), "/display/one", 320)
            app.mainWindow?.window?.makeKeyAndOrderFront(nil)
            try await until("hub focused") { app.mainWindow?.window?.isKeyWindow == true }
            try connect()
            try await until("connect returns to the window") { reopened.isKeyWindow && app.testViewers == [reopened] }
            reopened.close()
            try await until("original closed") { app.testViewers.isEmpty && model.connectingPeerIDs.isEmpty }
            try connect()
            try await until("connect opens a window") { app.testViewers.count == 1 }
            try await streams(page(app.testViewers[0]), "/display/one", 320)
        }
    }
#endif
