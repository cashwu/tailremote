import AppKit
import WebKit

@MainActor
final class ViewerWindows {
    private var active: [Viewer] = []
    private var closing: [Viewer] = []
    private var sequence = 0
    private let store: WKWebsiteDataStore

    init() {
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled {
                store = .nonPersistent()
                return
            }
        #endif
        store = .default()
    }

    private func source(_ id: String) async throws -> ViewerSource {
        let nodes: [TSAccess.Node]
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled { nodes = ViewerHarness.nodes } else { nodes = try await TSAccess.peers() }
        #else
            nodes = try await TSAccess.peers()
        #endif
        guard let node = nodes.first(where: { $0.ID == id }), let source = ViewerSource(node) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return source
    }

    private func existing(_ id: String, display: String? = nil, source: ViewerSource? = nil) -> Viewer? {
        let targets = active.map(\.location)
        guard let index = ViewerLocation.index(in: targets, peer: id, display: display, source: source) else {
            return nil
        }
        return active[index]
    }

    /// Without a display this returns to the most recent window of the device or opens its page.
    func open(peerID: String, fallbackTitle: String, display: ViewerDisplay? = nil) async throws {
        if let display {
            try await open(display, peerID: peerID, fallbackTitle: fallbackTitle)
            return
        }
        if let viewer = existing(peerID) { focus(viewer); return }
        let source = try await source(peerID)
        try Task.checkCancellation()
        if let viewer = existing(peerID) { focus(viewer); return }
        create(peerID, fallbackTitle, source, source.root)
    }

    private func open(_ display: ViewerDisplay, peerID: String, fallbackTitle: String) async throws {
        let source = try await source(peerID)
        let target = try await PeerDiscovery.prepareDisplay(display, at: source.root, size: Self.initialVirtualSize)
        try Task.checkCancellation()
        guard let url = source.url(display: target.id) else {
            throw PlatformError("The host sent an unusable display ID.")
        }
        guard let viewer = existing(peerID, display: target.id, source: source) else {
            create(peerID, fallbackTitle, source, url)
            return
        }
        focus(viewer)
        if target.isNew { viewer.load() }
    }

    // The remote page matches the display to the screen of its window once it loads.
    private static var initialVirtualSize: VirtualSpec {
        guard let screen = NSScreen.main else { return VirtualSpec(width: 1920, height: 1080, hiDPI: false) }
        return VirtualSpec(
            width: Int(screen.frame.width), height: Int(screen.frame.height), hiDPI: screen.backingScaleFactor >= 1.5)
    }

    private func create(_ id: String, _ title: String, _ source: ViewerSource, _ url: URL) {
        let viewer = Viewer(self, id, title, source, url, store)
        active.insert(viewer, at: 0)
        viewer.window.cascadeTopLeft(
            from: active.dropFirst().first.map { NSPoint(x: $0.window.frame.minX, y: $0.window.frame.maxY) } ?? .zero)
        focus(viewer)
        viewer.load()
    }

    fileprivate func focused(_ viewer: Viewer) {
        guard let index = active.firstIndex(where: { $0 === viewer }) else { return }
        active.remove(at: index)
        active.insert(viewer, at: 0)
    }

    private func focus(_ viewer: Viewer) {
        focused(viewer)
        NSApp.activate(ignoringOtherApps: true)
        if viewer.window.isMiniaturized { viewer.window.deminiaturize(nil) }
        viewer.window.makeKeyAndOrderFront(nil)
        viewer.window.makeFirstResponder(viewer.web)
    }

    fileprivate func nextSequence() -> Int { sequence += 1; return sequence }

    fileprivate enum Action { case retry, browser, display(URL) }

    fileprivate func perform(_ action: Action, from viewer: Viewer) {
        guard !viewer.busy, !viewer.closed else { return }
        viewer.busy = true
        if case .retry = action { viewer.checkingSource = true }
        let original = viewer.location
        Task { [weak viewer] in
            guard let viewer else { return }
            defer {
                viewer.checkingSource = false
                viewer.busy = false
            }
            let current = try? await source(original.id)
            guard viewer.location == original, !viewer.closed else { return }
            guard let current else { viewer.alert("viewer.loadFailed"); return }
            guard current == original.source else { viewer.alert("viewer.sourceChanged"); return }
            switch action {
            case .retry: viewer.load()
            case .browser:
                guard original.openBrowser(using: openBrowser) else {
                    viewer.alert("viewer.loadFailed"); return
                }
                viewer.window.close()
            case .display(let url):
                guard let display = current.display(url) else { return }
                if let match = existing(viewer.location.id, display: display, source: current) {
                    focus(match)
                } else {
                    create(original.id, viewer.window.title, current, url)
                }
            }
        }
    }

    private func openBrowser(_ url: URL) -> Bool {
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled {
                ViewerHarness.browserRequests.append(url)
                return ViewerHarness.acceptBrowser
            }
        #endif
        return NSWorkspace.shared.open(url)
    }

    fileprivate func retire(_ viewer: Viewer) {
        active.removeAll { $0 === viewer }
        closing.append(viewer)
        viewer.unload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak viewer] in
            if let viewer { self?.release(viewer) }
        }
    }

    fileprivate func release(_ viewer: Viewer) {
        viewer.web.navigationDelegate = nil
        viewer.web.uiDelegate = nil
        viewer.window.contentView = nil
        closing.removeAll { $0 === viewer }
    }

    func closeAll() {
        for viewer in active { viewer.window.close() }
        for viewer in closing { release(viewer) }
    }

    #if TAILREMOTE_UI_TEST
        var testWindows: [NSWindow] { active.map(\.window) }
    #endif
}

final class ViewerWindow: NSWindow {
    private static var swallowed = Set<UInt16>()
    // AppKit asks the key equivalent chain before dispatching a command key to sendEvent.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if consume(event) || super.performKeyEquivalent(with: event) { return true }
        // WebKit returns unhandled shortcuts to AppKit after DOM keydown. Only then
        // request paste for web/input.js's pending KeyV. Redispatching keyDown recurses.
        if event.type == .keyDown, event.keyCode == 9,
            event.modifierFlags.intersection([.command, .control, .shift, .option, .function]) == .command,
            event.characters?.lowercased() == "v", let web = contentView as? WKWebView,
            firstResponder === web, attachedSheet == nil
        {
            guard !event.isARepeat else { return true }
            return web.tryToPerform(#selector(NSText.paste(_:)), with: nil)
        }
        return false
    }

    override func sendEvent(_ event: NSEvent) {
        if !consume(event) { super.sendEvent(event) }
    }

    private func consume(_ event: NSEvent) -> Bool {
        if event.type == .keyUp, Self.swallowed.remove(event.keyCode) != nil { return true }
        if event.type == .keyDown, let command = ViewerShortcut(event) {
            Self.swallowed.insert(event.keyCode)
            if !event.isARepeat {
                switch command {
                case .close: performClose(nil)
                case .minimize: performMiniaturize(nil)
                case .quit: break
                }
            }
            return true
        }
        if event.type == .keyDown { Self.swallowed.remove(event.keyCode) }
        return false
    }
}

enum ViewerShortcut: String {
    case close = "w"
    case minimize = "m"
    case quit = "q"

    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        // Some layouts change scripts under Caps Lock. Preserve only the Command mapping.
        let character = flags.contains(.capsLock) ? event.characters(byApplyingModifiers: .command) : event.characters
        self.init(character, flags)
    }

    init?(_ character: String?, _ flags: NSEvent.ModifierFlags) {
        guard flags.intersection([.command, .option, .shift, .control, .function]) == .command else { return nil }
        self.init(rawValue: character?.lowercased() ?? "")
    }
}

@MainActor
private final class Viewer: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    weak var owner: ViewerWindows?
    var location: ViewerLocation
    var source: ViewerSource { location.source }
    let window = ViewerWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 600),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let web: WKWebView
    private let progress = NSView()
    private let spinner = NSProgressIndicator()
    var checkingSource = false { didSet { updateProgress() } }
    private var loading = false { didSet { updateProgress() } }

    private func updateProgress() {
        let visible = !closed && (checkingSource || loading)
        progress.isHidden = !visible
        if visible { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    var busy = false
    var closed = false
    private var observation: NSKeyValueObservation?
    private var navigation: WKNavigation?
    private var downloads: [WKDownload: ViewerFile?] = [:]
    private var panel: NSSavePanel?

    init(
        _ owner: ViewerWindows, _ id: String, _ title: String, _ source: ViewerSource, _ url: URL,
        _ store: WKWebsiteDataStore
    ) {
        self.owner = owner
        location = ViewerLocation(id: id, source: source, target: url, sequence: owner.nextSequence())
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled { ViewerHarness.isolateClipboard(config) }
        #endif
        #if TAILREMOTE_UI_TEST
            web =
                ViewerHarness.enabled
                ? ViewerHarness.TestWebView(frame: .zero, configuration: config)
                : WKWebView(frame: .zero, configuration: config)
        #else
            web = WKWebView(frame: .zero, configuration: config)
        #endif
        super.init()
        window.title = title
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        window.contentView = web
        window.center()
        let background = NSColor(white: 0.04, alpha: 1)
        web.underPageBackgroundColor = background
        progress.identifier = NSUserInterfaceItemIdentifier("viewer.connecting")
        progress.frame = web.bounds
        progress.autoresizingMask = [.width, .height]
        progress.wantsLayer = true
        progress.layer?.backgroundColor = background.cgColor
        progress.isHidden = true
        web.addSubview(progress)
        spinner.style = .spinning
        spinner.appearance = NSAppearance(named: .darkAqua)
        let label = NSTextField(labelWithString: AppLanguage.t("viewer.connecting", ["name": title]))
        label.textColor = .white
        label.font = .boldSystemFont(ofSize: 16)
        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        progress.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: progress.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: progress.centerYAnchor),
        ])
        let menu = NSMenu()
        for (key, action) in [("viewer.retry", #selector(retry)), ("viewer.openBrowser", #selector(browser))] {
            menu.addItem(withTitle: AppLanguage.t(key), action: action, keyEquivalent: "").target = self
        }
        let button = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 48, height: 26), pullsDown: true)
        menu.insertItem(withTitle: "⋯", action: nil, keyEquivalent: "", at: 0)
        button.menu = menu
        button.isBordered = false
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = button
        accessory.layoutAttribute = .right
        window.addTitlebarAccessoryViewController(accessory)
        web.navigationDelegate = self
        web.uiDelegate = self
        observation = web.observe(\.url, options: [.new]) { [weak self] view, _ in
            MainActor.assumeIsolated {
                guard let self, !self.closed, let url = view.url, self.source.page(url), url != self.location.target
                else {
                    return
                }
                self.location.target = url
                self.location.sequence = self.owner?.nextSequence() ?? 0
            }
        }
    }

    @objc func retry() { owner?.perform(.retry, from: self) }
    @objc func browser() { owner?.perform(.browser, from: self) }
    func load() {
        loading = true
        navigation = web.load(URLRequest(url: location.target))
        if navigation == nil {
            loading = false
            alert("viewer.loadFailed")
        }
    }
    func windowDidBecomeKey(_ notification: Notification) { owner?.focused(self) }
    func windowWillClose(_ notification: Notification) { closed = true; owner?.retire(self) }

    func unload() {
        loading = false
        observation = nil
        cancelTransfers()
        window.attachedSheet.map { window.endSheet($0) }
        web.stopLoading()
        navigation = web.load(URLRequest(url: URL(string: "about:blank")!))
    }

    func alert(_ key: String) {
        guard !closed, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = AppLanguage.t(key)
        alert.beginSheetModal(for: window)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler reply: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url else { reply(.cancel); return }
        if closed { reply(url.absoluteString == "about:blank" ? .allow : .cancel); return }
        guard action.request.httpMethod == "GET" else { reply(.cancel); return }
        if action.targetFrame == nil {
            if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame, source.display(url) != nil {
                owner?.perform(.display(url), from: self)
            }
            reply(.cancel)
        } else if action.shouldPerformDownload {
            reply(action.sourceFrame.isMainFrame && source.download(url) ? .download : .cancel)
        } else {
            reply(action.targetFrame?.isMainFrame == true && source.page(url) ? .allow : .cancel)
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler reply: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        guard let url = response.response.url else { reply(.cancel); return }
        if closed { reply(url.absoluteString == "about:blank" ? .allow : .cancel); return }
        if response.isForMainFrame, source.page(url), let http = response.response as? HTTPURLResponse,
            http.statusCode >= 400 && http.statusCode != 401
        {
            reply(.cancel)
            alert("viewer.loadFailed")
            return
        }

        reply(
            response.isForMainFrame && source.acceptsPage(response.response) && response.canShowMIMEType
                ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation nav: WKNavigation!) {
        if !closed { navigation = nav }
    }
    func webView(_ webView: WKWebView, didFinish nav: WKNavigation!) {
        guard nav === navigation else { return }
        loading = false
        if closed { owner?.release(self) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation nav: WKNavigation!, withError error: Error) {
        failed(nav, error)
    }
    func webView(_ webView: WKWebView, didFail nav: WKNavigation!, withError error: Error) { failed(nav, error) }
    private func failed(_ nav: WKNavigation?, _ error: Error) {
        guard nav === navigation else { return }
        if closed { owner?.release(self); return }
        loading = false
        let ns = error as NSError
        if ns.code != NSURLErrorCancelled && !(ns.domain == "WebKitErrorDomain" && ns.code == 102) {
            alert("viewer.loadFailed")
        }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        cancelTransfers()
        if closed { owner?.release(self) } else { alert("viewer.loadFailed") }
    }
    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) { decisionHandler(.deny) }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        guard !closed, let url = download.originalRequest?.url, source.download(url) else {
            download.cancel(nil); return
        }
        downloads[download] = .some(nil)
        download.delegate = self
    }

    func download(
        _ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void
    ) {
        // Cancel the transfer before resolving the redirect to avoid invalid WebKit network IPC.
        download.cancel(nil)
        decisionHandler(.cancel)
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled { ViewerHarness.rejectedRedirects += 1 }
        #endif
        downloads.removeValue(forKey: download)
    }

    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename name: String,
        completionHandler reply: @escaping (URL?) -> Void
    ) {
        guard !closed, downloads.keys.contains(download), panel == nil,
            source.acceptsDownload(response, requested: download.originalRequest?.url)
        else { downloads.removeValue(forKey: download); reply(nil); return }
        guard let suggestion = ViewerFile.suggestion(name) else {
            downloads.removeValue(forKey: download)
            reply(nil)
            alert("viewer.downloadFailed")
            return
        }
        let select: (URL?) -> Void = { [weak self] url in
            guard let self, !self.closed, self.downloads.keys.contains(download), let url else {
                self?.downloads.removeValue(forKey: download)
                reply(nil)
                return
            }
            do {
                let file = try ViewerFile(url)
                self.downloads[download] = file
                reply(file.staging)
            } catch {
                self.downloads.removeValue(forKey: download)
                reply(nil)
                self.alert(ViewerFile.message(for: error))
            }
        }
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled {
                select(ViewerHarness.destination); ViewerHarness.destination = nil; ViewerHarness.decisions += 1; return
            }
        #endif
        let save = NSSavePanel()
        panel = save
        save.nameFieldStringValue = suggestion
        save.beginSheetModal(for: window) { [weak self] result in
            self?.panel = nil
            select(result == .OK ? save.url : nil)
        }
    }
    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: download) ?? nil, !closed else { return }
        do { try file.finish() } catch { alert(ViewerFile.message(for: error)) }
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if downloads.removeValue(forKey: download) != nil { alert("viewer.downloadFailed") }
    }
    private func cancelTransfers() {
        panel?.cancel(nil)
        for download in downloads.keys { download.delegate = nil; download.cancel(nil) }
        downloads.removeAll()
    }
}
