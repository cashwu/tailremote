import CoreGraphics
import Foundation

struct VirtualSpec {
    let width: Int
    let height: Int
    let hiDPI: Bool

    var dictionary: [String: Any] { ["width": width, "height": height, "hiDPI": hiDPI] }

    init(width: Int, height: Int, hiDPI: Bool) {
        self.width = width; self.height = height; self.hiDPI = hiDPI
    }

    init?(dictionary dict: [String: Any]) {
        guard let w = JSONObject.int(dict, "width"),
            let h = JSONObject.int(dict, "height"),
            let d = JSONObject.bool(dict, "hiDPI")
        else { return nil }
        width = w; height = h; hiDPI = d
    }
}

@MainActor
final class PlatformDisplays {
    private struct Settings {
        var virtualDisplay: VirtualSpec?
        var originalModes: [String: PlatformDisplayMode]?
        var appliedModes: [String: PlatformDisplayMode]?

        init() {}

        init(dictionary dict: [String: Any]) {
            if let v = dict["virtualDisplay"] as? [String: Any] {
                virtualDisplay = VirtualSpec(dictionary: v)
            }
            if let orig = dict["originalModes"] as? [String: Any] {
                var map: [String: PlatformDisplayMode] = [:]
                for (k, v) in orig {
                    if let obj = v as? [String: Any], let m = PlatformDisplayMode(dictionary: obj) { map[k] = m }
                }
                originalModes = map
            }
            if let applied = dict["appliedModes"] as? [String: Any] {
                var map: [String: PlatformDisplayMode] = [:]
                for (k, v) in applied {
                    if let obj = v as? [String: Any], let m = PlatformDisplayMode(dictionary: obj) { map[k] = m }
                }
                appliedModes = map
            }
        }

        var hasVirtualModes: Bool { originalModes?["virtual"] != nil || appliedModes?["virtual"] != nil }

        var withoutVirtualModes: Settings {
            var next = self
            next.originalModes?["virtual"] = nil
            next.appliedModes?["virtual"] = nil
            return next
        }
    }

    private struct VirtualDisplay {
        let monitor: any VirtualMonitor
        /// Never saved as `virtualDisplay`, and removed once idle.
        var isTemporary: Bool
    }

    private static let idleLimit = Duration.seconds(30)
    private static let idleCheckInterval = Duration.seconds(5)

    private let file: URL
    private let system: any DisplaySystem
    private let clock: any DisplayClock
    private var virtual: VirtualDisplay? {
        didSet {
            guard virtual?.isTemporary != oldValue?.isTemporary else { return }
            idleCheck?.cancel()
            idleCheck = virtual?.isTemporary == true ? startIdleCheck() : nil
        }
    }
    private var virtualID: CGDirectDisplayID? { virtual?.monitor.displayID }
    private var idleCheck: Task<Void, Never>?
    private var lastVirtualUse: ContinuousClock.Instant
    private var sessionCount = 0
    private var configuringVirtual = false
    private var isQuitting = false
    private var settings = Settings()
    private var attemptedHeadlessDisplay = false

    init(
        settingsURL: URL = SettingsStore.defaultURL, system: (any DisplaySystem)? = nil,
        clock: any DisplayClock = SystemDisplayClock()
    ) {
        file = settingsURL
        self.system = system ?? MacDisplaySystem()
        self.clock = clock
        lastVirtualUse = clock.now
    }

    deinit { idleCheck?.cancel() }

    @inline(never)
    private func loadSavedVirtualSpec() throws -> VirtualSpec? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let dict = try JSONObject.decode(Data(contentsOf: file))
        settings = Settings(dictionary: dict)
        return settings.virtualDisplay
    }

    func restoreVirtual() async throws {
        if let spec = try loadSavedVirtualSpec() {
            try await apply(spec)
            virtual?.isTemporary = false
        } else {
            try await ensureHeadlessDisplay()
        }
    }

    func ensureHeadlessDisplay() async throws {
        guard virtual == nil, !configuringVirtual, settings.virtualDisplay == nil else { return }
        guard let ids = system.onlineDisplays() else { return }
        guard ids.allSatisfy(system.isPlaceholder) else {
            attemptedHeadlessDisplay = false
            return
        }
        // Applying a mode and removing it both generate screen-change notifications.
        guard !attemptedHeadlessDisplay else { return }
        attemptedHeadlessDisplay = true
        try await createTemporary(VirtualSpec(width: 1920, height: 1080, hiDPI: false))
    }

    /// A temporary request keeps an existing virtual display as it is. A permanent request resizes the
    /// existing one and makes it permanent.
    /// Throws 409 while another change is in progress.
    func setVirtual(width: Int, height: Int, hiDPI: Bool, temporary: Bool) async throws {
        lastVirtualUse = clock.now
        let spec = VirtualSpec(width: width, height: height, hiDPI: hiDPI)
        if temporary {
            guard !configuringVirtual else { throw Self.changeInProgress }
            if virtual == nil { try await createTemporary(spec) }
            return
        }
        try await apply(spec)
        var next = settings.withoutVirtualModes
        next.virtualDisplay = spec
        try save(next)
        virtual?.isTemporary = false
    }

    private func createTemporary(_ spec: VirtualSpec) async throws {
        try await apply(spec)
        // Modes left by an earlier virtual display would offer to restore the wrong size. The display
        // works even if this write fails, and the next successful one drops them from the file.
        guard settings.hasVirtualModes else { return }
        let next = settings.withoutVirtualModes
        do { try save(next) } catch { settings = next }
    }

    func removeVirtual() throws {
        guard !configuringVirtual else { throw Self.changeInProgress }
        var next = settings.withoutVirtualModes
        next.virtualDisplay = nil
        try save(next)
        attemptedHeadlessDisplay = true
        virtual = nil
    }

    var needsRemovalBeforeQuit: Bool { virtual != nil || configuringVirtual }

    /// Removes the virtual display but keeps its setting, then waits for macOS to rearrange the desktop.
    /// Exiting with the display still online can leave the external display of a closed MacBook black.
    /// No virtual display can be created afterwards.
    func removeVirtualBeforeQuit() async {
        isQuitting = true
        let id = virtualID
        virtual = nil
        for _ in 0..<50 {
            let isOnline = id.map { system.onlineDisplays()?.contains($0) ?? true } ?? false
            guard configuringVirtual || isOnline else { break }
            try? await clock.sleep(for: .milliseconds(100))
        }
        // The display leaves the list before macOS has finished reconfiguring the others.
        try? await clock.sleep(for: .seconds(1))
    }

    /// Call whenever the number of remote sessions may have changed.
    func sessionCountChanged(_ count: Int) {
        // Closing an unknown session reports zero again. Only a viewer that leaves restarts the idle time.
        if count == 0, sessionCount > 0 { lastVirtualUse = clock.now }
        sessionCount = count
    }

    /// Call when a viewer is about to connect to this display. Restarts the idle time of a virtual display.
    func willConnect(to id: CGDirectDisplayID) {
        if id == virtualID { lastVirtualUse = clock.now }
    }

    private func startIdleCheck() -> Task<Void, Never> {
        Task { [weak self, clock] in
            while (try? await clock.sleep(for: Self.idleCheckInterval)) != nil, !Task.isCancelled {
                guard let self else { return }
                removeIfIdle()
            }
        }
    }

    private func removeIfIdle() {
        guard virtual?.isTemporary == true, !configuringVirtual, sessionCount == 0,
            lastVirtualUse.duration(to: clock.now) >= Self.idleLimit, hasPhysicalDisplay
        else { return }
        // Keep the display when the file cannot be written. The next check tries again.
        if settings.hasVirtualModes, (try? save(settings.withoutVirtualModes)) == nil { return }
        attemptedHeadlessDisplay = false
        virtual = nil
    }

    private func apply(_ spec: VirtualSpec) async throws {
        let limit = spec.hiDPI ? 4096 : 8192
        guard (1...limit).contains(spec.width), (1...limit).contains(spec.height) else {
            throw PlatformError("Display dimensions must be between 1 and \(limit) pixels per side.")
        }
        guard !configuringVirtual, !isQuitting else { throw Self.changeInProgress }
        configuringVirtual = true
        defer { configuringVirtual = false }
        let monitor = try await system.applyVirtual(spec, to: virtual?.monitor)
        guard !isQuitting else { throw Self.changeInProgress }
        if virtual == nil {
            // Callers make it permanent only after it is in the settings, so a failed write leaves no
            // display that nothing would remove.
            virtual = VirtualDisplay(monitor: monitor, isTemporary: true)
            lastVirtualUse = clock.now
        }
    }

    private static var changeInProgress: PlatformError {
        PlatformError("A virtual display change is in progress.", status: 409)
    }

    /// The virtual display's desktop size in points, or nil when there is none.
    var virtualSize: (width: Int, height: Int)? {
        virtualID.flatMap(system.currentMode).map { ($0.width, $0.height) }
    }

    /// False when macOS cannot provide the display list, so nothing is removed on a guess.
    var hasPhysicalDisplay: Bool {
        guard let ids = system.onlineDisplays() else { return false }
        return ids.contains { $0 != virtualID && !system.isPlaceholder($0) }
    }

    private func save(_ next: Settings) throws {
        // A temporary display's modes end with it. In the file they would attach to a saved display that
        // returns at the next launch.
        let stored = virtual?.isTemporary == true ? next.withoutVirtualModes : next
        var root = SettingsStore.readDictionary(from: file)
        root["virtualDisplay"] = stored.virtualDisplay?.dictionary
        root["originalModes"] = stored.originalModes?.mapValues(\.dictionary)
        root["appliedModes"] = stored.appliedModes?.mapValues(\.dictionary)
        try SettingsStore.writeDictionary(root, to: file)
        settings = next
    }

    private func stableID(_ id: CGDirectDisplayID) -> String? {
        if id == virtualID { return "virtual" }
        return system.uuid(of: id)
    }

    func resolve(_ id: String) -> CGDirectDisplayID? {
        if id == "main" { return system.mainDisplay() }
        if id == "virtual" { return virtualID }
        return system.screens().first { stableID($0.id) == id }?.id
    }

    func match(_ id: CGDirectDisplayID, width: Int, height: Int, hiDPI: Bool) async throws {
        guard let key = stableID(id), let current = system.currentMode(of: id) else {
            throw PlatformError("This display is unavailable.", status: 404)
        }
        guard width > 0, height > 0 else { throw PlatformError("The display size must be positive.", status: 400) }
        if id == virtualID {
            lastVirtualUse = clock.now
            let scale = hiDPI ? 2 : 1
            if (width, height) == (current.width, current.height),
                current.pixelWidth == current.width * scale && current.pixelHeight == current.height * scale
            {
                return
            }
            let spec = VirtualSpec(width: width, height: height, hiDPI: hiDPI)
            try await apply(spec)
            var next = recordingOriginal(current, for: key)
            if virtual?.isTemporary == false { next.virtualDisplay = spec }
            try save(next)
            return
        }

        guard let target = system.mode(on: id, width: width, height: height, hiDPI: hiDPI) else {
            throw PlatformError("Unsupported display mode", status: 422)
        }
        if target.id == current.id { return }
        // The physical change lasts for the login session, including restarts.
        try save(recordingOriginal(current, applied: target, for: key))
        try system.setMode(target, on: id)
    }

    private func recordingOriginal(_ mode: PlatformDisplayMode, applied: PlatformDisplayMode? = nil, for key: String)
        -> Settings
    {
        var next = settings
        var originals = next.originalModes ?? [:]
        if originals[key] == nil { originals[key] = mode }
        next.originalModes = originals
        if let applied {
            var appliedMap = next.appliedModes ?? [:]
            appliedMap[key] = applied
            next.appliedModes = appliedMap
        }
        return next
    }

    func restorePhysicalModes() async {
        guard let originals = settings.originalModes, !originals.isEmpty else { return }
        for key in originals.keys where key != "virtual" {
            if let id = resolve(key), id != virtualID {
                try? await restoreMode(id, onlyIfUnchanged: true)
            }
        }
    }

    func restoreMode(_ id: CGDirectDisplayID, onlyIfUnchanged: Bool = false) async throws {
        guard let key = stableID(id), let current = system.currentMode(of: id) else {
            throw PlatformError("This display is unavailable.", status: 404)
        }
        if id == virtualID { lastVirtualUse = clock.now }
        guard let original = settings.originalModes?[key] else { return }
        if onlyIfUnchanged, let applied = settings.appliedModes?[key], !applied.matches(current) {
            var next = settings
            next.originalModes?[key] = nil
            next.appliedModes?[key] = nil
            try save(next)
            return
        }
        var restoredVirtual: VirtualSpec?
        if !original.matches(current) {
            if id == virtualID {
                let spec = VirtualSpec(
                    width: original.width, height: original.height, hiDPI: original.pixelWidth > original.width)
                try await apply(spec)
                restoredVirtual = spec
            } else {
                guard let target = original.restored(from: system.availableModes(on: id)) else {
                    throw PlatformError("This display no longer offers its original mode.", status: 422)
                }
                try system.setMode(target, on: id)
            }
        }
        var next = settings
        if let restoredVirtual, virtual?.isTemporary == false { next.virtualDisplay = restoredVirtual }
        next.originalModes?[key] = nil
        next.appliedModes?[key] = nil
        try save(next)
    }

    func row(_ id: CGDirectDisplayID, name: String? = nil) -> [String: Any]? {
        guard let key = stableID(id), let mode = system.currentMode(of: id) else { return nil }
        let isVirtual = id == virtualID
        let name = name ?? system.screens().first { $0.id == id }?.name
        let swap = system.swapsAxes(id)
        var info: [String: Any] = [
            "id": key, "name": name ?? (isVirtual ? "TailRemote Display" : "Display"),
            "width": swap ? mode.height : mode.width, "height": swap ? mode.width : mode.height,
            "pixelWidth": swap ? mode.pixelHeight : mode.pixelWidth,
            "pixelHeight": swap ? mode.pixelWidth : mode.pixelHeight, "refreshRate": mode.refreshRate,
            "primary": id == system.mainDisplay(), "isVirtual": isVirtual,
            "canRestore": settings.originalModes?[key].map { !$0.matches(mode) } ?? false,
        ]
        if system.isPlaceholder(id) { info["isPlaceholder"] = true }
        if !isVirtual {
            info["modes"] = system.compatibleModes(on: id)
        }
        return info
    }

    func list() -> [[String: Any]] {
        var rows = system.screens().compactMap { row($0.id, name: $0.name) }
        if let id = virtualID, !rows.contains(where: { $0["isVirtual"] as? Bool == true }), let pending = row(id) {
            rows.append(pending)
        }
        return rows
    }
}

struct PlatformError: LocalizedError {
    var errorDescription: String?
    var status: Int
    init(_ message: String, status: Int = 500) { errorDescription = message; self.status = status }
}
