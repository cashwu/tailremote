import AppKit
import ColorSync
import VirtualDisplay

/// Keeps a virtual display online. Releasing the last reference removes the display.
@MainActor
protocol VirtualMonitor: AnyObject {
    var displayID: CGDirectDisplayID { get }
}

extension TVVirtualMonitor: VirtualMonitor {}

/// Every read and change of the system's displays that `PlatformDisplays` needs.
/// Tests replace it so that they never touch the desktop.
@MainActor
protocol DisplaySystem {
    /// Includes mirrored displays. Returns nil when macOS cannot provide the list.
    func onlineDisplays() -> [CGDirectDisplayID]?
    func isPlaceholder(_ id: CGDirectDisplayID) -> Bool
    /// Displays that are part of the desktop, without mirrored secondaries.
    func screens() -> [(id: CGDirectDisplayID, name: String)]
    func mainDisplay() -> CGDirectDisplayID
    func uuid(of id: CGDirectDisplayID) -> String?

    func currentMode(of id: CGDirectDisplayID) -> PlatformDisplayMode?
    func availableModes(on id: CGDirectDisplayID) -> [PlatformDisplayMode]
    /// The mode that shows the desktop at this size, or nil when the display has none.
    func mode(on id: CGDirectDisplayID, width: Int, height: Int, hiDPI: Bool) -> PlatformDisplayMode?
    /// Sizes offered to viewers, as `[width, height, scale]`.
    func compatibleModes(on id: CGDirectDisplayID) -> [[Int]]
    func swapsAxes(_ id: CGDirectDisplayID) -> Bool
    func setMode(_ mode: PlatformDisplayMode, on id: CGDirectDisplayID) throws

    /// Resizes `monitor`, or creates a virtual display when it is nil, and extends the desktop onto it.
    /// Suspends until macOS publishes the mode. On failure a newly created display is removed.
    func applyVirtual(_ spec: VirtualSpec, to monitor: (any VirtualMonitor)?) async throws -> any VirtualMonitor
}

@MainActor
struct MacDisplaySystem: DisplaySystem {
    static func isPlaceholder(builtIn: Bool, vendor: UInt32, model: UInt32) -> Bool {
        // WindowServer can publish an "unkn"/"virt" display even without a monitor.
        !builtIn && vendor == 0x756E6B6E && model == 0x76697274
    }

    static func applyVirtualMode(_ apply: (Int) -> Bool) -> Bool {
        apply(120) || apply(60)
    }

    func onlineDisplays() -> [CGDirectDisplayID]? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return nil }
        return Array(ids.prefix(Int(count)))
    }

    func isPlaceholder(_ id: CGDirectDisplayID) -> Bool {
        Self.isPlaceholder(
            builtIn: CGDisplayIsBuiltin(id) != 0, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id)
        )
    }

    func screens() -> [(id: CGDirectDisplayID, name: String)] {
        NSScreen.screens.compactMap { screen in screen.platformDisplayID.map { ($0, screen.localizedName) } }
    }

    func mainDisplay() -> CGDirectDisplayID { CGMainDisplayID() }

    func uuid(of id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return (CFUUIDCreateString(nil, uuid) as String).lowercased()
    }

    func currentMode(of id: CGDirectDisplayID) -> PlatformDisplayMode? {
        CGDisplayCopyDisplayMode(id).map(PlatformDisplayMode.init)
    }

    func availableModes(on id: CGDirectDisplayID) -> [PlatformDisplayMode] {
        PlatformDisplayMode.available(on: id).map(PlatformDisplayMode.init)
    }

    func mode(on id: CGDirectDisplayID, width: Int, height: Int, hiDPI: Bool) -> PlatformDisplayMode? {
        guard let current = CGDisplayCopyDisplayMode(id) else { return nil }
        return PlatformDisplayMode.matching(on: id, current: current, width: width, height: height, hiDPI: hiDPI)
            .map(PlatformDisplayMode.init)
    }

    func compatibleModes(on id: CGDirectDisplayID) -> [[Int]] {
        guard let current = CGDisplayCopyDisplayMode(id) else { return [] }
        return PlatformDisplayMode.compatibleModes(on: id, current: current)
    }

    func swapsAxes(_ id: CGDirectDisplayID) -> Bool {
        guard let mode = CGDisplayCopyDisplayMode(id) else { return false }
        return PlatformDisplayMode.swapsAxes(display: id, mode: mode)
    }

    func setMode(_ mode: PlatformDisplayMode, on id: CGDirectDisplayID) throws {
        guard let target = PlatformDisplayMode.available(on: id).first(where: { $0.ioDisplayModeID == mode.id }) else {
            throw PlatformError("Unsupported display mode", status: 422)
        }
        try PlatformDisplayMode.set(target, on: id)
    }

    func applyVirtual(_ spec: VirtualSpec, to monitor: (any VirtualMonitor)?) async throws -> any VirtualMonitor {
        let prepared = try prepareVirtualApply(spec, on: monitor as? TVVirtualMonitor)
        let display = prepared.display
        let id = display.displayID
        // The layout transaction lets WindowServer publish the new display modes.
        try extendDisplay(id, origin: prepared.origin, bounds: prepared.bounds)
        var mode = try await publishedMode(for: spec, on: id)
        // WindowServer can restore a saved mirror relationship when the mode appears,
        // which causes CGDisplaySetDisplayMode to fail until un-mirrored.
        if CGDisplayIsInMirrorSet(id) != 0 { try extendDisplay(id, origin: prepared.origin, bounds: prepared.bounds) }
        if CGDisplayCopyDisplayMode(id)?.ioDisplayModeID != mode.ioDisplayModeID {
            var lastResult: CGError = .success
            for attempt in 0..<5 {
                if attempt > 0 {
                    try await Task.sleep(nanoseconds: 100_000_000)
                    if CGDisplayIsInMirrorSet(id) != 0 {
                        try extendDisplay(id, origin: prepared.origin, bounds: prepared.bounds)
                    }
                    mode = try await publishedMode(for: spec, on: id)
                    if CGDisplayCopyDisplayMode(id)?.ioDisplayModeID == mode.ioDisplayModeID {
                        lastResult = .success
                        break
                    }
                }
                lastResult = CGDisplaySetDisplayMode(id, mode, nil)
                if lastResult == .success { break }
            }
            guard lastResult == .success else {
                throw PlatformError(
                    "macOS could not activate virtual display mode \(mode.ioDisplayModeID) (\(lastResult.rawValue)).")
            }
        }
        // WindowServer can restore a saved mirror relationship when the mode appears.
        if CGDisplayIsInMirrorSet(id) != 0 { try extendDisplay(id, origin: prepared.origin, bounds: prepared.bounds) }
        // WindowServer remembers display modes per display-set combination and can revert
        // a physical display's custom resolution when the virtual display comes online.
        restoreSavedModes(prepared.savedModes)
        return display
    }

    @inline(never)
    private func prepareVirtualApply(
        _ spec: VirtualSpec, on monitor: TVVirtualMonitor?
    ) throws -> (
        display: TVVirtualMonitor,
        bounds: [CGDirectDisplayID: CGRect],
        savedModes: [CGDirectDisplayID: CGDisplayMode],
        origin: CGPoint
    ) {
        let desktop = NSScreen.screens.compactMap(\.platformDisplayID).filter { $0 != monitor?.displayID }
        var bounds: [CGDirectDisplayID: CGRect] = [:]
        var savedModes: [CGDirectDisplayID: CGDisplayMode] = [:]
        var rightEdge: CGFloat = 0
        for pid in desktop {
            let rect = CGDisplayBounds(pid)
            bounds[pid] = rect
            if rect.maxX > rightEdge { rightEdge = rect.maxX }
            if let m = CGDisplayCopyDisplayMode(pid) { savedModes[pid] = m }
        }
        let origin = monitor.map { CGDisplayBounds($0.displayID).origin } ?? CGPoint(x: rightEdge, y: 0)
        guard let display = monitor ?? TVVirtualMonitor(name: "TailRemote Display"),
            Self.applyVirtualMode({ rate in
                display.configure(
                    width: UInt(spec.width), height: UInt(spec.height), hiDPI: spec.hiDPI, refreshRate: CGFloat(rate)
                )
            })
        else {
            throw PlatformError("macOS could not activate the requested virtual display mode.")
        }
        return (display, bounds, savedModes, origin)
    }

    @inline(never)
    private func extendDisplay(_ id: CGDirectDisplayID, origin: CGPoint, bounds: [CGDirectDisplayID: CGRect]) throws {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else {
            throw PlatformError("Cannot configure displays.")
        }
        // A mirrored secondary is online but absent from NSScreen.screens.
        for other in onlineDisplays() ?? [] where CGDisplayMirrorsDisplay(other) == id {
            CGConfigureDisplayMirrorOfDisplay(config, other, kCGNullDirectDisplay)
            if let position = bounds[other]?.origin {
                CGConfigureDisplayOrigin(config, other, Int32(position.x), Int32(position.y))
            }
        }
        CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
        CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y))
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            throw PlatformError("Could not extend the desktop onto the virtual display.")
        }
    }

    @inline(never)
    private func restoreSavedModes(_ savedModes: [CGDirectDisplayID: CGDisplayMode]) {
        for (pid, savedMode) in savedModes {
            if let current = CGDisplayCopyDisplayMode(pid),
                current.ioDisplayModeID != savedMode.ioDisplayModeID
            {
                _ = CGDisplaySetDisplayMode(pid, savedMode, nil)
            }
        }
    }

    private func publishedMode(for spec: VirtualSpec, on id: CGDirectDisplayID) async throws -> CGDisplayMode {
        let scale = spec.hiDPI ? 2 : 1
        func lookup() -> CGDisplayMode? {
            PlatformDisplayMode.available(on: id).first {
                $0.width == spec.width && $0.height == spec.height && $0.pixelWidth == spec.width * scale
                    && $0.pixelHeight == spec.height * scale
            }
        }
        if let mode = lookup() { return mode }

        // WindowServer publishes some new mode lists after the main event loop
        // handles the reconfiguration. Wake on that notification, including on resize.
        let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { _ in continuation.yield(()) }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(3))
            continuation.finish()
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            timeout.cancel()
        }
        for await _ in changes {
            if let mode = lookup() { return mode }
        }
        if let mode = lookup() { return mode }
        let available = PlatformDisplayMode.available(on: id).map { "\($0.width)×\($0.height)@\($0.pixelWidth)" }
        throw PlatformError(
            "macOS did not publish \(spec.width) × \(spec.height) at \(scale)×. Available modes: \(available.joined(separator: ", "))."
        )
    }
}

private extension NSScreen {
    var platformDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
