import Foundation

struct ViewerSource: Equatable {
    let root: URL

    init?(_ node: TSAccess.Node) {
        guard node.Online, let url = node.url else { return nil }
        #if TAILREMOTE_UI_TEST
            if ViewerHarness.matches(node) {
                root = url
                return
            }
        #endif
        let dns = node.DNSName.lowercased()
        let host = dns.hasSuffix(".") ? String(dns.dropLast()) : dns
        let labels = host.components(separatedBy: ".")
        guard labels.count > 1, host.count <= 253, labels.last?.first?.isLetter == true,
            labels.allSatisfy({ label in
                (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }), url.host?.lowercased() == host, url.scheme == "https", url.port == TSAccess.remotePort,
            url.user == nil, url.password == nil
        else { return nil }
        root = url
    }

    private func components(_ url: URL) -> URLComponents? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: true),
            c.scheme == root.scheme, c.host?.lowercased() == root.host?.lowercased(), c.port == root.port,
            c.user == nil, c.password == nil, c.fragment == nil
        else { return nil }
        return c
    }

    func page(_ url: URL) -> Bool {
        guard let c = components(url), c.query == nil else { return false }
        return ["", "/"].contains(c.percentEncodedPath) || display(url) != nil
    }

    func display(_ url: URL) -> String? {
        let prefix = "/display/"
        guard let c = components(url), c.query == nil, c.percentEncodedPath.hasPrefix(prefix),
            let id = String(c.percentEncodedPath.dropFirst(prefix.count)).removingPercentEncoding,
            !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, id != ".", id != "..",
            id.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\").union(.controlCharacters)) == nil
        else { return nil }
        return id
    }

    /// The address of a display, or nil when `display(_:)` would not read the same ID back.
    func url(display id: String) -> URL? {
        // The characters that encodeURIComponent keeps, so the remote page builds the same path.
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        guard let segment = id.addingPercentEncoding(withAllowedCharacters: unreserved),
            var parts = URLComponents(url: root, resolvingAgainstBaseURL: true)
        else { return nil }
        parts.percentEncodedPath = "/display/" + segment
        guard let url = parts.url, display(url) == id else { return nil }
        return url
    }

    func acceptsPage(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse, let url = http.url else { return false }
        return page(url) && http.value(forHTTPHeaderField: "Content-Disposition") == nil
    }

    func acceptsDownload(_ response: URLResponse, requested: URL?) -> Bool {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let url = http.url, url == requested
        else { return false }
        return download(url)
    }

    func download(_ url: URL) -> Bool {
        guard let c = components(url), c.percentEncodedPath == "/api/files/download",
            let items = c.queryItems, items.count == 1, items[0].name == "token",
            let token = items[0].value
        else { return false }
        return !token.isEmpty
    }
}

final class ViewerFile {
    private let target: URL
    private let directory: URL
    var staging: URL { directory.appendingPathComponent("payload") }

    static func suggestion(_ name: String) -> String? {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "/\\"))
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return parts.joined(separator: "_")
            .components(separatedBy: CharacterSet(charactersIn: ":").union(.controlCharacters))
            .joined(separator: "_")
    }

    static func message(for error: Error) -> String {
        (error as? CocoaError)?.code == .fileWriteFileExists ? "viewer.fileExists" : "viewer.downloadFailed"
    }

    init(_ target: URL) throws {
        guard target.isFileURL, !FileManager.default.fileExists(atPath: target.path) else {
            throw CocoaError(.fileWriteFileExists)
        }
        self.target = target
        directory = target.deletingLastPathComponent().appendingPathComponent(".tailremote-" + UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    func finish() throws {
        // Same-volume exclusive rename also protects a file created after the save panel closed.
        guard renamex_np(staging.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            throw CocoaError(errno == EEXIST ? .fileWriteFileExists : .fileWriteUnknown)
        }
    }

    deinit {
        unlink(staging.path)
        rmdir(directory.path)
    }
}

struct ViewerLocation: Equatable {
    let id: String
    let source: ViewerSource
    var target: URL
    var sequence: Int

    // Windows arrive in focus order. Only display links prefer the most recent route change.
    static func index(in locations: [Self], peer: String, display: String? = nil, source: ViewerSource? = nil) -> Int? {
        var best: Int?
        for (index, location) in locations.enumerated() where location.id == peer {
            guard let display else { return index }
            guard let source, location.source == source, source.display(location.target) == display else { continue }
            if let best, locations[best].sequence >= location.sequence { continue }
            best = index
        }
        return best
    }

    func openBrowser(using open: (URL) -> Bool) -> Bool {
        source.page(target) && open(target)
    }
}
