#if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
    import AppKit
    import Foundation

    @MainActor
    enum UITestHarness {
        // Retain the scheduled timers so dropping a reference without invalidating it fails smoke.
        private static var pollingTimers: [Timer] = []

        // In memory and in a temporary file, so no test changes the desktop or the user's saved display.
        private static let displaySystem = FakeDisplaySystem()
        private static let displaySettings = FileManager.default.temporaryDirectory
            .appendingPathComponent("TailRemote-displays-\(UUID()).json")
        static let displays = PlatformDisplays(settingsURL: displaySettings, system: displaySystem)

        static func trackPolling(_ timers: [Timer]) {
            pollingTimers.removeAll { !$0.isValid }
            pollingTimers.append(contentsOf: timers)
        }

        static func isEnabled(_ args: [String]) -> Bool {
            #if TAILREMOTE_UI_TEST
                if args.contains("--ui-viewer") { return true }
            #endif
            return args.contains("--ui-quit") || args.contains("--ui-smoke") || args.contains("--ui-fuzz")
        }

        private static func log(_ msg: String) {
            fputs(msg, stdout)
            fputs("\n", stdout)
            fflush(stdout)
        }

        private static func fail(_ msg: String) -> Never {
            fputs("[ui-test] FAIL: ", stderr)
            fputs(msg, stderr)
            fputs("\n", stderr)
            fflush(stderr)
            exit(1)
        }

        private static func check(_ ok: Bool, _ msg: String) {
            if !ok { fail(msg) }
        }

        private static func pump(_ sec: TimeInterval) {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: sec))
        }

        private static func nextRand(_ s: inout UInt64) -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        private static func resize(_ win: HubWindow, height raw: CGFloat) {
            let clamped = min(max(raw, HubTheme.minHeight), HubTheme.maxManualHeight)
            let size = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: HubTheme.windowWidth, height: clamped))
                .size
            var f = win.frame
            f.origin.y += f.size.height - size.height
            f.size = size
            win.setFrame(f, display: true, animate: false)
            win.layoutIfNeeded()
            win.displayIfNeeded()
        }

        private static func checkInvariants(_ win: HubWindow, _ tag: String) {
            check(win.contentView != nil, tag)
            let cs = win.contentRect(forFrameRect: win.frame).size
            check(cs.width >= HubTheme.windowWidth - 1 && cs.width <= HubTheme.windowWidth + 1, tag)
            check(cs.height >= HubTheme.minHeight - 1 && cs.height <= HubTheme.maxManualHeight + 1, tag)
        }

        private static func makePeers() -> [DesktopPeer] {
            [
                DesktopPeer(
                    id: "p1", name: "Studio Mac", os: "macOS", available: true, latencyMs: 12, networkPath: "direct",
                    deviceType: "desktop"),
                DesktopPeer(
                    id: "p2", name: "Workstation", os: "windows", available: true, latencyMs: 95,
                    networkPath: "relay:tok",
                    viewing: true, deviceType: "desktop"),
                DesktopPeer(
                    id: "p3", name: "Living Room", os: "macOS", available: false, deviceType: "desktop",
                    lan: [
                        LANInterface(
                            name: "en0", mac: "AA:BB:CC:DD:EE:FF", ip: "192.168.1.50", broadcast: "192.168.1.255",
                            subnet: "192.168.1.0/24")
                    ],
                    lastSeen: Date().addingTimeInterval(-7200)),
                DesktopPeer(
                    id: "p5", name: "Office iMac", os: "macOS", available: false, deviceType: "desktop",
                    lastSeen: Date().addingTimeInterval(-900)),
                DesktopPeer(
                    id: "p4", name: "Laptop", os: "linux", available: true, latencyMs: 40, networkPath: "direct",
                    deviceType: "laptop"),
            ]
        }

        private static func makeIfaces() -> [DirectNetworkInterface] {
            [
                DirectNetworkInterface(name: "en0", address: "192.168.1.10", label: "Wi-Fi · 192.168.1.10"),
                DirectNetworkInterface(name: "en1", address: "10.0.0.5", label: "Ethernet · 10.0.0.5"),
            ]
        }

        private static func key(
            _ text: String, _ code: UInt16, in window: NSWindow, modifiers: NSEvent.ModifierFlags = .command
        ) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
                )
            else { fail("key event") }
            NSApp.sendEvent(event)
            pump(0.05)
        }

        static func run(delegate: AppDelegate, args: [String]) async {
            check(delegate.mainWindow == nil && NSApp.activationPolicy() == .accessory, "cold launch")
            #if TAILREMOTE_UI_TEST
                if ViewerHarness.enabled {
                    Task {
                        do {
                            if ViewerHarness.choosesDisplay {
                                try await ViewerHarness.runDisplays(delegate)
                            } else {
                                try await ViewerHarness.run(delegate)
                            }
                            log("[ui-viewer] PASS")
                            log("[ui-test] terminating cleanly")
                            exit(0)
                        } catch { fail(String(describing: error)) }
                    }
                    return
                }
            #endif
            if args.contains("--ui-quit") {
                await confirmQuitWithVirtualDisplay(delegate)
                return
            }
            menu(delegate, "menu.open")
            let savedLang = AppLanguage.shared.overrideCode

            if args.contains("--ui-smoke") {
                runSmoke(delegate)
                await checkVirtualDisplayCard(delegate)
                checkConnectMenu(delegate)
                log("[ui-smoke] PASS")
            }
            if args.contains("--ui-fuzz") {
                var seed: UInt64 = 0x5441494C52454D31
                var steps = 240
                if let i = args.firstIndex(of: "--seed"), i + 1 < args.count, let v = UInt64(args[i + 1]) { seed = v }
                if let i = args.firstIndex(of: "--steps"), i + 1 < args.count, let v = Int(args[i + 1]), v > 0 {
                    steps = v
                }
                runFuzz(delegate, seed: seed, steps: steps)
            }

            AppLanguage.shared.overrideCode = savedLang
            log("[ui-test] terminating cleanly")
            NSApp.terminate(nil)
        }

        private static func confirmQuitWithVirtualDisplay(_ delegate: AppDelegate) async {
            do { try await displays.setVirtual(width: 1728, height: 1117, hiDPI: true, temporary: true) } catch {
                fail("quit-virtual-add: \(error)")
            }
            menu(delegate, "menu.quit")
            let button = alertButton("menu.quit")
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification, object: nil, queue: nil
            ) { _ in
                MainActor.assumeIsolated {
                    check(displays.resolve("virtual") == nil, "quit-virtual-removed")
                    log("[ui-quit] confirming")
                }
            }
            // A click arrives from the run loop. Quitting inside this task would block the main queue,
            // and the removal could never finish.
            RunLoop.main.perform { MainActor.assumeIsolated { button.performClick(nil) } }
        }

        private static func awaitFocus(_ window: NSWindow) {
            let deadline = Date(timeIntervalSinceNow: 1)
            while !window.isKeyWindow && Date() < deadline {
                if let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) {
                    NSApp.sendEvent(event)
                }
            }
            check(window.isKeyWindow, "key window: \(String(describing: NSApp.keyWindow))")
        }

        private static func menu(_ delegate: AppDelegate, _ name: String) {
            guard let menu = delegate.statusItem.menu else { fail("status menu") }
            delegate.menuNeedsUpdate(menu)
            guard let item = menu.item(withTitle: AppLanguage.t(name)) else { fail(name) }
            if name == "menu.quit" { check(item.keyEquivalent.isEmpty, "quit shortcut") }
            menu.performActionForItem(at: menu.index(of: item))
            if name == "menu.open", let window = delegate.mainWindow?.window { awaitFocus(window) }
            if name == "menu.quit", let window = NSApp.windows.first(where: { $0.isVisible && $0.level == .floating }) {
                awaitFocus(window)
            }
        }

        private static func alertButton(_ name: String) -> NSButton {
            func find(_ view: NSView) -> NSButton? {
                if let button = view as? NSButton, button.title == AppLanguage.t(name) { return button }
                for child in view.subviews {
                    if let button = find(child) { return button }
                }
                return nil
            }
            guard let view = NSApp.keyWindow?.contentView, let button = find(view) else { fail(name) }
            return button
        }

        private static func checkMenuBar(_ delegate: AppDelegate, _ win: HubWindow) {
            func checkOpen() {
                check(delegate.mainWindow?.window === win && win.isVisible, "single visible window")
                check(win.isKeyWindow, "focus lost")
                check(pollingTimers.count == 2 && pollingTimers.allSatisfy(\.isValid), "expected two timers")
                check(NSApp.activationPolicy() == .accessory && !win.isMiniaturized, "accessory")
            }
            func cancel(_ input: String) {
                let visible = win.isVisible
                menu(delegate, "menu.quit")
                let button = alertButton("alert.cancel")
                guard let alert = button.window else { fail("alert") }
                check(button.keyEquivalent == "\r" && alertButton("menu.quit").keyEquivalent.isEmpty, "defaults")
                menu(delegate, "menu.quit")
                check(NSApp.keyWindow === alert, "duplicate alert")
                if input.isEmpty {
                    button.performClick(nil)
                } else {
                    key(input, input == "\r" ? 36 : 53, in: alert, modifiers: [])
                }
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
                check(!alert.isVisible && win.isVisible == visible && NSApp.activationPolicy() == .accessory, "cancel")
                menu(delegate, "menu.open")
                checkOpen()
            }
            for arguments in [["stop"], ["stop", "--daemon"]] {
                let cli = Process()
                cli.executableURL = Bundle.main.executableURL
                cli.arguments = arguments
                let output = Pipe()
                let errors = Pipe()
                cli.standardOutput = output
                cli.standardError = errors
                do { try cli.run() } catch { fail("launch stop") }
                cli.waitUntilExit()
                check(cli.terminationStatus == 1 && output.fileHandleForReading.readDataToEndOfFile().isEmpty, "stop")
                let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                check(message.contains("menu bar"), "stop guidance")
            }
            checkOpen()
            _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
            key("q", 12, in: win)
            checkOpen()
            cancel("")
            for action in [
                { win.standardWindowButton(.closeButton)?.performClick(nil) },
                { win.standardWindowButton(.miniaturizeButton)?.performClick(nil) },
                { key("w", 13, in: win) },
                { key("m", 46, in: win) },
                { key("W", 13, in: win, modifiers: [.command, .capsLock]) },
                { key("M", 46, in: win, modifiers: [.command, .capsLock]) },
            ] as [() -> Void] {
                action()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
                check(!win.isVisible && !win.isMiniaturized && NSApp.activationPolicy() == .accessory, "hide")
                check(pollingTimers.allSatisfy { !$0.isValid }, "polling after hide")
                cancel("\u{1b}")
            }
            cancel("\r")
        }

        private static func runSmoke(_ delegate: AppDelegate) {
            log("[ui-smoke] start")
            pump(0.03)

            guard let ctrl = delegate.mainWindow,
                let win = ctrl.window,
                let vc = win.contentViewController as? HubViewController
            else {
                fail("smoke-init")
            }
            checkMenuBar(delegate, win)
            let model = ctrl.model
            let peers = makePeers()
            let ifaces = makeIfaces()

            check(win.isVisible, "smoke-visible")
            checkInvariants(win, "smoke-initial")

            guard let menu = delegate.statusItem?.menu else { fail("smoke-menu") }
            delegate.menuNeedsUpdate(menu)
            check(menu.items.count >= 5, "smoke-menu-items")

            for h: CGFloat in [HubTheme.minHeight, 520, HubTheme.maxManualHeight, 300, 820] {
                resize(win, height: h)
                checkInvariants(win, "smoke-resize")
            }

            model.performBatch {
                model.screenRecording = false
                model.accessibility = false
            }
            win.layoutIfNeeded()
            check(!vc.permissionsBanner.view.isHidden && vc.shareCard.isHidden, "smoke-perms")
            check(vc.permissionsBanner.rowsCard.isHidden, "smoke-perms-collapsed")
            check(vc.permissionsBanner.header.accessibilityPerformPress(), "smoke-perms-expand")
            win.layoutIfNeeded()
            check(model.permissionsExpanded && !vc.permissionsBanner.rowsCard.isHidden, "smoke-perms-expanded")
            checkInvariants(win, "smoke-perms-expanded")
            check(vc.permissionsBanner.header.accessibilityPerformPress(), "smoke-perms-collapse")
            win.layoutIfNeeded()
            check(!model.permissionsExpanded && vc.permissionsBanner.rowsCard.isHidden, "smoke-perms-recollapsed")

            model.performBatch {
                model.screenRecording = true
                model.accessibility = true
                model.remoteURL = "https://smoke-mac.ts.net:7443"
                model.networkError = nil
                model.directEnabled = true
                model.directToken = "0123456789abcdef0123456789abcdef"
                model.directInterfaces = ifaces
                model.selectedDirectAddress = ifaces[0].address
                model.peers = peers
            }
            win.layoutIfNeeded()
            check(vc.permissionsBanner.view.isHidden && !vc.shareCard.isHidden, "smoke-share")
            check(!vc.peersCard.isHidden && vc.emptyCard.isHidden, "smoke-peers")

            check(vc.directTabBtn.control.isHidden && vc.directCard.view.isHidden, "smoke-tailscale-only")
            check(vc.tailscaleTabBtn.control.accessibilityPerformPress(), "smoke-tab-ts")
            win.layoutIfNeeded()
            check(model.shareTab == .tailscale && !vc.tailscaleCard.view.isHidden, "smoke-tab-ts-state")

            // The main window keeps the light Latte theme regardless of the system appearance.
            check(win.appearance?.name == .aqua && !HubTheme.isDark(win.effectiveAppearance), "smoke-light")

            for code in ["zh-Hant", "en"] {
                AppLanguage.shared.overrideCode = code
                win.layoutIfNeeded()
                checkInvariants(win, "smoke-lang")
            }

            win.close()
            pump(0.03)
            check(!win.isVisible, "smoke-closed")

            _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
            pump(0.03)
            check(win.isVisible, "smoke-reopen")
            checkInvariants(win, "smoke-reopen-bounds")
        }

        private static func checkVirtualDisplayCard(_ delegate: AppDelegate) async {
            guard let ctrl = delegate.mainWindow, let win = ctrl.window,
                let vc = win.contentViewController as? HubViewController
            else { fail("virtual-init") }
            let model = ctrl.model
            let card = vc.virtualDisplayCard
            let savedCount = model.sessionCount
            defer {
                model.sessionCount = savedCount
                displaySystem.hasPhysical = true
                try? FileManager.default.removeItem(at: displaySettings)
            }

            func add() async {
                do { try await displays.setVirtual(width: 1728, height: 1117, hiDPI: true, temporary: false) } catch {
                    fail("virtual-add: \(error)")
                }
                model.refreshLocal()
                win.layoutIfNeeded()
                check(!card.view.isHidden && card.view.frame.height > 40, "virtual-card")
                check(card.text.last?.contains("1728 × 1117") == true, "virtual-size: \(card.text)")
                checkInvariants(win, "virtual-bounds")
            }
            /// Presses the card's button and returns the dialog that must appear.
            func ask(_ message: String) -> NSWindow {
                check(card.removeButton.accessibilityPerformPress(), "virtual-press")
                return dialog(message)
            }
            func dialog(_ message: String) -> NSWindow {
                guard let alert = NSApp.windows.first(where: { $0.isVisible && $0.level == .floating }) else {
                    fail("virtual-dialog \(message)")
                }
                awaitFocus(alert)
                check(shows(AppLanguage.t(message), in: alert.contentView), message)
                check(alertButton("alert.cancel").keyEquivalent == "\r", "virtual-default")
                check(alertButton("virtual.remove").keyEquivalent.isEmpty, "virtual-remove-shortcut")
                return alert
            }
            func settle() {
                pump(0.05)
                win.layoutIfNeeded()
            }
            func checkKept(_ name: String) {
                settle()
                check(displays.resolve("virtual") != nil && !card.view.isHidden, "virtual-kept \(name)")
            }
            func checkRemoved(_ name: String) {
                settle()
                check(displays.resolve("virtual") == nil && card.view.isHidden, "virtual-removed \(name)")
                check(!NSApp.windows.contains { $0.isVisible && $0.level == .floating }, "virtual-quiet \(name)")
            }

            model.refreshLocal()
            check(card.view.isHidden, "virtual-none")

            for ready in [false, true] {
                await add()
                model.performBatch {
                    model.screenRecording = ready
                    model.accessibility = ready
                }
                win.layoutIfNeeded()
                check(!card.view.isHidden && vc.shareCard.isHidden == !ready, "virtual-permissions")
                check(card.removeButton.accessibilityPerformPress(), "virtual-press")
                checkRemoved("at once")
            }

            for (sessions, hasPhysical, message) in [
                (1, true, "virtual.removeDisconnects"), (1, false, "virtual.removeNoDisplay"),
            ] {
                model.sessionCount = { sessions }
                displaySystem.hasPhysical = hasPhysical
                await add()
                for input in ["", "\r", "\u{1b}"] {
                    let alert = ask(message)
                    if input.isEmpty {
                        alertButton("alert.cancel").performClick(nil)
                    } else {
                        key(input, input == "\r" ? 36 : 53, in: alert, modifiers: [])
                    }
                    checkKept(input.debugDescription)
                    check(!alert.isVisible, "virtual-cancel")
                }
                _ = ask(message)
                alertButton("virtual.remove").performClick(nil)
                checkRemoved(message)
            }

            displaySystem.hasPhysical = true
            await add()
            _ = ask("virtual.removeDisconnects")
            displaySystem.hasPhysical = false
            alertButton("virtual.remove").performClick(nil)
            checkKept("unplugged")
            _ = dialog("virtual.removeNoDisplay")
            alertButton("virtual.remove").performClick(nil)
            checkRemoved("unplugged")
        }

        /// Presses the arrow. The menu blocks until it closes, so a timer inside its event loop looks at it.
        private static func checkMenuOpens(_ connectMenu: ConnectMenu, expected: Bool) {
            let button = connectMenu.button
            guard let window = button.window, let screen = NSScreen.screens.first else { fail("connect-menu-window") }
            var opened = false
            var top: CGFloat?
            let timer = Timer(timeInterval: 0.3, repeats: false) { _ in
                let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
                let menu = windows?.first {
                    $0[kCGWindowOwnerPID as String] as? pid_t == getpid()
                        && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
                }
                if let bounds = menu?[kCGWindowBounds as String] as? [String: CGFloat], let y = bounds["Y"],
                    let height = bounds["Height"]
                {
                    // The window is larger than the menu by the same shadow margin above and below.
                    top = y + (height - connectMenu.menu.size.height) / 2
                }
                connectMenu.menu.cancelTracking()
            }
            let observer = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: connectMenu.menu, queue: nil
            ) { _ in
                opened = true
                RunLoop.main.add(timer, forMode: .common)
            }
            button.performPrimaryAction()
            NotificationCenter.default.removeObserver(observer)
            timer.invalidate()
            check(opened == expected, "connect-menu-opens \(expected)")
            guard expected else { return }
            // Window lists measure from the top of the first screen.
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            let bottom = screen.frame.maxY - frame.minY
            check(
                top.map { $0 >= bottom } == true, "connect-menu-below button=\(bottom) menu=\(String(describing: top))")
        }

        private static func checkConnectMenu(_ delegate: AppDelegate) {
            guard let ctrl = delegate.mainWindow, let win = ctrl.window,
                let vc = win.contentViewController as? HubViewController
            else { fail("connect-menu-init") }
            let model = ctrl.model
            let savedLanguage = AppLanguage.shared.overrideCode
            defer {
                model.connectingPeerIDs = []
                AppLanguage.shared.overrideCode = savedLanguage
            }
            model.peers = makePeers()
            for (code, titles) in [
                ("zh-Hant", ["用原本的螢幕連線", "用虛擬螢幕連線"]),
                ("en", ["Connect with the original display", "Connect with a virtual display"]),
            ] {
                AppLanguage.shared.overrideCode = code
                model.notifyChange()  // The window itself follows a language change one turn later.
                win.layoutIfNeeded()
                for peer in model.peers {
                    guard let row = vc.peerRowsByID[peer.id] else { fail("connect-menu-row \(peer.name)") }
                    let button = row.connectMenu.button
                    let isOnlineMac = peer.name == "Studio Mac"
                    check(button.isHidden == !isOnlineMac, "connect-menu-arrow \(peer.name)")
                    check(row.connectStack.isHidden == !peer.available, "connect-menu-gap \(peer.name)")
                    guard isOnlineMac else { continue }
                    check(row.connectMenu.menu.items.map(\.title) == titles, "connect-menu-items \(code)")
                    let frame = button.convert(button.bounds, to: row.view)
                    let connect = row.connectButton.convert(row.connectButton.bounds, to: row.view)
                    check(row.view.bounds.contains(frame) && connect.maxX <= frame.minX, "connect-menu-frame")
                    for isConnecting in [true, false] {
                        model.connectingPeerIDs = isConnecting ? [peer.id] : []
                        check(button.isEnabled == !isConnecting, "connect-menu-busy \(isConnecting)")
                        checkMenuOpens(row.connectMenu, expected: !isConnecting)
                    }
                }
            }
            // The button reads devices.show while this Mac is watching, and keeps the arrow.
            guard let index = model.peers.firstIndex(where: { $0.name == "Studio Mac" }) else {
                fail("connect-menu-mac")
            }
            model.peers[index].reportedViewing = true
            check(vc.peerRowsByID[model.peers[index].id]?.connectMenu.button.isHidden == false, "connect-menu-viewing")
            checkInvariants(win, "connect-menu-bounds")
        }

        private static func shows(_ text: String, in view: NSView?) -> Bool {
            guard let view else { return false }
            return (view as? NSTextField)?.stringValue == text || view.subviews.contains { shows(text, in: $0) }
        }

        private static func runFuzz(_ delegate: AppDelegate, seed: UInt64, steps: Int) {
            log("[ui-fuzz] seed=\(seed) steps=\(steps)")
            pump(0.02)

            guard let ctrl = delegate.mainWindow,
                let win = ctrl.window,
                let vc = win.contentViewController as? HubViewController
            else {
                fail("fuzz-init")
            }
            let model = ctrl.model
            let peers = makePeers()
            let ifaces = makeIfaces()
            let langs = ["en", "zh-Hant"]
            var state = seed
            var isOpen = win.isVisible
            var popoverOpen = false

            for step in 0..<steps {
                let op = Int(nextRand(&state) % 11)
                switch op {
                case 0:
                    if isOpen {
                        if popoverOpen { vc.directCard.togglePortPopover(); popoverOpen = false }
                        win.close()
                        isOpen = false
                    } else {
                        delegate.showMainWindow(refreshPeers: false)
                        isOpen = true
                    }
                case 1:
                    if !isOpen { delegate.showMainWindow(refreshPeers: false); isOpen = true }
                    resize(win, height: CGFloat(280 + Int(nextRand(&state) % 500)))
                case 2:
                    let ready = (nextRand(&state) % 3) != 0
                    model.performBatch {
                        model.screenRecording = ready
                        model.accessibility = ready
                    }
                case 3:
                    if isOpen && model.screenRecording && model.accessibility {
                        let btn = (nextRand(&state) & 1) == 0 ? vc.tailscaleTabBtn.control : vc.directTabBtn.control
                        _ = btn.accessibilityPerformPress()
                    }
                case 4:
                    let on = (nextRand(&state) & 1) == 1
                    let noIf = (nextRand(&state) % 3) == 0
                    let hasErr = (nextRand(&state) % 4) == 0
                    model.performBatch {
                        model.directEnabled = on
                        model.directToken = on ? "fedcba9876543210fedcba9876543210" : ""
                        model.directInterfaces = noIf ? [] : ifaces
                        model.directError = hasErr ? "Port in use" : nil
                        if !on { popoverOpen = false }
                    }
                case 5:
                    if isOpen && model.screenRecording && model.accessibility && model.shareTab == .direct
                        && model.directEnabled
                    {
                        vc.directCard.togglePortPopover()
                        popoverOpen.toggle()
                    }
                case 6:
                    let count = Int(nextRand(&state) % UInt64(peers.count + 1))
                    let hasErr = count == 0 && (nextRand(&state) & 1) == 0
                    let disc = count == 0 && (nextRand(&state) & 1) == 0
                    model.performBatch {
                        model.peers = Array(peers.prefix(count))
                        model.discoveryError = hasErr ? "Disconnected" : nil
                        model.discovering = disc
                    }
                case 7:
                    let online = (nextRand(&state) & 1) == 1
                    let conns = online ? Int(nextRand(&state) % 3) : 0
                    model.performBatch {
                        model.remoteURL = online ? "https://fuzz.ts.net:7443" : nil
                        model.networkError = online ? nil : "HTTPS required"
                        model.connections = conns
                    }
                case 8:
                    AppLanguage.shared.overrideCode = langs[Int(nextRand(&state) % UInt64(langs.count))]
                case 9:
                    model.permissionsExpanded.toggle()
                default:
                    if let menu = delegate.statusItem?.menu { delegate.menuNeedsUpdate(menu) }
                }

                if isOpen {
                    win.layoutIfNeeded()
                    checkInvariants(win, "fuzz-step")
                }
                if step & 15 == 0 { pump(0.002) }
            }

            if popoverOpen { vc.directCard.togglePortPopover() }
            if !isOpen { delegate.showMainWindow(refreshPeers: false) }
            win.layoutIfNeeded()
            checkInvariants(win, "fuzz-final")
            log("[ui-fuzz] PASS seed=\(seed) steps=\(steps)")
        }
    }
#endif
