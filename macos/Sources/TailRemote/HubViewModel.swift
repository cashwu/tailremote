import AppKit
import ServiceManagement

struct HubState: Equatable {
    enum AICopyTarget: Equatable {
        case tailscale, direct, discovery
    }

    let languageCode: String
    let deviceName: String
    let remoteURL: String?
    let networkError: String?
    let displayError: String?
    let virtualDisplay: HubViewModel.VirtualDisplay?
    let screenRecording: Bool
    let accessibility: Bool
    let launchAtLogin: Bool
    let lockScreenAccess: Bool
    let connections: Int
    let peers: [DesktopPeer]
    let incomingPeerIDs: Set<String>
    let connectingPeerIDs: [String]
    let wakingPeerIDs: [String]
    let peerWakeFeedback: [String: HubViewModel.WakeFeedback]
    let copiedPeerID: String?
    let discovering: Bool
    let discoveryError: String?
    let copied: Bool
    let directEnabled: Bool
    let directPort: UInt16
    let directToken: String
    let directInterfaces: [DirectNetworkInterface]
    let selectedDirectAddress: String
    let directError: String?
    let directCopied: Bool
    let shareTab: HubViewModel.ShareTab
    let permissionsExpanded: Bool
    let aiCopiedTarget: AICopyTarget?

    var directShareURL: String? {
        guard directEnabled, !directToken.isEmpty else { return nil }
        let ip =
            directInterfaces.first(where: { $0.address == selectedDirectAddress })?.address
            ?? directInterfaces.first?.address
        guard let ip else { return nil }
        return DirectNetwork.shareURL(ip: ip, port: directPort, token: directToken)
    }
}

@MainActor
final class HubViewModel {
    private let host: HostController
    private let onSyncTailnet: () async -> Void
    private let onOpenPeer: (DesktopPeer, ViewerDisplay?) async -> Void
    private let onPeersUpdated: ([DesktopPeer]) -> Void
    private let readRecent: () -> [String: String]

    // Replaceable, because tests have no real sessions and cannot answer a dialog.
    var sessionCount: () -> Int
    var confirmVirtualRemoval: (VirtualRemovalWarning, _ remove: @escaping () -> Void) -> Void =
        HubViewModel.presentVirtualRemovalConfirmation
    var showVirtualRemovalError: (Error) -> Void = HubViewModel.presentVirtualRemovalError

    var onChange: ((HubState) -> Void)?
    private var batchDepth = 0
    private var pendingChange = false

    var deviceName = "" {
        didSet { if deviceName != oldValue { notifyChange() } }
    }
    var remoteURL: String? {
        didSet { if remoteURL != oldValue { notifyChange() } }
    }
    var networkError: String? {
        didSet { if networkError != oldValue { notifyChange() } }
    }
    var displayError: String? {
        didSet { if displayError != oldValue { notifyChange() } }
    }
    struct VirtualDisplay: Equatable {
        let name: String
        let width: Int
        let height: Int
    }
    private(set) var virtualDisplay: VirtualDisplay? {
        didSet { if virtualDisplay != oldValue { notifyChange() } }
    }
    var screenRecording = false {
        didSet { if screenRecording != oldValue { notifyChange() } }
    }
    var accessibility = false {
        didSet { if accessibility != oldValue { notifyChange() } }
    }
    var launchAtLogin = false {
        didSet { if launchAtLogin != oldValue { notifyChange() } }
    }
    var lockScreenAccess = false {
        didSet { if lockScreenAccess != oldValue { notifyChange() } }
    }
    var connections = 0 {
        didSet { if connections != oldValue { notifyChange() } }
    }
    var peers: [DesktopPeer] = [] {
        didSet { if peers != oldValue { notifyChange() } }
    }
    var connectingPeerIDs: [String] = [] {
        didSet { if connectingPeerIDs != oldValue { notifyChange() } }
    }
    var wakingPeerIDs: [String] = [] {
        didSet { if wakingPeerIDs != oldValue { notifyChange() } }
    }
    struct WakeFeedback: Equatable {
        let message: String
        let isError: Bool
        var detail: String? = nil
    }
    var peerWakeFeedback: [String: WakeFeedback] = [:] {
        didSet { if peerWakeFeedback != oldValue { notifyChange() } }
    }
    var copiedPeerID: String? {
        didSet { if copiedPeerID != oldValue { notifyChange() } }
    }
    var aiCopiedTarget: HubState.AICopyTarget? {
        didSet { if aiCopiedTarget != oldValue { notifyChange() } }
    }
    var discovering = false {
        didSet { if discovering != oldValue { notifyChange() } }
    }
    var discoveryError: String? {
        didSet { if discoveryError != oldValue { notifyChange() } }
    }
    var copied = false {
        didSet { if copied != oldValue { notifyChange() } }
    }
    var directEnabled = false {
        didSet { if directEnabled != oldValue { notifyChange() } }
    }
    var directPort: UInt16 = DirectNetworkConfig.defaultPort {
        didSet { if directPort != oldValue { notifyChange() } }
    }
    var directToken = "" {
        didSet { if directToken != oldValue { notifyChange() } }
    }
    var directInterfaces: [DirectNetworkInterface] = [] {
        didSet { if directInterfaces != oldValue { notifyChange() } }
    }
    var selectedDirectAddress = "" {
        didSet { if selectedDirectAddress != oldValue { notifyChange() } }
    }
    var directError: String? {
        didSet { if directError != oldValue { notifyChange() } }
    }
    var directCopied = false {
        didSet { if directCopied != oldValue { notifyChange() } }
    }
    var shareTab: ShareTab = .tailscale {
        didSet {
            #if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
                if !UITestHarness.isEnabled(CommandLine.arguments) {
                    UserDefaults.standard.set(shareTab == .direct ? "direct" : "tailscale", forKey: "ShareTab")
                }
            #else
                UserDefaults.standard.set(shareTab == .direct ? "direct" : "tailscale", forKey: "ShareTab")
            #endif
            if shareTab != oldValue { notifyChange() }
        }
    }

    static let permissionsExpandedKey = "PermissionsExpanded"
    // UI tests start collapsed and never touch the user's saved choice.
    private static var persistsPreferences: Bool {
        #if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST
            !UITestHarness.isEnabled(CommandLine.arguments)
        #else
            true
        #endif
    }
    var permissionsExpanded =
        persistsPreferences && UserDefaults.standard.bool(forKey: permissionsExpandedKey)
    {
        didSet {
            guard permissionsExpanded != oldValue else { return }
            if Self.persistsPreferences {
                UserDefaults.standard.set(permissionsExpanded, forKey: Self.permissionsExpandedKey)
            }
            notifyChange()
        }
    }

    private var directInFlight = false
    private var desiredDirectEnabled: Bool?
    private var copyResetTask: Task<Void, Never>?
    private var directCopyResetTask: Task<Void, Never>?
    private var peerCopyResetTask: Task<Void, Never>?
    private var aiCopyResetTask: Task<Void, Never>?

    enum ShareTab: Equatable {
        case tailscale, direct
    }

    var directShareURL: String? {
        guard directEnabled, !directToken.isEmpty else { return nil }
        let ip =
            directInterfaces.first(where: { $0.address == selectedDirectAddress })?.address
            ?? directInterfaces.first?.address
        guard let ip else { return nil }
        return DirectNetwork.shareURL(ip: ip, port: directPort, token: directToken)
    }

    init(
        host: HostController,
        onSyncTailnet: @escaping () async -> Void,
        onOpenPeer: @escaping (DesktopPeer, ViewerDisplay?) async -> Void,
        onPeersUpdated: @escaping ([DesktopPeer]) -> Void,
        readRecent: @escaping () -> [String: String]
    ) {
        self.host = host
        self.onSyncTailnet = onSyncTailnet
        self.onOpenPeer = onOpenPeer
        self.onPeersUpdated = onPeersUpdated
        self.readRecent = readRecent
        sessionCount = { host.media.sessionCount }
        refreshLocal()
    }

    deinit {
        copyResetTask?.cancel()
        directCopyResetTask?.cancel()
        peerCopyResetTask?.cancel()
        aiCopyResetTask?.cancel()
        for task in wakeFeedbackTasks.values {
            task.cancel()
        }
    }

    func makeState() -> HubState {
        let incoming = Set(peers.compactMap { host.media.isControlled(by: $0.id) ? $0.id : nil })
        return HubState(
            languageCode: AppLanguage.shared.resolvedCode,
            deviceName: deviceName,
            remoteURL: remoteURL,
            networkError: networkError,
            displayError: displayError,
            virtualDisplay: virtualDisplay,
            screenRecording: screenRecording,
            accessibility: accessibility,
            launchAtLogin: launchAtLogin,
            lockScreenAccess: lockScreenAccess,
            connections: connections,
            peers: peers,
            incomingPeerIDs: incoming,
            connectingPeerIDs: connectingPeerIDs,
            wakingPeerIDs: wakingPeerIDs,
            peerWakeFeedback: peerWakeFeedback,
            copiedPeerID: copiedPeerID,
            discovering: discovering,
            discoveryError: discoveryError,
            copied: copied,
            directEnabled: directEnabled,
            directPort: directPort,
            directToken: directToken,
            directInterfaces: directInterfaces,
            selectedDirectAddress: selectedDirectAddress,
            directError: directError,
            directCopied: directCopied,
            shareTab: shareTab,
            permissionsExpanded: permissionsExpanded,
            aiCopiedTarget: aiCopiedTarget
        )
    }

    func notifyChange() {
        if batchDepth > 0 {
            pendingChange = true
            return
        }
        onChange?(makeState())
    }

    func performBatch(_ updates: () -> Void) {
        batchDepth += 1
        updates()
        batchDepth -= 1
        if batchDepth == 0 && pendingChange {
            pendingChange = false
            onChange?(makeState())
        }
    }

    func refreshLocal() {
        performBatch {
            deviceName = Host.current().localizedName ?? "Mac"
            remoteURL = host.access?.url.absoluteString
            networkError = host.networkError
            displayError = host.displayError
            refreshVirtualDisplay()
            let perms = PlatformPermissions.status()
            screenRecording = perms["screen"] ?? false
            accessibility = perms["control"] ?? false
            launchAtLogin = SMAppService.mainApp.status == .enabled
            lockScreenAccess = PrivilegedDaemonService.isEnabled
            connections = sessionCount()
            if !directInFlight {
                directEnabled = host.directConfig.enabled
            }
            directPort = host.directConfig.port
            directToken = host.directConfig.token
            directError = host.directError
            let ifaces = DirectNetwork.interfaces()
            directInterfaces = ifaces
            if !ifaces.contains(where: { $0.address == selectedDirectAddress }) {
                selectedDirectAddress = ifaces.first?.address ?? ""
            }
        }
    }

    enum VirtualRemovalWarning {
        case disconnectsViewers
        /// Covers connected viewers as well, so it never needs a second question.
        case leavesNoDisplay
    }

    private func refreshVirtualDisplay() {
        guard let id = host.displays.resolve("virtual"), let size = host.displays.virtualSize,
            let name = host.displays.row(id)?["name"] as? String
        else {
            virtualDisplay = nil
            return
        }
        virtualDisplay = VirtualDisplay(name: name, width: size.width, height: size.height)
    }

    /// Removes the virtual display at once when that affects nobody, otherwise asks first.
    func removeVirtualDisplay() { removeVirtualDisplay(confirmed: nil) }

    // Everything is read again here, because displays and viewers can change while the dialog is open.
    private func removeVirtualDisplay(confirmed: VirtualRemovalWarning?) {
        defer { refreshVirtualDisplay() }
        guard host.displays.resolve("virtual") != nil else { return }
        let warning: VirtualRemovalWarning? =
            !host.displays.hasPhysicalDisplay ? .leavesNoDisplay : sessionCount() > 0 ? .disconnectsViewers : nil
        if let warning, confirmed != warning, confirmed != .leavesNoDisplay {
            confirmVirtualRemoval(warning) { [weak self] in self?.removeVirtualDisplay(confirmed: warning) }
            return
        }
        do { try host.displays.removeVirtual() } catch { showVirtualRemovalError(error) }
    }

    private static func presentVirtualRemovalConfirmation(
        _ warning: VirtualRemovalWarning, remove: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = AppLanguage.t("virtual.removeTitle")
        switch warning {
        case .disconnectsViewers: alert.informativeText = AppLanguage.t("virtual.removeDisconnects")
        case .leavesNoDisplay: alert.informativeText = AppLanguage.t("virtual.removeNoDisplay")
        }
        alert.addButton(withTitle: AppLanguage.t("alert.cancel")).keyEquivalent = "\r"
        alert.addButton(withTitle: AppLanguage.t("virtual.remove")).keyEquivalent = ""
        NonModalAlert.present(
            alert, tag: "virtual-display-remove", cancelOnEscape: true,
            onResponse: { response in
                if response == .alertSecondButtonReturn { remove() }
            })
    }

    private static func presentVirtualRemovalError(_ error: Error) {
        NonModalAlert.presentError(
            tag: "virtual-display-remove-failed",
            title: AppLanguage.t("virtual.removeFailed"),
            summary: error.localizedDescription,
            context: "Remove virtual display",
            rawError: error.localizedDescription,
            status: "virtual display kept"
        )
    }

    private var viewingEpoch: UInt64 = 0
    private var viewingResults = ViewingResults()
    private var discoveryEpoch: UInt64 = 0
    private var refreshInFlight = false

    func refreshPeers(skipSync: Bool = false, background: Bool = false) async {
        if background && host.access == nil && directEnabled {
            return
        }
        guard !refreshInFlight else { return }
        refreshInFlight = true
        let silentRetry = background && discoveryError != nil && peers.isEmpty
        viewingEpoch &+= 1
        let startEpoch = viewingEpoch
        discoveryEpoch = startEpoch
        if !silentRetry {
            performBatch {
                discovering = true
                discoveryError = nil
            }
        }
        defer {
            refreshInFlight = false
            discovering = false
        }
        if !skipSync {
            await onSyncTailnet()
        }
        var nodes = host.access?.peers
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled { nodes = [ViewerHarness.node] }
        #endif
        guard let nodes else {
            performBatch {
                peers = []
                discoveryError = host.networkError
            }
            onPeersUpdated([])
            return
        }
        let onPartial: (@Sendable ([DesktopPeer]) -> Void)?
        if peers.isEmpty {
            onPartial = { [weak self] partial in
                _ = Task { @MainActor [weak self] in
                    guard let self, self.refreshInFlight, self.discoveryEpoch == startEpoch,
                        partial.count > self.peers.count
                    else { return }
                    let merged = self.reconcileViewing(partial, since: startEpoch)
                    self.performBatch {
                        self.discoveryError = nil
                        self.peers = merged
                    }
                    self.onPeersUpdated(merged)
                }
            }
        } else {
            onPartial = nil
        }
        do {
            let found = try await PeerDiscovery.discover(
                recent: readRecent(),
                nodes: nodes,
                onPartial: onPartial
            )
            let merged = reconcileViewing(found, since: startEpoch)
            performBatch {
                discoveryError = nil
                peers = merged
            }
            onPeersUpdated(merged)
        } catch {
            discoveryError = error.localizedDescription
        }
    }

    private func reconcileViewing(_ found: [DesktopPeer], since startEpoch: UInt64) -> [DesktopPeer] {
        found.map { viewingResults.merge($0, epoch: startEpoch) }
    }

    func copyURL() {
        guard let remoteURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(remoteURL, forType: .string)
        copied = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self else { return }
            self.copied = false
        }
    }

    func setDirectEnabled(_ enabled: Bool) {
        directEnabled = enabled
        desiredDirectEnabled = enabled
        guard !directInFlight else { return }
        directInFlight = true
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.directInFlight = false
                self.refreshLocal()
            }
            while let target = self.desiredDirectEnabled {
                self.desiredDirectEnabled = nil
                do {
                    _ = try await self.host.updateDirect(enabled: target)
                    self.performBatch {
                        self.directPort = self.host.directConfig.port
                        self.directToken = self.host.directConfig.token
                        self.directError = self.host.directError
                    }
                } catch {
                    NSLog("TailRemote Direct Network: %@", error.localizedDescription)
                    self.directError = error.localizedDescription
                }
            }
        }
    }

    func rotateDirectToken() {
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.host.updateDirect(rotateToken: true)
            } catch {
                NSLog("TailRemote Direct Network: %@", error.localizedDescription)
            }
            self.refreshLocal()
        }
    }

    func setDirectPort(_ port: UInt16) async -> String? {
        do {
            _ = try await host.updateDirect(port: port)
            refreshLocal()
            return nil
        } catch {
            refreshLocal()
            return error.localizedDescription
        }
    }

    func copyDirectURL() {
        guard let directShareURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(directShareURL, forType: .string)
        directCopied = true
        directCopyResetTask?.cancel()
        directCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self else { return }
            self.directCopied = false
        }
    }

    func copyPeerURL(_ peer: DesktopPeer) {
        guard let url = peer.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        copiedPeerID = peer.id
        peerCopyResetTask?.cancel()
        peerCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.copiedPeerID = nil
        }
    }

    func copyTroubleshootingForAI(_ target: HubState.AICopyTarget) {
        switch target {
        case .tailscale:
            guard let err = networkError else { return }
            let status = "tailscaleURL=\(remoteURL ?? "none"), directEnabled=\(directEnabled), directPort=\(directPort)"
            AITroubleshoot.copyPrompt(context: "Tailscale host setup", error: err, status: status)
        case .direct:
            guard let err = directError else { return }
            let status = "enabled=\(directEnabled), port=\(directPort), interfaces=\(directInterfaces.count)"
            AITroubleshoot.copyPrompt(context: "Direct Network (port \(directPort))", error: err, status: status)
        case .discovery:
            guard let err = discoveryError else { return }
            let status = "tailscaleURL=\(remoteURL ?? "none"), directEnabled=\(directEnabled)"
            AITroubleshoot.copyPrompt(context: "Tailscale peer discovery", error: err, status: status)
        }
        aiCopiedTarget = target
        aiCopyResetTask?.cancel()
        aiCopyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.aiCopiedTarget == target {
                self.aiCopiedTarget = nil
            }
        }
    }

    func requestPermission(_ kind: String) {
        _ = PlatformPermissions.request(kind)
        refreshLocal()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        Task { [weak self] in
            guard let self else { return }
            do {
                if enabled { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
            } catch {
                NSLog("TailRemote login item: %@", error.localizedDescription)
            }
            self.refreshLocal()
        }
    }

    func setLockScreenAccess(_ enabled: Bool) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try PrivilegedDaemonService.setEnabled(enabled)
            } catch {
                NSLog("TailRemote daemon: %@", error.localizedDescription)
            }
            self.refreshLocal()
        }
    }

    func refreshViewingPeers() {
        let targets = peers.filter { $0.available && $0.viewing && $0.url != nil }
        guard !targets.isEmpty else { return }
        viewingEpoch &+= 1
        let epoch = viewingEpoch
        for target in targets {
            guard let url = target.url else { continue }
            Task { [weak self] in
                guard let viewing = await PeerDiscovery.probeViewing(url: url), let self,
                    let index = self.peers.firstIndex(where: { $0.id == target.id && $0.url == url })
                else { return }
                var result = self.peers[index]
                result.reportedViewing = viewing
                let merged = self.viewingResults.merge(result, epoch: epoch)
                if merged != self.peers[index] {
                    self.peers[index] = merged
                    self.onPeersUpdated(self.peers)
                }
            }
        }
    }

    func isControlled(by peerID: String) -> Bool {
        host.media.isControlled(by: peerID)
    }

    func connect(to peer: DesktopPeer, display: ViewerDisplay? = nil) {
        guard !connectingPeerIDs.contains(peer.id) else { return }
        Task { [weak self] in
            await self?.onOpenPeer(peer, display)
        }
    }

    private var wakeFeedbackTasks: [String: Task<Void, Never>] = [:]

    func wake(peer: DesktopPeer) {
        guard !peer.available, !peer.lan.isEmpty, !wakingPeerIDs.contains(peer.id) else { return }
        let peerID = peer.id
        let targetLANs = peer.lan
        let onlineSnapshot = peers
        let localName = deviceName
        wakingPeerIDs.append(peerID)
        peerWakeFeedback[peerID] = nil
        wakeFeedbackTasks[peerID]?.cancel()
        Task { [weak self] in
            guard let self else { return }
            defer { self.wakingPeerIDs.removeAll { $0 == peerID } }
            do {
                let result = try await WakeOnLAN.wakeInterfaces(
                    targetLANs,
                    onlinePeers: onlineSnapshot,
                    localDeviceName: localName
                )
                let msg = AppLanguage.shared.t("devices.wakeSentVia", ["host": result.via])
                self.peerWakeFeedback[peerID] = WakeFeedback(message: msg, isError: false)
                self.wakeFeedbackTasks[peerID] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(4))
                    guard !Task.isCancelled, let self else { return }
                    self.peerWakeFeedback[peerID] = nil
                    await self.refreshPeers(skipSync: false, background: true)
                }
            } catch {
                let raw = error.localizedDescription
                let key =
                    (raw.contains("no online TailRemote peer") || raw.contains("Not on "))
                    ? "devices.wakeNoRelay"
                    : "devices.wakeFailed"
                let msg = AppLanguage.shared.t(key)
                self.peerWakeFeedback[peerID] = WakeFeedback(
                    message: msg,
                    isError: true,
                    detail: raw.isEmpty ? nil : raw
                )
                self.wakeFeedbackTasks[peerID] = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, let self else { return }
                    self.peerWakeFeedback[peerID] = nil
                }
            }
        }
    }
}

struct ViewingResults {
    private var latest: [String: (URL, UInt64, Bool)] = [:]

    mutating func merge(_ peer: DesktopPeer, epoch: UInt64) -> DesktopPeer {
        guard let url = peer.url else { return peer }
        if let (source, accepted, value) = latest[peer.id], source == url,
            accepted > epoch || peer.reportedViewing == nil
        {
            var merged = peer
            merged.reportedViewing = value
            return merged
        }
        if let value = peer.reportedViewing {
            latest[peer.id] = (url, epoch, value)
        } else if latest[peer.id]?.0 != url {
            latest[peer.id] = nil
        }
        return peer
    }
}
