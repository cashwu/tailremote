import Foundation

struct DesktopPeer: Sendable, Equatable {
    let id: String
    let name: String
    /// As Tailscale reports it, for example `macOS`.
    let os: String
    let available: Bool
    var latencyMs: Int?
    var networkPath: String?
    var reportedViewing: Bool?
    var viewing: Bool { reportedViewing ?? false }
    let deviceType: String?
    let url: URL?
    let lan: [LANInterface]
    let lastSeen: Date?

    var primaryLAN: LANInterface? { lan.first }
    var canWake: Bool { !lan.isEmpty }
    /// Only Mac hosts can create a virtual display for a single connection.
    var offersDisplayChoice: Bool { available && os == "macOS" }

    init(
        id: String,
        name: String,
        os: String,
        available: Bool,
        latencyMs: Int? = nil,
        networkPath: String? = nil,
        viewing: Bool? = nil,
        deviceType: String? = nil,
        url: URL? = nil,
        lan: [LANInterface] = [],
        lastSeen: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.os = os
        self.available = available
        self.latencyMs = latencyMs
        self.networkPath = networkPath
        self.reportedViewing = viewing
        self.deviceType = deviceType
        self.url = url
        self.lan = lan
        self.lastSeen = lastSeen
    }
}

struct ReverseControlActive: Error {}

/// The display to open on another Mac. Without a choice the remote page returns to the last one.
enum ViewerDisplay {
    case original, virtual
}

enum ViewerDisplayError: Error {
    case noPhysicalDisplay
    /// The host would save a requested virtual display permanently.
    case needsUpdate
}

struct ViewerDisplayTarget: Equatable {
    let id: String
    /// The host had no virtual display, so a window that still shows one lost its connection.
    let isNew: Bool
}

enum PeerDiscovery {
    private static let directSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config)
    }()

    static func probeViewing(url: URL) async -> Bool? {
        let request = URLRequest(
            url: url.appendingPathComponent("api/device"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 1.5)
        guard let (data, response) = try? await directSession.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200,
            let dict = try? JSONObject.decode(data),
            dict["service"] as? String == "tailremote"
        else { return nil }
        return JSONObject.bool(dict, "viewing")
    }

    static func checkControlDirection(_ viewer: TSAccess.Node, switchDirection: Bool) async throws {
        guard ["macOS", "windows", "linux"].contains(viewer.OS), let url = viewer.url else { return }
        var request = URLRequest(
            url: url.appendingPathComponent("api/control-state"),
            cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        if switchDirection {
            request.httpMethod = "POST"
            request.setValue(url.absoluteString, forHTTPHeaderField: "Origin")
        }
        guard let (data, response) = try? await directSession.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200,
            let dict = try? JSONObject.decode(data),
            let viewing = JSONObject.bool(dict, "viewing")
        else { return }
        if viewing && !switchDirection {
            throw ReverseControlActive()
        }
    }

    /// Finds the chosen display on a verified device and creates the virtual one when needed.
    /// The returned ID comes from the host, so check it before using it in a URL.
    static func prepareDisplay(
        _ choice: ViewerDisplay, at url: URL, size: VirtualSpec
    ) async throws -> ViewerDisplayTarget {
        let status = try await displayRequest(url, "api/status", timeout: 3)
        guard let displays = status["displays"] as? [[String: Any]] else {
            throw PlatformError("The host did not list its displays.")
        }
        func has(_ display: [String: Any], _ key: String) -> Bool { JSONObject.bool(display, key) == true }
        let virtual = displays.first { has($0, "isVirtual") }

        switch choice {
        case .original:
            let physical = displays.filter { !has($0, "isVirtual") && !has($0, "isPlaceholder") }
            guard let display = physical.first(where: { has($0, "primary") }) ?? physical.first else {
                throw ViewerDisplayError.noPhysicalDisplay
            }
            return ViewerDisplayTarget(id: try displayID(display), isNew: false)
        case .virtual:
            if has(status, "temporaryVirtualDisplays") {
                // Ask even when one exists, because the host may be about to remove it.
                let body = size.dictionary.merging(["temporary": true]) { $1 }
                let created = try await displayRequest(url, "api/displays", body: body, timeout: 20)
                return ViewerDisplayTarget(id: try displayID(created), isNew: virtual == nil)
            }
            guard let virtual else { throw ViewerDisplayError.needsUpdate }
            return ViewerDisplayTarget(id: try displayID(virtual), isNew: false)
        }
    }

    private static func displayID(_ display: [String: Any]) throws -> String {
        guard let id = display["id"] as? String else { throw PlatformError("The host sent a display without an ID.") }
        return id
    }

    private static func displayRequest(
        _ url: URL, _ path: String, body: [String: Any]? = nil, timeout: TimeInterval
    ) async throws -> [String: Any] {
        var request = URLRequest(
            url: url.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: timeout)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(url.absoluteString, forHTTPHeaderField: "Origin")
        }
        let (data, response) = try await directSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let reason = (try? JSONObject.decode(data))?["error"] as? String
            throw PlatformError("HTTP \(status): \(reason ?? path)", status: status)
        }
        return try JSONObject.decode(data)
    }

    static func accumulate(
        _ peer: DesktopPeer, into peers: inout [DesktopPeer], onPartial: (([DesktopPeer]) -> Void)?
    ) {
        guard let onPartial else {
            peers.append(peer)
            return
        }

        // Insert after equal peers to preserve task-group arrival order.
        var low = 0
        var high = peers.count
        while low < high {
            let mid = low + (high - low) / 2
            if precedes(peer, peers[mid]) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        peers.insert(peer, at: low)
        if peer.available { onPartial(peers) }
    }

    private static func precedes(_ lhs: DesktopPeer, _ rhs: DesktopPeer) -> Bool {
        if lhs.available != rhs.available { return lhs.available }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    static func sortedPeers(_ peers: [DesktopPeer]) -> [DesktopPeer] {
        peers.insertionSorted(by: precedes)
    }

    @inline(never)
    private static func parseOnlinePeer(
        data: Data, response: URLResponse, node: TSAccess.Node, url: URL,
        cached: CachedPeerWOL?, latencyMs: Int
    ) -> DesktopPeer? {
        guard (response as? HTTPURLResponse)?.statusCode == 200,
            let dict = try? JSONObject.decode(data),
            dict["service"] as? String == "tailremote",
            let name = dict["name"] as? String
        else { return nil }
        let viewing = JSONObject.bool(dict, "viewing")
        let deviceType = dict["deviceType"] as? String
        let lan = ((dict["lan"] as? [[String: Any]]) ?? []).compactMap(LANInterface.init(dictionary:))
        return DesktopPeer(
            id: node.ID, name: name, os: node.OS, available: true,
            latencyMs: latencyMs, networkPath: node.activeNetworkPath,
            viewing: viewing, deviceType: deviceType, url: url,
            lan: lan.isEmpty ? (cached?.lan ?? []) : lan)
    }

    static func parseRFC3339(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let b = Array(raw.utf8)
        guard b.count >= 20, b[4] == 45, b[7] == 45, (b[10] == 84 || b[10] == 116 || b[10] == 32),
            b[13] == 58, b[16] == 58
        else { return nil }
        func num(_ i: Int, _ len: Int) -> Int? {
            guard i + len <= b.count else { return nil }
            var v = 0
            for k in i..<(i + len) {
                let d = Int(b[k]) - 48
                guard d >= 0 && d <= 9 else { return nil }
                v = v * 10 + d
            }
            return v
        }
        guard let year = num(0, 4), year >= 2000,
            let mon = num(5, 2), (1...12).contains(mon),
            let day = num(8, 2), (1...31).contains(day),
            let hour = num(11, 2), (0...23).contains(hour),
            let min = num(14, 2), (0...59).contains(min),
            let sec = num(17, 2), (0...60).contains(sec)
        else { return nil }
        var idx = 19
        if idx < b.count && b[idx] == 46 {
            idx += 1
            while idx < b.count && b[idx] >= 48 && b[idx] <= 57 { idx += 1 }
        }
        var tzOffset = 0
        guard idx < b.count else { return nil }
        if b[idx] == 90 || b[idx] == 122 {
            idx += 1
        } else if b[idx] == 43 || b[idx] == 45 {
            let sign = b[idx] == 43 ? 1 : -1
            guard idx + 6 <= b.count, b[idx + 3] == 58,
                let tzh = num(idx + 1, 2), let tzm = num(idx + 4, 2)
            else { return nil }
            tzOffset = sign * (tzh * 3600 + tzm * 60)
            idx += 6
        } else {
            return nil
        }
        guard idx == b.count else { return nil }
        var t = tm()
        t.tm_year = Int32(year - 1900)
        t.tm_mon = Int32(mon - 1)
        t.tm_mday = Int32(day)
        t.tm_hour = Int32(hour)
        t.tm_min = Int32(min)
        t.tm_sec = Int32(sec)
        let epoch = timegm(&t)
        guard epoch > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(epoch - tzOffset))
    }

    @inline(never)
    private static func offlinePeer(node: TSAccess.Node, cached: CachedPeerWOL?, recent: [String: String])
        -> DesktopPeer?
    {
        let lastSeen = parseRFC3339(node.LastSeen)
        if let cached {
            return DesktopPeer(
                id: node.ID, name: recent[node.ID] ?? cached.name, os: node.OS, available: false,
                deviceType: cached.deviceType, url: node.url, lan: cached.lan, lastSeen: lastSeen)
        }
        return recent[node.ID].map {
            DesktopPeer(
                id: node.ID, name: $0, os: node.OS, available: false, url: node.url, lastSeen: lastSeen)
        }
    }

    @inline(never)
    static func finalizeDiscoveredPeers(
        probed: [DesktopPeer], latestNodes: [TSAccess.Node], wolCacheURL: URL
    ) -> [DesktopPeer] {
        var latestByID: [String: TSAccess.Node] = [:]
        for n in latestNodes { latestByID[n.ID] = n }
        let finalPeers = sortedPeers(
            probed.map { peer in
                guard peer.available, let path = latestByID[peer.id]?.activeNetworkPath else { return peer }
                var updated = peer
                updated.networkPath = path
                return updated
            })
        WakeOnLAN.cacheOnlinePeers(finalPeers, to: wolCacheURL)
        return finalPeers
    }

    static func discover(
        recent: [String: String],
        nodes prefetchedNodes: [TSAccess.Node]? = nil,
        wolCacheURL: URL = SettingsStore.defaultURL,
        onPartial: (@Sendable ([DesktopPeer]) -> Void)? = nil
    ) async throws -> [DesktopPeer] {
        let nodes = if let prefetchedNodes { prefetchedNodes } else { try await TSAccess.peers() }
        let desktopNodes = nodes.filter { ["macOS", "windows", "linux"].contains($0.OS) }
        let cachedWOL = WakeOnLAN.loadCachedPeers(from: wolCacheURL)
        let probed: [DesktopPeer] = await withTaskGroup(of: DesktopPeer?.self) { group in
            for node in desktopNodes {
                let cached = cachedWOL[node.ID]
                group.addTask {
                    if node.Online, let url = node.url {
                        let request = URLRequest(
                            url: url.appendingPathComponent("api/device"),
                            cachePolicy: .reloadIgnoringLocalCacheData,
                            timeoutInterval: 2)
                        let started = CFAbsoluteTimeGetCurrent()
                        if let (data, response) = try? await directSession.data(for: request) {
                            var ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded()))
                            if var peer = parseOnlinePeer(
                                data: data, response: response, node: node, url: url, cached: cached, latencyMs: ms)
                            {
                                // On background refreshes, measure one warm 1-RTT if the first probe paid cold TCP+TLS cost.
                                if ms > 100, onPartial == nil {
                                    let warmStart = CFAbsoluteTimeGetCurrent()
                                    if let (_, warmResp) = try? await directSession.data(for: request),
                                        (warmResp as? HTTPURLResponse)?.statusCode == 200
                                    {
                                        ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - warmStart) * 1000).rounded()))
                                        peer.latencyMs = ms
                                    }
                                }
                                return peer
                            }
                        }
                    }
                    return offlinePeer(node: node, cached: cached, recent: recent)
                }
            }
            var peers: [DesktopPeer] = []
            for await peer in group {
                if let peer {
                    accumulate(peer, into: &peers, onPartial: onPartial)
                }
            }
            return peers
        }
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.enabled { return sortedPeers(probed) }
        #endif
        // Re-read Tailscale status once after probing so Active/CurAddr/Relay reflect the fresh traffic.
        let latestNodes: [TSAccess.Node]
        if probed.contains(where: \.available), let latest = try? await TSAccess.peers() {
            latestNodes = latest
        } else {
            latestNodes = nodes
        }
        return finalizeDiscoveredPeers(probed: probed, latestNodes: latestNodes, wolCacheURL: wolCacheURL)
    }
}
