import AppKit
import QuartzCore

@MainActor
final class HubWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w", "m":
                performClose(nil)
                return true
            case "q":
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func miniaturize(_ sender: Any?) {
        performClose(sender)
    }

    func repositionTrafficLights() {
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let xOffsets: [CGFloat] = [18, 38, 58]
        // Position traffic lights at y=24pt from the top edge.
        let targetCenterFromWindowTop: CGFloat = 24
        if let titlebarView = standardWindowButton(.closeButton)?.superview,
            let container = titlebarView.superview,
            container.frame.height < HubTheme.titlebarHeight
        {
            let delta = HubTheme.titlebarHeight - container.frame.height
            var cf = container.frame
            cf.size.height = HubTheme.titlebarHeight
            if !((container.superview?.isFlipped) ?? false) {
                cf.origin.y -= delta
            }
            container.frame = cf
            titlebarView.frame = container.bounds
        }
        for (type, x) in zip(buttons, xOffsets) {
            guard let btn = standardWindowButton(type), let superview = btn.superview else { continue }
            var f = btn.frame
            let targetTop = targetCenterFromWindowTop - f.height * 0.5
            f.origin.x = x
            f.origin.y =
                superview.isFlipped
                ? targetTop
                : max(2, superview.bounds.height - targetTop - f.height)
            btn.setFrameOrigin(f.origin)
        }
    }

    override func layoutIfNeeded() {
        super.layoutIfNeeded()
        repositionTrafficLights()
    }
}

@MainActor
final class MainWindowController: NSObject {
    let model: HubViewModel
    private(set) var window: HubWindow?
    private var pollTimer: Timer?
    private var peerTimer: Timer?
    private var userResized = false
    private var lastTargetHeight: CGFloat = HubTheme.initialHeight
    private var suppressNextBecomeKeyRefresh = false

    init(model: HubViewModel) {
        self.model = model
    }

    deinit {
        pollTimer?.invalidate()
        peerTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    func show(refreshPeers shouldRefresh: Bool = true) {
        if window == nil {
            let controller = HubViewController(model: model) { [weak self] desiredHeight in
                self?.fitWindowHeight(to: desiredHeight)
            }
            let win = HubWindow(contentViewController: controller)
            win.title = "TailRemote"
            win.appearance = NSAppearance(named: .aqua)
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.titlebarSeparatorStyle = .none
            win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            win.collectionBehavior.insert(.fullScreenNone)
            win.isMovableByWindowBackground = true
            win.isReleasedWhenClosed = false
            win.setContentSize(NSSize(width: HubTheme.windowWidth, height: HubTheme.initialHeight))
            win.contentMinSize = NSSize(width: HubTheme.windowWidth, height: HubTheme.minHeight)
            win.contentMaxSize = NSSize(width: HubTheme.windowWidth, height: HubTheme.maxManualHeight)
            win.center()
            let nc = NotificationCenter.default
            nc.addObserver(
                self, selector: #selector(windowDidResize(_:)), name: NSWindow.didResizeNotification, object: win)
            nc.addObserver(
                self, selector: #selector(windowDidEndLiveResize(_:)), name: NSWindow.didEndLiveResizeNotification,
                object: win)
            nc.addObserver(
                self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: win)
            nc.addObserver(
                self, selector: #selector(windowWillStartLiveResize(_:)),
                name: NSWindow.willStartLiveResizeNotification, object: win)
            nc.addObserver(
                self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification, object: win)
            win.repositionTrafficLights()
            window = win
            fitWindowHeight(to: controller.naturalContentHeight())
        }
        #if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
            let uiTestMode = UITestHarness.isEnabled(CommandLine.arguments)
        #else
            let uiTestMode = false
        #endif
        if !uiTestMode { model.refreshLocal() }
        suppressNextBecomeKeyRefresh = !shouldRefresh
        window?.makeKeyAndOrderFront(nil)
        window?.repositionTrafficLights()
        NSApp.activate(ignoringOtherApps: true)
        startPolling(uiTestMode: uiTestMode)
        #if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
            if uiTestMode { UITestHarness.trackPolling([pollTimer, peerTimer].compactMap { $0 }) }
        #endif
        if shouldRefresh && !uiTestMode {
            Task { [weak self] in
                await self?.model.refreshPeers()
            }
        }
    }

    @objc private func windowDidResize(_ notification: Notification) {
        window?.repositionTrafficLights()
    }

    @objc private func windowDidEndLiveResize(_ notification: Notification) {
        window?.repositionTrafficLights()
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        #if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
            if UITestHarness.isEnabled(CommandLine.arguments) { return }
        #endif
        model.refreshLocal()
        if suppressNextBecomeKeyRefresh {
            suppressNextBecomeKeyRefresh = false
            return
        }
        model.refreshViewingPeers()
        Task { [weak self] in
            await self?.model.refreshPeers()
        }
    }

    @objc private func windowWillStartLiveResize(_ notification: Notification) {
        userResized = true
    }

    private func fitWindowHeight(to desiredContentHeight: CGFloat) {
        guard let window else { return }
        let screenCap = (window.screen?.visibleFrame.height ?? 760) - 48
        let maxAutoHeight = min(HubTheme.maxAutoHeight, max(HubTheme.initialHeight, screenCap))
        let clamped = min(max(ceil(desiredContentHeight), HubTheme.minHeight), maxAutoHeight)
        let currentContentHeight = window.contentRect(forFrameRect: window.frame).height
        if userResized && clamped < currentContentHeight { return }
        guard abs(clamped - currentContentHeight) >= 2, abs(clamped - lastTargetHeight) >= 1 else { return }
        lastTargetHeight = clamped

        let oldFrame = window.frame
        let newFrameRect = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: oldFrame.width, height: clamped))
        var targetFrame = oldFrame
        targetFrame.size.height = newFrameRect.height
        targetFrame.origin.y = oldFrame.maxY - newFrameRect.height

        if !window.isVisible {
            window.setFrame(targetFrame, display: true, animate: false)
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(targetFrame, display: true)
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        pollTimer?.invalidate()
        pollTimer = nil
        peerTimer?.invalidate()
        peerTimer = nil
    }

    private func startPolling(uiTestMode: Bool) {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard !uiTestMode else { return }
            Task { @MainActor in self?.model.refreshLocal() }
        }
        peerTimer?.invalidate()
        peerTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            guard !uiTestMode else { return }
            Task { @MainActor in await self?.model.refreshPeers(background: true) }
        }
    }
}
